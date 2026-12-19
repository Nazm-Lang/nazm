//! `cargo xtask host-run`: the one thing besides the contained runner that may start a program
//! written in Nazm on the macOS host (`docs/internal/runbook.md`, *What may run on the host: one
//! bounded-heap stage*; `openspec/changes/r6-host-qualification`, design decision 3).
//!
//! The rule it enforces is a ceiling from *inside*: a program built with `--heap-limit` counts
//! every byte it asks for and ends with `N0406` past its limit (`docs/user/spec.md`, *A bounded
//! heap*). So the runner does not trust a declaration; it reads the executable:
//!
//! - the counted heap is linked: the symbol `nz.heap_malloc` is in the file, or, in a stripped release
//!   image (which has no symbol table to name it), the heap unit's own message, whole, is: the heap
//!   unit is linked only when the program allocates, and carries that message and nothing else does;
//! - the limit is the number in the program's own `N0406` message, which the counted heap embeds
//!   and prints (`crates/nazm-runtime/src/heap.rs`, `message`); it must be present, single and at
//!   most 2 GiB.
//!
//! Then it admits at most two stages at once (a kernel lock on one of two files, plus a look for
//! a contained workload's container; two since 2026-10-22, the copyright holder's decision; with
//! `NAZM_HOST_RUN_WAIT_SECS=N` a third waits up to N seconds for a slot instead of being refused), runs it in the foreground in its own process group under a deadline
//! with its output drained and capped, and records its peak resident memory
//! (`/usr/bin/time -l`) and its wall time (the monotonic clock, spawn to reap, in the report line). A peak more than 256 MiB past the limit, or an
//! `N0406` that did not end the program with status 2, is the rule's **withdrawal condition**: it
//! is reported by that name, and a marker file makes every later run refuse until a person has
//! investigated and removed it.
//!
//! It is not a sandbox. It does not bound a task's stack, the image, C's allocations or children,
//! which is why it admits at most two at once (4 GiB of counted heap at worst) and keeps a
//! deadline.

use std::fs;
use std::io::Read;
#[cfg(unix)]
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};
use std::time::{Duration, Instant};

use crate::contained;

/// The most heap a host stage may be built with: 2 GiB.
pub(crate) const MAX_LIMIT: u64 = 2 * 1024 * 1024 * 1024;
/// How far past its limit a stage's peak resident memory may be before the rule is withdrawn.
pub(crate) const MARGIN: u64 = 256 * 1024 * 1024;
/// The deadline when none is given, and the longest one allowed.
const DEFAULT_DEADLINE: u64 = 900;
const MAX_DEADLINE: u64 = 3600;
/// The most of a program's stdout and of its stderr that is kept, unless `--max-output-mib` says
/// otherwise (never more than `MAX_OUTPUT_MIB`). Output past it is dropped and the run fails with
/// `EXIT_TRUNCATED`: a script comparing the output must never compare a prefix.
const OUTPUT_CAP: usize = 4 * 1024 * 1024;
const MAX_OUTPUT_MIB: usize = 256;
/// The largest executable the runner will read to check.
const MAX_IMAGE: u64 = 512 * 1024 * 1024;

const SYMBOL: &[u8] = b"nz.heap_malloc";
/// The heap unit's message up to its number (`nazm_runtime::heap`): the whole line, so a program's
/// own text that merely mentions a heap limit is not mistaken for the unit.
const LIMIT_BEFORE: &[u8] = b"nazm: error[N0406]: out of memory: the heap limit of ";
const LIMIT_AFTER: &[u8] = b" bytes is reached";
const N0406: &str = "error[N0406]";

/// Why a run is refused, by name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum Refusal {
    NotMacos,
    HostEnvironment(String),
    Usage(String),
    NoExecutable(String),
    NoCountedHeap,
    NoLimit,
    AmbiguousLimit(Vec<u64>),
    LimitTooLarge(u64),
    Withdrawn(String),
    AnotherStage,
    ContainedWorkload,
}

impl Refusal {
    /// The refusal's name, which the tests and the runbook cite.
    pub(crate) fn name(&self) -> &'static str {
        match self {
            Self::NotMacos => "not-macos",
            Self::HostEnvironment(_) => "host-environment",
            Self::Usage(_) => "usage",
            Self::NoExecutable(_) => "no-executable",
            Self::NoCountedHeap => "no-counted-heap",
            Self::NoLimit => "no-heap-limit",
            Self::AmbiguousLimit(_) => "ambiguous-heap-limit",
            Self::LimitTooLarge(_) => "heap-limit-too-large",
            Self::Withdrawn(_) => "withdrawn",
            Self::AnotherStage => "another-stage-running",
            Self::ContainedWorkload => "contained-workload-running",
        }
    }

    fn why(&self) -> String {
        match self {
            Self::NotMacos => {
                "the host runner is for the macOS host; elsewhere use `cargo xtask contained`"
                    .into()
            }
            Self::HostEnvironment(m) | Self::Usage(m) | Self::NoExecutable(m) => m.clone(),
            Self::NoCountedHeap => {
                "the executable does not link the counted heap (`nz.heap_malloc` is not in it): \
                 build it with `--heap-limit`"
                    .into()
            }
            Self::NoLimit => {
                "the executable carries no heap limit (its `N0406` message is not in it)".into()
            }
            Self::AmbiguousLimit(l) => format!("the executable names several heap limits: {l:?}"),
            Self::LimitTooLarge(l) => format!(
                "its heap limit is {l} bytes, over the 2 GiB ({MAX_LIMIT}) a host stage may have"
            ),
            Self::Withdrawn(m) => format!(
                "the rule is withdrawn: {m}. Host runs stay refused until it is investigated; \
                 then remove the marker file named above"
            ),
            Self::AnotherStage => {
                "two host stages this runner started are running: at most two at once".into()
            }
            Self::ContainedWorkload => {
                "a contained workload is running: no host stage beside it".into()
            }
        }
    }
}

/// The heap limit an executable's bytes show, once they show the counted heap linked.
pub(crate) fn heap_limit_of(image: &[u8]) -> Result<u64, Refusal> {
    let symbol = contains(image, SYMBOL);
    let mut found: Vec<u64> = Vec::new();
    let mut from = 0;
    while let Some(at) = find(image.get(from..).unwrap_or_default(), LIMIT_BEFORE) {
        let start = from + at + LIMIT_BEFORE.len();
        let rest = image.get(start..).unwrap_or_default();
        let digits = rest.iter().take_while(|b| b.is_ascii_digit()).count();
        let after = rest.get(digits..).unwrap_or_default();
        if digits > 0 && after.starts_with(LIMIT_AFTER) {
            if let Some(n) = rest
                .get(..digits)
                .and_then(|d| std::str::from_utf8(d).ok())
                .and_then(|d| d.parse::<u64>().ok())
            {
                if !found.contains(&n) {
                    found.push(n);
                }
            }
        }
        from = start;
    }
    // A release build is stripped, so the symbol is gone; the unit's message is its mark then.
    if !symbol && found.is_empty() {
        return Err(Refusal::NoCountedHeap);
    }
    match found.as_slice() {
        [] => Err(Refusal::NoLimit),
        [one] if *one > MAX_LIMIT => Err(Refusal::LimitTooLarge(*one)),
        [one] => Ok(*one),
        _ => Err(Refusal::AmbiguousLimit(found)),
    }
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

fn contains(hay: &[u8], needle: &[u8]) -> bool {
    find(hay, needle).is_some()
}

/// Peak resident memory in bytes from BSD `time -l`'s report (macOS reports bytes).
pub(crate) fn parse_peak_rss(report: &str) -> Option<u64> {
    report.lines().find_map(|l| {
        let n = l.trim().strip_suffix("maximum resident set size")?;
        n.trim().parse::<u64>().ok()
    })
}

/// Instructions retired from BSD `time -l`'s report (Apple silicon and recent Intel report it).
pub(crate) fn parse_instructions(report: &str) -> Option<u64> {
    report.lines().find_map(|l| {
        let n = l.trim().strip_suffix("instructions retired")?;
        n.trim().parse::<u64>().ok()
    })
}

/// The withdrawal condition a finished run shows, if any.
pub(crate) fn withdrawal(
    limit: u64,
    margin: u64,
    peak: Option<u64>,
    stderr: &str,
    code: Option<i32>,
) -> Option<String> {
    let Some(peak) = peak else {
        return Some("peak resident memory could not be read, so it cannot be compared".into());
    };
    if peak > limit.saturating_add(margin) {
        return Some(format!(
            "peak resident memory {peak} bytes exceeds the heap limit {limit} by more than {margin}"
        ));
    }
    if stderr.contains(N0406) && code != Some(2) {
        return Some(format!(
            "an N0406 was written but the program did not stop with status 2 (it ended {code:?})"
        ));
    }
    None
}

/// Whether `docker ps -q` output lists a contained workload's container.
pub(crate) fn lists_container(ps_quiet: &str) -> bool {
    ps_quiet.lines().any(|l| !l.trim().is_empty())
}

fn contained_running() -> bool {
    Command::new("docker")
        .args([
            "ps",
            "-q",
            "--filter",
            &format!("label={}", contained::RUN_OWNER),
        ])
        .output()
        .is_ok_and(|o| o.status.success() && lists_container(&String::from_utf8_lossy(&o.stdout)))
}

/// The lock files of the two stages that may run at once.
pub(crate) const SLOTS: [&str; 2] = ["lock", "lock-2"];
/// How long a stage may wait for a free slot, in seconds; unset, it is refused at once.
const WAIT_VAR: &str = "NAZM_HOST_RUN_WAIT_SECS";

/// Where the lock and the withdrawal marker live. `NAZM_HOST_RUN_DIR` moves them, for the tests.
fn state_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("NAZM_HOST_RUN_DIR") {
        return PathBuf::from(d);
    }
    let home = std::env::var_os("HOME").map_or_else(std::env::temp_dir, PathBuf::from);
    home.join(".cache").join("nazm-host-run")
}

struct Options {
    exe: PathBuf,
    args: Vec<String>,
    deadline: u64,
    margin: u64,
    /// Where the run's report line is appended; standard error when it is not given.
    report_to: Option<PathBuf>,
    output_cap: usize,
}

fn parse_args(args: &[String]) -> Result<Options, Refusal> {
    let usage = |m: &str| {
        Refusal::Usage(format!(
            "{m}\nusage: cargo xtask host-run [--deadline-secs N] [--report FILE] [--max-output-mib N] -- EXECUTABLE [ARGS...]"
        ))
    };
    let mut deadline = DEFAULT_DEADLINE;
    let mut margin = MARGIN;
    let mut report_to = None;
    let mut output_cap = OUTPUT_CAP;
    let mut i = 0;
    while let Some(a) = args.get(i) {
        match a.as_str() {
            "--" => {
                i += 1;
                break;
            }
            "--deadline-secs" => {
                deadline = args
                    .get(i + 1)
                    .and_then(|n| n.parse().ok())
                    .filter(|n| (1..=MAX_DEADLINE).contains(n))
                    .ok_or_else(|| usage(&format!("--deadline-secs takes 1..={MAX_DEADLINE}")))?;
                i += 2;
            }
            "--max-output-mib" => {
                output_cap = args
                    .get(i + 1)
                    .and_then(|n| n.parse::<usize>().ok())
                    .filter(|n| (1..=MAX_OUTPUT_MIB).contains(n))
                    .ok_or_else(|| {
                        usage(&format!("--max-output-mib takes 1..={MAX_OUTPUT_MIB}"))
                    })?
                    * 1024
                    * 1024;
                i += 2;
            }
            "--report" => {
                report_to = Some(PathBuf::from(
                    args.get(i + 1)
                        .ok_or_else(|| usage("--report takes a file"))?,
                ));
                i += 2;
            }
            // Only ever tighter than the rule's 256 MiB: for the tests of the breach report.
            "--margin-bytes" => {
                margin = args
                    .get(i + 1)
                    .and_then(|n| n.parse().ok())
                    .filter(|n| *n <= MARGIN)
                    .ok_or_else(|| usage("--margin-bytes takes at most 268435456"))?;
                i += 2;
            }
            other => return Err(usage(&format!("unknown option `{other}`"))),
        }
    }
    let Some(exe) = args.get(i) else {
        return Err(usage("no executable named"));
    };
    Ok(Options {
        exe: PathBuf::from(exe),
        args: args.get(i + 1..).unwrap_or_default().to_vec(),
        deadline,
        margin,
        report_to,
        output_cap,
    })
}

fn read_image(exe: &Path) -> Result<Vec<u8>, Refusal> {
    let bad = |m: String| Refusal::NoExecutable(format!("{}: {m}", exe.display()));
    let meta = fs::metadata(exe).map_err(|e| bad(e.to_string()))?;
    if !meta.is_file() {
        return Err(bad("not a regular file".into()));
    }
    #[cfg(unix)]
    if std::os::unix::fs::PermissionsExt::mode(&meta.permissions()) & 0o111 == 0 {
        return Err(bad("not executable".into()));
    }
    if meta.len() > MAX_IMAGE {
        return Err(bad(format!("larger than {MAX_IMAGE} bytes")));
    }
    let mut bytes = Vec::new();
    fs::File::open(exe)
        .and_then(|mut f| f.read_to_end(&mut bytes))
        .map_err(|e| bad(e.to_string()))?;
    Ok(bytes)
}

/// Reads one environment variable.
type EnvLookup = Box<dyn Fn(&str) -> Option<String>>;

/// `cargo xtask host-run [--deadline-secs N] -- EXECUTABLE [ARGS...]`.
/// What the runner asks of the machine it is on, as one value so a test can stand a Linux machine in
/// for a macOS one without a variable in the product: whether it is macOS, which program measures a
/// stage (`/usr/bin/time -l`), where the lock and marker live, and the environment it reads.
pub(crate) struct Host {
    macos: bool,
    time: PathBuf,
    state: Option<PathBuf>,
    env: EnvLookup,
    /// Whether a contained workload is running (`docker ps`).
    contained: fn() -> bool,
}

impl Host {
    fn real() -> Self {
        Self {
            macos: cfg!(target_os = "macos"),
            time: PathBuf::from("/usr/bin/time"),
            state: None,
            env: Box::new(|v| std::env::var(v).ok()),
            contained: contained_running,
        }
    }
}

pub(crate) fn host_run(args: &[String]) -> ExitCode {
    match run(args, &Host::real()) {
        Ok(code) => code,
        Err(r) => {
            eprintln!("host-run: refused [{}]: {}", r.name(), r.why());
            ExitCode::from(EXIT_REFUSED)
        }
    }
}

fn run(args: &[String], host: &Host) -> Result<ExitCode, Refusal> {
    if !host.macos {
        return Err(Refusal::NotMacos);
    }
    if let Some(m) = contained::host_env_refusal(&host.env) {
        return Err(Refusal::HostEnvironment(m));
    }
    let opts = parse_args(args)?;
    let limit = heap_limit_of(&read_image(&opts.exe)?)?;

    let dir = host.state.clone().unwrap_or_else(state_dir);
    let state = |e: std::io::Error| Refusal::Usage(format!("{}: {e}", dir.display()));
    fs::create_dir_all(&dir).map_err(state)?;
    let marker = dir.join("withdrawn");
    if let Ok(why) = fs::read_to_string(&marker) {
        return Err(Refusal::Withdrawn(format!(
            "{} (marker: {})",
            why.trim(),
            marker.display()
        )));
    }
    // Two slots, each a file whose kernel lock a running stage holds until it exits. With
    // `NAZM_HOST_RUN_WAIT_SECS=N` (1..=MAX_DEADLINE) a stage that finds both taken waits up to N
    // seconds for one to free instead of being refused at once: the limit stays two, a gate that
    // runs legs side by side only queues behind it.
    let wait = (host.env)(WAIT_VAR)
        .map(|v| {
            v.trim()
                .parse::<u64>()
                .ok()
                .filter(|n| (1..=MAX_DEADLINE).contains(n))
                .ok_or_else(|| {
                    Refusal::Usage(format!("{WAIT_VAR} takes 1..={MAX_DEADLINE}, not `{v}`"))
                })
        })
        .transpose()?
        .unwrap_or(0);
    let until = Instant::now() + Duration::from_secs(wait);
    let _lock = loop {
        let mut held = None;
        for slot in [SLOTS[0], SLOTS[1]] {
            let lock = fs::File::options()
                .read(true)
                .write(true)
                .create(true)
                .truncate(false)
                .open(dir.join(slot))
                .map_err(state)?;
            if lock.try_lock().is_ok() {
                held = Some(lock);
                break;
            }
        }
        match held {
            Some(lock) => break lock,
            None if Instant::now() < until => std::thread::sleep(Duration::from_millis(200)),
            None => return Err(Refusal::AnotherStage),
        }
    };
    if (host.contained)() {
        return Err(Refusal::ContainedWorkload);
    }

    let report = dir.join(format!("time-{}.txt", std::process::id()));
    let result = execute(&opts, &report, host);
    let _ = fs::remove_file(&report);
    let ran = result.map_err(Refusal::Usage)?;

    // The program's standard output is the only thing on this process's standard output, so a
    // script can compare it; the report goes with the program's standard error, after it.
    {
        use std::io::Write as _;
        let _ = std::io::stdout().write_all(&ran.stdout);
        let _ = std::io::stdout().flush();
        let _ = std::io::stderr().write_all(&ran.stderr);
    }
    let stderr_text = String::from_utf8_lossy(&ran.stderr).into_owned();
    let line = format!(
        "host-run: heap limit {limit} bytes; peak resident {} bytes; {}",
        ran.peak.map_or_else(|| "unknown".into(), |p| p.to_string()),
        if ran.timed_out {
            "DEADLINE reached, the stage was killed".to_owned()
        } else {
            format!("exit {:?}", ran.code)
        }
    ) + &ran
        .instructions
        .map_or_else(String::new, |n| format!("; instructions retired {n}"))
        + &format!("; wall {}", wall_text(ran.wall))
        + &if ran.truncated {
            format!(
                "; OUTPUT TRUNCATED at {} bytes (stdout {} bytes, stderr {} bytes)",
                opts.output_cap, ran.stdout_total, ran.stderr_total
            )
        } else {
            String::new()
        };
    // With `--report FILE` the report is appended there and standard error is the program's alone,
    // so a script can compare it.
    match &opts.report_to {
        None => eprintln!("{line}"),
        Some(file) => {
            use std::io::Write as _;
            let written = fs::File::options()
                .create(true)
                .append(true)
                .open(file)
                .and_then(|mut f| writeln!(f, "{line}"));
            if let Err(e) = written {
                return Err(Refusal::Usage(format!("{}: {e}", file.display())));
            }
        }
    }
    // A stage killed at its deadline leaves no resource report to read: not a breach.
    let unreadable_after_kill = ran.timed_out && ran.peak.is_none();
    if let Some(why) = withdrawal(limit, opts.margin, ran.peak, &stderr_text, ran.code)
        .filter(|_| !unreadable_after_kill)
    {
        let _ = fs::write(&marker, format!("{why} (running {})", opts.exe.display()));
        eprintln!(
            "host-run: WITHDRAWAL CONDITION: {why}. The host rule is withdrawn: only \
             `cargo xtask contained` until it is investigated (marker: {})",
            marker.display()
        );
        return Ok(ExitCode::from(EXIT_WITHDRAWN));
    }
    if ran.truncated && !ran.timed_out {
        return Ok(ExitCode::from(EXIT_TRUNCATED));
    }
    Ok(ExitCode::from(exit_status(ran.code, ran.timed_out)))
}

/// Status of a refused run, a stage past its deadline, a stage killed by a signal and a withdrawal.
/// They are the shell's own conventions where it has one (`timeout` uses 124), so a program's
/// status never has to be guessed from them: a script that needs the program's own status compares
/// it with these.
pub(crate) const EXIT_REFUSED: u8 = 1;
pub(crate) const EXIT_DEADLINE: u8 = 124;
pub(crate) const EXIT_SIGNALLED: u8 = 125;
pub(crate) const EXIT_WITHDRAWN: u8 = 70;
/// Output past `--max-output-mib` was dropped: what a script compared would be a prefix.
pub(crate) const EXIT_TRUNCATED: u8 = 126;

/// The status `host-run` exits with: the program's own, passed through.
pub(crate) fn exit_status(code: Option<i32>, timed_out: bool) -> u8 {
    if timed_out {
        return EXIT_DEADLINE;
    }
    match code {
        Some(c) => u8::try_from(c & 0xff).unwrap_or(EXIT_SIGNALLED),
        None => EXIT_SIGNALLED,
    }
}

/// A stage's wall time as the report line writes it: seconds, microsecond resolution.
pub(crate) fn wall_text(wall: Duration) -> String {
    format!("{:.6} s", wall.as_secs_f64())
}

struct Ran {
    /// Monotonic clock around the child's whole life (`/usr/bin/time` included), spawn to reap.
    wall: Duration,
    stdout: Vec<u8>,
    stderr: Vec<u8>,
    stdout_total: u64,
    stderr_total: u64,
    truncated: bool,
    code: Option<i32>,
    peak: Option<u64>,
    instructions: Option<u64>,
    timed_out: bool,
}

fn execute(opts: &Options, report: &Path, host: &Host) -> Result<Ran, String> {
    let mut cmd = Command::new(&host.time);
    cmd.arg("-l")
        .arg("-o")
        .arg(report)
        .arg(&opts.exe)
        .args(&opts.args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(unix)]
    cmd.process_group(0);
    let mut child = cmd
        .spawn()
        .map_err(|e| format!("cannot start {}: {e}", host.time.display()))?;
    let out = child
        .stdout
        .take()
        .map(|s| contained::drain(s, opts.output_cap));
    let err = child
        .stderr
        .take()
        .map(|s| contained::drain(s, opts.output_cap));
    let pgid = child.id();
    let start = Instant::now();
    // The child is reaped by a thread blocked in `wait`, which reads the clock the moment the child is
    // gone: a polling loop here added up to its interval to every wall time (the first 0.12.0 quiet
    // window read 20 ms steps into 100 ms fan-in runs). The deadline is a timeout on that thread's answer.
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let s = child.wait();
        let _ = tx.send((s, Instant::now()));
    });
    let mut timed_out = false;
    let (status, end) = match rx.recv_timeout(Duration::from_secs(opts.deadline)) {
        Ok((s, end)) => (s.map_err(|e| format!("waiting for the stage: {e}"))?, end),
        Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
            timed_out = true;
            // Our own process group, which we created for this one stage.
            let _ = Command::new("/bin/kill")
                .args(["-KILL", "--", &format!("-{pgid}")])
                .status();
            let (s, end) = rx.recv().map_err(|e| format!("reaping the stage: {e}"))?;
            (s.map_err(|e| format!("reaping the stage: {e}"))?, end)
        }
        Err(e) => return Err(format!("waiting for the stage: {e}")),
    };
    let wall = end.duration_since(start);
    let take = |rx: Option<std::sync::mpsc::Receiver<(Vec<u8>, u64)>>| {
        rx.and_then(|r| r.recv_timeout(Duration::from_secs(5)).ok())
            .unwrap_or_default()
    };
    let (stdout, stdout_total) = take(out);
    let (stderr, stderr_total) = take(err);
    let time_report = fs::read_to_string(report).ok();
    let peak = time_report.as_deref().and_then(parse_peak_rss);
    let instructions = time_report.as_deref().and_then(parse_instructions);
    Ok(Ran {
        wall,
        truncated: stdout_total > stdout.len() as u64 || stderr_total > stderr.len() as u64,
        stdout,
        stderr,
        stdout_total,
        stderr_total,
        code: status.code(),
        peak,
        instructions,
        timed_out,
    })
}

#[cfg(test)]
mod tests {
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
    use super::*;

    fn image(limit: &str, symbol: bool) -> Vec<u8> {
        let mut v = b"\0junk\0".to_vec();
        if symbol {
            v.extend_from_slice(b"_nz.heap_malloc\0");
        }
        v.extend_from_slice(
            format!(
                "nazm: error[N0406]: out of memory: the heap limit of {limit} bytes is reached\n"
            )
            .as_bytes(),
        );
        v
    }

    #[test]
    fn a_limit_is_read_from_the_programs_own_message() {
        assert_eq!(heap_limit_of(&image("4194304", true)), Ok(4_194_304));
        assert_eq!(heap_limit_of(&image("2147483648", true)), Ok(MAX_LIMIT));
    }

    #[test]
    fn a_program_without_the_counted_heap_is_refused() {
        assert_eq!(
            heap_limit_of(b"junk the heap limit of 4194304 bytes is reached, mentioned only"),
            Err(Refusal::NoCountedHeap)
        );
        assert_eq!(
            heap_limit_of(b"no heap at all"),
            Err(Refusal::NoCountedHeap)
        );
    }

    #[test]
    fn a_stripped_release_image_is_known_by_the_heap_units_message() {
        // no symbol table (`strip`), the message whole: admitted with its limit
        assert_eq!(heap_limit_of(&image("268435456", false)), Ok(268_435_456));
    }

    #[test]
    fn a_program_that_names_no_limit_is_refused() {
        assert_eq!(
            heap_limit_of(b"nz.heap_malloc and nothing else"),
            Err(Refusal::NoLimit)
        );
    }

    #[test]
    fn a_limit_over_two_gib_is_refused() {
        assert_eq!(
            heap_limit_of(&image("2147483649", true)),
            Err(Refusal::LimitTooLarge(2_147_483_649))
        );
    }

    #[test]
    fn two_different_limits_are_refused() {
        let mut v = image("1048576", true);
        v.extend(image("2097152", true));
        assert_eq!(
            heap_limit_of(&v),
            Err(Refusal::AmbiguousLimit(vec![1_048_576, 2_097_152]))
        );
    }

    #[test]
    fn the_instruction_count_is_read_from_the_time_report() {
        let r = "  1.00 real\n   123456 instructions retired\n  99 maximum resident set size\n";
        assert_eq!(parse_instructions(r), Some(123_456));
        assert_eq!(parse_instructions("no counter here\n"), None);
    }

    #[test]
    fn the_wall_time_is_written_in_seconds_with_microseconds() {
        assert_eq!(wall_text(Duration::from_millis(1234)), "1.234000 s");
        assert_eq!(wall_text(Duration::from_micros(7)), "0.000007 s");
    }

    #[test]
    fn the_peak_is_read_from_the_time_report() {
        let t = "        0.00 real         0.00 user         0.00 sys\n   1802240  maximum resident set size\n";
        assert_eq!(parse_peak_rss(t), Some(1_802_240));
        assert_eq!(parse_peak_rss("nothing"), None);
    }

    #[test]
    fn a_peak_past_the_limit_and_margin_withdraws_the_rule() {
        let l = 1 << 20;
        assert!(withdrawal(l, MARGIN, Some(l + MARGIN), "", Some(0)).is_none());
        assert!(withdrawal(l, MARGIN, Some(l + MARGIN + 1), "", Some(0)).is_some());
        assert!(withdrawal(l, MARGIN, None, "", Some(0)).is_some());
    }

    #[test]
    fn an_n0406_that_did_not_stop_the_program_withdraws_the_rule() {
        let l = 1 << 20;
        let said = "nazm: error[N0406]: out of memory";
        assert!(withdrawal(l, MARGIN, Some(1), said, Some(2)).is_none());
        assert!(withdrawal(l, MARGIN, Some(1), said, Some(0)).is_some());
        assert!(withdrawal(l, MARGIN, Some(1), said, None).is_some());
    }

    #[test]
    fn the_programs_exit_status_is_passed_through() {
        assert_eq!(exit_status(Some(0), false), 0);
        assert_eq!(exit_status(Some(2), false), 2);
        assert_eq!(exit_status(Some(255), false), 255);
        assert_eq!(exit_status(None, false), EXIT_SIGNALLED);
        assert_eq!(exit_status(Some(0), true), EXIT_DEADLINE);
        assert_eq!(exit_status(Some(3), true), EXIT_DEADLINE);
    }

    #[test]
    fn a_contained_workload_is_seen_in_docker_ps_output() {
        assert!(lists_container("0123abcd\n"));
        assert!(!lists_container("\n  \n"));
        assert!(!lists_container(""));
    }

    #[test]
    fn the_margin_may_only_be_tightened() {
        let a = |v: &[&str]| parse_args(&v.iter().map(|s| (*s).to_owned()).collect::<Vec<_>>());
        assert!(a(&["--margin-bytes", "0", "--", "x"]).is_ok());
        assert!(a(&["--margin-bytes", "268435457", "--", "x"]).is_err());
        assert!(a(&["--deadline-secs", "0", "--", "x"]).is_err());
        assert!(a(&["--deadline-secs", "3601", "--", "x"]).is_err());
        assert!(a(&["--"]).is_err());
    }

    /// A machine that is macOS as far as the runner can tell, with `time` replaced by a script that
    /// runs the stage and writes a BSD-style report of `peak` bytes, and its state in `dir`.
    #[cfg(unix)]
    fn macos_like(dir: &Path, peak: u64) -> Host {
        use std::os::unix::fs::PermissionsExt as _;
        let time = dir.join("fake-time");
        fs::write(
            &time,
            format!(
                "#!/bin/sh\nreport=$3\nshift 3\n\"$@\"\ncode=$?\nprintf '  {peak}  maximum resident set size\\n' > \"$report\"\nexit $code\n"
            ),
        )
        .unwrap();
        fs::set_permissions(&time, fs::Permissions::from_mode(0o755)).unwrap();
        Host {
            macos: true,
            time,
            state: Some(dir.join("state")),
            env: Box::new(|_| None),
            contained: || false,
        }
    }

    /// A stage: a script carrying the symbol and the limit message the runner reads, then `body`.
    #[cfg(unix)]
    fn stage(dir: &Path, name: &str, limit: &str, body: &str) -> PathBuf {
        use std::os::unix::fs::PermissionsExt as _;
        let p = dir.join(name);
        fs::write(
            &p,
            format!(
                "#!/bin/sh\n# _nz.heap_malloc\n# nazm: error[N0406]: out of memory: the heap limit of {limit} bytes is reached\n{body}"
            ),
        )
        .unwrap();
        fs::set_permissions(&p, fs::Permissions::from_mode(0o755)).unwrap();
        p
    }

    #[cfg(unix)]
    fn args(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| (*s).to_owned()).collect()
    }

    #[cfg(unix)]
    fn exit_of(r: &Result<ExitCode, Refusal>) -> String {
        format!("{r:?}")
    }

    #[cfg(unix)]
    fn refusal_of(r: Result<ExitCode, Refusal>) -> &'static str {
        match r {
            Err(e) => e.name(),
            Ok(c) => panic!("the run was not refused: {c:?}"),
        }
    }

    #[cfg(unix)]
    #[test]
    fn a_missing_or_non_executable_file_is_refused_by_name() {
        let d = tempfile::tempdir().unwrap();
        let host = macos_like(d.path(), 1);
        let absent = d.path().join("absent");
        let a = args(&["--", absent.to_str().unwrap()]);
        assert_eq!(refusal_of(run(&a, &host)), "no-executable");
        let data = d.path().join("data");
        fs::write(
            &data,
            "# nz.heap_malloc the heap limit of 1 bytes is reached",
        )
        .unwrap();
        let a = args(&["--", data.to_str().unwrap()]);
        assert_eq!(refusal_of(run(&a, &host)), "no-executable");
    }

    #[cfg(unix)]
    #[test]
    fn a_host_that_declares_containment_is_refused_by_name() {
        let d = tempfile::tempdir().unwrap();
        let exe = stage(d.path(), "ok", "4194304", "echo ran\n");
        for var in ["NAZM_CONTAINED", "NAZM_ALLOW_UNCONTAINED"] {
            let mut host = macos_like(d.path(), 1);
            host.env = Box::new(move |v| (v == var).then(|| "1".to_owned()));
            let a = args(&["--", exe.to_str().unwrap()]);
            assert_eq!(refusal_of(run(&a, &host)), "host-environment", "{var}");
        }
    }

    #[cfg(unix)]
    #[test]
    fn a_third_stage_is_refused_while_two_run() {
        let d = tempfile::tempdir().unwrap();
        let host = macos_like(d.path(), 1);
        fs::create_dir_all(d.path().join("state")).unwrap();
        let exe = stage(d.path(), "ok", "4194304", "echo ran\n");
        let a = args(&["--", exe.to_str().unwrap()]);
        let hold = |name: &str| {
            let f = fs::File::options()
                .read(true)
                .write(true)
                .create(true)
                .truncate(false)
                .open(d.path().join("state").join(name))
                .unwrap();
            // A test thread that forks in parallel inherits this descriptor until its exec, so
            // the lock can read as taken for a moment; wait that out rather than flake.
            let mut waited = 0;
            while f.try_lock().is_err() {
                assert!(waited < 500, "slot {name} never became free");
                waited += 1;
                std::thread::sleep(std::time::Duration::from_millis(10));
            }
            f
        };
        // One stage running: a second is admitted.
        let first = hold(SLOTS[0]);
        assert!(
            run(&a, &host).is_ok(),
            "a second stage runs beside the first"
        );
        // Two running: a third is refused.
        let second = hold(SLOTS[1]);
        assert_eq!(refusal_of(run(&a, &host)), "another-stage-running");
        // A slot is free once a stage ends.
        drop(first);
        // A parallel test's fork can hold an inherited copy of the freed slot until its exec;
        // a short wait rides that out (the slot itself is free).
        let patient = Host {
            env: Box::new(|v| (v == WAIT_VAR).then(|| "5".to_string())),
            ..macos_like(d.path(), 1)
        };
        assert!(
            run(&a, &patient).is_ok(),
            "a slot is free once a stage ends"
        );
        drop(second);
    }

    #[cfg(unix)]
    #[test]
    fn a_stage_told_to_wait_queues_for_a_slot_and_is_refused_when_the_wait_ends() {
        let d = tempfile::tempdir().unwrap();
        let state = d.path().join("state");
        fs::create_dir_all(&state).unwrap();
        let exe = stage(d.path(), "ok", "4194304", "echo ran\n");
        let a = args(&["--", exe.to_str().unwrap()]);
        let waiting = |secs: &'static str| Host {
            env: Box::new(move |v| (v == WAIT_VAR).then(|| secs.to_string())),
            ..macos_like(d.path(), 1)
        };
        let hold = |name: &str| {
            let f = fs::File::options()
                .read(true)
                .write(true)
                .create(true)
                .truncate(false)
                .open(state.join(name))
                .unwrap();
            let mut waited = 0;
            while f.try_lock().is_err() {
                assert!(waited < 500, "slot {name} never became free");
                waited += 1;
                std::thread::sleep(Duration::from_millis(10));
            }
            f
        };
        // A bad value is a usage refusal, not a silent zero.
        assert_eq!(refusal_of(run(&a, &waiting("soon"))), "usage");
        let first = hold(SLOTS[0]);
        let second = hold(SLOTS[1]);
        // Both slots stay taken: the wait ends and the stage is refused as before.
        let t0 = Instant::now();
        assert_eq!(refusal_of(run(&a, &waiting("1"))), "another-stage-running");
        assert!(t0.elapsed() >= Duration::from_millis(900), "it waited");
        // A slot frees while it waits: the stage is admitted and runs.
        let freer = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(500));
            drop(first);
        });
        assert!(
            run(&a, &waiting("30")).is_ok(),
            "admitted once a slot frees"
        );
        freer.join().unwrap();
        drop(second);
    }

    #[cfg(unix)]
    #[test]
    fn a_peak_past_the_limit_is_the_withdrawal_condition_and_later_runs_are_refused() {
        let d = tempfile::tempdir().unwrap();
        // A one-byte limit and no margin: the reported peak is past it.
        let over = stage(d.path(), "over", "1", "echo ran\n");
        let host = macos_like(d.path(), 4096);
        let a = args(&["--margin-bytes", "0", "--", over.to_str().unwrap()]);
        let r = run(&a, &host);
        assert!(
            exit_of(&r).contains(&format!("{EXIT_WITHDRAWN}")),
            "withdrawn: {r:?}"
        );
        let marker = d.path().join("state").join("withdrawn");
        assert!(marker.exists());

        let fine = stage(d.path(), "fine", "4194304", "echo ran\n");
        let b = args(&["--", fine.to_str().unwrap()]);
        assert_eq!(refusal_of(run(&b, &host)), "withdrawn");
        fs::remove_file(&marker).unwrap();
        assert!(run(&b, &host).is_ok());
        assert!(!marker.exists(), "a run within its limit leaves no marker");
    }

    #[cfg(unix)]
    #[test]
    fn a_stage_past_its_deadline_is_killed_with_its_children() {
        let d = tempfile::tempdir().unwrap();
        let pidfile = d.path().join("child.pid");
        let exe = stage(
            d.path(),
            "hangs",
            "4194304",
            &format!("sleep 30 &\necho $! > {}\nwait\n", pidfile.display()),
        );
        let report = d.path().join("report.txt");
        let a = args(&[
            "--deadline-secs",
            "1",
            "--report",
            report.to_str().unwrap(),
            "--",
            exe.to_str().unwrap(),
        ]);
        let r = run(&a, &macos_like(d.path(), 4096));
        assert!(
            exit_of(&r).contains(&format!("{EXIT_DEADLINE}")),
            "deadline status: {r:?}"
        );
        let said = fs::read_to_string(&report).unwrap();
        assert!(said.contains("DEADLINE reached"), "{said}");
        // The sleeper the stage started is gone, or killed and waiting to be reaped.
        let pid = fs::read_to_string(&pidfile).unwrap().trim().to_owned();
        assert!(
            gone_within(&pid, Duration::from_secs(5)),
            "the stage's child {pid} outlived its deadline"
        );
    }

    #[cfg(unix)]
    #[test]
    fn gone_within_finds_a_living_process_and_not_a_killed_one() {
        let mut child = Command::new("sleep").arg("30").spawn().unwrap();
        let pid = child.id().to_string();
        assert!(
            !gone_within(&pid, Duration::from_millis(200)),
            "a sleeping process is alive"
        );
        child.kill().unwrap();
        assert!(
            gone_within(&pid, Duration::from_secs(5)),
            "a killed, unreaped process counts as gone"
        );
        child.wait().unwrap();
        assert!(
            gone_within(&pid, Duration::from_secs(5)),
            "a reaped process is gone"
        );
    }

    /// Whether process `pid` is gone, or killed and only waiting to be reaped (state `Z`), within `limit`.
    /// A SIGKILLed child of a killed stage is orphaned and reaped by init when init gets to it, so signal 0
    /// alone can still find it for a moment (seen on GitHub's Ubuntu runner).
    #[cfg(unix)]
    fn gone_within(pid: &str, limit: Duration) -> bool {
        let start = Instant::now();
        loop {
            let o = Command::new("ps")
                .args(["-o", "stat=", "-p", pid])
                .output()
                .unwrap();
            let stat = String::from_utf8_lossy(&o.stdout).trim().to_owned();
            if !o.status.success() || stat.is_empty() || stat.starts_with('Z') {
                return true;
            }
            if start.elapsed() >= limit {
                return false;
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    #[cfg(unix)]
    #[test]
    fn the_report_line_carries_the_childs_wall_time() {
        let d = tempfile::tempdir().unwrap();
        let exe = stage(d.path(), "naps", "4194304", "sleep 0.3\necho ok\n");
        let report = d.path().join("report.txt");
        let a = args(&[
            "--report",
            report.to_str().unwrap(),
            "--",
            exe.to_str().unwrap(),
        ]);
        assert!(run(&a, &macos_like(d.path(), 4096)).is_ok());
        let said = fs::read_to_string(&report).unwrap();
        let wall: f64 = said
            .split("; wall ")
            .nth(1)
            .and_then(|t| t.split(" s").next())
            .and_then(|t| t.trim().parse().ok())
            .unwrap_or_else(|| panic!("no wall time in {said}"));
        assert!((0.3..5.0).contains(&wall), "wall {wall} in {said}");
        assert!(said.contains("peak resident 4096 bytes"), "{said}");
    }
}
