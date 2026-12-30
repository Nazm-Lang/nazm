//! The contained runner: the only path by which a generated compiler stage, the selfhost
//! suite, the self-build, fuzzing, the mutation catalogue or a heavy benchmark may run.
//!
//! # Why this exists rather than an environment variable
//!
//! `NAZM_CONTAINED=1` is a *declaration*. This is the ceiling. On 2026-09-21 the selfhost
//! suite panicked the machine three times: the stage drivers accumulated their output by
//! copying, `cargo test` runs one thread per core, and ten of them grew until nothing
//! could be scheduled. macOS could not have stopped it — `RLIMIT_AS` is an alias of
//! `RLIMIT_RSS` there and `setrlimit(2)` documents it as advisory, so the kernel prefers
//! to reclaim from an offender rather than refuse its allocation. A cgroup refuses.
//!
//! The runner sets `NAZM_CONTAINED=1` *inside* the container, where a real ceiling
//! applies. Nothing sets it on the host.
//!
//! # What is bounded, and how each was verified on this daemon
//!
//! | bound | mechanism | verified by |
//! | --- | --- | --- |
//! | memory | `--memory` | probe allocates *and touches* past the cap, `OOMKilled` observed |
//! | swap | `--memory-swap` equal to `--memory` | `memory.swap.max` reads 0 inside |
//! | CPU | `--cpus` | `cpu.max` inside |
//! | processes | `--pids-limit` | `pids.max` inside |
//! | disk | `--storage-opt size` | probe fills the writable layer |
//! | scratch | `tmpfs` with `size=` | probe overruns the tmpfs |
//! | single file | `--ulimit fsize` | probe writes past it |
//! | wall clock | deadline, then `docker kill` on the **container** | probe sleeps past it |
//! | output | concurrent drain with a byte cap | probe floods stdout and stderr |
//! | descendants | `--init` plus container teardown | probe detaches a grandchild |
//!
//! Killing the `docker` client is not killing the container, so the deadline kills the
//! container by name. The flag semantics follow `crates/nazm-bench/src/engine/docker.rs`,
//! which already documents why `--memory-swap` must equal `--memory`.

use std::io::Read;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::time::{Duration, Instant};

pub(crate) const IMAGE: &str = "nazm-contained:1.98.1";

/// The same image built for `linux/amd64` (Gate 3, `docs/internal/systems-domains.md` Part A): on an
/// Apple-silicon host it runs under emulation, and its evidence is labelled *emulated host*.
pub(crate) const IMAGE_AMD64: &str = "nazm-contained-amd64:1.98.1";

/// Whether this run uses [`IMAGE_AMD64`]; set once, from `cargo xtask contained --platform amd64`.
static AMD64: std::sync::OnceLock<bool> = std::sync::OnceLock::new();

/// Choose the image for this run (only the first call counts).
pub(crate) fn use_amd64(on: bool) {
    let _ = AMD64.set(on);
}

/// The image this run's workloads execute in.
pub(crate) fn image() -> &'static str {
    if AMD64.get().copied().unwrap_or(false) {
        IMAGE_AMD64
    } else {
        IMAGE
    }
}

/// `docker run`'s platform for [`image`]: nothing for the host's own.
fn platform_args() -> &'static [&'static str] {
    if AMD64.get().copied().unwrap_or(false) {
        &["--platform", "linux/amd64"]
    } else {
        &[]
    }
}

/// How much of the machine one contained workload may use. N14.1.
///
/// One owner for the three numbers that have to agree: the CPU quota the container gets,
/// the Cargo job count its builds use, and the libtest thread count its test runs use.
/// Every workload takes its values from here and nothing spells them again. Memory, swap,
/// pids, storage and deadlines are **not** part of a profile: they are ceilings, and a
/// profile never loosens one.
///
/// A profile is internal parallelism for **one** workload. It never means two workloads,
/// or two mutants, at once.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct ExecutionProfile {
    pub(crate) name: &'static str,
    pub(crate) milli_cpus: u32,
    pub(crate) cargo_jobs: u32,
    pub(crate) test_threads: u32,
    /// Test binaries run at once by the scheduled suite (`xtask workspace-tests`); 1 is
    /// `cargo test`'s own one-after-another. Only `tests` reads it. N32-H3.
    pub(crate) test_workers: u32,
}

impl ExecutionProfile {
    /// One CPU, one job, one thread: the rule the 2026-09-21 incident produced, kept as
    /// the conservative profile for debugging and for reproducing an old result, and the
    /// default for every workload the N14.1 calibration did not qualify for anything else.
    pub(crate) const P1: Self = Self {
        name: "p1",
        milli_cpus: 1000,
        cargo_jobs: 1,
        test_threads: 1,
        test_workers: 1,
    };
    /// Four CPUs, four jobs, four test threads: the fastest profile that stayed inside the
    /// frozen memory gates on the workloads it is the default for. P2, P4 with one and two
    /// test threads, and P6 were measured and dropped; `docs/internal/performance-log.md` says why.
    pub(crate) const P4T4: Self = Self {
        name: "p4t4",
        milli_cpus: 4000,
        cargo_jobs: 4,
        test_threads: 4,
        test_workers: 1,
    };
    /// Eight CPUs, eight jobs, eight test threads: the whole of the Linux VM's CPUs (R1.5 8.2,
    /// approved by the copyright holder 2026-10-22). Opt-in by name, under the same memory,
    /// swap and pid ceilings as every profile: a workload whose eight jobs cross them is
    /// stopped as any other, and keeps its calibrated default.
    pub(crate) const P8T8: Self = Self {
        name: "p8t8",
        milli_cpus: 8000,
        cargo_jobs: 8,
        test_threads: 8,
        test_workers: 1,
    };
    /// The scheduled suite's calibration candidates (N32-H3): the same four CPUs and four
    /// build jobs as P4T4, with test binaries run at once. Opt-in by name; no workload
    /// defaults to one, so a machine that has not measured them keeps P4T4.
    const fn scheduled(name: &'static str, workers: u32, threads: u32) -> Self {
        Self {
            name,
            milli_cpus: 4000,
            cargo_jobs: 4,
            test_threads: threads,
            test_workers: workers,
        }
    }
    pub(crate) const P4W2T2: Self = Self::scheduled("p4w2t2", 2, 2);
    pub(crate) const P4W3T2: Self = Self::scheduled("p4w3t2", 3, 2);
    pub(crate) const P4W4T1: Self = Self::scheduled("p4w4t1", 4, 1);
    pub(crate) const P4W2T4: Self = Self::scheduled("p4w2t4", 2, 4);
    pub(crate) const P4W1T4: Self = Self::scheduled("p4w1t4", 1, 4);

    /// Every profile a workload may be run under, by name.
    pub(crate) const ALL: &'static [Self] = &[
        Self::P1,
        Self::P4T4,
        Self::P8T8,
        Self::P4W1T4,
        Self::P4W2T2,
        Self::P4W3T2,
        Self::P4W4T1,
        Self::P4W2T4,
    ];

    pub(crate) fn by_name(name: &str) -> Option<Self> {
        Self::ALL.iter().copied().find(|p| p.name == name)
    }
}

/// Every limit the runner imposes. Defaults are budgets, not guesses: the migrated stages
/// peak near 11 MB, and `rustc` building this workspace needs on the order of 1-2 GB, so
/// 4 GiB leaves room for the build while staying well under the 7.75 GiB Linux VM.
/// Raising one of these to make a workload pass is the wrong move — investigate instead.
#[derive(Debug, Clone)]
pub(crate) struct Bounds {
    pub(crate) memory_mb: u32,
    /// The CPU quota, from [`Self::profile`]; kept as its own field because the probe
    /// sets it directly.
    pub(crate) milli_cpus: u32,
    /// The workload's internal parallelism, N14.1. Its job and thread counts reach the
    /// container as `NAZM_CARGO_JOBS` and `NAZM_TEST_THREADS`.
    pub(crate) profile: ExecutionProfile,
    pub(crate) pids: u32,
    pub(crate) storage_gb: u32,
    pub(crate) scratch_mb: u32,
    pub(crate) fsize_bytes: u64,
    pub(crate) deadline: Duration,
    pub(crate) output_cap: usize,
    /// What, if anything, may be copied out when the workload succeeds.
    ///
    /// `None` for every workload that produces nothing. The manifest inside is written by
    /// the workload and is therefore **data, not instruction**: it can say anything, and
    /// the supervisor decides what is permitted.
    pub(crate) export: Option<ExportPolicy>,
    /// The persistent verification target to mount at `/work/target`, by volume name
    /// (N32-H2). `None` for a workload that must not share build state — a benchmark, a
    /// release, an arbitrary `run` — which then builds on the image's own layer.
    pub(crate) cache: Option<String>,
}

impl Default for Bounds {
    fn default() -> Self {
        Self {
            memory_mb: 4096,
            milli_cpus: ExecutionProfile::P1.milli_cpus,
            profile: ExecutionProfile::P1,
            pids: 512,
            storage_gb: 8,
            scratch_mb: 512,
            fsize_bytes: 512 * 1024 * 1024,
            deadline: Duration::from_secs(3600),
            output_cap: 4 * 1024 * 1024,
            export: None,
            cache: None,
        }
    }
}

// ---------------------------------------------------------------------------
// The persistent verification target (N32-H2)
// ---------------------------------------------------------------------------

/// The label every harness-owned cache volume carries. Only a volume with it is ever
/// listed, pruned or removed; anything else on the machine is not this runner's.
pub(crate) const CACHE_OWNER: &str = "nazm.owner=nazm-verification-harness";
/// Bumped when what a cache volume holds, or how it is laid out, changes.
const CACHE_VERSION: &str = "1";
/// How many compatibility generations are kept. A new key beyond this removes the oldest.
const CACHE_GENERATIONS: usize = 2;
/// A volume over this many MiB is emptied at the start of the next workload that mounts
/// it. A cache is disposable; a disk filled over months is not.
pub(crate) const CACHE_MAX_MIB: u64 = 16 * 1024;

/// Everything a build artefact in the target could depend on that Cargo's own fingerprints
/// do not already cover — the toolchain and base image, the lockfile, the toolchain pin,
/// the flags and the profile. Source is not here: Cargo rebuilds from source bytes on disk,
/// and a mutation session extracts its copy with fresh modification times (`tar -m`), so
/// no workspace artefact of an earlier session is ever taken for current.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct CacheFields {
    pub(crate) image: String,
    pub(crate) lockfile: String,
    pub(crate) toolchain: String,
    pub(crate) rustflags: String,
    pub(crate) profile: String,
}

/// The compatibility key: BLAKE3 over a domain tag, the cache version and every field,
/// length-prefixed. Any change is a new key and a new volume — never a partial reuse.
pub(crate) fn cache_key(f: &CacheFields) -> String {
    let mut h = blake3::Hasher::new();
    for part in [
        "nazm.verification-cache",
        CACHE_VERSION,
        &f.image,
        &f.lockfile,
        &f.toolchain,
        &f.rustflags,
        &f.profile,
    ] {
        h.update(&(part.len() as u64).to_le_bytes());
        h.update(part.as_bytes());
    }
    h.finalize().to_hex().to_string()
}

/// Which cache a workload builds in, if any.
///
/// Two, never one: a mutation session's copy lives at `/work/mut` and every other build is
/// of the read-only checkout at `/src`. Cargo keeps the two apart for everything it hashes,
/// but a binary is also copied to `target/debug/<name>` under its bare name, and a unit it
/// finds fresh is not copied there again — so in one shared target a checkout's test could
/// run the binary a mutation session's copy last built, a mutant's included. N32-H2 found
/// exactly this: `nazm docs` built from `/work/mut` answering the workspace suite.
pub(crate) fn cache_namespace(workload: &str) -> Option<&'static str> {
    match workload {
        "mutate" => Some("mutate"),
        "tests" | "selfhost" | "selfbuild" | "sched" | "linux-selfbuild" | "linux-x86-build"
        | "wasi-run" | "elfrun" => Some("src"),
        _ => None,
    }
}

/// The volume a namespace and key name.
pub(crate) fn cache_volume(namespace: &str, key: &str) -> String {
    format!("nazm-verify-{namespace}-{}", key.get(..16).unwrap_or(key))
}

/// What a mutation session links its Rust with: the image's `ld.lld` (LLD 19), as `NAME=VALUE`
/// words for the session's `export`, one per Linux target. A campaign relinks a test binary for
/// every mutant, and GNU `ld` took more than half of that: 5.6 s a rebuild of `nazm-cli`'s
/// `cli_m_r` against 2.6 s (2026-12-29, three each). Cargo's per-target variables reach
/// only what Cargo builds, never the programs the tests build with `clang`. Every other workload keeps
/// GNU `ld`, so the suite's evidence is of the binaries it always was.
pub(crate) fn mutate_linker() -> String {
    ["AARCH64", "X86_64"]
        .map(|arch| {
            format!("CARGO_TARGET_{arch}_UNKNOWN_LINUX_GNU_RUSTFLAGS=\"{MUTATE_LINK_ARGS}\"")
        })
        .join(" ")
}

const MUTATE_LINK_ARGS: &str = "-Clink-arg=-fuse-ld=lld -Clink-arg=-B/usr/lib/llvm-19/bin";

/// This repository's fields, read now. The container sets no `RUSTFLAGS` and the host's is
/// not passed in, so the flags are the image's, and the mutation session's linker; they are
/// recorded rather than assumed.
pub(crate) fn cache_fields(repo: &Path) -> Result<CacheFields, String> {
    let image = Command::new("docker")
        .args([
            "image",
            "inspect",
            image(),
            "--format",
            "{{.Id}} {{json .Config.Env}}",
        ])
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned())
        .ok_or_else(|| format!("cannot inspect the image `{}`", image()))?;
    let digest = |name: &str| -> Result<String, String> {
        std::fs::read(repo.join(name))
            .map(|b| blake3::hash(&b).to_hex().to_string())
            .map_err(|e| format!("{name}: {e}"))
    };
    let rustflags = image
        .split_whitespace()
        .skip(1)
        .collect::<Vec<_>>()
        .join(" ");
    Ok(CacheFields {
        image: image
            .split_whitespace()
            .next()
            .unwrap_or_default()
            .to_owned(),
        lockfile: digest("Cargo.lock")?,
        toolchain: digest("rust-toolchain.toml")?,
        rustflags: format!("image env {rustflags}; no RUSTFLAGS passed; mutate {MUTATE_LINK_ARGS}"),
        profile: "dev and test, as Cargo.toml declares them".to_owned(),
    })
}

/// A harness-owned volume, as listed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct CacheVolume {
    pub(crate) name: String,
    pub(crate) namespace: String,
    pub(crate) key: String,
    pub(crate) created: u64,
}

/// Which of `owned` to remove so that at most [`CACHE_GENERATIONS`] of `current`'s
/// namespace remain, `current` always among them: the oldest others first. Another
/// namespace's volumes are never counted or removed here. Only harness-owned volumes are
/// ever passed.
pub(crate) fn cache_prunable(owned: &[CacheVolume], current: &str, namespace: &str) -> Vec<String> {
    let mut others: Vec<&CacheVolume> = owned
        .iter()
        .filter(|v| v.name != current && v.namespace == namespace)
        .collect();
    others.sort_by(|a, b| b.created.cmp(&a.created).then_with(|| a.name.cmp(&b.name)));
    others
        .into_iter()
        .skip(CACHE_GENERATIONS.saturating_sub(1))
        .map(|v| v.name.clone())
        .collect()
}

/// Every harness-owned cache volume. A volume without the owner label is never listed.
pub(crate) fn cache_list() -> Vec<CacheVolume> {
    let names: Vec<String> = Command::new("docker")
        .args([
            "volume",
            "ls",
            "-q",
            "--filter",
            &format!("label={CACHE_OWNER}"),
        ])
        .output()
        .map(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default();
    names
        .into_iter()
        .filter_map(|name| {
            let o = Command::new("docker")
                .args([
                    "volume",
                    "inspect",
                    &name,
                    "--format",
                    "{{index .Labels \"nazm.compat\"}} {{index .Labels \"nazm.created\"}} {{index .Labels \"nazm.owner\"}} {{index .Labels \"nazm.namespace\"}}",
                ])
                .output()
                .ok()?;
            let text = String::from_utf8_lossy(&o.stdout).trim().to_owned();
            let mut f = text.split_whitespace();
            let key = f.next()?.to_owned();
            let created = f.next()?.parse().ok()?;
            let owned = f.next()? == "nazm-verification-harness";
            let namespace = f.next().unwrap_or_default().to_owned();
            owned.then_some(CacheVolume {
                name,
                namespace,
                key,
                created,
            })
        })
        .collect()
}

/// The volume for this repository's key, created with its labels if it does not exist, and
/// older generations beyond the bound removed. The first mount of a new volume copies in
/// the image's warmed `/work/target`, so a cold key starts from the image, not from nothing.
pub(crate) fn cache_ensure(repo: &Path, namespace: &str) -> Result<String, String> {
    let fields = cache_fields(repo)?;
    let key = cache_key(&fields);
    let name = cache_volume(namespace, &key);
    let exists = Command::new("docker")
        .args(["volume", "inspect", &name])
        .output()
        .is_ok_and(|o| o.status.success());
    if !exists {
        let created = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_secs());
        let made = Command::new("docker")
            .args(["volume", "create"])
            .args(["--label", CACHE_OWNER])
            .args(["--label", &format!("nazm.compat={key}")])
            .args(["--label", &format!("nazm.created={created}")])
            .args(["--label", &format!("nazm.cache-version={CACHE_VERSION}")])
            .args(["--label", &format!("nazm.namespace={namespace}")])
            .arg(&name)
            .output()
            .map_err(|e| e.to_string())?;
        if !made.status.success() {
            return Err(String::from_utf8_lossy(&made.stderr).trim().to_owned());
        }
        eprintln!("contained: new verification cache {name} for compatibility key {key}");
    }
    for old in cache_prunable(&cache_list(), &name, namespace) {
        let _ = Command::new("docker").args(["volume", "rm", &old]).output();
        eprintln!("contained: removed the older verification cache {old}");
    }
    Ok(name)
}

/// Remove every harness-owned cache volume. The next workload is slower; nothing else
/// changes.
pub(crate) fn cache_clear() -> Vec<String> {
    let mut gone = Vec::new();
    for v in cache_list() {
        let o = Command::new("docker")
            .args(["volume", "rm", &v.name])
            .output();
        if o.is_ok_and(|o| o.status.success()) {
            gone.push(v.name);
        }
    }
    gone
}

/// Distinct outcomes. Collapsing these into "failed" is what lets a resource problem be
/// mistaken for a test problem, so they never share a variant.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Outcome {
    Passed,
    Failed(i32),
    Timeout,
    MemoryLimit,
    OutputOverflow,
    ToolFailure(String),
    ExportRefused(String),
    Unavailable(String),
}

impl Outcome {
    pub(crate) fn word(&self) -> &'static str {
        match self {
            Self::Passed => "passed",
            Self::Failed(_) => "failed",
            Self::Timeout => "timeout",
            Self::MemoryLimit => "memory-limit",
            Self::OutputOverflow => "output-overflow",
            Self::ToolFailure(_) => "tool-failure",
            Self::ExportRefused(_) => "export-refused",
            Self::Unavailable(_) => "unavailable",
        }
    }
}

/// Where artefacts may come from, where they may go, and which names are allowed.
#[derive(Debug, Clone)]
pub(crate) struct ExportPolicy {
    /// The manifest's path inside the container.
    pub(crate) manifest: String,
    /// The directory validated artefacts are moved into.
    pub(crate) dest: std::path::PathBuf,
    /// Exactly the names permitted. Decided by the supervisor from the mode it was asked
    /// for and the platform it independently measured — never from the manifest, which is
    /// the workload's own output.
    pub(crate) allowed: Vec<String>,
    /// The most any one artefact of this policy may be, in bytes.
    ///
    /// Stated per policy rather than as one constant, because the budgets are genuinely
    /// different and a single number would have to be the largest of them: a benchmark
    /// record is a few kilobytes and a release archive is tens of megabytes, and giving
    /// the record the archive's allowance would mean it could fill a disk unnoticed.
    /// Each caller writes down what its own artefact can legitimately be.
    pub(crate) max_bytes: u64,
}

pub(crate) struct Report {
    pub(crate) outcome: Outcome,
    pub(crate) stdout: String,
    pub(crate) stderr: String,
    pub(crate) stdout_bytes: u64,
    pub(crate) stderr_bytes: u64,
    pub(crate) elapsed: Duration,
    pub(crate) oom_killed: bool,
}

fn docker_available() -> Result<(), String> {
    match Command::new("docker").arg("info").output() {
        Ok(o) if o.status.success() => Ok(()),
        Ok(o) => Err(format!(
            "the Docker daemon is not reachable: {}",
            String::from_utf8_lossy(&o.stderr)
                .lines()
                .next()
                .unwrap_or("")
                .trim()
        )),
        Err(e) => Err(format!("could not run `docker`: {e}")),
    }
}

fn image_present() -> bool {
    Command::new("docker")
        .args(["image", "inspect", image()])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

/// Drains a stream to exhaustion on its own thread, keeping at most `cap` bytes. Draining
/// matters as much as capping: a child that fills a pipe nobody reads simply blocks, and
/// the deadline then reports a hang that is really a full buffer.
pub(crate) fn drain<R: Read + Send + 'static>(
    mut r: R,
    cap: usize,
) -> mpsc::Receiver<(Vec<u8>, u64)> {
    let (tx, rx) = mpsc::channel();
    std::thread::spawn(move || {
        let mut kept = Vec::new();
        let mut total: u64 = 0;
        let mut buf = [0u8; 64 * 1024];
        while let Ok(n) = r.read(&mut buf) {
            if n == 0 {
                break;
            }
            total += n as u64;
            if kept.len() < cap {
                let room = cap - kept.len();
                if let Some(slice) = buf.get(..n.min(room)) {
                    kept.extend_from_slice(slice);
                }
            }
        }
        let _ = tx.send((kept, total));
    });
    rx
}

/// Is this process under a memory ceiling it cannot exceed? `NAZM_CONTAINED=1` *and* a cgroup
/// v2 `memory.max` that is a number. The variable alone is a declaration, and on macOS — no
/// cgroup, and the contained image is Linux — it is never true (Q1-A2-02).
pub(crate) fn under_ceiling() -> bool {
    std::env::var("NAZM_CONTAINED").as_deref() == Ok("1")
        && ceiling_value(
            std::fs::read_to_string("/sys/fs/cgroup/memory.max")
                .ok()
                .as_deref(),
        )
}

/// `memory.max`'s text is a byte count, not `max` and not absent.
pub(crate) fn ceiling_value(memory_max: Option<&str>) -> bool {
    memory_max.is_some_and(|t| t.trim().parse::<u64>().is_ok_and(|n| n > 0))
}

/// Why a heavy workload refuses to start here, or `None` under a ceiling.
pub(crate) fn refuse_uncontained(what: &str) -> Option<String> {
    if under_ceiling() {
        return None;
    }
    Some(format!(
        "refusing to run `{what}` with no resource ceiling: it runs only inside the contained \
         runner (`cargo xtask contained …`), where `NAZM_CONTAINED=1` is set and the cgroup caps \
         memory. Setting the variable on a host does not make a ceiling (docs/internal/runbook.md)."
    ))
}

/// The supervisor runs on the host, so either variable in its own environment is the forbidden
/// host configuration, not a waiver it should pass on (`AGENTS.md`, *Always / never*).
pub(crate) fn host_env_refusal(get: impl Fn(&str) -> Option<String>) -> Option<String> {
    ["NAZM_CONTAINED", "NAZM_ALLOW_UNCONTAINED"]
        .into_iter()
        .find(|v| get(v).is_some())
        .map(|v| {
            format!(
                "contained: `{v}` is set in the host's environment; unset it. The runner sets \
                 `NAZM_CONTAINED=1` inside the container itself, and nothing sets either on a host."
            )
        })
}

/// The label every contained run's container carries from creation, with its supervisor's
/// pid and host beside it. Ownership is the label, never the name: a container named like
/// one of this runner's — a Compose service `nazm-postgres-1`, another user's run, a run on a
/// shared daemon from another machine — is not this runner's to remove (Q1-A2-01).
pub(crate) const RUN_OWNER: &str = "nazm.owner=nazm-contained-runner";
const SUPERVISOR_PID: &str = "nazm.supervisor-pid";
const SUPERVISOR_HOST: &str = "nazm.supervisor-host";

/// A container `docker ps` listed under [`RUN_OWNER`]: its name and its two supervisor labels.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Listed {
    pub(crate) name: String,
    pub(crate) pid: String,
    pub(crate) host: String,
}

/// Containers a supervisor on this host labelled as its own and then left behind by dying:
/// labelled [`RUN_OWNER`], named `nazm-<name>-<pid>` with the same `pid` in its label, the
/// label's host this one, and that `pid` certainly not a process (`alive` answers `true`
/// whenever it cannot tell). Exactly those. N32-H; Q1-A2-01.
///
/// Every contained run starts by removing them. The mounted checkout is read-only, so a
/// stranded container never holds the host's tree mutated; what it holds is a disposable
/// copy, a CPU and memory reservation, and a deadline still running.
pub(crate) fn stale(listed: &[Listed], host: &str, alive: impl Fn(u32) -> bool) -> Vec<String> {
    if host.is_empty() {
        return Vec::new();
    }
    listed
        .iter()
        .filter(|c| {
            let Some(rest) = c.name.strip_prefix("nazm-") else {
                return false;
            };
            let Some((workload, pid)) = rest.rsplit_once('-') else {
                return false;
            };
            let named = !workload.is_empty()
                && workload
                    .chars()
                    .all(|ch| ch.is_ascii_lowercase() || ch == '-');
            let pid = pid
                .parse::<u32>()
                .ok()
                .filter(|p| pid == p.to_string() && c.pid == pid);
            named && c.host == host && pid.is_some_and(|p| p != std::process::id() && !alive(p))
        })
        .map(|c| c.name.clone())
        .collect()
}

/// This machine's name, as the supervisor labels record it; empty when it cannot be read, and
/// then nothing is reaped.
pub(crate) fn host_name() -> String {
    Command::new("hostname")
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned())
        .unwrap_or_default()
}

/// Is `pid` a process? `ps -p`, not `kill -0`: `kill -0` also fails for a live process that
/// belongs to someone else (pid 1, another user's run), which would read as dead. When `ps`
/// itself cannot run, the answer is "alive" — an unknown is never a licence to remove.
fn process_alive(pid: u32) -> bool {
    Command::new("ps")
        .args(["-p", &pid.to_string(), "-o", "pid="])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_or(true, |s| s.success())
}

/// Remove the containers [`stale`] names, by exact name.
fn reap_stale() -> Vec<String> {
    let listed: Vec<Listed> = Command::new("docker")
        .args([
            "ps",
            "-a",
            "--filter",
            &format!("label={RUN_OWNER}"),
            "--format",
            &format!(
                "{{{{.Names}}}}\t{{{{.Label \"{SUPERVISOR_PID}\"}}}}\t{{{{.Label \"{SUPERVISOR_HOST}\"}}}}"
            ),
        ])
        .output()
        .map(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .filter_map(|l| {
                    let mut f = l.split('\t');
                    Some(Listed {
                        name: f.next()?.to_owned(),
                        pid: f.next()?.to_owned(),
                        host: f.next()?.to_owned(),
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    let gone = stale(&listed, &host_name(), process_alive);
    for n in &gone {
        let _ = Command::new("docker").args(["rm", "-f", n]).output();
    }
    gone
}

/// `argv`, with the cache's size bound checked first when a cache is mounted: over
/// [`CACHE_MAX_MIB`], the volume is emptied before the workload starts.
fn guarded(argv: &[&str], cached: bool) -> Vec<String> {
    let mut out: Vec<String> = argv.iter().map(|a| (*a).to_owned()).collect();
    if cached {
        if let (Some("sh"), Some("-c"), Some(script)) = (
            argv.first().copied(),
            argv.get(1).copied(),
            argv.get(2).copied(),
        ) {
            if let Some(last) = out.get_mut(2) {
                *last = format!(
                    "s=$(du -sm /work/target 2>/dev/null | cut -f1); \
                     if [ \"${{s:-0}}\" -gt {CACHE_MAX_MIB} ]; then \
                     echo \"contained: the verification cache is ${{s}} MiB, over {CACHE_MAX_MIB}; emptied\" >&2; \
                     find /work/target -mindepth 1 -maxdepth 1 -exec rm -rf {{}} +; fi; {script}"
                );
            }
        }
    }
    out
}

/// Runs `argv` inside the bounded environment with `repo` mounted read-only at `/src`.
/// The `docker` arguments a contained run is started with — every isolation property in one place,
/// a pure function a test can read (v1, Q1-A2-07: built inline, the properties held but nothing
/// asserted them). `container` is the run's name, `pid` and `host` the supervisor's.
pub(crate) fn run_argv(
    repo: &Path,
    container: &str,
    argv: &[&str],
    b: &Bounds,
    pid: u32,
    host: &str,
) -> Vec<String> {
    let mut a: Vec<String> = Vec::new();
    let mut push = |items: &[&str]| a.extend(items.iter().map(|s| (*s).to_owned()));
    // `--rm` only when nothing has to be copied out: a removed container has no files.
    if b.export.is_none() {
        push(&["run", "--rm"]);
    } else {
        push(&["run"]);
    }
    push(&["--name", container]);
    push(&["--label", RUN_OWNER]);
    push(&["--label", &format!("{SUPERVISOR_PID}={pid}")]);
    push(&["--label", &format!("{SUPERVISOR_HOST}={host}")]);
    push(&["--memory", &format!("{}m", b.memory_mb)]);
    // Equal to --memory: a cap that can be exceeded by swapping is not a cap.
    push(&["--memory-swap", &format!("{}m", b.memory_mb)]);
    push(&[
        "--cpus",
        &format!("{:.3}", f64::from(b.milli_cpus) / 1000.0),
    ]);
    push(&["--pids-limit", &b.pids.to_string()]);
    push(&["--storage-opt", &format!("size={}G", b.storage_gb)]);
    push(&["--ulimit", &format!("fsize={}", b.fsize_bytes)]);
    push(&[
        "--tmpfs",
        &format!("/scratch:rw,exec,size={}m", b.scratch_mb),
    ]);
    // Reaps orphans, so a detached grandchild cannot accumulate against the pid limit.
    push(&["--init"]);
    // No network, ever (N34): the image carries every crate and the repository every
    // asset, so a workload that reached for the network would be one whose evidence
    // could not be reproduced offline.
    push(&["--network", "none"]);
    push(&["--log-driver", "none"]);
    push(&[
        "--mount",
        &format!("type=bind,source={},target=/src,readonly", repo.display()),
    ]);
    if let Some(v) = &b.cache {
        push(&[
            "--mount",
            &format!("type=volume,source={v},target=/work/target"),
        ]);
    }
    // The only place a real ceiling applies, so the only place this is set.
    push(&["--env", "NAZM_CONTAINED=1"]);
    push(&["--env", &format!("NAZM_PROFILE={}", b.profile.name)]);
    push(&[
        "--env",
        &format!("NAZM_CARGO_JOBS={}", b.profile.cargo_jobs),
    ]);
    push(&[
        "--env",
        &format!("NAZM_TEST_THREADS={}", b.profile.test_threads),
    ]);
    push(&["--env", "CARGO_TARGET_DIR=/work/target"]);
    push(platform_args());
    push(&[image()]);
    a.extend(guarded(argv, b.cache.is_some()));
    a
}

pub(crate) fn run(repo: &Path, name: &str, argv: &[&str], b: &Bounds) -> Report {
    let empty = Report {
        outcome: Outcome::Passed,
        stdout: String::new(),
        stderr: String::new(),
        stdout_bytes: 0,
        stderr_bytes: 0,
        elapsed: Duration::ZERO,
        oom_killed: false,
    };
    if let Some(why) = host_env_refusal(|v| std::env::var(v).ok()) {
        return Report {
            outcome: Outcome::Unavailable(why),
            ..empty
        };
    }
    if let Err(why) = docker_available() {
        return Report {
            outcome: Outcome::Unavailable(why),
            ..empty
        };
    }
    for n in reap_stale() {
        eprintln!("contained: removed {n}, left behind by a supervisor that is no longer running");
    }
    if !image_present() {
        return Report {
            outcome: Outcome::Unavailable(format!(
                "image `{0}` is absent. Build it:\n    docker build {1}-f docker/contained.Dockerfile -t {0} .",
                image(),
                if platform_args().is_empty() { "" } else { "--platform linux/amd64 " }
            )),
            ..empty
        };
    }

    let container = format!("nazm-{name}-{}", std::process::id());
    let mut cmd = Command::new("docker");
    cmd.args(run_argv(
        repo,
        &container,
        argv,
        b,
        std::process::id(),
        &host_name(),
    ))
    .stdin(Stdio::null())
    .stdout(Stdio::piped())
    .stderr(Stdio::piped());

    let started = Instant::now();
    let mut child = match cmd.spawn() {
        Ok(c) => c,
        Err(e) => {
            return Report {
                outcome: Outcome::ToolFailure(format!("spawn: {e}")),
                ..empty
            };
        }
    };
    let (Some(cout), Some(cerr)) = (child.stdout.take(), child.stderr.take()) else {
        let _ = child.kill();
        return Report {
            outcome: Outcome::ToolFailure("docker gave no pipes to drain".to_owned()),
            ..empty
        };
    };
    let out_rx = drain(cout, b.output_cap);
    let err_rx = drain(cerr, b.output_cap);

    let mut timed_out = false;
    let status = loop {
        match child.try_wait() {
            Ok(Some(s)) => break Some(s),
            Ok(None) => {
                if started.elapsed() >= b.deadline {
                    timed_out = true;
                    // The container, not the client: terminating the client leaves the
                    // daemon's container running.
                    let _ = Command::new("docker").args(["kill", &container]).output();
                    let _ = child.wait();
                    break None;
                }
                std::thread::sleep(Duration::from_millis(50));
            }
            Err(e) => {
                return Report {
                    outcome: Outcome::ToolFailure(format!("wait: {e}")),
                    ..empty
                };
            }
        }
    };
    let elapsed = started.elapsed();
    let (okept, ototal) = out_rx.recv().unwrap_or_default();
    let (ekept, etotal) = err_rx.recv().unwrap_or_default();

    // `--rm` removes it, so inspect may legitimately find nothing; absence is not evidence
    // of an OOM either way, and the exit code carries the signal.
    let oom = Command::new("docker")
        .args(["inspect", &container, "--format", "{{.State.OOMKilled}}"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "true")
        .unwrap_or(false);
    let code = status.and_then(|s| s.code()).unwrap_or(-1);
    let cap = b.output_cap as u64;
    let overflow = ototal > cap || etotal > cap;
    let mut outcome = if timed_out {
        Outcome::Timeout
    } else if oom || code == 137 {
        Outcome::MemoryLimit
    } else if code == 0 {
        if overflow {
            Outcome::OutputOverflow
        } else {
            Outcome::Passed
        }
    } else {
        Outcome::Failed(code)
    };

    // Export only from a workload that succeeded, and only once the container has
    // stopped. A failed export is a failed command: copying nothing and reporting success
    // is how a missing artefact becomes an invisible one.
    if let Some(policy) = &b.export {
        if outcome == Outcome::Passed {
            if let Err(why) = export_validated(&container, policy) {
                outcome = Outcome::ExportRefused(why);
            }
        }
    }

    let _ = Command::new("docker")
        .args(["rm", "-f", &container])
        .output();

    Report {
        outcome,
        stdout: String::from_utf8_lossy(&okept).into_owned(),
        stderr: String::from_utf8_lossy(&ekept).into_owned(),
        stdout_bytes: ototal,
        stderr_bytes: etotal,
        elapsed,
        oom_killed: oom,
    }
}

/// Containers this runner left behind. Always zero, or the runner has a leak.
pub(crate) fn survivors() -> usize {
    Command::new("docker")
        .args(["ps", "-aq", "--filter", "name=nazm-"])
        .output()
        .map(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .filter(|l| !l.trim().is_empty())
                .count()
        })
        .unwrap_or(0)
}

/// Copies out exactly what the policy permits, or refuses and changes nothing.
///
/// The manifest is written by the workload, so every line of it is treated as a claim to
/// be checked rather than a fact. Artefacts are staged and validated first; the
/// destination is touched only once all of them pass, so a refusal cannot leave a
/// half-replaced baseline behind.
fn export_validated(container: &str, policy: &ExportPolicy) -> Result<(), String> {
    /// A manifest is a handful of short lines. Anything larger is not one.
    const MANIFEST_MAX: u64 = 4096;

    // Quiescence: a running container is still writing, and copying from one is copying
    // from a moving target.
    let running = Command::new("docker")
        .args(["inspect", container, "--format", "{{.State.Running}}"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "true")
        .unwrap_or(false);
    if running {
        return Err(format!("{container} is still running; refusing to export"));
    }

    let stage = std::env::temp_dir().join(format!("nazm-export-{container}"));
    let _ = std::fs::remove_dir_all(&stage);
    std::fs::create_dir_all(&stage).map_err(|e| format!("staging directory: {e}"))?;
    let cleanup = |s: &std::path::Path| {
        let _ = std::fs::remove_dir_all(s);
    };

    let result = (|| -> Result<Vec<(String, std::path::PathBuf)>, String> {
        let manifest_local = stage.join("EXPORTS");
        // Bounded during the transfer, not after it: a manifest larger than a manifest
        // could ever be is refused while the rest of it is still inside the container.
        copy_out_bounded(container, &policy.manifest, &manifest_local, MANIFEST_MAX)
            .map_err(|e| format!("manifest {}: {e}", policy.manifest))?;
        let text = std::fs::read_to_string(&manifest_local)
            .map_err(|e| format!("manifest is not text: {e}"))?;

        let dir = std::path::Path::new(&policy.manifest)
            .parent()
            .map_or_else(|| "/".to_owned(), |p| p.display().to_string());

        let mut seen: Vec<String> = Vec::new();
        let mut staged: Vec<(String, std::path::PathBuf)> = Vec::new();
        for line in text.lines().filter(|l| !l.trim().is_empty()) {
            let mut parts = line.split_whitespace();
            let (Some(name), Some(size), None) = (parts.next(), parts.next(), parts.next()) else {
                return Err(format!("malformed manifest line: {line:?}"));
            };
            if !policy.allowed.iter().any(|a| a == name) {
                return Err(format!(
                    "{name} is not permitted here; this run may export {:?}",
                    policy.allowed
                ));
            }
            if seen.iter().any(|s| s == name) {
                return Err(format!("{name} is listed twice"));
            }
            seen.push(name.to_owned());
            let declared: u64 = size
                .parse()
                .map_err(|_| format!("{name}: unreadable size {size:?}"))?;
            if declared > policy.max_bytes {
                return Err(format!(
                    "{name}: declared {declared} bytes, over this policy's {} budget",
                    policy.max_bytes
                ));
            }

            let local = stage.join(name);
            // The manifest's own claim is the transfer budget. Nothing crosses onto host
            // storage beyond the size it declared, and a symlink, directory or device node
            // is refused from the archive header — before any of it is extracted.
            let written = copy_out_bounded(container, &format!("{dir}/{name}"), &local, declared)
                .map_err(|e| format!("{name}: {e}"))?;
            if written != declared {
                return Err(format!(
                    "{name}: transferred {written} bytes, manifest declared {declared}"
                ));
            }
            staged.push((name.to_owned(), local));
        }
        if staged.is_empty() {
            return Err("the manifest named nothing".to_owned());
        }
        Ok(staged)
    })();

    let staged = match result {
        Ok(v) => v,
        Err(e) => {
            cleanup(&stage);
            return Err(e);
        }
    };

    // Everything validated; only now is the destination touched.
    for (name, local) in &staged {
        let dest = policy.dest.join(name);
        if let Err(e) = std::fs::copy(local, &dest) {
            cleanup(&stage);
            return Err(format!("{name}: could not place it: {e}"));
        }
        let bytes = std::fs::metadata(&dest).map(|m| m.len()).unwrap_or(0);
        eprintln!("contained: exported {name} ({bytes} bytes)");
    }
    cleanup(&stage);
    Ok(())
}

/// Copy one path out of a stopped container, refusing anything that is not a regular file
/// and stopping the moment the transfer exceeds `max` bytes.
///
/// `docker cp SRC DEST` writes the whole file to host storage and leaves every question
/// about it until afterwards, so a workload that emits a huge artefact has already filled
/// the disk by the time the check runs. Post-copy validation cannot enforce a transfer
/// budget — only the transfer can.
///
/// `docker cp SRC -` instead writes a tar stream to stdout, and a tar header states the
/// entry's type and size *before* any of its bytes follow. Reading the stream here means
/// a directory, a symlink, a device node or an oversized file is rejected while its
/// content is still inside the container, and that no more than `max` bytes are ever
/// written out. Returns how many bytes were written.
fn copy_out_bounded(
    container: &str,
    inside: &str,
    local: &std::path::Path,
    max: u64,
) -> Result<u64, String> {
    use std::io::{Read as _, Write as _};

    let mut child = Command::new("docker")
        .arg("cp")
        .arg(format!("{container}:{inside}"))
        .arg("-")
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .map_err(|e| format!("could not run docker cp: {e}"))?;
    let Some(mut stream) = child.stdout.take() else {
        let _ = child.kill();
        let _ = child.wait();
        return Err("docker cp gave no stream".to_owned());
    };

    // Every failure below goes through here: kill the transfer first, so a refused copy
    // cannot keep pulling bytes, then let docker's own message explain it if it has one.
    let stop = |child: &mut std::process::Child, why: String| -> String {
        let _ = child.kill();
        let said = child.stderr.take().map_or(String::new(), |s| {
            let mut buf = Vec::new();
            let _ = s.take(4096).read_to_end(&mut buf);
            String::from_utf8_lossy(&buf)
                .lines()
                .next()
                .unwrap_or_default()
                .trim()
                .to_owned()
        });
        let _ = child.wait();
        if said.is_empty() {
            why
        } else {
            format!("{why} ({said})")
        }
    };

    let mut header = [0_u8; 512];
    if let Err(e) = stream.read_exact(&mut header) {
        return Err(stop(
            &mut child,
            format!("no tar header from docker cp: {e}"),
        ));
    }
    let at = |lo: usize, hi: usize| -> &[u8] { header.get(lo..hi).unwrap_or_default() };
    if at(257, 262) != b"ustar" {
        return Err(stop(&mut child, "not a tar stream".to_owned()));
    }

    // Type before size: reject what should never be extracted at all.
    match header.get(156).copied().unwrap_or(0) {
        b'0' | 0 => {}
        b'2' => return Err(stop(&mut child, format!("{inside} is a symlink"))),
        b'5' => return Err(stop(&mut child, format!("{inside} is a directory"))),
        // Measured on this daemon: `docker cp` writes plain ustar for the short names and
        // small sizes exported here, so a PAX header means something about the artefact
        // changed — a very long name, a size past the octal field. Named rather than
        // folded into the catch-all so it reads as "unhandled", not as "malicious".
        b'x' | b'g' => {
            return Err(stop(
                &mut child,
                format!("{inside}: the archive is PAX-extended, which this path does not read"),
            ))
        }
        t => {
            let kind = char::from(t);
            return Err(stop(
                &mut child,
                format!("{inside} is not a regular file (tar entry type {kind:?})"),
            ));
        }
    }

    // A size with the high bit set is base-256 encoded, which tar uses only for sizes too
    // large for the octal field — over 8 GiB, and so far over any budget here that the
    // encoding alone settles it.
    if header.get(124).copied().unwrap_or(0) & 0x80 != 0 {
        return Err(stop(
            &mut child,
            format!(
                "{inside}: size is base-256 encoded, vastly over the {max}-byte transfer budget"
            ),
        ));
    }
    let raw = String::from_utf8_lossy(at(124, 136)).into_owned();
    let digits = raw.trim_matches(|c: char| c == '\0' || c == ' ');
    let size = match u64::from_str_radix(digits, 8) {
        Ok(n) => n,
        Err(_) => {
            return Err(stop(
                &mut child,
                format!("{inside}: unreadable tar size field {digits:?}"),
            ))
        }
    };
    if size > max {
        return Err(stop(
            &mut child,
            format!(
                "{inside}: the archive header declares {size} bytes, over the {max}-byte transfer budget"
            ),
        ));
    }

    // Only now does anything reach host storage, and only `size` bytes of it.
    let mut file = match std::fs::File::create(local) {
        Ok(f) => f,
        Err(e) => return Err(stop(&mut child, format!("{inside}: {e}"))),
    };
    let mut buf = vec![0_u8; 64 * 1024];
    let mut left = size;
    while left > 0 {
        let want = usize::try_from(left.min(buf.len() as u64)).unwrap_or(0);
        let Some(slot) = buf.get_mut(..want) else {
            return Err(stop(&mut child, format!("{inside}: internal buffer error")));
        };
        let n = match stream.read(slot) {
            Ok(0) => {
                return Err(stop(
                    &mut child,
                    format!("{inside}: the stream ended {left} bytes early"),
                ))
            }
            Ok(n) => n,
            Err(e) => return Err(stop(&mut child, format!("{inside}: {e}"))),
        };
        let Some(got) = slot.get(..n) else {
            return Err(stop(&mut child, format!("{inside}: short read")));
        };
        if let Err(e) = file.write_all(got) {
            return Err(stop(&mut child, format!("{inside}: {e}")));
        }
        left -= n as u64;
    }
    if let Err(e) = file.flush() {
        return Err(stop(&mut child, format!("{inside}: {e}")));
    }
    drop(file);

    // The payload is in hand; the rest of the archive is padding and end-of-file blocks
    // that nothing here needs, so the transfer stops rather than draining it.
    let _ = child.kill();
    let _ = child.wait();
    Ok(size)
}

/// The platform slug of the image the workloads run in, measured by the supervisor.
///
/// Not taken from this machine: a Darwin host driving a Linux image would name
/// `baseline-darwin-arm64.json` for a file the container called
/// `baseline-linux-aarch64.json`, and the export would silently miss. Not taken from the
/// workload either, since that is the thing being checked. The shape matches
/// `bench::baseline_path`, which is what actually writes the file.
pub(crate) fn image_platform_slug() -> Result<String, String> {
    let out = Command::new("docker")
        .args(["run", "--rm", "--network", "none"])
        .args(platform_args())
        .args([image(), "uname", "-sm"])
        .output()
        .map_err(|e| format!("could not run docker: {e}"))?;
    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr).trim().to_owned());
    }
    let host = String::from_utf8_lossy(&out.stdout).trim().to_owned();
    if host.is_empty() {
        return Err("`uname -sm` in the image said nothing".to_owned());
    }
    Ok(host
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() {
                c.to_ascii_lowercase()
            } else {
                '-'
            }
        })
        .collect())
}

#[cfg(test)]
mod tests {
    // The same allowance the integration tests carry: a fixture that cannot be built is a
    // broken test, and panicking says so at the line it happened.
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

    use super::*;

    fn fields() -> CacheFields {
        CacheFields {
            image: "sha256:image".to_owned(),
            lockfile: "lock".to_owned(),
            toolchain: "1.98.1".to_owned(),
            rustflags: "none".to_owned(),
            profile: "dev".to_owned(),
        }
    }

    /// Every compatibility field is in the key: a changed lockfile, toolchain, image,
    /// flags or profile is a new key and so a new volume, never a partial reuse. N32-H2.
    #[test]
    fn a_mutation_session_links_with_lld_on_both_linux_targets_and_quotes_its_flags() {
        let words = mutate_linker();
        for arch in ["AARCH64", "X86_64"] {
            assert!(
                words.contains(&format!(
                    "CARGO_TARGET_{arch}_UNKNOWN_LINUX_GNU_RUSTFLAGS=\"-Clink-arg=-fuse-ld=lld "
                )),
                "{words}"
            );
        }
        // `export A="…" B="…"`: a flag outside its quotes would be a name to export.
        assert_eq!(words.matches('"').count(), 4, "{words}");
    }

    #[test]
    fn every_compatibility_field_changes_the_cache_key() {
        let base = cache_key(&fields());
        assert_eq!(base, cache_key(&fields()));
        let changed: [fn(&mut CacheFields); 5] = [
            |f| f.lockfile = "lock2".to_owned(),
            |f| f.toolchain = "1.99.0".to_owned(),
            |f| f.image = "sha256:other".to_owned(),
            |f| f.rustflags = "-C target-cpu=native".to_owned(),
            |f| f.profile = "release".to_owned(),
        ];
        for change in changed {
            let mut f = fields();
            change(&mut f);
            assert_ne!(cache_key(&f), base);
            assert_ne!(
                cache_volume("src", &cache_key(&f)),
                cache_volume("src", &base)
            );
        }
        assert!(cache_volume("src", &base).starts_with("nazm-verify-src-"));
    }

    /// Pruning keeps the current volume and the newest other, and is only ever handed
    /// harness-owned volumes: `cache_list` filters on the owner label.
    #[test]
    fn pruning_keeps_the_current_generation_and_the_newest_other() {
        let v = |name: &str, created| CacheVolume {
            name: name.to_owned(),
            namespace: "src".to_owned(),
            key: name.to_owned(),
            created,
        };
        let owned = [v("a", 1), v("b", 3), v("c", 2), v("current", 0)];
        assert_eq!(cache_prunable(&owned, "current", "src"), ["c", "a"]);
        assert!(cache_prunable(&[v("current", 0)], "current", "src").is_empty());
        assert!(cache_prunable(&[v("b", 3), v("current", 0)], "current", "src").is_empty());
        // Another namespace's generations are its own.
        let mut m = v("m", 9);
        m.namespace = "mutate".to_owned();
        assert!(cache_prunable(&[m, v("current", 0)], "current", "src").is_empty());
    }

    /// A mutation session never builds in the target the checkout's workloads build in: a
    /// binary Cargo copies out under its bare name would otherwise cross from a mutation
    /// copy — a mutant's included — into the workspace suite. N32-H2.
    #[test]
    fn a_mutation_session_and_the_checkouts_workloads_never_share_a_target() {
        let mutate = cache_namespace("mutate");
        assert!(mutate.is_some());
        for w in [
            "tests",
            "selfhost",
            "selfbuild",
            "sched",
            "linux-selfbuild",
            "linux-x86-build",
            "wasi-run",
            "elfrun",
        ] {
            assert_eq!(cache_namespace(w), Some("src"), "{w}");
            assert_ne!(cache_namespace(w), mutate, "{w}");
        }
        // linux-x86-run builds nothing with Cargo: it runs what linux-x86-build made.
        for w in ["bench", "release", "run", "probe", "linux-x86-run"] {
            assert_eq!(cache_namespace(w), None, "{w}");
        }
        // The benchmark namespace is asked for by name, and is neither of these.
        assert_ne!(Some("bench"), mutate);
        assert_ne!(Some("bench"), cache_namespace("tests"));
    }

    /// The size bound runs before the workload's own script, and only where a cache is
    /// mounted.
    #[test]
    fn the_size_bound_guards_a_mounted_cache_only() {
        let argv = ["sh", "-c", "cd /src && cargo test"];
        let guarded_argv = guarded(&argv, true);
        let script = guarded_argv.get(2).unwrap();
        assert!(script.contains("du -sm /work/target"));
        assert!(script.ends_with("cd /src && cargo test"));
        assert_eq!(guarded(&argv, false), argv.map(str::to_owned).to_vec());
    }

    #[test]
    fn only_a_dead_supervisors_own_containers_are_stale() {
        let c = |name: &str, pid: &str, host: &str| Listed {
            name: name.to_owned(),
            pid: pid.to_owned(),
            host: host.to_owned(),
        };
        let listed = [
            c("nazm-mutate-100", "100", "here"),
            c("nazm-tests-200", "200", "here"),
            c("nazm-mutate-300", "300", "here"),
            c("nazm-run-0100", "0100", "here"),
            c("nazm-mutate-", "", "here"),
            c("nazm--400", "400", "here"),
            c("nazm-Mutate-500", "500", "here"),
            c("other-mutate-600", "600", "here"),
            c("nazm-mutate-700x", "700x", "here"),
            // Another machine's supervisor, on a shared daemon: its pid means nothing here.
            c("nazm-tests-800", "800", "elsewhere"),
            // A label whose pid disagrees with the name.
            c("nazm-tests-900", "901", "here"),
        ];
        // 300 is alive; every other pid is dead.
        let alive = |p: u32| p == 300;
        assert_eq!(
            stale(&listed, "here", alive),
            ["nazm-mutate-100", "nazm-tests-200"]
        );
        // This supervisor's own container is never stale, whatever liveness says.
        let own = [c(
            &format!("nazm-mutate-{}", std::process::id()),
            &std::process::id().to_string(),
            "here",
        )];
        assert!(stale(&own, "here", |_| false).is_empty());
        // No host name, no reaping.
        assert!(stale(&listed, "", |_| false).is_empty());
    }

    /// Q1-A2-02: a ceiling is a number in `memory.max`, and the supervisor refuses either
    /// variable in its own environment.
    #[test]
    fn a_declaration_is_not_a_ceiling() {
        assert!(ceiling_value(Some("4294967296\n")));
        assert!(!ceiling_value(Some("max\n")));
        assert!(!ceiling_value(Some("0")));
        assert!(!ceiling_value(None));
        if cfg!(target_os = "macos") {
            assert!(!under_ceiling());
            assert!(refuse_uncontained("mutate").is_some());
        }
        assert!(host_env_refusal(|_| None).is_none());
        for set in ["NAZM_CONTAINED", "NAZM_ALLOW_UNCONTAINED"] {
            let why = host_env_refusal(|v| (v == set).then(|| "1".to_owned())).unwrap();
            assert!(why.contains(set), "{why}");
        }
    }

    /// Q1-A2-01: ownership is the label, and liveness is `ps`. A container shaped like this
    /// runner's — Compose's `nazm-postgres-1` — is not listed under the label, so it is never
    /// a candidate; and pid 1, which `kill -0` reports as dead to an unprivileged user, is a
    /// live process.
    #[test]
    #[cfg_attr(
        windows,
        ignore = "the contained runner is Unix-only: pid 1 is no Windows process, and `ps` is MSYS's"
    )]
    fn a_foreign_container_named_like_ours_is_never_reaped() {
        let compose = Listed {
            name: "nazm-postgres-1".to_owned(),
            pid: "1".to_owned(),
            host: "here".to_owned(),
        };
        // Even listed with labels that match, pid 1 is alive.
        assert!(stale(std::slice::from_ref(&compose), "here", process_alive).is_empty());
        assert!(process_alive(1));
        // The listing asks Docker for the label, not the name.
        assert!(RUN_OWNER.starts_with("nazm.owner=") && RUN_OWNER != CACHE_OWNER);
    }

    use std::path::PathBuf;

    /// Small fixture image: anything with a shell. The export path never runs a workload,
    /// it only reads a stopped container, so the image's contents are irrelevant.
    const FIXTURE_IMAGE: &str = "alpine:3.20";

    fn docker_or_skip() -> bool {
        if std::env::var("NAZM_REQUIRE_DOCKER").as_deref() != Ok("1") {
            eprintln!("skipping: set NAZM_REQUIRE_DOCKER=1 to exercise the export path");
            return false;
        }
        let up = Command::new("docker")
            .arg("info")
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false);
        assert!(
            up,
            "NAZM_REQUIRE_DOCKER=1 but no daemon. These are the only tests that establish \
             the export path refuses what it should; skipping them silently would report \
             green on no evidence."
        );
        true
    }

    /// Leaves a *stopped* container whose `/out` holds whatever `script` created.
    fn fixture(name: &str, script: &str) -> String {
        let container = format!("nazm-exporttest-{name}-{}", std::process::id());
        let _ = Command::new("docker")
            .args(["rm", "-f", &container])
            .output();
        let out = Command::new("docker")
            .args([
                "run",
                "--name",
                &container,
                "--network",
                "none",
                FIXTURE_IMAGE,
            ])
            .args(["sh", "-c", &format!("mkdir -p /out && {script}")])
            .output()
            .expect("docker run");
        assert!(
            out.status.success(),
            "fixture {name} did not build: {}",
            String::from_utf8_lossy(&out.stderr)
        );
        container
    }

    fn drop_fixture(c: &str) {
        let _ = Command::new("docker").args(["rm", "-f", c]).output();
    }

    fn policy(dest: &std::path::Path, allowed: &[&str]) -> ExportPolicy {
        ExportPolicy {
            manifest: "/out/EXPORTS".to_owned(),
            dest: dest.to_path_buf(),
            allowed: allowed.iter().map(|s| (*s).to_owned()).collect(),
            // The fixtures below declare five bytes and ship two megabytes, so the budget
            // has to sit between the two for the oversized case to be the thing under
            // test rather than the budget itself.
            max_bytes: 1024 * 1024,
        }
    }

    fn scratch(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("nazm-exportdest-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).expect("dest");
        d
    }

    #[test]
    fn a_named_artefact_of_the_declared_size_is_exported() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "ok",
            "printf 'hello' > /out/record.json && echo \"record.json 5\" > /out/EXPORTS",
        );
        let dest = scratch("ok");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_ok(), "{r:?}");
        assert_eq!(
            std::fs::read_to_string(dest.join("record.json")).unwrap(),
            "hello"
        );
    }

    #[test]
    fn a_manifest_naming_a_file_that_is_not_there_is_refused() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture("missing", "echo \"record.json 5\" > /out/EXPORTS");
        let dest = scratch("missing");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "a missing artefact must refuse, got {r:?}");
        assert!(!dest.join("record.json").exists());
    }

    #[test]
    fn a_size_that_does_not_match_the_file_is_refused() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "mismatch",
            "printf 'hello' > /out/record.json && echo \"record.json 99\" > /out/EXPORTS",
        );
        let dest = scratch("mismatch");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "{r:?}");
        assert!(!dest.join("record.json").exists());
    }

    #[test]
    fn a_name_the_policy_does_not_permit_is_refused() {
        if !docker_or_skip() {
            return;
        }
        // A *check* run: the baseline is not among the permitted names.
        let c = fixture(
            "forbidden",
            "printf 'x' > /out/baseline.json && echo \"baseline.json 1\" > /out/EXPORTS",
        );
        let dest = scratch("forbidden");
        std::fs::write(dest.join("baseline.json"), "ORIGINAL").unwrap();
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "{r:?}");
        assert_eq!(
            std::fs::read_to_string(dest.join("baseline.json")).unwrap(),
            "ORIGINAL",
            "a refused export must leave the existing baseline exactly as it was"
        );
    }

    #[test]
    fn a_symlink_is_refused() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "symlink",
            "printf 'hello' > /out/real && ln -s real /out/record.json && echo \"record.json 5\" > /out/EXPORTS",
        );
        let dest = scratch("symlink");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "a symlink must refuse, got {r:?}");
    }

    #[test]
    fn an_oversized_manifest_is_refused_before_it_is_parsed() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "bigmanifest",
            "printf 'hello' > /out/record.json && i=0; while [ $i -lt 500 ]; do echo \"record.json 5\" >> /out/EXPORTS; i=$((i+1)); done",
        );
        let dest = scratch("bigmanifest");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "{r:?}");
        assert!(!dest.join("record.json").exists());
    }

    #[test]
    fn a_manifest_that_names_nothing_is_refused() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "empty",
            "printf 'hello' > /out/record.json && : > /out/EXPORTS",
        );
        let dest = scratch("empty");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "an empty manifest must refuse, got {r:?}");
    }

    #[test]
    fn a_malformed_line_is_refused() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "malformed",
            "printf 'hello' > /out/record.json && echo \"record.json 5 extra\" > /out/EXPORTS",
        );
        let dest = scratch("malformed");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        assert!(r.is_err(), "{r:?}");
    }

    /// The case post-copy validation cannot catch: a manifest declaring five bytes for an
    /// artefact holding two megabytes. The old path copied all two megabytes onto the host
    /// and only then compared sizes, so the budget was enforced after the damage.
    #[test]
    fn an_artefact_larger_than_it_declared_never_reaches_the_destination() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "oversized",
            "dd if=/dev/zero of=/out/record.json bs=1024 count=2048 2>/dev/null \
             && echo \"record.json 5\" > /out/EXPORTS",
        );
        let dest = scratch("oversized");
        let r = export_validated(&c, &policy(&dest, &["record.json"]));
        drop_fixture(&c);
        let why = format!("{r:?}");
        assert!(r.is_err(), "an oversized artefact must refuse, got {why}");
        assert!(
            why.contains("transfer budget"),
            "it must refuse during the transfer, not after it: {why}"
        );
        assert!(!dest.join("record.json").exists());
    }

    /// The same bound, measured on the transfer itself rather than through the policy:
    /// once the header is over budget nothing is written, so no file is created at all.
    #[test]
    fn the_transfer_stops_at_the_budget_before_writing() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture(
            "budget",
            "dd if=/dev/zero of=/out/record.json bs=1024 count=2048 2>/dev/null",
        );
        let dir = scratch("budget");
        let local = dir.join("record.json");
        let r = copy_out_bounded(&c, "/out/record.json", &local, 5);
        drop_fixture(&c);
        assert!(
            r.is_err(),
            "2 MiB against a 5-byte budget must refuse: {r:?}"
        );
        assert!(
            !local.exists(),
            "nothing may be written once the header is over budget"
        );
    }

    /// A non-regular entry is refused from the archive header, before extraction.
    #[test]
    fn a_directory_is_refused_from_the_header() {
        if !docker_or_skip() {
            return;
        }
        let c = fixture("dir", "mkdir -p /out/record.json");
        let dir = scratch("dir");
        let local = dir.join("record.json");
        let r = copy_out_bounded(&c, "/out/record.json", &local, 1024);
        drop_fixture(&c);
        let why = format!("{r:?}");
        assert!(r.is_err(), "a directory must refuse, got {why}");
        assert!(why.contains("directory"), "{why}");
        assert!(!local.exists());
    }

    /// The value after `flag` in a docker argument list, the first time it appears.
    fn after<'a>(a: &'a [String], flag: &str) -> Option<&'a str> {
        a.iter()
            .position(|x| x == flag)
            .and_then(|i| a.get(i + 1))
            .map(String::as_str)
    }

    /// Q1-A2-07: every isolation property of a contained run, read off the argument list it is
    /// started with — no network, the repository bound read-only, swap no larger than memory,
    /// every ceiling set, no daemon socket, no privilege — with and without the verification
    /// cache, which is the one other mount there may be.
    #[test]
    fn a_contained_run_is_isolated_by_its_arguments() {
        let repo = Path::new("/repo");
        let mut b = Bounds::default();
        for cache in [None, Some("nazm-verify".to_owned())] {
            b.cache = cache.clone();
            let a = run_argv(repo, "nazm-t-1", &["true"], &b, 7, "h");
            assert_eq!(after(&a, "--network"), Some("none"), "{a:?}");
            assert_eq!(
                after(&a, "--memory-swap"),
                after(&a, "--memory"),
                "swap past memory is not a cap: {a:?}"
            );
            assert_eq!(
                after(&a, "--memory"),
                Some(format!("{}m", b.memory_mb).as_str())
            );
            assert!(after(&a, "--pids-limit").is_some() && after(&a, "--cpus").is_some());
            assert!(after(&a, "--storage-opt").is_some() && after(&a, "--ulimit").is_some());
            assert!(a.iter().any(|x| x == "--init"), "{a:?}");
            let mounts: Vec<&str> = a
                .iter()
                .enumerate()
                .filter(|(_, x)| *x == "--mount")
                .filter_map(|(i, _)| a.get(i + 1).map(String::as_str))
                .collect();
            assert!(
                mounts.contains(&"type=bind,source=/repo,target=/src,readonly"),
                "{mounts:?}"
            );
            // The repository read-only; the cache the only other mount, and a named volume.
            assert_eq!(mounts.len(), 1 + usize::from(cache.is_some()), "{mounts:?}");
            for m in &mounts {
                assert!(
                    m.ends_with(",readonly") || m.starts_with("type=volume,"),
                    "a writable bind: {m}"
                );
            }
            for x in &a {
                assert!(
                    !x.contains("docker.sock"),
                    "the daemon's socket mounted: {a:?}"
                );
                assert!(
                    !matches!(
                        x.as_str(),
                        "--privileged" | "--cap-add" | "--device" | "--pid" | "--ipc" | "--userns"
                    ),
                    "{x}: {a:?}"
                );
                assert!(!x.starts_with("--network=") && !x.starts_with("--volume") && x != "-v");
            }
            assert!(a.iter().any(|x| x == "NAZM_CONTAINED=1"), "{a:?}");
        }
    }
}
