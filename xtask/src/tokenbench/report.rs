//! The summary report, as the protocol's metrics define them (`evaluation.md` §5).
//!
//! Cost per accepted solution is never alone: acceptance, voids, wall clock, turns and the
//! failure modes sit beside it, and the three cost lines (model charges, execution
//! infrastructure, human intervention) are separate. A figure that some runs did not report is
//! printed with its count of missing runs and marked a lower bound; it is never filled with
//! zero. The report names the model and the Claude Code version and says nothing else about
//! who made them. It applies no decision rule: the protocol's §6 is not binding until the
//! holder pre-registers it, and a trial has no power to decide anything.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write as _;
use std::path::Path;

use super::record::Record;

/// A count as a float, for ratios and rates only.
#[allow(clippy::cast_precision_loss)]
fn f(n: u64) -> f64 {
    n as f64
}

fn ratio(a: u64, b: u64) -> Option<f64> {
    (b != 0).then(|| f(a) / f(b))
}

fn pct(a: u64, b: u64) -> String {
    ratio(a, b).map_or("n/a".to_owned(), |r| format!("{:.0}%", r * 100.0))
}

fn median(mut v: Vec<u64>) -> Option<u64> {
    v.sort_unstable();
    let n = v.len();
    if n == 0 {
        return None;
    }
    let mid = n.checked_div(2)?;
    let hi = *v.get(mid)?;
    if n.checked_rem(2)? == 1 {
        return Some(hi);
    }
    let lo = *v.get(mid.checked_sub(1)?)?;
    Some(lo.saturating_add(hi).checked_div(2).unwrap_or(hi))
}

fn show(o: Option<u64>) -> String {
    o.map_or("n/a".to_owned(), |n| n.to_string())
}

/// Tokens that were fresh work: input, output and cache creation. Cache reads are the same
/// context read again at a discount and are reported on their own line.
fn fresh(r: &Record) -> Option<u64> {
    Some(
        r.tokens_in?
            .saturating_add(r.tokens_out?)
            .saturating_add(r.tokens_cache_creation?),
    )
}

#[derive(Default)]
struct Arm {
    language: String,
    attempts: u64,
    voids: u64,
    accepted: u64,
    budget_turns: u64,
    budget_wall: u64,
    fresh: u64,
    out: u64,
    cache_read: u64,
    no_usage: u64,
    cost: f64,
    cost_missing: u64,
    turns: Vec<u64>,
    wall_ms: Vec<u64>,
    modes: BTreeMap<String, u64>,
}

impl Arm {
    fn fresh_per_accepted(&self) -> Option<f64> {
        ratio(self.fresh, self.accepted)
    }
}

fn group(done: &BTreeMap<String, Record>) -> BTreeMap<String, Arm> {
    let mut arms: BTreeMap<String, Arm> = BTreeMap::new();
    for r in done.values() {
        let a = arms.entry(r.arm.clone()).or_default();
        a.language.clone_from(&r.language);
        if r.outcome == "void" {
            a.voids += 1;
            let why = r.reason.clone().unwrap_or_default();
            *a.modes.entry(format!("void: {why}")).or_default() += 1;
            continue;
        }
        a.attempts += 1;
        match r.outcome.as_str() {
            "accepted" => a.accepted += 1,
            "budget_exceeded" => {
                if r.reason.as_deref() == Some("turns") {
                    a.budget_turns += 1;
                } else {
                    a.budget_wall += 1;
                }
                *a.modes
                    .entry(format!("budget: {}", r.reason.clone().unwrap_or_default()))
                    .or_default() += 1;
            }
            _ => {
                *a.modes.entry(r.verdict.clone()).or_default() += 1;
            }
        }
        match fresh(r) {
            Some(n) => {
                a.fresh = a.fresh.saturating_add(n);
                a.out = a.out.saturating_add(r.tokens_out.unwrap_or(0));
                a.cache_read = a
                    .cache_read
                    .saturating_add(r.tokens_cache_read.unwrap_or(0));
            }
            None => a.no_usage += 1,
        }
        match r.cost_usd_notional {
            Some(c) => a.cost += c,
            None => a.cost_missing += 1,
        }
        if let Some(t) = r.turns {
            a.turns.push(t);
        }
        a.wall_ms.push(r.wall_ms);
    }
    arms
}

fn lower_bound(missing: u64) -> String {
    if missing == 0 {
        String::new()
    } else {
        format!(" (lower bound: {missing} run(s) reported no usage)")
    }
}

/// The report text.
pub(crate) fn render(out_dir: &Path, done: &BTreeMap<String, Record>) -> Result<String, String> {
    let start: serde_json::Value = std::fs::read_to_string(out_dir.join("run.json"))
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or(serde_json::Value::Null);
    let text = |k: &str| {
        start.get(k).map_or("unknown".to_owned(), |v| {
            v.as_str().map_or_else(|| v.to_string(), str::to_owned)
        })
    };
    let models: BTreeSet<&str> = done
        .values()
        .flat_map(|r| r.models_used.iter().map(String::as_str))
        .collect();
    let versions: BTreeSet<&str> = done.values().map(|r| r.claude_version.as_str()).collect();
    let arms = group(done);
    let tasks: BTreeSet<&str> = done.values().map(|r| r.task.as_str()).collect();

    let mut s = String::new();
    let _ = writeln!(s, "# Token-cost benchmark report\n");
    let _ = writeln!(s, "Schema `{}`.\n", super::record::SCHEMA);
    let _ = writeln!(
        s,
        "- Model: {} (requested as `{}`)",
        if models.is_empty() {
            "not reported".to_owned()
        } else {
            models.iter().copied().collect::<Vec<_>>().join(", ")
        },
        text("model_requested")
    );
    if models.len() > 1 {
        let _ = writeln!(
            s,
            "- **More than one model answered. Do not compare across runs.**"
        );
    }
    let _ = writeln!(
        s,
        "- Claude Code: {}",
        versions.iter().copied().collect::<Vec<_>>().join(", ")
    );
    let _ = writeln!(s, "- Effort: {}", text("effort"));
    let _ = writeln!(
        s,
        "- Budgets: at most {} turns and {} s of wall clock per run; the same for every arm",
        text("max_turns"),
        text("timeout_secs")
    );
    let _ = writeln!(s, "- Task set digest: `{}`", text("task_set_digest"));
    let _ = writeln!(
        s,
        "- Commit: `{}`{}",
        text("commit"),
        if start.get("tree_dirty").and_then(serde_json::Value::as_bool) == Some(true) {
            " (**the tree was dirty: not publishable**)"
        } else {
            ""
        }
    );
    let _ = writeln!(s, "- Tasks: {}; entries: {}\n", tasks.len(), done.len());

    let _ = writeln!(s, "## Per arm\n");
    let _ = writeln!(
        s,
        "| arm | language | attempts | accepted | acceptance | voids | void rate | over turns | over wall |\n| --- | --- | --- | --- | --- | --- | --- | --- | --- |"
    );
    for (id, a) in &arms {
        let _ = writeln!(
            s,
            "| {id} | {} | {} | {} | {} | {} | {} | {} | {} |",
            a.language,
            a.attempts,
            a.accepted,
            pct(a.accepted, a.attempts),
            a.voids,
            pct(a.voids, a.attempts.saturating_add(a.voids)),
            a.budget_turns,
            a.budget_wall
        );
    }
    let _ = writeln!(
        s,
        "\nAcceptance is the share of attempts whose solution passed every hidden case within the budgets. A void is a fault of the evaluator (the driver, the hidden test, or a result with no usage in it); it is outside the acceptance denominator and counted here.\n"
    );

    let _ = writeln!(s, "## Tokens per accepted solution\n");
    let _ = writeln!(
        s,
        "Fresh tokens are input, output and cache creation; cache reads are the same context read again and are shown apart. Totals cover **all attempts, failures included**, divided by the accepted solutions. This figure is not read alone: it needs the acceptance column beside it.\n"
    );
    let _ = writeln!(
        s,
        "| arm | fresh tokens, all attempts | of which output | cache reads | accepted | fresh tokens per accepted |\n| --- | --- | --- | --- | --- | --- |"
    );
    for (id, a) in &arms {
        let per = a.fresh_per_accepted().map_or_else(
            || "n/a (nothing accepted)".to_owned(),
            |v| format!("{v:.0}{}", if a.no_usage > 0 { " or more" } else { "" }),
        );
        let _ = writeln!(
            s,
            "| {id} | {}{} | {} | {} | {} | {per} |",
            a.fresh,
            lower_bound(a.no_usage),
            a.out,
            a.cache_read,
            a.accepted
        );
    }

    let _ = writeln!(s, "\n## Cost, as three lines\n");
    let _ = writeln!(
        s,
        "| arm | model charges, notional USD (list prices, from Claude Code; not billed on a subscription) | per accepted | execution infrastructure | human intervention |\n| --- | --- | --- | --- | --- |"
    );
    for (id, a) in &arms {
        let per = ratio_f(a.cost, a.accepted).map_or("n/a".to_owned(), |v| format!("{v:.2}"));
        let _ = writeln!(
            s,
            "| {id} | {:.2}{} | {per} | not measured (this machine) | none: headless |",
            a.cost,
            lower_bound(a.cost_missing)
        );
    }

    let _ = writeln!(s, "\n## Time and turns\n");
    let _ = writeln!(
        s,
        "| arm | median turns | median wall clock (s) | total wall clock (s) |\n| --- | --- | --- | --- |"
    );
    for (id, a) in &arms {
        let total: u64 = a.wall_ms.iter().sum();
        let _ = writeln!(
            s,
            "| {id} | {} | {} | {} |",
            show(median(a.turns.clone())),
            show(median(a.wall_ms.clone()).map(|m| m.checked_div(1000).unwrap_or(0))),
            total.checked_div(1000).unwrap_or(0)
        );
    }

    let _ = writeln!(s, "\n## Per task\n");
    let arm_ids: Vec<&String> = arms.keys().collect();
    let _ = write!(s, "| task |");
    for id in &arm_ids {
        let _ = write!(s, " {id} accepted | {id} median fresh tokens |");
    }
    let _ = writeln!(s);
    let _ = write!(s, "| --- |");
    for _ in &arm_ids {
        let _ = write!(s, " --- | --- |");
    }
    let _ = writeln!(s);
    for t in &tasks {
        let _ = write!(s, "| {t} |");
        for id in &arm_ids {
            let rs: Vec<&Record> = done
                .values()
                .filter(|r| r.task == *t && &r.arm == *id && r.outcome != "void")
                .collect();
            let acc = rs.iter().filter(|r| r.outcome == "accepted").count();
            let med = median(rs.iter().filter_map(|r| fresh(r)).collect());
            let _ = write!(s, " {acc} of {} | {} |", rs.len(), show(med));
        }
        let _ = writeln!(s);
    }

    let _ = writeln!(s, "\n## Failure modes\n");
    for (id, a) in &arms {
        if a.modes.is_empty() {
            let _ = writeln!(s, "- {id}: none");
        } else {
            let list: Vec<String> = a.modes.iter().map(|(k, v)| format!("{k} {v}")).collect();
            let _ = writeln!(s, "- {id}: {}", list.join(", "));
        }
    }

    if arms.len() > 1 {
        let _ = writeln!(s, "\n## Ratios of fresh tokens per accepted solution\n");
        let ids: Vec<&String> = arms.keys().collect();
        for a in &ids {
            for b in &ids {
                if a == b {
                    continue;
                }
                let (Some(x), Some(y)) = (
                    arms.get(*a).and_then(Arm::fresh_per_accepted),
                    arms.get(*b).and_then(Arm::fresh_per_accepted),
                ) else {
                    continue;
                };
                if y != 0.0 {
                    let _ = writeln!(s, "- {a} / {b}: {:.2}", x / y);
                }
            }
        }
    }

    let small = arms
        .values()
        .any(|a| a.attempts.saturating_add(a.voids) < 30);
    let _ = writeln!(s, "\n## What this report does not say\n");
    if small {
        let _ = writeln!(
            s,
            "- This is a trial: too few entries for any interval, and none is given. No decision rule is applied."
        );
    }
    let _ = writeln!(
        s,
        "- Repeated runs of one task are not independent samples: task identity explains most of the variance in cost (`evaluation.md` §6). Every figure here is a point figure, not a test.\n- The decision rule of `evaluation.md` §6 is not binding until it is pre-registered, and this report does not apply it.\n- These are results for this model, this Claude Code version, these tasks and this configuration, and no others."
    );
    Ok(s)
}

fn ratio_f(a: f64, n: u64) -> Option<f64> {
    (n != 0).then(|| a / f(n))
}
