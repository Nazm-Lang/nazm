//! The token-benchmark driver against a fake `claude`.
//!
//! These tests never run the real `claude`: it would spend the holder's subscription. A shell
//! script stands in for it, prints recorded-shaped JSON, and writes down how it was called. Each
//! scenario names what the n-th call does. The task set is a one-task, one-arm set whose
//! "language" is `sh`, so no compiler or interpreter beyond the shell is needed.
//!
//! Unix only: the stand-in is a shell script made executable by its mode bits.

#![cfg(unix)]
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::indexing_slicing
)]

use std::path::{Path, PathBuf};
use std::process::{Command, Output};

use serde_json::Value;

const FAKE: &str = r#"#!/bin/bash
# A fake `claude`. FAKE_DIR holds `scenario` (one behaviour per call) and receives a record of
# each call. It never reaches a network.
if [ "$1" = "--version" ]; then echo "2.1.999 (Claude Code)"; exit 0; fi
n=$(( $(cat "$FAKE_DIR/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_DIR/count"
mkdir -p "$FAKE_DIR/calls"
printf '%s\n' "$@" > "$FAKE_DIR/calls/$n.args"
pwd > "$FAKE_DIR/calls/$n.cwd"
cat > "$FAKE_DIR/calls/$n.stdin"
env | grep -c '^NAZM_' > "$FAKE_DIR/calls/$n.nazm_env" || true
what=$(sed -n "${n}p" "$FAKE_DIR/scenario")
[ -n "$what" ] || what=$(tail -n 1 "$FAKE_DIR/scenario")
good() { echo 'read x; echo $((x * 2))' > solution.sh; }
bad() { echo 'read x; echo $((x * 3))' > solution.sh; }
usage='"usage":{"input_tokens":100,"cache_creation_input_tokens":200,"cache_read_input_tokens":300,"output_tokens":50}'
result() { # subtype turns
  echo "{\"type\":\"result\",\"subtype\":\"$1\",\"is_error\":false,\"duration_ms\":1234,\"duration_api_ms\":1000,\"num_turns\":$2,\"result\":\"done\",\"session_id\":\"s-$n\",\"total_cost_usd\":0.05,$usage,\"modelUsage\":{\"claude-test-1\":{}}}"
}
case "$what" in
  ok-good) good; result success 3 ;;
  ok-bad) bad; result success 3 ;;
  ok-nousage) good; echo '{"type":"result","subtype":"success","is_error":false,"num_turns":2,"result":"done"}' ;;
  deleted) rm -f solution.sh; result success 2 ;;
  max-turns) good; result error_max_turns 31 ;;
  many-turns) good; result success 99 ;;
  limit:*) echo "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":true,\"result\":\"Claude AI usage limit reached|$(( $(date +%s) + ${what#limit:} ))\"}"; exit 1 ;;
  limit-text) echo '{"type":"result","subtype":"success","is_error":true,"result":"You have hit your limit - resets 3pm"}'; exit 1 ;;
  crash) echo "boom" >&2; exit 2 ;;
  overloaded) echo '{"type":"result","is_error":true,"result":"API Error: 529 overloaded_error"}'; exit 1 ;;
  slow) good; sleep 30 ;;
  stream-good) echo '{"type":"system","subtype":"init","tools":["Bash"]}'; echo '{"type":"assistant","message":{"content":[{"type":"text","text":"writing it"}]}}'; echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"ok"}]}}'; good; result success 4 ;;
  stream-crash) echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"rate limit exceeded: 503 quota"}]}}'; echo '{"type":"result","subtype":"error_during_execution","is_error":true,"result":"it stopped"}'; exit 1 ;;
  *) echo "unknown scenario $what" >&2; exit 9 ;;
esac
"#;

struct Rig {
    dir: tempfile::TempDir,
}

impl Rig {
    fn new(scenario: &[&str]) -> Self {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path();
        std::fs::create_dir_all(p.join("fake")).unwrap();
        std::fs::write(p.join("fake/scenario"), scenario.join("\n") + "\n").unwrap();
        std::fs::write(p.join("claude"), FAKE).unwrap();
        make_executable(&p.join("claude"));
        // One task, one arm.
        let set = p.join("set");
        std::fs::create_dir_all(set.join("tasks/double/template/sh")).unwrap();
        std::fs::create_dir_all(set.join("tasks/double/hidden")).unwrap();
        std::fs::create_dir_all(set.join("reference/sh")).unwrap();
        std::fs::write(
            set.join("arms.toml"),
            "[[arm]]\nid = \"sh\"\nlanguage = \"Shell\"\nfile = \"solution.sh\"\nrun = [\"sh\", \"solution.sh\"]\ncheck = [\"sh\", \"-n\", \"solution.sh\"]\nbash_allow = [\"sh *\"]\nnote = \"Use only sh.\"\n",
        )
        .unwrap();
        std::fs::write(
            set.join("tasks/double/prompt.md"),
            "Write a {language} program in {file} that doubles the number on standard input. Run as {run}. Example: 4 gives 8.\n",
        )
        .unwrap();
        std::fs::write(
            set.join("tasks/double/template/sh/solution.sh"),
            "# write it here\n",
        )
        .unwrap();
        for (i, (input, want)) in [("21\n", "42\n"), ("0\n", "0\n"), ("-5\n", "-10\n")]
            .iter()
            .enumerate()
        {
            std::fs::write(set.join(format!("tasks/double/hidden/{i}.in")), input).unwrap();
            std::fs::write(set.join(format!("tasks/double/hidden/{i}.out")), want).unwrap();
        }
        std::fs::write(
            set.join("reference/sh/double.sh"),
            "read x; echo $((x * 2))\n",
        )
        .unwrap();
        Self { dir }
    }

    fn path(&self, rel: &str) -> PathBuf {
        self.dir.path().join(rel)
    }

    fn xtask(&self, args: &[&str]) -> Output {
        Command::new(env!("CARGO_BIN_EXE_xtask"))
            .arg("token-bench")
            .args(args)
            .env("FAKE_DIR", self.path("fake"))
            .env("NAZM_RESULT_REPORT", "1")
            .output()
            .unwrap()
    }

    /// `run` with every pacing delay off and the fake `claude`, plus `extra`.
    fn run(&self, extra: &[&str]) -> Output {
        let set = self.path("set");
        let out = self.path("out");
        let claude = self.path("claude");
        let mut a = vec![
            "run",
            "--tasks",
            set.to_str().unwrap(),
            "--out",
            out.to_str().unwrap(),
            "--model",
            "test-model",
            "--claude",
            claude.to_str().unwrap(),
            "--min-gap-secs",
            "0",
            "--retry-gap-secs",
            "0",
            "--no-idle-check",
        ];
        a.extend_from_slice(extra);
        self.xtask(&a)
    }

    fn records(&self) -> Vec<Value> {
        std::fs::read_to_string(self.path("out/results.jsonl"))
            .unwrap_or_default()
            .lines()
            .map(|l| serde_json::from_str(l).unwrap())
            .collect()
    }

    fn calls(&self) -> usize {
        std::fs::read_to_string(self.path("fake/count")).map_or(0, |s| s.trim().parse().unwrap())
    }
}

fn make_executable(p: &Path) {
    use std::os::unix::fs::PermissionsExt as _;
    std::fs::set_permissions(p, std::fs::Permissions::from_mode(0o755)).unwrap();
}

fn text(o: &Output) -> String {
    format!(
        "{}{}",
        String::from_utf8_lossy(&o.stdout),
        String::from_utf8_lossy(&o.stderr)
    )
}

#[test]
fn a_correct_run_is_accepted_and_recorded_with_everything_the_protocol_names() {
    let rig = Rig::new(&["ok-good"]);
    let o = rig.run(&[]);
    assert!(o.status.success(), "{}", text(&o));
    let rs = rig.records();
    assert_eq!(rs.len(), 1);
    let r = &rs[0];
    assert_eq!(r["outcome"], "accepted");
    assert_eq!(r["verdict"], "pass");
    assert_eq!(r["cases_passed"], 3);
    assert_eq!(r["cases_total"], 3);
    assert_eq!(r["tokens_in"], 100);
    assert_eq!(r["tokens_out"], 50);
    assert_eq!(r["tokens_cache_creation"], 200);
    assert_eq!(r["tokens_cache_read"], 300);
    assert_eq!(r["usage_missing"], false);
    assert_eq!(r["turns"], 3);
    assert_eq!(r["duration_ms"], 1234);
    assert_eq!(r["model_requested"], "test-model");
    assert_eq!(r["models_used"][0], "claude-test-1");
    assert_eq!(r["claude_version"], "2.1.999 (Claude Code)");
    assert_eq!(r["invocations"], 1);
    assert_eq!(r["key"], "double.sh.1");
    assert_eq!(r["schema"], "nazm.token-bench/1");
    assert!(r["task_set_digest"].as_str().unwrap().len() == 64);
}

#[test]
fn the_call_is_headless_json_budgeted_and_confined_to_a_fresh_sandbox() {
    let rig = Rig::new(&["ok-good"]);
    assert!(rig.run(&["--max-turns", "12"]).status.success());
    let args = std::fs::read_to_string(rig.path("fake/calls/1.args")).unwrap();
    let args: Vec<&str> = args.lines().collect();
    let has = |a: &str| args.contains(&a);
    let after = |a: &str| {
        let i = args.iter().position(|x| *x == a).unwrap();
        args[i + 1]
    };
    assert!(has("-p"));
    assert_eq!(after("--output-format"), "stream-json");
    assert!(has("--verbose"));
    assert_eq!(after("--model"), "test-model");
    assert_eq!(after("--max-turns"), "12");
    assert_eq!(after("--permission-mode"), "dontAsk");
    assert_eq!(after("--permission-prompts"), "none");
    // The shell is limited to the arm's own command; the file tools are named; no network.
    let allowed = after("--allowedTools");
    assert!(allowed.contains("Bash(sh *)"), "{allowed}");
    assert!(
        !allowed.contains("Bash,") && !allowed.ends_with("Bash"),
        "{allowed}"
    );
    assert_eq!(after("--disallowedTools"), "WebFetch,WebSearch");
    for f in [
        "--safe-mode",
        "--restricted",
        "--strict-mcp-config",
        "--disable-slash-commands",
        "--no-session-persistence",
    ] {
        assert!(has(f), "{f} missing from {args:?}");
    }
    // The prompt is not an argument (the list options would swallow it): it is on stdin.
    let stdin = std::fs::read_to_string(rig.path("fake/calls/1.stdin")).unwrap();
    assert!(
        stdin.contains("Write a Shell program in solution.sh"),
        "{stdin}"
    );
    assert!(stdin.contains("Run as sh solution.sh"), "{stdin}");
    assert!(
        stdin.contains("Use only sh."),
        "the arm's note is appended: {stdin}"
    );
    // The hidden cases are nowhere in what the agent was told.
    assert!(!stdin.contains("-10"), "{stdin}");
    // It ran in a sandbox of the run's own, and with no NAZM_* variable.
    let cwd = std::fs::read_to_string(rig.path("fake/calls/1.cwd")).unwrap();
    assert!(cwd.contains("out/sandboxes/double.sh.1"), "{cwd}");
    let nazm_env = std::fs::read_to_string(rig.path("fake/calls/1.nazm_env")).unwrap();
    assert_eq!(nazm_env.trim(), "0");
    // The sandbox is gone afterwards; the solution and the raw answer are kept.
    assert!(!rig.path("out/sandboxes/double.sh.1").exists());
    assert!(rig.path("out/solutions/double.sh.1.solution.sh").is_file());
    assert!(rig.path("out/raw/double.sh.1.1.jsonl").is_file());
}

#[test]
fn a_wrong_solution_is_rejected_with_its_verdict() {
    let rig = Rig::new(&["ok-bad"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "rejected");
    assert_eq!(r["verdict"], "wrong_answer");
    assert_eq!(
        r["cases_passed"], 1,
        "only the input 0 agrees with tripling"
    );
    // Its tokens still count: all attempts do.
    assert_eq!(r["tokens_out"], 50);
}

#[test]
fn a_deleted_solution_file_is_a_missing_solution_not_a_crash() {
    let rig = Rig::new(&["deleted"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "rejected");
    assert_eq!(r["verdict"], "missing_solution");
    assert_eq!(r["cases_passed"], 0);
}

#[test]
fn a_finished_entry_is_skipped_and_a_stopped_run_resumes() {
    let rig = Rig::new(&["ok-good"]);
    let o = rig.run(&["--repeats", "3", "--limit", "1"]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.records().len(), 1);
    assert_eq!(rig.calls(), 1);
    let o = rig.run(&["--repeats", "3"]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.records().len(), 3);
    assert_eq!(rig.calls(), 3, "the first entry was not run again");
    let keys: Vec<String> = rig
        .records()
        .iter()
        .map(|r| r["key"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(keys, ["double.sh.1", "double.sh.2", "double.sh.3"]);
    // Everything finished: a third start runs nothing.
    assert!(rig.run(&["--repeats", "3"]).status.success());
    assert_eq!(rig.calls(), 3);
}

#[test]
fn a_resume_under_a_different_model_or_task_set_is_refused() {
    let rig = Rig::new(&["ok-good"]);
    assert!(rig
        .run(&["--repeats", "2", "--limit", "1"])
        .status
        .success());
    let o = rig.run(&["--model", "another-model"]);
    assert!(!o.status.success());
    assert!(
        text(&o).contains("different model_requested"),
        "{}",
        text(&o)
    );
    assert_eq!(rig.calls(), 1);
    std::fs::write(rig.path("set/tasks/double/hidden/9.in"), "7\n").unwrap();
    std::fs::write(rig.path("set/tasks/double/hidden/9.out"), "14\n").unwrap();
    let o = rig.run(&[]);
    assert!(!o.status.success());
    assert!(text(&o).contains("task_set_digest"), "{}", text(&o));
}

#[test]
fn a_limit_with_a_reset_time_is_waited_out_and_costs_no_attempt() {
    let rig = Rig::new(&["limit:2", "ok-good"]);
    let t = std::time::Instant::now();
    let o = rig.run(&["--limit-margin-secs", "0"]);
    assert!(o.status.success(), "{}", text(&o));
    assert!(
        t.elapsed().as_millis() >= 1000,
        "it did not wait for the reset"
    );
    assert_eq!(rig.calls(), 2);
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "accepted");
    assert_eq!(r["invocations"], 1, "the limit answer is not an attempt");
    assert!(r["limit_wait_secs"].as_u64().unwrap() >= 1);
    assert!(text(&o).contains("usage limit is in force"), "{}", text(&o));
}

#[test]
fn a_limit_without_a_reset_time_backs_off_by_the_fallback_schedule() {
    let rig = Rig::new(&["limit-text", "limit-text", "ok-good"]);
    let o = rig.run(&["--limit-fallback-secs", "0.2", "--limit-margin-secs", "0"]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.calls(), 3);
    assert_eq!(rig.records()[0]["outcome"], "accepted");
}

#[test]
fn a_wait_past_the_ceiling_stops_the_run_cleanly_and_it_resumes_later() {
    let rig = Rig::new(&["limit:3600", "ok-good"]);
    let o = rig.run(&["--limit-ceiling-secs", "10"]);
    assert_eq!(o.status.code(), Some(4), "{}", text(&o));
    assert!(rig.records().is_empty(), "a limit is not a result");
    assert!(text(&o).contains("paused"), "{}", text(&o));
    let o = rig.run(&["--limit-ceiling-secs", "10"]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.records()[0]["outcome"], "accepted");
}

#[test]
fn a_transient_failure_is_retried_once_and_a_second_one_voids_the_entry() {
    let rig = Rig::new(&["crash", "ok-good"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "accepted");
    assert_eq!(r["invocations"], 2);

    let rig = Rig::new(&["crash", "overloaded"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "void");
    assert!(r["reason"]
        .as_str()
        .unwrap()
        .contains("claude failed twice"));
    assert_eq!(r["verdict"], "not_run");
    assert_eq!(r["usage_missing"], true);
    assert!(r["tokens_out"].is_null(), "missing is null, never zero");
}

#[test]
fn a_streamed_session_is_kept_whole_and_its_tool_output_is_not_read_as_a_limit() {
    // The result line of a stream is the result; the session's messages before it are kept.
    let rig = Rig::new(&["stream-good"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "accepted");
    assert_eq!(r["turns"], 4);
    let raw = std::fs::read_to_string(rig.path("out/raw/double.sh.1.1.jsonl")).unwrap();
    assert_eq!(raw.lines().count(), 4, "{raw}");
    assert!(raw.contains("\"type\":\"assistant\""), "{raw}");

    // A failure whose tool output says "rate limit", "503" and "quota" is a failure, not a
    // limit or an overloaded service: retried once, then void, and no wait.
    let rig = Rig::new(&["stream-crash", "stream-crash"]);
    let o = rig.run(&[]);
    assert!(o.status.success(), "{}", text(&o));
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "void");
    assert_eq!(r["limit_wait_secs"], 0);
    assert!(r["reason"].as_str().unwrap().contains("it stopped"), "{r}");
}

#[test]
fn a_void_entry_is_run_again_only_when_asked() {
    let rig = Rig::new(&["crash", "crash", "ok-good"]);
    assert!(rig.run(&[]).status.success());
    assert_eq!(rig.records()[0]["outcome"], "void");
    assert!(rig.run(&[]).status.success());
    assert_eq!(rig.calls(), 2, "a void entry is finished, by default");
    assert!(rig.run(&["--retry-void"]).status.success());
    assert_eq!(rig.calls(), 3);
    let recs = rig.records();
    assert_eq!(recs.len(), 2, "the journal keeps both lines");
    assert_eq!(recs[1]["outcome"], "accepted");
    let report = std::fs::read_to_string(rig.path("out/report.md")).unwrap();
    assert!(
        report.contains("| sh | Shell | 1 | 1 | 100% | 0 |"),
        "the later line counts: {report}"
    );
}

#[test]
fn a_result_without_its_usage_is_void_never_a_free_run() {
    let rig = Rig::new(&["ok-nousage"]);
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "void");
    assert_eq!(r["reason"], "usage_missing");
    assert_eq!(r["usage_missing"], true);
    assert!(r["tokens_in"].is_null() && r["tokens_out"].is_null());
    // The hidden test still ran, so the evidence is kept.
    assert_eq!(r["verdict"], "pass");
}

#[test]
fn the_turn_budget_binds_whether_claude_stops_at_it_or_reports_more() {
    for scenario in ["max-turns", "many-turns"] {
        let rig = Rig::new(&[scenario]);
        assert!(rig.run(&["--max-turns", "30"]).status.success());
        let r = &rig.records()[0];
        assert_eq!(r["outcome"], "budget_exceeded", "{scenario}");
        assert_eq!(r["reason"], "turns");
        // A correct answer past the budget is still not accepted; the verdict is kept.
        assert_eq!(r["verdict"], "pass");
    }
}

#[test]
fn the_wall_clock_budget_kills_the_run_and_records_no_usage_as_none() {
    let rig = Rig::new(&["slow"]);
    let t = std::time::Instant::now();
    assert!(rig.run(&["--timeout-secs", "1"]).status.success());
    assert!(
        t.elapsed().as_secs() < 20,
        "the sleeping fake was not killed"
    );
    let r = &rig.records()[0];
    assert_eq!(r["outcome"], "budget_exceeded");
    assert_eq!(r["reason"], "wall");
    assert_eq!(r["usage_missing"], true);
    assert!(r["tokens_out"].is_null());
}

#[test]
fn a_busy_session_defers_the_run_and_nothing_is_started() {
    let rig = Rig::new(&["ok-good"]);
    let act = rig.path("activity/proj");
    std::fs::create_dir_all(&act).unwrap();
    std::fs::write(act.join("session.jsonl"), "{}\n").unwrap();
    let set = rig.path("set");
    let out = rig.path("out");
    let claude = rig.path("claude");
    let act_dir = rig.path("activity");
    let base = |extra: &[&str]| {
        let mut a = vec![
            "run",
            "--tasks",
            set.to_str().unwrap(),
            "--out",
            out.to_str().unwrap(),
            "--model",
            "test-model",
            "--claude",
            claude.to_str().unwrap(),
            "--min-gap-secs",
            "0",
            "--activity-dir",
            act_dir.to_str().unwrap(),
            "--quiet-secs",
            "60",
        ];
        a.extend_from_slice(extra);
        rig.xtask(&a)
    };
    let o = base(&[]);
    assert_eq!(o.status.code(), Some(3), "{}", text(&o));
    assert!(text(&o).contains("deferred"), "{}", text(&o));
    assert_eq!(rig.calls(), 0, "no call was made while a session was busy");
    assert!(rig.records().is_empty());

    // An hour old is quiet.
    let old = Command::new("touch")
        .args(["-t", "202001010000"])
        .arg(act.join("session.jsonl"))
        .status()
        .unwrap();
    assert!(old.success());
    let o = base(&[]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.calls(), 1);
}

#[test]
fn the_idle_check_can_wait_for_a_session_to_go_quiet() {
    let rig = Rig::new(&["ok-good"]);
    let act = rig.path("activity/proj");
    std::fs::create_dir_all(&act).unwrap();
    std::fs::write(act.join("s.jsonl"), "{}\n").unwrap();
    let set = rig.path("set");
    let out = rig.path("out");
    let claude = rig.path("claude");
    let act_dir = rig.path("activity");
    // Quiet after 2 s; wait up to 30 s; poll is capped by the wait, so this takes a few seconds.
    let o = rig.xtask(&[
        "run",
        "--tasks",
        set.to_str().unwrap(),
        "--out",
        out.to_str().unwrap(),
        "--model",
        "test-model",
        "--claude",
        claude.to_str().unwrap(),
        "--min-gap-secs",
        "0",
        "--activity-dir",
        act_dir.to_str().unwrap(),
        "--quiet-secs",
        "2",
        "--wait-idle-secs",
        "30",
    ]);
    assert!(o.status.success(), "{}", text(&o));
    assert_eq!(rig.calls(), 1);
}

#[test]
fn the_minimum_gap_separates_runs() {
    let rig = Rig::new(&["ok-good"]);
    let t = std::time::Instant::now();
    assert!(rig
        .run(&["--repeats", "2", "--min-gap-secs", "2"])
        .status
        .success());
    assert!(t.elapsed().as_secs_f64() >= 1.9, "{:?}", t.elapsed());
    assert_eq!(rig.records().len(), 2);
}

#[test]
fn the_report_names_the_model_and_version_and_qualifies_missing_figures() {
    let rig = Rig::new(&["ok-good", "ok-nousage", "slow", "ok-bad"]);
    assert!(rig
        .run(&["--repeats", "4", "--timeout-secs", "1"])
        .status
        .success());
    let report = std::fs::read_to_string(rig.path("out/report.md")).unwrap();
    assert!(report.contains("claude-test-1"), "{report}");
    assert!(report.contains("2.1.999 (Claude Code)"), "{report}");
    for other in ["GPT", "OpenAI", "Gemini", "Llama", "Mistral"] {
        assert!(!report.contains(other), "{other} in {report}");
    }
    // 1 accepted of 3 attempts (one wrong, one wall-clock) and 1 void.
    assert!(
        report.contains("| sh | Shell | 3 | 1 | 33% | 1 | 25% | 0 | 1 |"),
        "{report}"
    );
    // The wall-clock run reported no usage: totals are marked as lower bounds, never zero-filled.
    assert!(
        report.contains("lower bound: 1 run(s) reported no usage"),
        "{report}"
    );
    assert!(report.contains("fresh tokens per accepted"), "{report}");
    assert!(report.contains("Cost, as three lines"), "{report}");
    assert!(
        report.contains("not applied") || report.contains("does not apply"),
        "{report}"
    );
    assert!(report.contains("trial"), "{report}");
    assert!(report.contains("wrong_answer 1"), "{report}");
    // The same figures from the journal alone.
    let o = rig.xtask(&["report", "--out", rig.path("out").to_str().unwrap()]);
    assert!(o.status.success());
    assert_eq!(String::from_utf8_lossy(&o.stdout), report);
}

#[test]
fn the_plan_prints_the_exact_call_and_the_prompt_and_runs_nothing() {
    let rig = Rig::new(&["ok-good"]);
    let o = rig.xtask(&[
        "plan",
        "--tasks",
        rig.path("set").to_str().unwrap(),
        "--model",
        "m",
    ]);
    assert!(o.status.success());
    let t = text(&o);
    assert!(t.contains("double.sh.1"), "{t}");
    assert!(t.contains("--output-format stream-json --verbose"), "{t}");
    assert!(t.contains("Write a Shell program"), "{t}");
    assert_eq!(rig.calls(), 0);
}

#[test]
fn validate_runs_the_reference_solutions_against_the_hidden_cases() {
    let rig = Rig::new(&["ok-good"]);
    let tasks = rig.path("set");
    let o = rig.xtask(&[
        "validate",
        "--tasks",
        tasks.to_str().unwrap(),
        "--out",
        rig.path("v").to_str().unwrap(),
    ]);
    assert!(o.status.success(), "{}", text(&o));
    assert!(
        text(&o).contains("pass          double sh (3 cases)"),
        "{}",
        text(&o)
    );
    // A reference that is wrong is caught: the cases and the reference must agree.
    std::fs::write(
        rig.path("set/reference/sh/double.sh"),
        "read x; echo $((x * 3))\n",
    )
    .unwrap();
    let o = rig.xtask(&[
        "validate",
        "--tasks",
        tasks.to_str().unwrap(),
        "--out",
        rig.path("v").to_str().unwrap(),
    ]);
    assert!(!o.status.success());
    assert!(text(&o).contains("wrong_answer"), "{}", text(&o));
}

#[test]
fn a_solution_that_does_not_parse_is_a_compile_error_and_one_that_crashes_a_crash() {
    for (body, verdict) in [
        ("if then\n", "compile_error"),
        ("exit 3\n", "crash"),
        ("while true; do :; done\n", "case_timeout"),
    ] {
        let rig = Rig::new(&["ok-good"]);
        let tasks = rig.path("set");
        std::fs::write(rig.path("set/reference/sh/double.sh"), body).unwrap();
        let o = rig.xtask(&[
            "validate",
            "--tasks",
            tasks.to_str().unwrap(),
            "--out",
            rig.path("v").to_str().unwrap(),
            "--case-timeout-secs",
            "1",
        ]);
        assert!(!o.status.success());
        assert!(text(&o).contains(verdict), "{verdict}: {}", text(&o));
    }
}

#[test]
fn only_the_solution_file_is_judged_not_what_else_the_agent_left() {
    // The agent leaves a helper the solution would need: it is not carried to the hidden test.
    let rig = Rig::new(&["ok-good"]);
    std::fs::write(
        rig.path("claude"),
        FAKE.replace(
            "good() { echo 'read x; echo $((x * 2))' > solution.sh; }",
            "good() { echo 'echo helper; read x; . ./helper.sh' > solution.sh; echo 'echo $((x * 2))' > helper.sh; }",
        ),
    )
    .unwrap();
    assert!(rig.run(&[]).status.success());
    let r = &rig.records()[0];
    assert_ne!(r["verdict"], "pass");
    assert_eq!(r["outcome"], "rejected");
}

/// The committed trial set loads, and its references pass wherever the language's tool is
/// installed. A tool that is missing is reported, never counted as a pass.
#[test]
fn the_committed_trial_set_is_well_formed_and_its_references_agree_with_its_cases() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let tasks = root.join("bench/token/trial");
    let tmp = tempfile::tempdir().unwrap();
    let o = Command::new(env!("CARGO_BIN_EXE_xtask"))
        .args(["token-bench", "plan", "--tasks"])
        .arg(&tasks)
        .args(["--repeats", "2"])
        .output()
        .unwrap();
    let t = text(&o);
    assert!(o.status.success(), "{t}");
    // 5 tasks x 3 arms x 2 repeats.
    assert!(t.contains("30 entries"), "{t}");
    for task in ["sum", "word-freq", "brackets", "rle", "roman"] {
        assert!(t.contains(&format!("{task}.nazm.1")), "{task}: {t}");
        assert!(t.contains(&format!("{task}.python.2")), "{task}: {t}");
        assert!(t.contains(&format!("{task}.typescript.1")), "{task}: {t}");
    }
    // Arms are interleaved: consecutive entries of a block differ in arm.
    let keys: Vec<&str> = t
        .lines()
        .filter(|l| l.starts_with("  ") && l.contains('.'))
        .collect();
    assert!(keys.len() >= 30);
    // The same prompt in every arm but for the language, file and run command.
    let prompt = |arm: &str| {
        let o = Command::new(env!("CARGO_BIN_EXE_xtask"))
            .args([
                "token-bench",
                "plan",
                "--only",
                "rle",
                "--arms",
                arm,
                "--tasks",
            ])
            .arg(&tasks)
            .output()
            .unwrap();
        text(&o)
    };
    let nazm = prompt("nazm");
    assert!(
        nazm.contains("Write a Nazm program in `solution.nz`"),
        "{nazm}"
    );
    assert!(nazm.contains("NAZM_QUICK_REFERENCE.md"), "{nazm}");
    assert!(!nazm.contains("solution.py"), "{nazm}");

    let mut ran = 0;
    for (arm, tool) in [
        ("python", "python3"),
        ("typescript", "node"),
        ("nazm", "nazm"),
    ] {
        let version = Command::new(tool)
            .arg("--version")
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string());
        let Some(version) = version else {
            eprintln!("SKIPPED {arm}: `{tool}` is not installed here");
            continue;
        };
        // The TypeScript arm runs `node solution.ts` by type stripping without a flag, and checks
        // it with `stripTypeScriptTypes`; the trial set is checked on Node 24. An older Node is
        // skipped and said, as a missing tool is.
        if arm == "typescript" && !node_strips_types(&version) {
            eprintln!(
                "SKIPPED {arm}: node {version} is older than the Node 24 the trial set is checked on"
            );
            continue;
        }
        let o = Command::new(env!("CARGO_BIN_EXE_xtask"))
            .args(["token-bench", "validate", "--arms", arm, "--tasks"])
            .arg(&tasks)
            .arg("--out")
            .arg(tmp.path())
            .output()
            .unwrap();
        assert!(o.status.success(), "{arm}: {}", text(&o));
        assert_eq!(text(&o).matches("pass ").count(), 5, "{arm}: {}", text(&o));
        ran += 1;
    }
    assert!(ran > 0, "no language tool at all was installed");
}

/// Whether a `node --version` answer (`v24.13.0`) is a Node the TypeScript arm is checked on.
fn node_strips_types(version: &str) -> bool {
    version
        .trim_start_matches('v')
        .split('.')
        .next()
        .and_then(|m| m.parse::<u32>().ok())
        .is_some_and(|major| major >= 24)
}
