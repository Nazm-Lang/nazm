#!/usr/bin/env bash
# Verify a downloaded Nazm release (R1.5 D16, `openspec/changes/release-trust/` D3): what users run, and
# what the release checklist runs after signing.
#
#   scripts/verify-release.sh DIR IDENTITY ISSUER
#
# DIR holds the downloaded archive(s), the provenance statement of each (ARCHIVE.intoto.json), SHA256SUMS
# and SHA256SUMS.sigstore.json. IDENTITY and ISSUER are the signer the project publishes (SECURITY.md,
# nazm.dev). They are not read from DIR: whoever could change the archives could change that too, so
# DIR/SIGNER is never trusted. Each step rests on the one before it:
#
#   1. the signer is named, by you;
#   2. SHA256SUMS is signed by exactly that signer (cosign: certificate, signature, transparency log);
#   3. every file here is one SHA256SUMS lists, with that digest, and at least one is an archive;
#   4. each archive's provenance statement is there and says what the archive's own record says
#      (scripts/release-provenance.py).
#
# Exit 0 only when all four hold. 2: not verified, something needed is missing (a signer, cosign, python3);
# without cosign, steps 3 and 4 still run and what was not checked is said. 3: not signed. 4: signed by
# another, or not validly. 5: a file is refused. 6: a provenance statement is refused. Only cosign uses
# the network, for Sigstore's public keys. Nothing downloaded is run.
set -euo pipefail
refuse() { echo "REFUSED: $2" >&2; exit "$1"; }
here=$(cd -- "$(dirname -- "$0")" && pwd)
if command -v shasum > /dev/null 2>&1; then sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
else sha256_of() { sha256sum "$1" | cut -d' ' -f1; }; fi

# --- 1. the signer --------------------------------------------------------------------------------
if [ $# -ne 3 ] || [ -z "$2" ] || [ -z "$3" ]; then
  echo "usage: scripts/verify-release.sh DIR IDENTITY ISSUER" >&2
  echo "NOT VERIFIED: name the signer, as SECURITY.md publishes it. A SIGNER file in DIR is not proof of who signed." >&2
  exit 2
fi
dir=$1 identity=$2 issuer=$3
[ -d "$dir" ] || { echo "NOT VERIFIED: $dir is not a directory" >&2; exit 2; }
command -v python3 > /dev/null || { echo "NOT VERIFIED: python3 is needed to read the provenance statements" >&2; exit 2; }
sums="$dir/SHA256SUMS"
[ -f "$sums" ] || refuse 3 "SHA256SUMS is missing: there is nothing signed to check against"

# --- 2. the signature -----------------------------------------------------------------------------
[ -f "$sums.sigstore.json" ] || refuse 3 "SHA256SUMS.sigstore.json is missing: this release is not signed"
signed=no
if command -v cosign > /dev/null; then
  cosign verify-blob --bundle "$sums.sigstore.json" --certificate-identity "$identity" --certificate-oidc-issuer "$issuer" "$sums" >&2 \
    || refuse 4 "SHA256SUMS is not signed by $identity ($issuer)"
  signed=yes
fi

# --- 3. the files ---------------------------------------------------------------------------------
# A line is a digest, two spaces and a plain file name, once.
if grep -Evq '^[0-9a-f]{64}  [A-Za-z0-9_][A-Za-z0-9._-]*$' "$sums"; then refuse 5 "SHA256SUMS has a line that is not a digest and a file name"; fi
[ -z "$(cut -c67- "$sums" | sort | uniq -d)" ] || refuse 5 "SHA256SUMS lists a file twice"
archives=0 uncovered=
for f in "$dir"/* "$dir"/.[!.]*; do
  [ -e "$f" ] || [ -L "$f" ] || continue
  name=${f##*/}
  case $name in
    SHA256SUMS | SHA256SUMS.sigstore.json) continue ;;
    # Published beside the archives, and not in SHA256SUMS: said, and never counted.
    SIGNER | index.json | sbom.json) uncovered="$uncovered $name"; continue ;;
  esac
  want=$(awk -v n="$name" '$2 == n { print $1 }' "$sums")
  [ -n "$want" ] || refuse 5 "$name is not listed in SHA256SUMS"
  [ -f "$f" ] && [ "$(sha256_of "$f")" = "$want" ] || refuse 5 "$name does not have the digest SHA256SUMS gives"
  case $name in *.tar.gz) archives=$((archives + 1)) ;; esac
done
[ "$archives" -gt 0 ] || refuse 5 "there is no archive in $dir: nothing was checked"

# --- 4. the provenance ----------------------------------------------------------------------------
for f in "$dir"/*.tar.gz; do
  name=${f##*/}
  [ -f "$f.intoto.json" ] || refuse 6 "$name.intoto.json, the provenance statement of $name, is missing"
  python3 -I "$here/release-provenance.py" check "$f" "$f.intoto.json" || refuse 6 "the provenance statement of $name"
done

[ -z "$uncovered" ] || echo "not covered by the signature, not checked:$uncovered"
if [ "$signed" = no ]; then
  cat >&2 << TXT
NOT VERIFIED: cosign is not installed, so the signature was not checked.
  checked:     $archives archive(s) match SHA256SUMS, and each has a provenance statement that says what its record says
  not checked: who wrote SHA256SUMS. Whoever changed an archive could have changed it too.
Install cosign (https://docs.sigstore.dev/cosign/system_config/installation/) and run this again.
TXT
  exit 2
fi
echo "verified: $archives archive(s), each with its provenance, signed by $identity"
