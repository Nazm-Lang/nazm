# The provenance statement of a release archive (`openspec/changes/release-trust/`, D2): an in-toto
# Statement v1 with a SLSA provenance v1 predicate, made from the archive and nothing else.
#
#   python3 -I scripts/release-provenance.py make ARCHIVE               writes ARCHIVE.intoto.json
#   python3 -I scripts/release-provenance.py check ARCHIVE STATEMENT
#
# What it says is what the archive's SELFBUILD.txt records (`scripts/release-archive.sh` wrote it from a
# passed self-build): the source commit, the builder, the inputs by digest, the configuration and the
# record itself. Nothing is added from the machine it runs on, so the same archive always gives the same
# statement, and `check` makes it again and compares the bytes. Nothing in the archive is run.
#
# It is a claim of the maintainer, who signs its digest in SHA256SUMS. No SLSA level is claimed
# (docs/internal/bootstrap.md, section 6). Exit 0; 1 when a statement is refused; 2 for an archive
# that has no whole record to make one from.
import hashlib, json, os, re, sys, tarfile

REPO = "https://github.com/Nazm-Lang/nazm"
DOC = REPO + "/blob/main/docs/internal/bootstrap.md"
BUILD_TYPE = DOC + "#nazm-self-build-v1"
# The environment lines that name a tool or a library. The others name the machine, or repeat the record.
TOOLS = ("ProductVersion", "BuildVersion", "SDKSettings.json Version", "os-release", "clang", "gcc", "ld -v",
         "libc", "x86_64 linker", "x86_64 C library", "MACOSX_DEPLOYMENT_TARGET")


def stop(code, why):
    sys.stderr.write("release-provenance: %s\n" % why)
    sys.exit(code)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def selfbuild_of(archive):
    """The archive's triple and its SELFBUILD.txt; the archive holds one directory, nazm-TRIPLE."""
    m = re.fullmatch(r"nazm-([a-z0-9_-]+)\.tar\.gz", os.path.basename(archive))
    if not m:
        stop(2, "%s is not named nazm-TRIPLE.tar.gz" % archive)
    name = "nazm-%s/SELFBUILD.txt" % m.group(1)
    try:
        with tarfile.open(archive, "r:gz") as t:
            found = [x for x in t.getmembers() if x.name == name]
            if len(found) != 1 or not found[0].isfile():
                stop(2, "%s does not hold exactly one %s" % (archive, name))
            return m.group(1), t.extractfile(found[0]).read().decode("utf-8")
    except (OSError, EOFError, tarfile.TarError, UnicodeDecodeError) as e:
        stop(2, "%s cannot be read: %s" % (archive, e))


def section(text, heading):
    """The indented block under the line HEADING matches, as it was before it was indented."""
    m = re.search(r"(?m)^%s\n((?:  .*\n)+)" % heading, text)
    return "".join(line[2:] + "\n" for line in m.group(1).splitlines()) if m else ""


def field(text, key):
    m = re.search(r"(?m)^%s (.+)$" % re.escape(key), text)
    if not m:
        stop(2, "the record has no `%s` line" % key)
    return m.group(1)


def digest_field(text, key, size=64):
    v = field(text, key)
    if not re.fullmatch("[0-9a-f]{%d}" % size, v):
        stop(2, "`%s` is not a digest: %s" % (key, v))
    return v


def statement(archive):
    triple, sb = selfbuild_of(archive)
    with open(archive, "rb") as f:
        archive_sha = sha256(f.read())
    head = sb[sb.find("schema nazm.release-selfbuild/1\n"):] if "schema nazm.release-selfbuild/1\n" in sb else ""
    record = section(head, r"the self-build's record \(fixpoint\.txt\):")
    environment = section(head, r"the environment \(environment\.txt, PATH left out\):")
    if not record.startswith("schema nazm.selfbuild-record/1\n") or not record.endswith("\nresult passed\n") or not environment:
        stop(2, "SELFBUILD.txt does not carry a whole passed self-build record")
    commit, source = digest_field(head, "source-commit", 40), digest_field(head, "build-input-digest")
    for key, want in (("source-commit", commit), ("build-input-digest", source), ("target", triple)):
        if field(record, key) != want:
            stop(2, "the self-build record's `%s` is not SELFBUILD.txt's" % key)
    if field(head, "triple") != triple:
        stop(2, "SELFBUILD.txt is for %s, not %s" % (field(head, "triple"), triple))

    inputs = [
        {"name": "source", "uri": "git+" + REPO, "digest": {"gitCommit": commit}},
        {"name": "seed (the Rust nazm built from the source; it builds stage 0)",
         "digest": {"sha256": digest_field(record, "seed-sha256")}},
    ]
    byproducts = [{"name": "fixpoint.txt", "digest": {"sha256": sha256(record.encode())}}]
    # A cross-built archive names the self-build that made its builder.
    builder_record = section(head, r"the builder's record \(.*\):")
    if re.search("(?m)^builder-record-sha256 ", record):
        if sha256(builder_record.encode()) != digest_field(record, "builder-record-sha256"):
            stop(2, "the builder's record in SELFBUILD.txt is not the one the self-build names")
        inputs.append({"name": "builder (the last stage's nazm of the builder's record)",
                       "digest": {"sha256": digest_field(record, "builder-sha256")}})
        byproducts.append({"name": "fixpoint.txt of the builder", "digest": {"sha256": sha256(builder_record.encode())}})
    byproducts.append({"name": "environment.txt", "digest": {"sha256": digest_field(record, "environment-sha256")}})
    # Files nobody built here (`bundled` lines) are named by where they came from, or there is no statement.
    if re.search("(?m)^bundled ", head):
        sources = re.findall(r"(?m)^(https://\S+)\n\(SHA-256 ([0-9a-f]{64})\)$", sb)
        if not sources:
            stop(2, "SELFBUILD.txt lists bundled files and does not say what they were copied from")
        for uri, sha in sources:
            inputs.append({"name": "bundled files (copied, not built)", "uri": uri, "digest": {"sha256": sha}})

    lines = environment.splitlines()
    tools = [re.sub(r"\s+", " ", x) for x in lines if re.split(r"[:=]", x)[0] in TOOLS]
    tools += [b for a, b in zip(lines, lines[1:]) if a == "clang --version:"]
    return {
        "_type": "https://in-toto.io/Statement/v1",
        "subject": [{"name": os.path.basename(archive), "digest": {"sha256": archive_sha}}],
        "predicateType": "https://slsa.dev/provenance/v1",
        "predicate": {
            "buildDefinition": {
                "buildType": BUILD_TYPE,
                "externalParameters": {
                    "source": {"uri": "git+" + REPO, "digest": {"gitCommit": commit}},
                    "target": triple,
                    "version": field(head, "version"),
                },
                "internalParameters": {
                    "script": field(record, "script"),
                    "backend": field(record, "backend"),
                    "heapLimit": field(record, "heap-limit"),
                    "sourceTreeClean": field(head, "source-tree-clean"),
                    "buildInputDigest": source,
                    "tools": sorted(set(tools)),
                },
                "resolvedDependencies": inputs,
            },
            "runDetails": {
                "builder": {"id": DOC + "#the-release-builder"},
                "byproducts": byproducts,
            },
        },
    }


def encoded(archive):
    return (json.dumps(statement(archive), indent=2, sort_keys=True, ensure_ascii=True) + "\n").encode()


def check(archive, path):
    want = encoded(archive)
    with open(path, "rb") as f:
        have = f.read()
    if have != want:
        try:
            subject = json.loads(have)["subject"][0]
            other = subject["name"] != os.path.basename(archive) or subject["digest"] != json.loads(want)["subject"][0]["digest"]
        except (ValueError, KeyError, IndexError, TypeError):
            stop(1, "%s is not a provenance statement" % path)
        stop(1, "%s is about another archive than %s" % (path, archive) if other
             else "%s does not say what the record in %s says" % (path, archive))


def main(args):
    if len(args) == 2 and args[0] == "make":
        data = encoded(args[1])
        with open(args[1] + ".intoto.json", "wb") as f:
            f.write(data)
    elif len(args) == 3 and args[0] == "check":
        check(args[1], args[2])
    else:
        stop(2, "usage: release-provenance.py make ARCHIVE | check ARCHIVE STATEMENT")


main(sys.argv[1:])
