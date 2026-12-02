//! The token-cost benchmark driver (`cargo xtask token-bench`), release-0-12-0 item 3.4.
//!
//! It puts the same small tasks to Claude Code headless (`claude -p`) in each arm's language,
//! one fresh sandbox per (task, arm, repeat), judges each solution against hidden cases outside
//! the sandbox, and records tokens, turns and time as one JSON line per entry. It runs on the
//! holder's subscription, so it paces itself: a minimum gap between runs, no start while a
//! working session looks busy, a wait for the reset when a limit is hit, and resume by skipping
//! finished entries. `docs/internal/research/evaluation.md` is the protocol; the design is
//! `openspec/changes/token-benchmark/design.md`.
//!
//! ```text
//! cargo xtask token-bench plan     --tasks DIR [--arms A,B] [--repeats N]
//! cargo xtask token-bench validate --tasks DIR [--arms A,B]
//! cargo xtask token-bench run      --tasks DIR --out DIR --model M [options]
//! cargo xtask token-bench report   --out DIR
//! ```
//!
//! Nothing here decides anything: the decision rule of the protocol (§6) is not applied, and
//! no pre-registration is written. That is the holder's act.

mod claude;
mod pace;
mod record;
mod report;
mod taskset;
mod verify;

use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::{Duration, Instant};

use claude::Answer;
use record::Record;
use taskset::{Arm, Task, TaskSet};

/// Exit status of a run that stopped because a working session was busy.
const EXIT_DEFERRED: u8 = 3;
/// Exit status of a run that stopped because a limit's wait passed the ceiling.
const EXIT_LIMITED: u8 = 4;

#[derive(Debug)]
struct Opts {
    tasks: PathBuf,
    out: PathBuf,
    arms: Option<Vec<String>>,
    only_tasks: Option<Vec<String>>,
    repeats: u32,
    model: Option<String>,
    effort: Option<String>,
    max_turns: u32,
    timeout: Duration,
    case_timeout: Duration,
    claude: String,
    min_gap: Duration,
    retry_gap: Duration,
    idle_check: bool,
    activity_dir: PathBuf,
    quiet: Duration,
    wait_idle: Duration,
    limit_margin: Duration,
    limit_fallback: Duration,
    limit_ceiling: Duration,
    retry_void: bool,
    limit: Option<usize>,
}

fn secs(v: &str, flag: &str) -> Result<Duration, String> {
    let n: f64 = v
        .parse()
        .map_err(|_| format!("{flag}: {v:?} is not a number of seconds"))?;
    if !n.is_finite() || n < 0.0 {
        return Err(format!("{flag}: {v:?} is not a number of seconds"));
    }
    Ok(Duration::from_secs_f64(n))
}

fn home_projects() -> PathBuf {
    std::env::var_os("HOME")
        .map_or_else(|| PathBuf::from("."), PathBuf::from)
        .join(".claude")
        .join("projects")
}

fn list(v: &str) -> Vec<String> {
    v.split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

fn parse(args: &[String]) -> Result<Opts, String> {
    let mut o = Opts {
        tasks: PathBuf::from("bench/token/trial"),
        out: PathBuf::from("bench-runs/token-trial"),
        arms: None,
        only_tasks: None,
        repeats: 1,
        model: None,
        effort: None,
        max_turns: 30,
        timeout: Duration::from_secs(900),
        case_timeout: Duration::from_secs(20),
        claude: "claude".to_owned(),
        min_gap: Duration::from_secs(120),
        retry_gap: Duration::from_secs(30),
        idle_check: true,
        activity_dir: home_projects(),
        quiet: Duration::from_secs(300),
        wait_idle: Duration::ZERO,
        limit_margin: Duration::from_secs(60),
        limit_fallback: Duration::from_secs(900),
        limit_ceiling: Duration::from_secs(8 * 3600),
        retry_void: false,
        limit: None,
    };
    let mut it = args.iter();
    while let Some(flag) = it.next() {
        let mut value = |name: &str| {
            it.next()
                .cloned()
                .ok_or_else(|| format!("{name} needs a value"))
        };
        match flag.as_str() {
            "--tasks" => o.tasks = PathBuf::from(value(flag)?),
            "--out" => o.out = PathBuf::from(value(flag)?),
            "--arms" => o.arms = Some(list(&value(flag)?)),
            "--only" => o.only_tasks = Some(list(&value(flag)?)),
            "--repeats" => {
                o.repeats = value(flag)?
                    .parse()
                    .map_err(|_| "--repeats needs a whole number".to_owned())?;
            }
            "--model" => o.model = Some(value(flag)?),
            "--effort" => o.effort = Some(value(flag)?),
            "--max-turns" => {
                o.max_turns = value(flag)?
                    .parse()
                    .map_err(|_| "--max-turns needs a whole number".to_owned())?;
            }
            "--timeout-secs" => o.timeout = secs(&value(flag)?, flag)?,
            "--case-timeout-secs" => o.case_timeout = secs(&value(flag)?, flag)?,
            "--claude" => o.claude = value(flag)?,
            "--min-gap-secs" => o.min_gap = secs(&value(flag)?, flag)?,
            "--retry-gap-secs" => o.retry_gap = secs(&value(flag)?, flag)?,
            "--no-idle-check" => o.idle_check = false,
            "--activity-dir" => o.activity_dir = PathBuf::from(value(flag)?),
            "--quiet-secs" => o.quiet = secs(&value(flag)?, flag)?,
            "--wait-idle-secs" => o.wait_idle = secs(&value(flag)?, flag)?,
            "--limit-margin-secs" => o.limit_margin = secs(&value(flag)?, flag)?,
            "--limit-fallback-secs" => o.limit_fallback = secs(&value(flag)?, flag)?,
            "--limit-ceiling-secs" => o.limit_ceiling = secs(&value(flag)?, flag)?,
            "--retry-void" => o.retry_void = true,
            "--limit" => {
                o.limit = Some(
                    value(flag)?
                        .parse()
                        .map_err(|_| "--limit needs a whole number".to_owned())?,
                );
            }
            other => return Err(format!("unknown option {other}")),
        }
    }
    // Children run in other directories, so every path they are handed must be absolute.
    for p in [&mut o.tasks, &mut o.out, &mut o.activity_dir] {
        *p = std::path::absolute(&*p).map_err(|e| format!("{}: {e}", p.display()))?;
    }
    if o.repeats == 0 || o.max_turns == 0 {
        return Err("--repeats and --max-turns must be at least 1".to_owned());
    }
    Ok(o)
}

pub(crate) fn run(args: &[String]) -> ExitCode {
    let Some((cmd, rest)) = args.split_first() else {
        eprintln!("{USAGE}");
        return ExitCode::FAILURE;
    };
    let result = parse(rest).and_then(|o| match cmd.as_str() {
        "plan" => plan(&o),
        "validate" => validate(&o),
        "run" => drive(&o),
        "report" => report_cmd(&o),
        other => Err(format!("unknown token-bench command {other}\n{USAGE}")),
    });
    match result {
        Ok(code) => ExitCode::from(code),
        Err(e) => {
            eprintln!("token-bench: {e}");
            ExitCode::FAILURE
        }
    }
}

const USAGE: &str = "usage: cargo xtask token-bench plan|validate|run|report [options]
  --tasks DIR (bench/token/trial)  --out DIR (bench-runs/token-trial)  --arms A,B  --only T,U
  --repeats N (1)  --model M (required for run)  --effort E  --max-turns N (30)
  --timeout-secs N (900)  --min-gap-secs N (120)  --claude PATH (claude)
  --no-idle-check  --activity-dir DIR  --quiet-secs N (300)  --wait-idle-secs N (0)
  --limit-ceiling-secs N (28800)  --retry-void  --limit N";

struct Selection<'a> {
    arms: Vec<&'a Arm>,
    tasks: Vec<&'a Task>,
}

fn select<'a>(set: &'a TaskSet, o: &Opts) -> Result<Selection<'a>, String> {
    let arms = match &o.arms {
        None => set.arms.iter().collect(),
        Some(ids) => ids
            .iter()
            .map(|id| set.arm(id).ok_or_else(|| format!("no arm {id}")))
            .collect::<Result<Vec<_>, _>>()?,
    };
    let tasks = match &o.only_tasks {
        None => set.tasks.iter().collect(),
        Some(ids) => ids
            .iter()
            .map(|id| set.task(id).ok_or_else(|| format!("no task {id}")))
            .collect::<Result<Vec<_>, _>>()?,
    };
    if arms.is_empty() || tasks.is_empty() {
        return Err("nothing selected".to_owned());
    }
    Ok(Selection { arms, tasks })
}

/// One scheduled entry.
struct Entry<'a> {
    task: &'a Task,
    arm: &'a Arm,
    repeat: u32,
}

/// The order of the run. Repeats are blocks; within a block each task is run in every arm,
/// and the arms' order is rotated from one task to the next, so that a slow hour or a
/// tightening limit does not land on one arm (`evaluation.md` §4, arms are interleaved).
fn schedule<'a>(sel: &Selection<'a>, repeats: u32) -> Vec<Entry<'a>> {
    let mut v = Vec::new();
    for repeat in 1..=repeats {
        for (ti, task) in sel.tasks.iter().enumerate() {
            let n = sel.arms.len();
            let shift = ti.saturating_add(usize::try_from(repeat - 1).unwrap_or(0));
            for k in 0..n {
                let idx = k.saturating_add(shift).checked_rem(n).unwrap_or(0);
                if let Some(arm) = sel.arms.get(idx) {
                    v.push(Entry { task, arm, repeat });
                }
            }
        }
    }
    v
}

fn plan(o: &Opts) -> Result<u8, String> {
    let set = taskset::load(&o.tasks)?;
    let sel = select(&set, o)?;
    let entries = schedule(&sel, o.repeats);
    println!(
        "task set {} ({} tasks, {} arms), digest {}",
        set.root.display(),
        set.tasks.len(),
        set.arms.len(),
        set.digest
    );
    println!("{} entries:", entries.len());
    for e in &entries {
        println!("  {}", record::key(&e.task.id, &e.arm.id, e.repeat));
    }
    if let Some(e) = entries.first() {
        let cfg = claude_config(o, o.model.as_deref().unwrap_or("MODEL"));
        println!();
        println!("the first entry would run, in a fresh sandbox as its working directory:");
        println!(
            "  {} {}  < prompt",
            cfg.program,
            claude::args(&cfg, e.arm).join(" ")
        );
        println!("with this prompt:\n---\n{}---", set.prompt(e.task, e.arm));
    }
    Ok(0)
}

/// Run every reference solution against its hidden cases: the cases agree with the references,
/// and the arms' commands work on this machine.
fn validate(o: &Opts) -> Result<u8, String> {
    let set = taskset::load(&o.tasks)?;
    let sel = select(&set, o)?;
    let dir = o.out.join("validate");
    let mut bad = 0;
    for arm in &sel.arms {
        for task in &sel.tasks {
            let Some(reference) = set.reference(task, arm) else {
                println!("no reference  {} {}", task.id, arm.id);
                bad += 1;
                continue;
            };
            let scratch = verify::scratch_dir(&dir, &record::key(&task.id, &arm.id, 0));
            match verify::judge(task, arm, &reference, &scratch, o.case_timeout) {
                Ok(j) if j.verdict == verify::Verdict::Pass => {
                    println!("pass          {} {} ({} cases)", task.id, arm.id, j.total);
                }
                Ok(j) => {
                    println!(
                        "FAIL          {} {}: {} ({} of {})",
                        task.id,
                        arm.id,
                        j.verdict.name(),
                        j.passed,
                        j.total
                    );
                    bad += 1;
                }
                Err(e) => {
                    println!("ERROR         {} {}: {e}", task.id, arm.id);
                    bad += 1;
                }
            }
        }
    }
    std::fs::remove_dir_all(&dir).ok();
    if bad == 0 {
        Ok(0)
    } else {
        Err(format!("{bad} reference solutions did not pass"))
    }
}

fn claude_config(o: &Opts, model: &str) -> claude::Config {
    claude::Config {
        program: o.claude.clone(),
        model: model.to_owned(),
        effort: o.effort.clone(),
        max_turns: o.max_turns,
        timeout: o.timeout,
    }
}

fn run_line(program: &str, args: &[String], cwd: &Path) -> Option<String> {
    let f = crate::procs::run(&crate::procs::Invocation {
        program: program.to_owned(),
        args: args.to_vec(),
        cwd: cwd.to_path_buf(),
        env: Vec::new(),
        deadline: Duration::from_secs(60),
    });
    match f.ended {
        crate::procs::Ended::Exited(s) if s.success() => {
            Some(f.stdout.lines().next().unwrap_or("").trim().to_owned())
        }
        _ => None,
    }
}

fn git_state() -> (String, bool) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
    let head = run_line("git", &["rev-parse".to_owned(), "HEAD".to_owned()], &root)
        .unwrap_or_else(|| "unknown".to_owned());
    let dirty = run_line(
        "git",
        &["status".to_owned(), "--porcelain".to_owned()],
        &root,
    )
    .is_none_or(|l| !l.is_empty());
    (head, dirty)
}

/// Why a run stopped before the schedule was done.
enum Stop {
    Deferred(String),
    Limited,
    Fatal(String),
}

struct Pacer {
    last_end: Option<Instant>,
}

fn drive(o: &Opts) -> Result<u8, String> {
    let model = o
        .model
        .clone()
        .ok_or("--model is required: the protocol pins the model, and the report names it")?;
    let set = taskset::load(&o.tasks)?;
    let sel = select(&set, o)?;
    let cfg = claude_config(o, &model);
    std::fs::create_dir_all(&o.out)
        .map_err(|e| format!("cannot create {}: {e}", o.out.display()))?;

    let version = run_line(&o.claude, &["--version".to_owned()], &o.out)
        .ok_or_else(|| format!("`{} --version` failed: is Claude Code installed?", o.claude))?;
    let mut tools = serde_json::Map::new();
    for arm in &sel.arms {
        if let Some((p, a)) = arm.version.split_first() {
            let v = run_line(p, a, &o.out)
                .ok_or_else(|| format!("arm {}: `{}` failed", arm.id, arm.version.join(" ")))?;
            tools.insert(arm.id.clone(), serde_json::Value::String(v));
        }
    }
    preflight(o, &set, &cfg, &version, &sel, tools)?;

    let journal = o.out.join("results.jsonl");
    let mut done = record::read(&journal)?;
    let entries = schedule(&sel, o.repeats);
    let pending: Vec<&Entry<'_>> = entries
        .iter()
        .filter(
            |e| match done.get(&record::key(&e.task.id, &e.arm.id, e.repeat)) {
                None => true,
                Some(r) => o.retry_void && r.outcome == "void",
            },
        )
        .collect();
    println!(
        "{} of {} entries to run ({} finished)",
        pending.len(),
        entries.len(),
        entries.len().saturating_sub(pending.len())
    );

    let mut pacer = Pacer { last_end: None };
    let mut ran = 0usize;
    let mut stop: Option<Stop> = None;
    for e in pending {
        if o.limit.is_some_and(|l| ran >= l) {
            break;
        }
        match execute(o, &set, &cfg, &version, e, &mut pacer) {
            Ok(r) => {
                record::append(&journal, &r)?;
                println!(
                    "{:<28} {:<16} verdict {:<14} {} turns, {} output tokens, {}s",
                    r.key,
                    r.outcome,
                    r.verdict,
                    r.turns.map_or("?".to_owned(), |t| t.to_string()),
                    r.tokens_out.map_or("?".to_owned(), |t| t.to_string()),
                    r.wall_ms.checked_div(1000).unwrap_or(0)
                );
                done.insert(r.key.clone(), r);
                ran += 1;
            }
            Err(s) => {
                stop = Some(s);
                break;
            }
        }
    }
    let text = report::render(&o.out, &done)?;
    std::fs::write(o.out.join("report.md"), &text)
        .map_err(|e| format!("cannot write the report: {e}"))?;
    match stop {
        None => Ok(0),
        Some(Stop::Deferred(why)) => {
            eprintln!("deferred: {why}. Nothing was started; run the same command again later.");
            Ok(EXIT_DEFERRED)
        }
        Some(Stop::Limited) => {
            eprintln!(
                "paused: a usage limit's wait passes --limit-ceiling-secs. Run the same command again after the reset."
            );
            Ok(EXIT_LIMITED)
        }
        Some(Stop::Fatal(e)) => Err(e),
    }
}

/// The start record. A resumed run must be the run it resumes: same task set, model, budgets
/// and Claude Code, or the journal would mix measurements of different things.
fn preflight(
    o: &Opts,
    set: &TaskSet,
    cfg: &claude::Config,
    version: &str,
    sel: &Selection<'_>,
    tools: serde_json::Map<String, serde_json::Value>,
) -> Result<(), String> {
    let path = o.out.join("run.json");
    let (commit, dirty) = git_state();
    let now = serde_json::json!({
        "schema": record::SCHEMA,
        "task_set_digest": set.digest,
        "model_requested": cfg.model,
        "effort": cfg.effort,
        "max_turns": cfg.max_turns,
        "timeout_secs": cfg.timeout.as_secs(),
        "claude_version": version,
        "arms": sel.arms.iter().map(|a| a.id.clone()).collect::<Vec<_>>(),
        "tool_versions": tools,
        "repeats": o.repeats,
    });
    if let Ok(text) = std::fs::read_to_string(&path) {
        let before: serde_json::Value =
            serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
        for k in [
            "task_set_digest",
            "model_requested",
            "effort",
            "max_turns",
            "timeout_secs",
            "claude_version",
        ] {
            if before.get(k) != now.get(k) {
                return Err(format!(
                    "{} was started with a different {k} ({} then, {} now): resuming would mix two measurements; use a new --out",
                    o.out.display(),
                    before.get(k).map_or("none".to_owned(), ToString::to_string),
                    now.get(k).map_or("none".to_owned(), ToString::to_string),
                ));
            }
        }
        return Ok(());
    }
    let mut start = now;
    if let Some(m) = start.as_object_mut() {
        m.insert("started_unix".to_owned(), pace::now_unix().into());
        m.insert("commit".to_owned(), commit.into());
        m.insert("tree_dirty".to_owned(), dirty.into());
    }
    let text = serde_json::to_string_pretty(&start).map_err(|e| e.to_string())?;
    std::fs::write(&path, text).map_err(|e| format!("cannot write {}: {e}", path.display()))
}

fn sleep_noting(why: &str, d: Duration) {
    if d.is_zero() {
        return;
    }
    eprintln!("waiting {}s: {why}", d.as_secs());
    pace::sleep(d);
}

/// Wait until no working session looks busy, or give up after `--wait-idle-secs`.
fn wait_until_idle(o: &Opts) -> Result<(), Stop> {
    if !o.idle_check {
        return Ok(());
    }
    let started = Instant::now();
    loop {
        let Some(busy) = pace::recent_transcript(&o.activity_dir, o.quiet) else {
            return Ok(());
        };
        if started.elapsed() >= o.wait_idle {
            return Err(Stop::Deferred(format!(
                "a Claude Code session wrote {} within the last {}s",
                busy.display(),
                o.quiet.as_secs()
            )));
        }
        sleep_noting(
            "a Claude Code session is busy",
            Duration::from_secs(30).min(o.wait_idle),
        );
    }
}

fn digest_file(p: &Path) -> Option<String> {
    let bytes = std::fs::read(p).ok()?;
    Some(blake3::hash(&bytes).to_hex().to_string())
}

fn add_context(set: &TaskSet, arm: &Arm, sandbox: &Path) -> Result<(), String> {
    for spec in &arm.context {
        let (src, name) = spec
            .rsplit_once(':')
            .ok_or_else(|| format!("arm {}: context {spec:?} is not SOURCE:NAME", arm.id))?;
        let from = set.root.join(src);
        std::fs::copy(&from, sandbox.join(name))
            .map_err(|e| format!("arm {}: cannot copy {}: {e}", arm.id, from.display()))?;
    }
    Ok(())
}

#[allow(clippy::too_many_lines)]
fn execute(
    o: &Opts,
    set: &TaskSet,
    cfg: &claude::Config,
    version: &str,
    e: &Entry<'_>,
    pacer: &mut Pacer,
) -> Result<Record, Stop> {
    let fatal = |m: String| Stop::Fatal(format!("{}: {m}", e.task.id));
    let key = record::key(&e.task.id, &e.arm.id, e.repeat);
    let sandbox = o.out.join("sandboxes").join(&key);
    let fresh_sandbox = || -> Result<(), String> {
        if sandbox.exists() {
            std::fs::remove_dir_all(&sandbox).map_err(|x| x.to_string())?;
        }
        taskset::copy_tree(&set.template(e.task, e.arm), &sandbox)?;
        add_context(set, e.arm, &sandbox)
    };
    let prompt_path = o.out.join("prompts").join(format!("{key}.txt"));
    std::fs::create_dir_all(o.out.join("prompts")).map_err(|x| fatal(x.to_string()))?;
    std::fs::write(&prompt_path, set.prompt(e.task, e.arm)).map_err(|x| fatal(x.to_string()))?;
    let args = claude::args(cfg, e.arm);

    let mut invocations = 0u32;
    let mut waited = Duration::ZERO;
    let mut limit_steps = 0u32;
    let mut void_reason: Option<String> = None;
    let mut final_elapsed: Duration;
    let answer = loop {
        wait_until_idle(o)?;
        if let Some(end) = pacer.last_end {
            let since = end.elapsed();
            if since < o.min_gap {
                sleep_noting("the minimum gap between runs", o.min_gap - since);
            }
        }
        // Rechecked after the gap: a session may have started while we waited.
        wait_until_idle(o)?;
        // Every call starts from the template: a limit or a failure may have left edits behind.
        fresh_sandbox().map_err(&fatal)?;
        invocations += 1;
        let inv = verify::with_stdin(&cfg.program, &args, &prompt_path, &sandbox, cfg.timeout);
        let finished = crate::procs::run(&inv);
        pacer.last_end = Some(Instant::now());
        final_elapsed = finished.elapsed;
        save_raw(&o.out, &key, invocations, &finished);
        match claude::classify(&finished) {
            Answer::Limited { reset_unix } => {
                let Some(wait) = pace::limit_wait(
                    reset_unix,
                    pace::now_unix(),
                    o.limit_margin,
                    limit_steps,
                    o.limit_fallback,
                    o.limit_ceiling,
                ) else {
                    return Err(Stop::Limited);
                };
                limit_steps += 1;
                waited += wait;
                sleep_noting("a usage limit is in force", wait);
                pacer.last_end = Some(Instant::now());
                // A limit answer is not an attempt: nothing was spent, nothing is counted.
                invocations -= 1;
            }
            Answer::Transient(why) | Answer::Failed(why) if invocations < 2 => {
                eprintln!("{key}: {why}; trying once more");
                sleep_noting("before the retry", o.retry_gap);
            }
            Answer::Transient(why) | Answer::Failed(why) => {
                void_reason = Some(format!("claude failed twice: {why}"));
                break None;
            }
            Answer::SpawnFailed(why) => {
                void_reason = Some(format!("claude did not start: {why}"));
                break None;
            }
            other => break Some(other),
        }
    };
    // The last call's own wall clock; waits for limits and gaps are not in it.
    let wall_ms = u64::try_from(final_elapsed.as_millis()).unwrap_or(u64::MAX);

    // The solution is taken out of the sandbox, then judged alone in another directory.
    let solution = sandbox.join(&e.arm.file);
    let kept = o
        .out
        .join("solutions")
        .join(format!("{key}.{}", e.arm.file));
    std::fs::create_dir_all(o.out.join("solutions")).map_err(|x| fatal(x.to_string()))?;
    if solution.is_file() {
        std::fs::copy(&solution, &kept).map_err(|x| fatal(x.to_string()))?;
    }
    let judged = if void_reason.is_some() {
        None
    } else {
        let scratch = verify::scratch_dir(&o.out, &key);
        let j = verify::judge(e.task, e.arm, &kept, &scratch, o.case_timeout);
        std::fs::remove_dir_all(&scratch).ok();
        match j {
            Ok(j) => Some(j),
            Err(why) => {
                void_reason = Some(format!("the hidden test could not run: {why}"));
                None
            }
        }
    };
    std::fs::remove_dir_all(&sandbox).ok();

    let mut r = Record {
        schema: record::SCHEMA.to_owned(),
        key,
        task: e.task.id.clone(),
        arm: e.arm.id.clone(),
        language: e.arm.language.clone(),
        repeat: e.repeat,
        outcome: "void".to_owned(),
        reason: void_reason.clone(),
        verdict: judged
            .as_ref()
            .map_or("not_run", |j| j.verdict.name())
            .to_owned(),
        cases_passed: judged
            .as_ref()
            .map_or(0, |j| u64::try_from(j.passed).unwrap_or(0)),
        cases_total: u64::try_from(e.task.cases.len()).unwrap_or(0),
        tokens_in: None,
        tokens_out: None,
        tokens_cache_creation: None,
        tokens_cache_read: None,
        usage_missing: true,
        turns: None,
        duration_ms: None,
        wall_ms,
        cost_usd_notional: None,
        model_requested: cfg.model.clone(),
        models_used: Vec::new(),
        claude_version: version.to_owned(),
        session_id: None,
        invocations,
        limit_wait_secs: waited.as_secs(),
        solution_digest: digest_file(&kept),
        task_set_digest: set.digest.clone(),
        finished_unix: pace::now_unix(),
    };
    let passed = judged
        .as_ref()
        .is_some_and(|j| j.verdict == verify::Verdict::Pass);
    match answer {
        _ if void_reason.is_some() => {}
        Some(Answer::TimedOut) => {
            r.outcome = "budget_exceeded".to_owned();
            r.reason = Some("wall".to_owned());
        }
        Some(Answer::Done(s) | Answer::OverTurns(s)) => {
            let over = s.subtype == "error_max_turns"
                || s.turns.is_some_and(|t| t > u64::from(cfg.max_turns));
            r.tokens_in = s.usage.input;
            r.tokens_out = s.usage.output;
            r.tokens_cache_creation = s.usage.cache_creation;
            r.tokens_cache_read = s.usage.cache_read;
            r.usage_missing = !s.usage.complete();
            r.turns = s.turns;
            r.duration_ms = s.duration_ms;
            r.cost_usd_notional = s.cost_usd;
            r.models_used = s.models;
            r.session_id = s.session_id;
            if over {
                r.outcome = "budget_exceeded".to_owned();
                r.reason = Some("turns".to_owned());
            } else if r.usage_missing {
                // Never silently zero: an answer without its usage is not a measurement.
                r.reason = Some("usage_missing".to_owned());
            } else if passed {
                r.outcome = "accepted".to_owned();
            } else {
                r.outcome = "rejected".to_owned();
            }
        }
        _ => {
            r.reason = Some("no answer".to_owned());
        }
    }
    Ok(r)
}

fn save_raw(out: &Path, key: &str, n: u32, f: &crate::procs::Finished) {
    let dir = out.join("raw");
    if std::fs::create_dir_all(&dir).is_ok() {
        std::fs::write(dir.join(format!("{key}.{n}.jsonl")), &f.stdout).ok();
        if !f.stderr.is_empty() {
            std::fs::write(dir.join(format!("{key}.{n}.stderr")), &f.stderr).ok();
        }
    }
}

fn report_cmd(o: &Opts) -> Result<u8, String> {
    let done = record::read(&o.out.join("results.jsonl"))?;
    let text = report::render(&o.out, &done)?;
    std::fs::write(o.out.join("report.md"), &text)
        .map_err(|e| format!("cannot write the report: {e}"))?;
    print!("{text}");
    Ok(0)
}
