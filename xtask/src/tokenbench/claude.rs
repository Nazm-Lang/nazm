//! One `claude -p` call: its command line, and what its answer means.
//!
//! The answer is classified, never assumed. A rate or usage limit is not a failed attempt and
//! costs nothing; it is a reason to wait. A result with no usage in it is not a free run;
//! [`Success`] keeps every figure as an `Option` so that nothing missing becomes a zero.

use std::time::Duration;

use serde_json::Value;

use super::taskset::Arm;
use crate::procs::{Ended, Finished};

#[derive(Debug, Clone)]
pub(crate) struct Config {
    /// The `claude` executable.
    pub(crate) program: String,
    pub(crate) model: String,
    pub(crate) effort: Option<String>,
    pub(crate) max_turns: u32,
    pub(crate) timeout: Duration,
}

/// The tools the agent has. Shell commands are limited by the arm's own allow list.
const TOOLS: &str = "Bash,Read,Write,Edit,Glob,Grep";
const FILE_TOOLS: &[&str] = &["Read", "Write", "Edit", "Glob", "Grep"];

/// The arguments after the program name. The prompt is not among them: it is read from
/// standard input, because `--tools` and `--allowedTools` take lists and would swallow it.
///
/// Why each flag is here:
/// * `-p --output-format stream-json --verbose` — headless; every message of the session, one JSON
///   line each, ending with the result object (usage, turns, cost and time). The driver writes no
///   session history (below), so this output, kept in `raw/`, is the only transcript a run has:
///   where the turns and tokens went is read from it (the first full trial, run with `json`, kept
///   only the result object and could not be analysed turn by turn);
/// * `--safe-mode`, `--restricted`, `--strict-mcp-config`, `--disable-slash-commands` — no user
///   or project configuration, `CLAUDE.md`, hooks, plugins, skills or MCP servers reach the run,
///   so every arm starts from the same bare agent, and the file tools stay in the sandbox;
/// * `--tools` and `--allowedTools` with `--permission-mode dontAsk` and `--permission-prompts
///   none` — the file tools plus only the shell commands the arm names; anything else is denied
///   at once, and nobody is asked;
/// * `--disallowedTools` — no network tools;
/// * `--no-session-persistence` — nothing is written to the holder's session history, which the
///   idle check reads, and nothing can be resumed into another run.
pub(crate) fn args(cfg: &Config, arm: &Arm) -> Vec<String> {
    let mut allowed: Vec<String> = FILE_TOOLS.iter().map(|t| (*t).to_owned()).collect();
    allowed.extend(arm.bash_allow.iter().map(|p| format!("Bash({p})")));
    let mut a: Vec<String> = [
        "-p",
        "--output-format",
        "stream-json",
        "--verbose",
        "--model",
        &cfg.model,
        "--max-turns",
        &cfg.max_turns.to_string(),
        "--permission-mode",
        "dontAsk",
        "--permission-prompts",
        "none",
        "--tools",
        TOOLS,
        "--allowedTools",
        &allowed.join(","),
        "--disallowedTools",
        "WebFetch,WebSearch",
        "--safe-mode",
        "--restricted",
        "--strict-mcp-config",
        "--disable-slash-commands",
        "--no-session-persistence",
    ]
    .iter()
    .map(|s| (*s).to_owned())
    .collect();
    if let Some(e) = &cfg.effort {
        a.push("--effort".to_owned());
        a.push(e.clone());
    }
    a
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(crate) struct Usage {
    pub(crate) input: Option<u64>,
    pub(crate) output: Option<u64>,
    pub(crate) cache_creation: Option<u64>,
    pub(crate) cache_read: Option<u64>,
}

impl Usage {
    /// Every figure is present.
    pub(crate) fn complete(&self) -> bool {
        self.input.is_some()
            && self.output.is_some()
            && self.cache_creation.is_some()
            && self.cache_read.is_some()
    }
}

#[derive(Debug, Clone)]
pub(crate) struct Success {
    pub(crate) usage: Usage,
    pub(crate) turns: Option<u64>,
    pub(crate) duration_ms: Option<u64>,
    pub(crate) session_id: Option<String>,
    pub(crate) models: Vec<String>,
    pub(crate) cost_usd: Option<f64>,
    pub(crate) subtype: String,
}

#[derive(Debug)]
pub(crate) enum Answer {
    Done(Success),
    /// Claude Code stopped at its turn limit.
    OverTurns(Success),
    /// A rate or usage limit, with the reset time (Unix seconds) when the answer gave one.
    Limited {
        reset_unix: Option<u64>,
    },
    /// An overloaded or briefly unavailable service: try again soon.
    Transient(String),
    /// Anything else that is not a result.
    Failed(String),
    /// The wall-clock timeout passed; the tree was killed.
    TimedOut,
    SpawnFailed(String),
}

/// The result object in `stdout`: the whole of it, or the last line that is one.
fn result_object(stdout: &str) -> Option<Value> {
    let is_result = |v: &Value| v.get("type").and_then(Value::as_str) == Some("result");
    if let Ok(v) = serde_json::from_str::<Value>(stdout.trim()) {
        if is_result(&v) {
            return Some(v);
        }
        if let Some(items) = v.as_array() {
            return items.iter().rev().find(|i| is_result(i)).cloned();
        }
    }
    stdout
        .lines()
        .rev()
        .filter_map(|l| serde_json::from_str::<Value>(l.trim()).ok())
        .find(is_result)
}

fn as_u64(v: Option<&Value>) -> Option<u64> {
    v.and_then(Value::as_u64)
}

fn parse_success(v: &Value) -> Success {
    let usage = v.get("usage");
    let field = |k: &str| as_u64(usage.and_then(|u| u.get(k)));
    let models = v
        .get("modelUsage")
        .and_then(Value::as_object)
        .map(|m| m.keys().cloned().collect())
        .unwrap_or_default();
    Success {
        usage: Usage {
            input: field("input_tokens"),
            output: field("output_tokens"),
            cache_creation: field("cache_creation_input_tokens"),
            cache_read: field("cache_read_input_tokens"),
        },
        turns: as_u64(v.get("num_turns")),
        duration_ms: as_u64(v.get("duration_ms")),
        session_id: v
            .get("session_id")
            .and_then(Value::as_str)
            .map(str::to_owned),
        models,
        cost_usd: v.get("total_cost_usd").and_then(Value::as_f64),
        subtype: v
            .get("subtype")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_owned(),
    }
}

const LIMIT_WORDS: &[&str] = &[
    "usage limit",
    "limit reached",
    "hit your limit",
    "rate limit",
    "rate_limit",
    "too many requests",
    "quota",
];
const TRANSIENT_WORDS: &[&str] = &[
    "overloaded",
    "temporarily unavailable",
    "service unavailable",
    "529",
    "503",
    "econnreset",
    "etimedout",
];

/// A Unix time, in seconds, from a number that may be in milliseconds.
fn seconds(n: u64) -> u64 {
    if n > 100_000_000_000 {
        n.checked_div(1000).unwrap_or(n)
    } else {
        n
    }
}

/// A reset time somewhere in a JSON value: `resetsAt`, `resets_at`, `reset_at`, `resetAt`.
fn find_reset(v: &Value) -> Option<u64> {
    match v {
        Value::Object(m) => {
            for (k, x) in m {
                if matches!(
                    k.as_str(),
                    "resetsAt" | "resets_at" | "reset_at" | "resetAt"
                ) {
                    if let Some(n) = x.as_u64() {
                        return Some(seconds(n));
                    }
                }
            }
            m.values().find_map(find_reset)
        }
        Value::Array(a) => a.iter().find_map(find_reset),
        _ => None,
    }
}

/// The older spelling: `Claude AI usage limit reached|1760000000`.
fn reset_after_bar(text: &str) -> Option<u64> {
    let (_, rest) = text.split_once("limit reached|")?;
    let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
    digits.parse().ok().map(seconds)
}

fn mentions(text: &str, words: &[&str]) -> bool {
    let t = text.to_lowercase();
    words.iter().any(|w| t.contains(w))
}

/// What a finished `claude` process means.
pub(crate) fn classify(f: &Finished) -> Answer {
    let status_ok = match &f.ended {
        Ended::SpawnFailed(why) => return Answer::SpawnFailed(why.clone()),
        Ended::TimedOut => return Answer::TimedOut,
        Ended::PipeHeld => return Answer::Failed("an output pipe stayed open".to_owned()),
        Ended::Overflowed => return Answer::Failed("output past the cap".to_owned()),
        Ended::Exited(s) => s.success(),
    };
    let object = result_object(&f.stdout);
    let is_error = object
        .as_ref()
        .and_then(|v| v.get("is_error"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let text = object
        .as_ref()
        .and_then(|v| v.get("result"))
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let subtype = object
        .as_ref()
        .and_then(|v| v.get("subtype"))
        .and_then(Value::as_str)
        .unwrap_or("");

    if subtype == "error_max_turns" {
        if let Some(v) = &object {
            return Answer::OverTurns(parse_success(v));
        }
    }
    if is_error || !status_ok || object.is_none() {
        let everything = format!("{text}\n{}\n{}", f.stderr, not_transcript(&f.stdout));
        if mentions(&everything, LIMIT_WORDS) {
            let reset = object
                .as_ref()
                .and_then(find_reset)
                .or_else(|| reset_after_bar(&everything));
            return Answer::Limited { reset_unix: reset };
        }
        if mentions(&everything, TRANSIENT_WORDS) {
            return Answer::Transient(first_line(&everything));
        }
        let why = if object.is_none() {
            format!(
                "no result object in the output: {}",
                first_line(&everything)
            )
        } else {
            first_line(&everything)
        };
        return Answer::Failed(why);
    }
    match &object {
        Some(v) => Answer::Done(parse_success(v)),
        None => Answer::Failed("no result object in the output".to_owned()),
    }
}

/// `stdout` without the session's own messages: the tools' results (`user`) and the start-up
/// record (`system`) carry file contents and command output, which may say "rate limit" or "503"
/// without the service having said anything. The model's messages and the result stay, since an
/// older limit answer came as the model's text.
fn not_transcript(stdout: &str) -> String {
    stdout
        .lines()
        .filter(|l| {
            let kind = serde_json::from_str::<Value>(l.trim())
                .ok()
                .and_then(|v| v.get("type").and_then(Value::as_str).map(str::to_owned));
            !matches!(kind.as_deref(), Some("user" | "system"))
        })
        .collect::<Vec<_>>()
        .join("\n")
}

fn first_line(s: &str) -> String {
    s.lines()
        .map(str::trim)
        .find(|l| !l.is_empty())
        .unwrap_or("")
        .chars()
        .take(200)
        .collect()
}
