//! The journal: one JSON line per finished entry, appended as it finishes.
//!
//! An entry is a (task, arm, repeat). It is finished when a line with its key is in
//! `results.jsonl`; a run that stops anywhere resumes by skipping those. When a key appears more
//! than once (a void entry run again with `--retry-void`), the last line is the one that counts.

use std::collections::BTreeMap;
use std::io::Write as _;
use std::path::Path;

use serde::{Deserialize, Serialize};

/// Every record and the report.
pub(crate) const SCHEMA: &str = "nazm.token-bench/1";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct Record {
    pub(crate) schema: String,
    pub(crate) key: String,
    pub(crate) task: String,
    pub(crate) arm: String,
    pub(crate) language: String,
    pub(crate) repeat: u32,
    /// `accepted`, `rejected` (the hidden test failed), `budget_exceeded` (turns or wall clock)
    /// or `void` (a fault of the evaluator, not of the agent).
    pub(crate) outcome: String,
    /// For `budget_exceeded`: `turns` or `wall`. For `void`: what went wrong.
    pub(crate) reason: Option<String>,
    /// The hidden test's verdict: `pass`, `wrong_answer`, `compile_error`, `crash`,
    /// `case_timeout`, `missing_solution`, or `not_run` for a void entry.
    pub(crate) verdict: String,
    pub(crate) cases_passed: u64,
    pub(crate) cases_total: u64,
    /// Tokens as Claude Code reported them; `null` is "not reported", never zero.
    pub(crate) tokens_in: Option<u64>,
    pub(crate) tokens_out: Option<u64>,
    pub(crate) tokens_cache_creation: Option<u64>,
    pub(crate) tokens_cache_read: Option<u64>,
    pub(crate) usage_missing: bool,
    pub(crate) turns: Option<u64>,
    /// Claude Code's own duration, and the driver's wall clock around the process.
    pub(crate) duration_ms: Option<u64>,
    pub(crate) wall_ms: u64,
    /// What Claude Code computed from list prices: notional on a subscription, never billed.
    pub(crate) cost_usd_notional: Option<f64>,
    pub(crate) model_requested: String,
    pub(crate) models_used: Vec<String>,
    pub(crate) claude_version: String,
    pub(crate) session_id: Option<String>,
    /// Claude invocations made for this entry (a transient failure is retried once).
    pub(crate) invocations: u32,
    /// Seconds spent waiting out limits for this entry.
    pub(crate) limit_wait_secs: u64,
    pub(crate) solution_digest: Option<String>,
    pub(crate) task_set_digest: String,
    pub(crate) finished_unix: u64,
}

/// The key of one entry.
pub(crate) fn key(task: &str, arm: &str, repeat: u32) -> String {
    format!("{task}.{arm}.{repeat}")
}

pub(crate) fn append(path: &Path, r: &Record) -> Result<(), String> {
    let line = serde_json::to_string(r).map_err(|e| format!("cannot encode a record: {e}"))?;
    let mut f = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
        .map_err(|e| format!("cannot open {}: {e}", path.display()))?;
    writeln!(f, "{line}").map_err(|e| format!("cannot write {}: {e}", path.display()))?;
    f.sync_all()
        .map_err(|e| format!("cannot sync {}: {e}", path.display()))
}

/// The records by key, the last of each key winning. A missing file is an empty journal; a line
/// that does not parse is an error, not something to skip.
pub(crate) fn read(path: &Path) -> Result<BTreeMap<String, Record>, String> {
    let mut map = BTreeMap::new();
    let Ok(text) = std::fs::read_to_string(path) else {
        return Ok(map);
    };
    for (n, line) in text.lines().enumerate() {
        if line.trim().is_empty() {
            continue;
        }
        let r: Record =
            serde_json::from_str(line).map_err(|e| format!("{}:{}: {e}", path.display(), n + 1))?;
        map.insert(r.key.clone(), r);
    }
    Ok(map)
}
