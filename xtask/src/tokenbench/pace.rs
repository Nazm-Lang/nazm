//! Pacing: when a run may start, and how long it waits.
//!
//! The driver spends the holder's subscription, which a working session needs too. So it
//! starts an entry only after a minimum gap since the last one, only while no interactive
//! Claude Code session looks busy, and it sits out a rate or usage limit until the reset the
//! answer named.
//!
//! **The idle check is a heuristic, and says so.** Claude Code writes every session's
//! transcript as a `.jsonl` file under `~/.claude/projects/`; a session that did anything in
//! the last `quiet` seconds has touched one. That sees a busy session, including subagents and
//! background work, and cannot see one that is open but thinking silently for longer than
//! `quiet`. The runs themselves use `--no-session-persistence` and write no transcript, so the
//! driver does not mistake itself for a session. `--no-idle-check` turns the check off.

use std::path::Path;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// Seconds since the Unix epoch.
pub(crate) fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// The path of a transcript written less than `quiet` ago under `dir`, if there is one.
/// Looks two directory levels down (`projects/PROJECT/SESSION.jsonl`).
pub(crate) fn recent_transcript(dir: &Path, quiet: Duration) -> Option<std::path::PathBuf> {
    fn scan(dir: &Path, depth: u32, quiet: Duration) -> Option<std::path::PathBuf> {
        for entry in std::fs::read_dir(dir).ok()?.flatten() {
            let path = entry.path();
            if path.is_dir() {
                if depth > 0 {
                    if let Some(p) = scan(&path, depth - 1, quiet) {
                        return Some(p);
                    }
                }
            } else if path.extension().and_then(|e| e.to_str()) == Some("jsonl") {
                let age = entry
                    .metadata()
                    .ok()
                    .and_then(|m| m.modified().ok())
                    .and_then(|t| SystemTime::now().duration_since(t).ok());
                // A time in the future counts as just now.
                if age.is_none_or(|a| a < quiet) {
                    return Some(path);
                }
            }
        }
        None
    }
    scan(dir, 2, quiet)
}

pub(crate) fn sleep(d: Duration) {
    std::thread::sleep(d);
}

/// The wait after a limit answer: until the reset plus a margin, else the n-th fallback.
/// `Some(wait)`, or `None` when the wait would pass `ceiling`.
pub(crate) fn limit_wait(
    reset_unix: Option<u64>,
    now: u64,
    margin: Duration,
    fallback_step: u32,
    fallback_base: Duration,
    ceiling: Duration,
) -> Option<Duration> {
    let wait = match reset_unix {
        Some(r) => Duration::from_secs(r.saturating_sub(now)).saturating_add(margin),
        None => fallback_base
            .saturating_mul(1_u32.checked_shl(fallback_step.min(4)).unwrap_or(16))
            .min(Duration::from_secs(3600).max(fallback_base)),
    };
    (wait <= ceiling).then_some(wait)
}
