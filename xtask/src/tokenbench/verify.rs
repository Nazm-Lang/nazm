//! The hidden test: one solution file, copied alone into a fresh directory outside the agent's
//! sandbox, run against every case the agent never saw.
//!
//! Only the arm's one file is carried over, so an agent that edits other files, leaves a helper
//! behind or tampers with its own tooling cannot change what is run. A program that cannot be
//! started at all is the evaluator's fault, not the agent's, and is returned as an error so the
//! entry is voided rather than counted as a failure.

use std::path::{Path, PathBuf};
use std::time::Duration;

use super::taskset::{Arm, Task};
use crate::procs::{self, Ended, Invocation};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Verdict {
    Pass,
    WrongAnswer,
    CompileError,
    Crash,
    CaseTimeout,
    MissingSolution,
}

impl Verdict {
    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::Pass => "pass",
            Self::WrongAnswer => "wrong_answer",
            Self::CompileError => "compile_error",
            Self::Crash => "crash",
            Self::CaseTimeout => "case_timeout",
            Self::MissingSolution => "missing_solution",
        }
    }
}

#[derive(Debug)]
pub(crate) struct Judged {
    pub(crate) verdict: Verdict,
    pub(crate) passed: usize,
    pub(crate) total: usize,
}

/// The shell that starts a child: it takes the input file's name, drops every `NAZM_*` variable
/// from the environment (a developer's checkout sets some, such as `NAZM_RESULT_REPORT`, which
/// makes `nazm run` print an extra line; a user's `nazm` is run without them, so the benchmark's
/// is too), and runs the program with that file as its standard input.
const WRAPPER: &str = "in=$NAZM_TOKEN_BENCH_STDIN; for v in $(env | sed -n 's/^\\(NAZM_[A-Za-z0-9_]*\\)=.*/\\1/p'); do unset \"$v\"; done; exec \"$@\" < \"$in\"";

/// `program args` with standard input read from `input`, as a command the process runner can
/// start (it gives its child no standard input of its own).
pub(crate) fn with_stdin(
    program: &str,
    args: &[String],
    input: &Path,
    cwd: &Path,
    deadline: Duration,
) -> Invocation {
    let mut a = vec![
        "-c".to_owned(),
        WRAPPER.to_owned(),
        "sh".to_owned(),
        program.to_owned(),
    ];
    a.extend(args.iter().cloned());
    Invocation {
        program: "sh".to_owned(),
        args: a,
        cwd: cwd.to_path_buf(),
        env: vec![(
            "NAZM_TOKEN_BENCH_STDIN".to_owned(),
            input.to_string_lossy().into_owned(),
        )],
        deadline,
    }
}

/// Trailing whitespace on a line and trailing blank lines do not count.
pub(crate) fn normalize(s: &str) -> String {
    let lines: Vec<&str> = s.lines().map(str::trim_end).collect();
    lines.join("\n").trim_end().to_owned()
}

fn exited_ok(f: &procs::Finished) -> bool {
    matches!(&f.ended, Ended::Exited(s) if s.success())
}

/// Judge `solution` for `task` under `arm`, in the fresh directory `scratch`.
pub(crate) fn judge(
    task: &Task,
    arm: &Arm,
    solution: &Path,
    scratch: &Path,
    case_timeout: Duration,
) -> Result<Judged, String> {
    let total = task.cases.len();
    if !solution.is_file() {
        return Ok(Judged {
            verdict: Verdict::MissingSolution,
            passed: 0,
            total,
        });
    }
    if scratch.exists() {
        std::fs::remove_dir_all(scratch)
            .map_err(|e| format!("cannot clear {}: {e}", scratch.display()))?;
    }
    std::fs::create_dir_all(scratch)
        .map_err(|e| format!("cannot create {}: {e}", scratch.display()))?;
    std::fs::copy(solution, scratch.join(&arm.file))
        .map_err(|e| format!("cannot copy {}: {e}", solution.display()))?;

    if let Some((prog, args)) = arm.check.split_first() {
        let f = procs::run(&Invocation {
            program: prog.clone(),
            args: args.to_vec(),
            cwd: scratch.to_path_buf(),
            env: Vec::new(),
            deadline: case_timeout.saturating_mul(3),
        });
        match &f.ended {
            Ended::SpawnFailed(why) => return Err(format!("the check command: {why}")),
            Ended::Exited(s) if s.success() => {}
            _ => {
                return Ok(Judged {
                    verdict: Verdict::CompileError,
                    passed: 0,
                    total,
                })
            }
        }
    }

    let (prog, args) = arm
        .run
        .split_first()
        .ok_or_else(|| format!("arm {} has an empty run command", arm.id))?;
    let mut passed = 0;
    let mut first_failure: Option<Verdict> = None;
    for case in &task.cases {
        let f = procs::run(&with_stdin(prog, args, &case.input, scratch, case_timeout));
        let verdict = match &f.ended {
            Ended::SpawnFailed(why) => return Err(format!("the run command: {why}")),
            Ended::TimedOut => Verdict::CaseTimeout,
            Ended::Exited(_) if exited_ok(&f) => {
                if normalize(&f.stdout) == normalize(&case.expected) {
                    Verdict::Pass
                } else {
                    Verdict::WrongAnswer
                }
            }
            _ => Verdict::Crash,
        };
        if verdict == Verdict::Pass {
            passed += 1;
        } else if first_failure.is_none() {
            first_failure = Some(verdict);
        }
    }
    Ok(Judged {
        verdict: first_failure.unwrap_or(Verdict::Pass),
        passed,
        total,
    })
}

/// Where a run keeps the verification directory of one entry.
pub(crate) fn scratch_dir(out: &Path, key: &str) -> PathBuf {
    out.join("verify").join(key)
}
