//! The task set: arms, tasks, their sandbox templates and hidden cases, read from a directory.
//!
//! ```text
//! DIR/arms.toml                      one [[arm]] per language/tooling configuration
//! DIR/tasks/ID/prompt.md             the task, with {language}, {file}, {run} and {tool} (the run command's first word) filled per arm
//! DIR/tasks/ID/template/ARM/...      the sandbox the agent starts in
//! DIR/tasks/ID/hidden/N.in, N.out    the cases the agent never sees (stdin, expected stdout)
//! DIR/reference/ARM/ID.EXT           optional known-good solutions, for `validate` only
//! ```
//!
//! Nothing under `hidden/` or `reference/` is ever copied into a sandbox.

use std::path::{Path, PathBuf};

use serde::Deserialize;

/// One configuration under test: a language and the tools that go with it.
#[derive(Debug, Clone, Deserialize)]
pub(crate) struct Arm {
    pub(crate) id: String,
    /// The name the prompt uses.
    pub(crate) language: String,
    /// The one file the agent writes and the hidden cases run.
    pub(crate) file: String,
    /// The command that runs `file`, reading standard input.
    pub(crate) run: Vec<String>,
    /// An optional command that must pass before the cases run (a type check or a compile).
    #[serde(default)]
    pub(crate) check: Vec<String>,
    /// Shell commands the agent may run, as `Bash(PATTERN)` rules, and nothing else.
    #[serde(default)]
    pub(crate) bash_allow: Vec<String>,
    /// A command whose output names the language tool's version, recorded with the run.
    #[serde(default)]
    pub(crate) version: Vec<String>,
    /// Files copied into the sandbox beside the template, as `SOURCE:NAME`, SOURCE relative to
    /// the task set's directory. Tokens spent reading them count like any other.
    #[serde(default)]
    pub(crate) context: Vec<String>,
    /// Appended to the prompt for this arm, after a blank line.
    #[serde(default)]
    pub(crate) note: String,
}

#[derive(Debug, Deserialize)]
struct ArmsFile {
    arm: Vec<Arm>,
}

/// One hidden case.
#[derive(Debug, Clone)]
pub(crate) struct Case {
    pub(crate) input: PathBuf,
    pub(crate) expected: String,
}

#[derive(Debug, Clone)]
pub(crate) struct Task {
    pub(crate) id: String,
    pub(crate) dir: PathBuf,
    pub(crate) prompt: String,
    pub(crate) cases: Vec<Case>,
}

#[derive(Debug)]
pub(crate) struct TaskSet {
    pub(crate) root: PathBuf,
    pub(crate) arms: Vec<Arm>,
    pub(crate) tasks: Vec<Task>,
    /// BLAKE3 of every file under the root, by path and content.
    pub(crate) digest: String,
}

impl TaskSet {
    pub(crate) fn arm(&self, id: &str) -> Option<&Arm> {
        self.arms.iter().find(|a| a.id == id)
    }

    pub(crate) fn task(&self, id: &str) -> Option<&Task> {
        self.tasks.iter().find(|t| t.id == id)
    }

    /// The prompt one arm is given for one task.
    pub(crate) fn prompt(&self, task: &Task, arm: &Arm) -> String {
        let mut text = task
            .prompt
            .replace("{language}", &arm.language)
            .replace("{file}", &arm.file)
            .replace("{run}", &arm.run.join(" "))
            .replace("{tool}", arm.run.first().map(String::as_str).unwrap_or(""));
        if !arm.note.is_empty() {
            text.push('\n');
            text.push_str(&arm.note);
            text.push('\n');
        }
        text
    }

    /// The template directory of one (task, arm).
    pub(crate) fn template(&self, task: &Task, arm: &Arm) -> PathBuf {
        task.dir.join("template").join(&arm.id)
    }

    /// The reference solution of one (task, arm), when there is one.
    pub(crate) fn reference(&self, task: &Task, arm: &Arm) -> Option<PathBuf> {
        let ext = Path::new(&arm.file).extension()?.to_str()?;
        let p = self
            .root
            .join("reference")
            .join(&arm.id)
            .join(format!("{}.{ext}", task.id));
        p.is_file().then_some(p)
    }
}

/// Read and check a task set.
pub(crate) fn load(root: &Path) -> Result<TaskSet, String> {
    let arms_path = root.join("arms.toml");
    let text = std::fs::read_to_string(&arms_path)
        .map_err(|e| format!("cannot read {}: {e}", arms_path.display()))?;
    let file: ArmsFile =
        toml::from_str(&text).map_err(|e| format!("{}: {e}", arms_path.display()))?;
    for arm in &file.arm {
        if arm.run.is_empty() || arm.file.is_empty() || arm.id.is_empty() {
            return Err(format!(
                "arm {:?}: id, file and run must all be given",
                arm.id
            ));
        }
        if arm.file.contains('/') || arm.file.contains("..") {
            return Err(format!("arm {}: file must be a bare file name", arm.id));
        }
    }
    let mut ids = file.arm.iter().map(|a| a.id.as_str()).collect::<Vec<_>>();
    ids.sort_unstable();
    if ids.windows(2).any(|w| w.first() == w.get(1)) {
        return Err("arms.toml names an arm twice".to_owned());
    }

    let mut tasks = Vec::new();
    for dir in sorted_entries(&root.join("tasks"))? {
        if !dir.is_dir() {
            continue;
        }
        let id = file_name(&dir);
        let prompt = std::fs::read_to_string(dir.join("prompt.md"))
            .map_err(|e| format!("task {id}: cannot read prompt.md: {e}"))?;
        let mut cases = Vec::new();
        for input in sorted_entries(&dir.join("hidden"))? {
            if input.extension().and_then(|e| e.to_str()) != Some("in") {
                continue;
            }
            let expected_path = input.with_extension("out");
            let expected = std::fs::read_to_string(&expected_path)
                .map_err(|e| format!("task {id}: cannot read {}: {e}", expected_path.display()))?;
            cases.push(Case { input, expected });
        }
        if cases.is_empty() {
            return Err(format!("task {id}: no hidden cases"));
        }
        for arm in &file.arm {
            let t = dir.join("template").join(&arm.id);
            if !t.is_dir() {
                return Err(format!(
                    "task {id}: no template for arm {} at {}",
                    arm.id,
                    t.display()
                ));
            }
        }
        tasks.push(Task {
            id,
            dir,
            prompt,
            cases,
        });
    }
    if tasks.is_empty() {
        return Err(format!("{}: no tasks", root.join("tasks").display()));
    }
    let digest = digest_tree(root)?;
    Ok(TaskSet {
        root: root.to_path_buf(),
        arms: file.arm,
        tasks,
        digest,
    })
}

fn file_name(p: &Path) -> String {
    p.file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("?")
        .to_owned()
}

fn sorted_entries(dir: &Path) -> Result<Vec<PathBuf>, String> {
    let rd = std::fs::read_dir(dir).map_err(|e| format!("cannot read {}: {e}", dir.display()))?;
    let mut v = Vec::new();
    for e in rd {
        v.push(e.map_err(|e| format!("{}: {e}", dir.display()))?.path());
    }
    v.sort();
    Ok(v)
}

fn walk(dir: &Path, out: &mut Vec<PathBuf>) -> Result<(), String> {
    for p in sorted_entries(dir)? {
        if p.is_dir() {
            walk(&p, out)?;
        } else {
            out.push(p);
        }
    }
    Ok(())
}

/// BLAKE3 over the sorted relative paths and contents of every file under `root`.
pub(crate) fn digest_tree(root: &Path) -> Result<String, String> {
    let mut files = Vec::new();
    walk(root, &mut files)?;
    let mut h = blake3::Hasher::new();
    for f in files {
        let rel = f.strip_prefix(root).unwrap_or(&f);
        h.update(rel.to_string_lossy().as_bytes());
        h.update(&[0]);
        let bytes = std::fs::read(&f).map_err(|e| format!("cannot read {}: {e}", f.display()))?;
        h.update(&(bytes.len() as u64).to_le_bytes());
        h.update(&bytes);
    }
    Ok(h.finalize().to_hex().to_string())
}

/// Copy a directory's files (one level of nesting at a time) into `to`.
pub(crate) fn copy_tree(from: &Path, to: &Path) -> Result<(), String> {
    std::fs::create_dir_all(to).map_err(|e| format!("cannot create {}: {e}", to.display()))?;
    for p in sorted_entries(from)? {
        let dest = to.join(file_name(&p));
        if p.is_dir() {
            copy_tree(&p, &dest)?;
        } else {
            std::fs::copy(&p, &dest)
                .map_err(|e| format!("cannot copy {} to {}: {e}", p.display(), dest.display()))?;
        }
    }
    Ok(())
}
