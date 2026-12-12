//! Validated MIR lowered to LIR — the one native lowering — and printed as the LLVM IR text a
//! native build compiles (N105, `docs/internal/architecture.md` §7.106).
//!
//! # Where this sits
//!
//! `docs/internal/architecture.md` §2 describes eight IR levels. Three exist: Core IR (`nazm-cir`, N39),
//! MIR (`nazm-mir`, N40), and the LLVM text written here. This crate reads **validated MIR and
//! nothing of the checker** — it depends on neither `nazm-cir` nor `nazm-core`, and takes no
//! `Resolution` — and what it adds is what MIR deliberately leaves out: layout (canonical by
//! name), symbols spelled from MIR's durable identities, linkage, one unit per module and per
//! generic instance, and the instructions each MIR statement and terminator means
//! (`docs/internal/architecture.md` §7.42).
//!
//! It is named for level 7 and is no longer shaped like anything of its own: until N40 it held
//! a structured typed tree over numbered slots between Core IR and the text, and the emitter
//! decided every exit's cleanup. MIR decides both now; what remains here is level 9's work.
//! Reading the crate list as a progress bar against §2 is what produced four contradictory
//! status claims in September 2026; `docs/internal/master-architecture.md` §3 states the rule that
//! replaced it.
//!
//! # Scope
//!
//! Every checked program except three shapes, each refused by name in [`lower`] with no output:
//! recursion (a call cycle, direct or mutual), a `main` taking anything but capabilities or not
//! returning `Int`, and a task handed an `Ints` or a `Strs`. The authority is [`lower`] and
//! `nazm capabilities`, both read from the implementation; `docs/internal/capability-matrix.md` carries
//! the architectural view.

pub mod abi;
pub mod backend;
mod debug;
pub mod ir;
pub mod lower;
pub mod names;
pub mod op;
pub mod symbol;

pub use nazm_runtime::{
    Needs, MEMORY_FORMAT, MEMORY_VARIABLE, RESULT_STATUS, RESULT_VARIABLE, TARGET_NOTE,
};

/// What a program sees when a native call stack is exhausted (N49): `N0408`'s message.
pub const STACK_EXHAUSTED: &str = "the native call stack is exhausted";

/// What a program sees when `exit_with` is given a status outside `0..=255` (v1, Q1-B-05):
/// `N0416`'s message, the interpreter's too.
pub const EXIT_STATUS: &str = "this exit status is outside 0 to 255";

/// One unit as the LLVM text the default backend compiles, on a 64-bit hosted target, where
/// failures unwind (4.2): its LIR, lowered, validated and printed (N105). For a caller that
/// measures or inspects the text; a build goes through [`backend::LlvmText`].
///
/// # Panics
///
/// Never on validated MIR: a lowering defect is reported as an empty text and no needs.
#[must_use]
pub fn emit_unit(native: &Native, unit: &Unit, names: &SourceNames<'_>) -> (String, Needs) {
    match op::lower_unit(native, unit, names, abi::DataLayout::LP64, false, false) {
        Ok(m) => (
            op::llvm::module(
                &m,
                op::llvm::Failures::Unwind,
                op::llvm::Probes::Inline,
                op::llvm::Code::Plain,
            ),
            m.needs,
        ),
        Err(_) => (String::new(), Needs::default()),
    }
}
pub use ir::{
    ArithOp, CmpOp, EnumLayout, EnumTy, External, Owns, RecordLayout, RecordTy, Ty, Unit,
    VariantLayout,
};
pub use lower::{lower, lower_as, LowerError, Native, Sig};
pub use names::SourceNames;
/// The runtime component (N53), which both backends depend on and neither owns.
pub use nazm_runtime as runtime;
pub use nazm_runtime::emit_runtime;

/// The platform entry calling `entry`, `main`'s symbol.
#[must_use]
pub fn emit_entry(entry: &NativeSymbol, roots: usize, needs: Needs) -> String {
    nazm_runtime::emit_entry(&entry.to_string(), roots, needs)
}

/// [`emit_entry`] with the target's argument hook, if it has one (Gate 3), and the function it ends
/// the process through, if not by returning (`quit`: Windows', 2026-12-12).
#[must_use]
pub fn emit_entry_for(
    entry: &NativeSymbol,
    roots: usize,
    needs: Needs,
    args: Option<&str>,
    stack: Option<u64>,
    quit: Option<&str>,
) -> String {
    nazm_runtime::emit_entry_for(&entry.to_string(), roots, needs, args, stack, quit)
}
pub use symbol::{Linkage, NativeSymbol};

/// Every `Vec` type of a program, by its source spelling, and whether `--layout soa` lays it out
/// one array per field — `None` — or why not (N68, `docs/internal/architecture.md` §7.70). The same rule
/// the emitter applies, stated once for the report.
#[must_use]
pub fn layouts(native: &Native) -> Vec<(String, Option<&'static str>)> {
    let mut out: std::collections::BTreeMap<String, Option<&'static str>> =
        std::collections::BTreeMap::new();
    for u in native.units.iter().chain(native.instances.iter()) {
        for v in &u.vecs {
            let why = match v.elem {
                ir::Ty::Record(r) => match u.records.iter().find(|l| l.id == r) {
                    Some(l) if l.fields.is_empty() => Some("its record has no fields"),
                    Some(l) if l.fields.iter().all(|f| matches!(f, ir::Ty::Int | ir::Ty::Bool)) => None,
                    Some(_) => Some("a field is not an `Int` or a `Bool`: the element owns storage or holds a value of its own layout"),
                    None => Some("its record's layout is not in this unit"),
                },
                _ => Some("its element is not a record"),
            };
            out.entry(v.source.clone()).or_insert(why);
        }
    }
    out.into_iter().collect()
}
