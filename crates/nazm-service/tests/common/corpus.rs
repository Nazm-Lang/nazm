//! The whole-corpus check of the context packets (N27), shared by the `context_corpus_*` test
//! binaries. It is one function over a share of the repository's `.nz` files, so the four binaries
//! together check every definition once and CI can run them on different shards (it took 979 s as
//! one test, against under a second for the rest of `context.rs`).
//!
//! The cost is not spread by file: measured locally, `compiler/sema.nz` alone is about 72 % of it
//! (64 s of 88 s; the next file is 5 s). So the files in `SLICED` are shared by *definition*
//! (every part checks the definitions whose index is its own, modulo the number of parts) and every
//! other file goes whole to one part, packed greedily by size. `assignment` is pure, and a test in
//! `context.rs` checks that the parts cover every file and every definition exactly once.

use std::path::{Path, PathBuf};

use nazm_service::{ContextResult, LanguageService};

use super::on_the_service_stack;

/// Files whose definitions are shared across all parts instead of the file going to one part.
pub(crate) const SLICED: &[&str] = &["compiler/sema.nz"];

/// The number of `context_corpus_*` binaries.
pub(crate) const PARTS: usize = 4;

/// What one part checks of one file: all of it, or the definitions with `index % of == residue`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Unit {
    pub(crate) file: PathBuf,
    pub(crate) slice: Option<(usize, usize)>,
}

/// Every `.nz` file under `compiler/` and `examples/`, sorted.
pub(crate) fn corpus_files() -> Vec<PathBuf> {
    let root = repository_root();
    let mut files: Vec<PathBuf> = Vec::new();
    for dir in ["compiler", "examples"] {
        let mut stack = vec![root.join(dir)];
        while let Some(d) = stack.pop() {
            for e in std::fs::read_dir(&d).unwrap() {
                let p = e.unwrap().path();
                if p.is_dir() {
                    stack.push(p);
                } else if p.extension().is_some_and(|x| x == "nz") {
                    files.push(p);
                }
            }
        }
    }
    files.sort();
    files
}

fn repository_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(Path::parent)
        .unwrap()
        .to_path_buf()
}

/// A cost proxy for a whole file: its definitions times its size (each definition's packet is built
/// over the whole file, so the cost grows faster than the size; size alone ranks the huge but
/// definition-free `stdlib_data.nz` and the unparsable `long_chain.nz` far too high).
fn cost_estimate(file: &Path) -> u64 {
    let text = std::fs::read_to_string(file).unwrap();
    let definitions = text
        .lines()
        .map(|l| l.strip_prefix("pub ").unwrap_or(l))
        .filter(|l| ["fn ", "struct ", "enum "].iter().any(|k| l.starts_with(k)))
        .count() as u64;
    (definitions + 1) * text.len() as u64
}

/// The units of each of `parts` parts: sliced files in every part, the rest packed greedily (largest
/// first, each to the part with the least estimated cost so far, ties to the lowest part).
pub(crate) fn assignment(files: &[PathBuf], parts: usize) -> Vec<Vec<Unit>> {
    let root = repository_root();
    let is_sliced = |f: &Path| SLICED.iter().any(|s| f == root.join(s));
    let mut out: Vec<Vec<Unit>> = vec![Vec::new(); parts];
    let mut load = vec![0u64; parts];
    let mut whole: Vec<(u64, &PathBuf)> = Vec::new();
    for f in files {
        if is_sliced(f) {
            for (part, units) in out.iter_mut().enumerate() {
                units.push(Unit {
                    file: f.clone(),
                    slice: Some((part, parts)),
                });
            }
        } else {
            whole.push((cost_estimate(f), f));
        }
    }
    whole.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(b.1)));
    for (size, f) in whole {
        let part = (0..parts).min_by_key(|&p| (load[p], p)).unwrap();
        load[part] += size;
        out[part].push(Unit {
            file: f.clone(),
            slice: None,
        });
    }
    out
}

pub(crate) fn every_definition_of_the_repository_has_a_packet_every_layer_agrees_with(part: usize) {
    // Over real source: for every function, record and enum of every clean document, the
    // packet's ranges and signature are its outline symbol's (N22); its identifier is
    // classified as that kind's declaration (N23); each dependency occurrence is a use the
    // reference index gives the linked entity (N17); its callers and callees are call
    // hierarchy's (N25); and it serialises to the same bytes twice.
    use nazm_core::sema::ReferenceTarget;
    let units = assignment(&corpus_files(), PARTS).swap_remove(part);
    on_the_service_stack(move || {
        let (mut documents, mut packets, mut deps, mut calls) = (0, 0, 0, 0);
        let (mut largest, mut largest_source, mut largest_name) = (0usize, 0usize, String::new());
        for Unit { file: path, slice } in &units {
            let mut s = LanguageService::new();
            let published = s.open_from_disk(path).unwrap();
            if !published[0].diagnostics.is_empty() {
                continue;
            }
            let decided = nazm_service::root::decide(path, None).unwrap();
            let loaded = nazm_service::load::load(path, decided.path()).unwrap();
            let a = nazm_core::analyse(&loaded.map, &loaded.graph, nazm_core::Entry::Absent);
            if !a.diagnostics.is_empty() {
                continue;
            }
            let index = nazm_core::sema::ReferenceIndex::of(&a.resolution);
            documents += 1;
            let symbols = s.document_symbols(path, 0).unwrap().symbols;
            let identifiers = s.semantic_identifiers(path, 0).unwrap();
            for (index_of_symbol, sym) in symbols.iter().enumerate() {
                if slice.is_some_and(|(residue, of)| index_of_symbol % of != residue) {
                    continue;
                }
                let result = s.context(path, 0, path, sym.name_start);
                let json = result.to_json();
                assert_eq!(json, result.to_json());
                let ContextResult::Available(p) = result else {
                    panic!("{}: {} has no packet", path.display(), sym.name);
                };
                packets += 1;
                // N22.
                assert_eq!(
                    (
                        p.target.source.start,
                        p.target.source.end,
                        p.target.source.name_start,
                        p.target.source.name_end
                    ),
                    (sym.start, sym.end, sym.name_start, sym.name_end)
                );
                assert_eq!(
                    p.target.signature,
                    if sym.kind == nazm_service::SymbolKind::Function {
                        sym.detail.clone()
                    } else {
                        None
                    }
                );
                // N23.
                let class = identifiers
                    .identifiers
                    .iter()
                    .find(|i| i.start == sym.name_start && i.end == sym.name_end)
                    .map(|i| (i.class, i.role));
                let want = match sym.kind {
                    nazm_service::SymbolKind::Function => nazm_service::SemanticClass::Function,
                    nazm_service::SymbolKind::Record => nazm_service::SemanticClass::Record,
                    _ => nazm_service::SemanticClass::Enum,
                };
                assert_eq!(class, Some((want, nazm_service::Role::Declaration)));
                // N17: every dependency occurrence is a use of the linked entity, found
                // there by the reference index — the entity declared where the link says.
                for d in &p.dependencies {
                    deps += 1;
                    for o in &d.occurrences {
                        let t = index
                            .target(nazm_span::Span::new(
                                nazm_span::FileId::ROOT,
                                o.start,
                                o.end,
                            ))
                            .unwrap();
                        assert!(!matches!(t, ReferenceTarget::Local(_)));
                        // Every link is declared in a file of the compilation, at the
                        // place the reference index declares the entity.
                        let span = index.declaration(t).unwrap();
                        assert!(loaded.graph.module_of(span.file) != loaded.graph.prelude());
                        assert_eq!(
                            (d.declaration.start, d.declaration.end),
                            (span.start, span.end),
                            "{}",
                            d.name
                        );
                        assert!(!d.declaration.file.is_empty());
                    }
                }
                // N25.
                if let (Some(callers), Some(callees)) = (&p.callers.items, &p.callees.items) {
                    let item = s
                        .prepare_call_hierarchy(path, 0, sym.name_start)
                        .unwrap()
                        .unwrap();
                    let inc = s.incoming_calls(&item.locator).unwrap();
                    let out = s.outgoing_calls(&item.locator).unwrap();
                    assert_eq!(
                        callers
                            .iter()
                            .map(|c| (c.name.clone(), c.calls.len()))
                            .collect::<Vec<_>>(),
                        inc.iter()
                            .map(|c| (c.from.name.clone(), c.calls.len()))
                            .collect::<Vec<_>>()
                    );
                    assert_eq!(
                        callees
                            .iter()
                            .map(|c| (c.name.clone(), c.calls.len()))
                            .collect::<Vec<_>>(),
                        out.iter()
                            .map(|c| (c.to.name.clone(), c.calls.len()))
                            .collect::<Vec<_>>()
                    );
                    calls += callers.len() + callees.len();
                }
                if json.len() > largest {
                    largest = json.len();
                    largest_source = p.target.source.text.len();
                    largest_name = format!("{}:{}", path.display(), sym.name);
                }
            }
        }
        eprintln!(
            "{documents} documents: {packets} packets, {deps} dependency links, {calls} call edges; largest packet {largest} bytes ({largest_source} bytes of target source) for {largest_name}"
        );
        assert!(documents > 0 && packets > 0 && deps > 0 && calls > 0);
    });
}
