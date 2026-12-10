# Beginner desk study

**Status: first draft, 2026-11-29. A desk study: no beginner was recruited, surveyed or contacted, and
nothing here says Nazm was tested on beginners.** Method, rubric and threats to validity are in
`openspec/changes/beginner-desk-study/design.md`; this file is the study and its evidence. It is the
first slice of 0.12.0 item 3.3 (the holder's decision, 2026-11-28).

What it can support: which beginner mistakes and hard ideas the published research and public
learner posts report, how six languages compare on them, and, by one reader's judgement against a
written rubric, whether Nazm's diagnostics for 31 small programs give a beginner something to act on.
What it cannot support: any claim that a Nazm beginner succeeds or fails at anything.

## 1. Summary

1. **The one large dataset is Java, not Nazm.** Blackbox (Altadmri and Brown 2015; Brown and Altadmri
   2017) counts 18 novice Java mistakes. The commonest are mismatched brackets or quotes, wrong
   argument types in a call, and a missing return. Educators did not agree with each other or with
   the data about which mistakes are commonest. Mapping Java mistakes to Nazm is by analogy only.
2. **Syntax matters less than one expects, and the usual C-style choices are not special.** Stefik and
   Siebert (2013): in two small experiments with people who had never programmed, Java and Perl did
   not beat a language with randomly chosen keywords; Python, Ruby and Quorum did. `==` and
   `for`-loop syntax were hard; semicolons and type annotations cost "minor deficits".
3. **Error messages are the best-studied lever and the evidence is mixed.** Enhanced messages helped
   in Becker's studies and did not in Denny et al.'s and Pettit and Homer's (the last two cited
   second-hand here). Marceau et al. found vocabulary and highlighting both misled students.
4. **Of 31 programs, Nazm gave an actionable diagnostic for 15, a partly actionable one for 9, a
   not actionable one for 4, and no diagnostic for 3** (one of the three is a case where no
   diagnostic is needed: `==` on strings does what a beginner expects). The four failures are all
   `N0100` parse errors on the 4th-ranked Blackbox mistake and its relatives (`=` for `==`, `=>` for
   `>=`, a C-style `for`, a keyword used as a name).
5. **Fifteen proposed follow-ups** (section 8), each its own change and review. None is made here.
   One is a documentation defect found on the way: the guide says Nazm has no `_` match arm, and the
   checker accepts it with a warning (`N0632`).

## 2. Sources

Marked **read** when the full text (or the page named) was opened and checked in this study;
**abstract** when only an abstract or record was seen; **cited from X** when the work was not opened.
Access was by web fetch on 2026-11-29. Nothing was opened through a paywall.

### Published research

| # | Work | Status |
| --- | --- | --- |
| S1 | Andreas Stefik and Susanna Siebert. "An Empirical Investigation into Programming Language Syntax." *ACM Transactions on Computing Education* 13(4), Article 19, November 2013. doi:10.1145/2534973 | **read** (full text; the ACM version) |
| S2 | Amjad Altadmri and Neil C. C. Brown. "37 Million Compilations: Investigating Novice Programming Mistakes in Large-Scale Student Data." *SIGCSE '15*, pp. 522-527. doi:10.1145/2676723.2677258 | **read** (publisher PDF from kar.kent.ac.uk/46742) |
| S3 | Neil C. C. Brown and Amjad Altadmri. "Novice Java Programming Mistakes: Large-Scale Data vs. Educator Beliefs." *ACM Transactions on Computing Education* 17(2), Article 7, 2017. doi:10.1145/2994154 | **read** (author's accepted manuscript from kar.kent.ac.uk/57219; the text says "ACM Journal Name, Vol. 2, No. 3, Article 1, May 2016" in its running header, so page and table numbers differ from the published version) |
| S4 | Guillaume Marceau, Kathi Fisler and Shriram Krishnamurthi. "Mind Your Language: On Novices' Interactions with Error Messages." *Onward! 2011*, pp. 3-18 | **read** (cs.brown.edu/~sk/Publications/Papers/Published/mfk-mind-lang-novice-inter-error-msg/paper.pdf) |
| S5 | Brett A. Becker, Paul Denny, Raymond Pettit and nine others. "Compiler Error Messages Considered Unhelpful: The Landscape of Text-Based Programming Error Message Research." *ITiCSE 2019 Working Group Reports*. doi:10.1145/3344429.3372508 | **abstract** (iticse19-wg10.github.io); the ten guideline headings are **cited from** Greg Wilson's review at neverworkintheory.org/2021/09/02/compiler-error-messages-considered-unhelpful.html. The full report was not opened (the ACM page refused the fetch) |
| S6 | Brett A. Becker. "An Effective Approach to Enhancing Compiler Error Messages." *SIGCSE '16*, pp. 126-131 | **abstract** (search record; the results are **cited from** the repository record and the journal follow-up it mentions); not opened |
| S7 | Paul Denny, Andrew Luxton-Reilly and Dave Carpenter. "Enhancing Syntax Error Messages Appears Ineffectual." *ITiCSE '14*, pp. 273-278. doi:10.1145/2591708.2591748 | **abstract** only; its finding is **cited from** the search summary, and S1 cites Denny et al. 2011 and 2012 on syntax errors (below) |
| S8 | Pettit and Homer, SIGCSE 2017, on enhanced compiler messages | **cited from** a search summary of S6; the title and venue were not checked, so it is cited here only as "a 2017 study reported no measurable benefit" |
| S9 | Shuofei Zhu, Ziyi Zhang, Boqin Qin, Aiping Xiong and Linhai Song. "Learning and Programming Challenges of Rust: A Mixed-Methods Study." *ICSE 2022*, pp. 1269-1281. doi:10.1145/3510003.3510164 | **read** (par.nsf.gov/servlets/purl/10321050; abstract, findings table and sections 1-2; not every section) |
| S10 | Yizhou Qian and James Lehman. "Students' Misconceptions and Other Difficulties in Introductory Programming: A Literature Review." *ACM Transactions on Computing Education*, 2017 (listed as vol. 18 issue 1 by some indexes). doi:10.1145/3077618 | **abstract** (index pages); not opened |
| S11 | Juha Sorva. "Notional Machines and Introductory Programming Education." *ACM Transactions on Computing Education* 13(2), Article 8, 2013. doi:10.1145/2483710.2483713 | **abstract** (Crossref record as relayed by a search); not opened |
| S12 | Lewandowski et al., "Commonsense Understanding of Concurrency: Computing Students and Concert Tickets," *Communications of the ACM*, July 2010 | **cited from** a search result's title and URL (cacm.acm.org); not opened, and the author list is not verified here |
| S13 | Strömbäck et al., a 2019 study of concurrency bugs in final exams | **cited from** a search summary only; the title, venue and numbers were not checked |

### Language documentation and public pages (all **read** unless stated)

| # | Page | Used for |
| --- | --- | --- |
| D1 | Python 3.10 "What's New", section "Better error messages" (docs.python.org/3/whatsnew/3.10.html) | message texts for unclosed brackets, a missing colon, `=` for `==`, indentation, `NameError` suggestions |
| D2 | The Rust Programming Language, ch. 1.1 and ch. 4.1 (doc.rust-lang.org/book) | installing Rust; the book's own description of ownership and its first move error |
| D3 | Go tutorial "Get started with Go" (go.dev/doc/tutorial/getting-started) | install to first program |
| D4 | Node.js documentation, "Modules: TypeScript" (nodejs.org/api/typescript.html) | running `.ts` files natively |
| D5 | MDN, "TypeError: "x" is (not) "y"" (developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Errors/Unexpected_type) | JavaScript's message for an unexpected `undefined` |
| D6 | Princeton, "Your First Java Program: Hello World" (introcs.cs.princeton.edu/java/11hello) | the Java first-program ceremony and the `NoSuchMethodError` |
| D7 | OpenJDK, JEP 512, "Compact Source Files and Instance Main Methods" | **abstract** only: the page refused the fetch; its status (delivered in Java 25) is **cited from** search results including docs.oracle.com/en/java/javase/25 |
| D8 | The Rust blog, "The many journeys of learning Rust" (blog.rust-lang.org/2026/06/25/vision-doc-journeys-to-learning-rust) | what Rust learners and experienced developers say; it states no interview or survey counts |
| D9 | Nazm: `docs/user/getting-started.md`, `docs/user/guide.md`, `docs/user/diagnostics.md` | install, first program, the language as taught |

### Public learner posts

Cited by link; at most a phrase is quoted; no author, handle or username is recorded or needed.
They are anecdotes, not a sample (design.md, *Threats*).

| # | Link | What it shows |
| --- | --- | --- |
| P1 | discuss.python.org/t/python-not-found-by-command-prompt/45612 | after installing Python on Windows 11, "Python was not found"; replies: add the folder not the executable to `PATH`, use the `py` launcher, reinstall with the PATH option, turn off Windows app execution aliases |
| P2 | python.org/pipermail/python-list/2019-August/892800.html | a mailing-list thread with the title "'python' is not recognized as an internal or external command" (title seen in search results; the thread was **not opened**) |
| P3 | groups.google.com/g/golang-nuts/c/vjH68SgdhZo (December 2011) | a learner finds Go's "declared and not used" error discouraging and asks what would make it easier for beginners; replies defend the rule and suggest the blank identifier |
| P4 | users.rust-lang.org/t/is-rust-lang-hard-for-a-beginner/93395 | listed in search results; **not opened** |
| P5 | Public Rust learner accounts listed by a search (the Rust users forum and blogs) | **not opened**; only D8 is used for Rust learners' accounts |

A search for a canonical Stack Overflow question on each of five mistakes returned mirrors and
tutorials, not the questions themselves; no Stack Overflow page is cited.

## 3. The comparison, per aspect

Each aspect gives what the evidence says, then a table of the six languages. A cell says only what a
source above supports; a dash means no source was found, never "no problem".

### 3.1 Syntax

**Evidence.** S1 (read). Study 3 had 18 and Study 4 had 72 university students from non-programming
classes who said they had never programmed, tasked with writing small programs from example sheets
in Ruby, Java, Perl, Python, Quorum and "Randomo" (random keywords). Java and Perl accuracy was not
significantly higher than Randomo; Python, Ruby and Quorum were. Among the specifics the paper
reports: `==` was used correctly by 1 of 48 participants in Perl, Java, Python and Ruby, against 67% for
Quorum's single `=`; `for` was used correctly "approximately 18%" of the time in Ruby, against 58%
for Quorum's `repeat 10 times` in Study 4 (85% in Study 3); the paper's summary says type annotations and semicolons "appear to
cause minor deficits". Its limits are its own: small samples, one site, tiny programs, "preliminary"
Token Accuracy Maps. S1 also cites Denny et al. as showing that semicolon errors are "relatively
trivial" (second-hand). S3 ranks "mismatched brackets and quotation marks" first among syntax
mistakes in real code.

| | syntax a beginner meets first | evidence |
| --- | --- | --- |
| Python | no braces, no semicolons, no declared types, indentation | S1: above placebo; D1: indentation messages now name the block |
| JavaScript / TypeScript | braces, optional semicolons, `==` versus `===` | none found in S1 (not tested); TypeScript adds type annotations (S1: minor deficit, for annotations in general) |
| Java | braces, semicolons, declared types, `==` | S1: not above placebo; S2/S3: mistakes A, C, D, E, F |
| Go | braces, no semicolons written, declared types by `:=` or `var` | not in S1; P3 for one rule |
| Rust | braces, semicolons, types, `&`, `'a`, `mut` | not in S1; S9 for rules, not syntax |
| Nazm | braces, a required `;`, `==`, types written on every function, `let mut`, `for i in 0..n`, `Enum.Variant(field: x)` | by S1's own features it sits with Java and Rust, not Python; untested |

### 3.2 Error messages

**Evidence.**
- S5 (abstract; headings cited from a review): messages "could be more effective, particularly for
  novices"; the ten design guidelines (increase readability, reduce cognitive load, provide context,
  use a positive tone, show examples of similar errors, show solutions or hints, allow dynamic
  interaction, provide scaffolding, use logical argumentation, report errors at the right time) are
  each classed by the report as historical, anecdotal or empirical evidence, and the full report
  says which. This study did not read which.
- S6 (cited from record): enhanced messages lowered errors and repeated errors in CS1 Java; the
  journal follow-up reports about 200 students and almost 50,000 errors. S7 and S8 (cited
  second-hand): enhancement "appears ineffectual" and "no measurable benefit". The disagreement is
  real and unresolved here.
- S4 (read): in DrRacket, students misread the vocabulary ("identifier" for "variable") and the
  highlight (the paper lists five different meanings of one highlight; "edit here" fits at most two).
  Its principles: messages should not propose solutions (students treat the tool as an oracle, and a
  fix that fits most cases misleads in the others) and should not prompt incorrect edits. The
  students interviewed asked for proposed corrections. This is a direct tension with guideline
  "show solutions or hints" and with what Nazm's `help` and `fix` lines do.
- S3 (read): a missing semicolon after `if` and `==` on strings are never compile errors in Java, and
  the authors argue they should be; such mistakes had inflated times to fix (a median capped at 1000
  seconds for B and D, 387 s for E).
- S9 (read): in a survey of 101 Rust programmers, 10.0% "always" understood compiler errors for
  lifetime-rule violations against 39.6% for ownership-rule violations. D8: Rust diagnostics "were
  often praised as a primary teacher". Those are practising programmers, not beginners.

| | what its messages are known for | evidence |
| --- | --- | --- |
| Python | since 3.10, names the unclosed bracket (`'{' was never closed`), `expected ':'`, `Maybe you meant '==' instead of '='?`, `Did you mean:` for names | D1 |
| JavaScript / TypeScript | the same fault has different wording per engine (`Cannot read properties of undefined (reading 'x')` in V8-based engines, `"x" is undefined` in Firefox) | D5 |
| Java | `NoSuchMethodError: main` when `main` lacks `String[] args`; `javac` messages were not analysed in S2/S3 beyond detecting mistakes | D6, S2 |
| Go | "declared and not used" is a hard error by design | P3 |
| Rust | long multi-label diagnostics with a `help:` and a `rustc --explain` code; praised as a teacher; lifetime errors least understood | D2, D8, S9 |
| Nazm | stable code, one primary span, `help`, `fix` or `suggestion` with a "right when" condition on some; `N0100` for most parse errors | D9, section 6 |

### 3.3 Installing and the first program

**Evidence.** Mostly documentation, plus anecdotes; no controlled study of installation was found.
Anecdotes P1 and P3 show the two typical stumbling places: the environment after installing (PATH,
aliases) and rules enforced on a first program.

| | to a first run | what a beginner must know or fix | evidence |
| --- | --- | --- | --- |
| Python | install, `python file.py` | on Windows, `PATH`, the `py` launcher, app execution aliases | P1, P2 |
| JavaScript / TypeScript | install Node, `node file.js`; `.ts` files run directly by type stripping, enabled by default from Node 22.18 and 23.6, with no type checking | `enum`, `namespace`, decorators and parameter properties are unsupported in stripping; imports need extensions | D4 |
| Java | install a JDK, `javac HelloWorld.java`, `java HelloWorld`; `public class`, `public static void main(String[] args)` explained later or memorised in intro texts | Java 25 delivers compact source files and instance `main` (JEP 512) so a top-level `void main()` is enough | D6, D7 |
| Go | install, `go mod init example/hello`, a file with `package main` and an `import`, `go run .` | modules before the first line of code | D3 |
| Rust | `rustup` (a shell script on Linux and macOS), a linker (`xcode-select --install`, `build-essential`), Visual Studio build tools on Windows, then `cargo` | a linker is a C toolchain the beginner may not have | D2 |
| Nazm | `brew install nazm-lang/tap/nazm` or a release archive (README.md); `docs/user/getting-started.md` instead starts with `git clone` and `cargo build --release -p nazm-cli` (the Rust toolchain plus `clang`); then `fn main() { println("Hello, Nazm!") }` and `nazm run hello.nz` | printing needs no capability; files and the network do (`N0369`); Windows needs llvm-mingw | D9 |

Nazm's first program is one statement inside `fn main`: no import, no class, no `main` parameters.
That is the shape of Rust's and shorter than Java's before Java 25 and Go's. Its install, by the page
written for beginners, is the longest of the six, because `getting-started.md` leads with a source
build although `brew` and release archives exist (README.md).

### 3.4 The commonest mistakes

**Evidence.** S2 and S3 (read) are the only large-scale source: Java in BlueJ, 18 predefined mistakes
chosen from educators' lists (so mistakes outside the 18 are invisible), detected by a custom parser
and compiler messages (so detection can err). S3's Table I (two years, over 900 thousand users,
almost 100 million compilation events; frequencies as printed there): C brackets and quotes
1,861,627; I wrong argument types 1,034,788; O missing return 817,140; A `=` for `==` 405,748;
N discarded result 274,963; B `==` on strings 274,387; M non-static as static 202,017; R interface
not implemented 186,643; P types in a call 117,295; E semicolon after `if` or loop 108,717; K
semicolon after a method header 86,606; D `&` for `&&` 61,965; J no parentheses on a call 43,165;
Q wrong return type 32,435; L `=<` 9,381; F wrong `for` separators 6,424; H keyword as a name 2,568;
G braces for a condition 284. Median time to fix: C 17 s, I 59 s, O 38 s, A 113 s, E 387 s;
N, B and D were capped at 1000 s. By total time to fix the order is C, I, B, N, A, O. Students learn
to avoid C; the others show little learning over three to six months. Educators' rankings agreed
weakly with each other (W = 0.408) and moderately with the data, whatever their experience.

| | the mistake that the literature and the posts name most | evidence |
| --- | --- | --- |
| Python | indentation, a missing colon, an unclosed bracket (what 3.10 chose to improve) | D1; P1 for install |
| JavaScript / TypeScript | using `undefined` or `null` as an object | D5 (a message page, not a study) |
| Java | S3's list; strings with `==` is the best known | S2, S3 |
| Go | an unused variable or import, which the compiler refuses | P3 |
| Rust | moves and borrows, lifetimes | S9, D2, D8 |
| Nazm | untested; section 6 | |

### 3.5 The hard ideas

The idea is named where a source names it; for the rest the table says "no study found".

| idea | what a source says | languages |
| --- | --- | --- |
| types | S1: annotations cause "minor deficits" for beginners and the benefit of static types may arrive only with experience. S3: wrong argument types (I) and wrong return types (Q) are the 2nd and 14th commonest mistakes; I is repeated by the same users, which the authors read as difficulty with types | Python and JavaScript hide it until run time; Java, Go, Rust and Nazm show it at once. Nazm requires types on every function |
| mutation | S10 reports difficulties in "syntactic, conceptual, and strategic knowledge" in general (abstract only); no study of mutability keywords for beginners was found | Python and JavaScript mutate freely; Rust and Nazm make `mut` explicit; Nazm also never allows assigning to a parameter |
| absence (null, none) | D5 only describes the error; no study of beginners and `null` was found | JavaScript `undefined` and `null`; Java `null`; Go zero values and `nil`; Rust and Nazm `Option` |
| concurrency | S12 and S13 (cited second-hand): students find it hard to reason about, and name a race more easily than they remove it | Go goroutines, Rust threads and `Send`, Java threads; Nazm scoped tasks, no shared sequences |
| ownership and aliasing | S9 (read): Rust's rules are hard in practice, lifetimes more than ownership; D2 says ownership "is a new concept for many programmers"; S11 (abstract): notional machines are central to learning | Rust has ownership; Nazm has handles (shared) and values (copied), documented in the guide, with no borrow checker |

## 4. Where the evidence is thin

- No published beginner study of **Nazm-like** features: capabilities, effects, closed enums without a
  wildcard, structured tasks.
- No study of beginners and `null`, or of mutability keywords, was found.
- Blackbox is Java in one beginners' IDE; its 18 mistakes were chosen by educators.
- The error-message literature disagrees on whether enhancing messages helps (S6 against S7 and S8),
  and only S4 was read in full here.
- The learner posts are a convenience sample of people who posted.

## 5. Method of the Nazm check

31 programs were written, one mistake each (`docs/internal/research/beginner-mistakes/`). Each starts
with a comment naming the mistake and its source. Each was run with `nazm check`, and where it
compiled, `nazm run`. Binary: the cached `nazm 0.10.0` (built 15 October) as the brief required;
`nazm check` was repeated with a 0.11.0 build (`~/nazm-rel2-aarch64/stage3/nazm`, the compiler
written in Nazm) and the text was **identical for all 31**. `nazm run` was not repeated with 0.11.0
(that build needs `NAZM_PIPELINE` for `run`). The diagnostics below are exact output.
Verdicts use the rubric of design.md, section 3:

- **L** locates: the span is on or next to the cause.
- **N** names: says in plain words what is wrong.
- **D** directs: says or makes obvious what to do next.
- **M** does not mislead: nothing would send a beginner to a wrong edit.
- **Actionable** = L, N, D, M all hold. **Partly** = M holds and at least two of L, N, D. **Not
  actionable** = M fails or fewer than two of L, N, D hold. **No diagnostic** = nothing is said.

Fourteen of Blackbox's eighteen mistakes are covered; M has no Nazm counterpart, R is only approximated
(27), and G and K were not written.

One rater (the author of this study) judged all 31, knowing the compiler; that is the main threat to
the verdicts (design.md, *Threats*).

## 6. Results

### 6.1 Verdicts

Blackbox letters and rank are from S3's Table I. A "·" means the mistake is not one of the 18.

| # | mistake | Blackbox (rank) | code | L | N | D | M | verdict |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | `=` for `==` in an `if` | A (4) | N0100 | y | n | n | n | **not actionable** |
| 02 | closing brace missing | C (1) | N0100 | n | y | y | y | partly |
| 03 | string not closed | C (1) | N0002 then N0100 | y | y | y | y | actionable (the second error is noise) |
| 04 | `&` for `&&` | D (12) | N0304 | y | y | n | y | partly |
| 05 | `;` after the `if` condition | E (10) | N0100 | y | y | y | y | actionable |
| 06 | C-style `for (...; ...; i++)` | F (16) | N0100 twice | y | n | n | n | **not actionable** |
| 07 | keyword `match` as a name | H (17) | N0100 twice | y | n | n | n | **not actionable** |
| 08 | `five` for `five()` | J (13) | N0304 | y | y | n | y | partly |
| 09 | `=>` for `>=` | L (15) | N0100 | y | n | n | n | **not actionable** |
| 10 | types in a call, `add(Int 1, Int 2)` | P (9) | N0100 | y | y | n | y | partly |
| 11 | argument of the wrong type | I (2) | N0300 | y | y | y | y | actionable |
| 12 | `let n: Int = name()` returns `Str` | Q (14) | N0300 | y | y | y | y | actionable |
| 13 | `==` on two strings | B (6) | none | | | | | no trap: compares contents, exit status 1 |
| 14 | result of `str_len(s);` thrown away | N (5) | none | | | | | **no diagnostic** |
| 15 | missing return (stray `;`) | O (3) | N0300 | y | y | y | y | actionable |
| 16 | assign to a non-`mut` binding | · | N0310 | y | y | y | y | actionable |
| 17 | assign to a parameter | · | N0310 | y | y | y | y | actionable |
| 18 | misspelled name | · | N0200 | y | y | n | y | partly |
| 19 | `Option[Int] + 1` | · | N0304 | y | y | n | y | partly |
| 20 | `match` misses a variant | · | N0343 | y | y | y | y | actionable |
| 21 | two names, one sequence | · | none | | | | | **no diagnostic** (by design; exit status 2, not 1) |
| 22 | index past the end | · | N0405 at run time | y | y | n | y | partly |
| 23 | division by zero | · | N0401 at run time | y | y | y | y | actionable |
| 24 | `write_file` without `IoCap` | · | N0369 | y | y | y | y | actionable |
| 25 | Python's `def` | · | N0100 | y | y | y | y | actionable |
| 26 | `"n = " + n` | · | N0304 | y | y | n | y | partly |
| 27 | record built with a field missing | R family | N0334 | y | y | y | y | actionable |
| 28 | `spawn` outside a `scope` | · | N0320 | y | y | y | y | actionable |
| 29 | a sequence passed to a task | · | N0321 | y | n | y | y | partly (jargon) |
| 30 | no `main` | · | N0204 | y | y | y | y | actionable |
| 31 | `let a = 1 let b = 2;` | · | N0100 | y | y | y | y | actionable |

Totals: 15 actionable (03, 05, 11, 12, 15, 16, 17, 20, 23, 24, 25, 27, 28, 30, 31), 9 partly
(02, 04, 08, 10, 18, 19, 22, 26, 29), 4 not actionable (01, 06, 07, 09), 3 with no diagnostic
(13, 14, 21; 13 needs none).

### 6.2 Reading the verdicts

- **The four failures share one cause.** Every one is an `N0100` "expected X, found Y" at the point the
  parser lost the thread, with no word about what the beginner meant. They include Blackbox's 4th
  commonest mistake (A, 405,748 occurrences, median 113 s to fix, the longest of any syntax mistake
  that is a compile error in S3's Table I). Python 3.10 added a "Maybe you meant '==' instead of '='?" message for the related case of
  assigning to an attribute (D1); Nazm has nothing of the kind.
- **Type-flavoured and name-flavoured errors are good at locating and naming and weak at directing.**
  Seven of the nine partly cases fail only D: the message states the types or the name and stops
  (04, 08, 10, 18, 19, 22 and 26).
- **The mutation, record, enum, capability, scope and missing-return diagnostics are the strongest**:
  they carry a `help` that says what to do, and 16 adds a machine-applicable `fix`. Recommend keeping
  their wording as the house style.
- **Cascades.** 03, 06 and 07 print a second `N0100` after the real one. A beginner reads the first
  and may be sent by the second to a wrong line; Blackbox's most frequent mistake (C) is where this
  appears.
- **02 reports end of file** (line 10, column 1, one line past the last line of the file) and never
  mentions which `{` is open; Python 3.10's `'{' was never closed` is the contrast (D1).
- **Marceau's principle (S4) pulls against several of these proposals** because they add suggestions.
  The proposals below that add a suggestion keep Nazm's convention of stating when the suggestion is
  right ("right when", seen in 03's `N0002`), which answers the objection that a fix that fits most
  cases misleads in the rest. Whether to add them is for the review to weigh.
- **13 is the good news**: `==` on `Str` compares contents (the program returned 1), so the Java trap
  (B, 274,387 occurrences, a compile-time silence in Java that S3's authors argue should be an error)
  does not exist.
- **14 and 21 are silent for stated reasons.** Discarding a call's result is how a statement works in a
  language with no unit type (`docs/user/spec.md`, *An expression may be a statement*); aliasing is
  documented, not accidental. They are listed because the Blackbox data says silence costs beginners:
  N is 5th by frequency and, with B and D, hits S3's 1000-second cap.
- **A defect in the documentation, found on the way.** `docs/user/guide.md` says "There is no `_ => …`
  arm — deliberately"; `docs/user/spec.md` says "no top-level wildcard" (line 889) and also has a
  section on wildcards (line 5180); the checker accepts `_ => 9` on an enum with warning `N0632`, and
  `N0343`'s own help says "a `_` covers the rest". A beginner who reads the guide and then reads
  `N0343` meets two answers.

## 7. Nazm against the other five, in one table

Only entries the evidence above supports.

| | install to first run | first program | message style | the risk the sources name |
| --- | --- | --- | --- | --- |
| Python | easy; Windows PATH trouble in posts | one statement | 3.10 added many "did you mean" texts | indentation, punctuation |
| JavaScript / TypeScript | install Node; `.ts` runs directly from Node 22.18 / 23.6, untyped | one statement | engine-specific wording | `undefined` |
| Java | JDK, two commands | a class and `main` (shortened in Java 25) | terse | S3's 18, `==` on strings |
| Go | install, `go mod init` | a package and an import | terse; hard unused errors | unused variables |
| Rust | `rustup`, a linker | `fn main` and one statement | long, with `help` | ownership, lifetimes |
| Nazm | `brew`, archive or source build; `clang` for `nazm build` and `run` | `fn main` and one statement | mixed: strong `help` on rules, bare `N0100` on syntax | not yet known |

## 8. Findings: gaps and proposed changes

Each row is a follow-up for its own change and review; **none is made here.** "Evidence" cites the
program and the source. Priority is by Blackbox rank and by the verdict (the four failures first).

| # | gap | proposed change | evidence | priority |
| --- | --- | --- | --- | --- |
| F1 | `=` where `==` was meant and `=>` for `>=` give a bare `N0100` | in the parser's "expected `{` to start a block" after an `if` or `while` condition: when the found token is `=`, add the help "`=` assigns; to compare, write `==`"; when it is `=>` or `=<`, "write `>=`" (resp. `<=`) | 01, 09 (not actionable); S3 rank 4; D1 has a related message in Python | high |
| F2 | a C-style `for` is answered with "expected a pattern, found `let`" | after `for (`, a diagnostic naming Nazm's forms, `for i in 0..6 { }` and `for x in items { }`, and for `i++` the help "write `i += 1`" | 06 (not actionable); S1 on loop syntax; S3 F | high |
| F3 | a keyword used as a name gives "expected a pattern" | a message "`match` is a keyword and cannot be a name; choose another" when the token is a reserved word in a binding position | 07; S3 H | medium (rare in S3: 2,568) |
| F4 | an unclosed `{` is reported at end of file | a secondary label at the opening `{` ("this `{` is never closed"), as `N0310` already labels a declaration | 02; S3 C (1st); D1 | high |
| F5 | cascading second `N0100` after a first parse error | stop reporting after a lexical error, or print follow-ons marked "may be a consequence" | 03, 06, 07; S4 on misleading highlights | medium |
| F6 | `&` or `|` on `Bool`; `+` on `Str` and `Int`; a function used as a value; `Option` used as its inner type: the message states the types and stops | one help line each: "use `&&`/`||` for and/or"; "build text with `f\"n = {n}\"` or `str_concat`"; "`five` is a function: call it, `five()`"; "this may be absent: take it apart with `match` or `.unwrap_or(0)`" | 04, 26, 08, 19; S4 on suggestions (weigh); S5 "show solutions or hints" | medium |
| F7 | an undefined name offers no near match | suggest the nearest defined name when one is within a small edit distance (`totl` for `total`) | 18; D1 does this | medium |
| F8 | a run-time index failure omits the index and length | "index 2, length 2" in `N0405`'s text | 22 | low |
| F9 | `add(Int 1, Int 2)` says "expected `)`" | when a type name stands where an argument is expected, "types are written in the declaration, not in the call" | 10; S3 P | low |
| F10 | a call to a pure function whose result is discarded is silent | a warning for a discarded result of a function that declares `! {}` or is a known-pure built-in, leaving effectful calls as statements | 14; S3 N (5th), B and D; spec: *An expression may be a statement* | medium |
| F11 | two names for one sequence silently share it | a guide section "two names, one sequence" using program 21, beside the type table; no diagnostic | 21; S9, D2 (the contrast with Rust); S11 | medium |
| F12 | `N0321`'s help is a paragraph of jargon | lead with one plain sentence ("a task cannot be given a sequence, because both would change it at once"), keep the rest as a second line | 29 | low |
| F13 | `N0300` wording: "`n` is written `Int`" and "a `Int`" | "`n` is declared `Int`"; "an `Int`" | 12, 15 | low |
| F14 | **documentation defect:** the guide denies a wildcard arm the checker accepts | reconcile `docs/user/guide.md`, `docs/user/spec.md` (lines 889 and 5180) and `N0343`'s help; a documentation change, no semantics | 20 and a probe (`_ => 9` gives `N0632`) | high (it contradicts itself in front of a beginner) |
| F15 | the beginners' page leads with a source build | lead `getting-started.md` with `brew install nazm-lang/tap/nazm` and the release archive (both in README.md) and keep the source build as an alternative; the first program stays | section 3.3; P1 and D2 for what installation trouble looks like | medium |

F1, F2, F3, F5, F12 and F13 are made (`openspec/changes/beginner-followups-wording`); F11, F14 and F15 are too.
F4, F6, F7 (for an undefined variable) and F9 are made too (2026-12-08). F8 is made (2026-12-09): a run-time index failure says "index 2, length 2". F10 stays open.

The positive controls to keep: `N0310`, `N0320`, `N0334`, `N0343`, `N0369` and the `N0002` "right
when" text.

## 9. What this study does not claim

- That any of this was tested on a beginner. It was not.
- That the rubric measures what a beginner can do. It is one reader's judgement against four
  questions; a study with beginners could overturn any verdict.
- That the counts of mistakes carry over from Java. They are the nearest large data there is.
- That the second-hand citations (S5 headings, S6, S7, S8, S12, S13) are accurate beyond what the
  secondary source said; each is marked.

## 10. The programs and what Nazm printed

The programs are in `docs/internal/research/beginner-mistakes/`. Output is exact, from the
directory the file is in, with `nazm 0.10.0` (the 0.11.0 build gave the same `check` text).
Programs 01, 03, 06, 07, 09, 12, 15 and 29 were run again after F1, F2, F3, F5, F12 and F13 were made
(`openspec/changes/beginner-followups-wording`): their blocks below show the new text, from the branch's
build; every other block is the 0.10.0 output.

#### 01. = where == was meant, inside an if condition.

`01-assign-for-compare.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `{` to start a block, found `=`
  --> 01-assign-for-compare.nz:6:10
  |
6 |     if a = b {
  |          ^ expected `{`
  = help: `=` assigns; to compare two values, write `==`
nazm: 1 error
```

#### 02. a closing brace is missing at the end of the file.

`02-unbalanced-brace.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `}` to close the block, found end of file
  --> 02-unbalanced-brace.nz:10:1
   |
10 | 
   | ^ expected `}`
nazm: 1 error
```

#### 03. a string literal is not closed.

`03-unterminated-string.nz`; `nazm check` exit 1:

```text
error[N0002]: this string has no closing quote
  --> 03-unterminated-string.nz:4:13
  |
4 |     println("Hello, Nazm!)
  |             ^^^^^^^^^^^^^^ this string has no closing quote
  = suggestion: close the string -> `"`
    right when: the string was meant to end at the end of this line, rather than a quote being missing from somewhere earlier
nazm: 1 error
```

#### 04. & where && was meant (a short-circuit operator confused with a bitwise one).

`04-bitwise-for-logical.nz`; `nazm check` exit 1:

```text
error[N0304]: `&` does not apply to `Bool`
  --> 04-bitwise-for-logical.nz:6:17
  |
6 |     if (a == 0) & (b == 0) {
  |                 ^ `&` does not apply to `Bool`
  = at 6:9: this is `Bool`
  = at 6:20: this is `Bool`
nazm: 1 error
```

#### 05. a semicolon right after the if condition.

`05-semicolon-after-if.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `{` to start a block, found `;`
  --> 05-semicolon-after-if.nz:6:14
  |
6 |     if a == 3; {
  |              ^ expected `{`
nazm: 1 error
```

#### 06. a C-style for loop with a counter, a test and i++.

`06-c-style-for.nz`; `nazm check` exit 1:

```text
error[N0100]: a `for` loop is written `for NAME in …`, not with a counter, a test and a step
  --> 06-c-style-for.nz:5:10
  |
5 |     for (let mut i = 0; i < 6; i++) {
  |          ^^^ not a Nazm `for` loop
  = help: count with `for i in 0..6 { … }` or visit a sequence with `for x in items { … }`; to step by hand, use `while` and write `i += 1` (there is no `i++`)
nazm: 1 error
```

#### 07. a keyword used as a variable name.

`07-keyword-as-name.nz`; `nazm check` exit 1:

```text
error[N0100]: expected a pattern, found `match`
  --> 07-keyword-as-name.nz:4:9
  |
4 |     let match = 4;
  |         ^^^^^ expected a pattern, found `match`
  = help: `match` is a keyword and cannot be a name; choose another name
nazm: 1 error
```

#### 08. naming a function without calling it.

`08-call-without-parens.nz`; `nazm check` exit 1:

```text
error[N0304]: `+` cannot combine `fn() -> Int` with `Int`
  --> 08-call-without-parens.nz:9:7
  |
9 |     x + 1
  |       ^ `+` cannot combine `fn() -> Int` with `Int`
  = at 9:5: this is `fn() -> Int`
  = at 9:9: this is `Int`
nazm: 1 error
```

#### 09. => where >= was meant.

`09-wrong-comparison-operator.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `{` to start a block, found `=>`
  --> 09-wrong-comparison-operator.nz:5:10
  |
5 |     if a => 3 {
  |          ^^ expected `{`
  = help: there is no `=>` comparison; write `>=` for greater than or equal
nazm: 1 error
```

#### 10. the parameter types written again in the call.

`10-type-in-call.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `)` to close the argument list, found integer `1`
  --> 10-type-in-call.nz:8:13
  |
8 |     add(Int 1, Int 2)
  |             ^ expected `)`
nazm: 1 error
```

#### 11. an argument of the wrong type.

`11-wrong-argument-type.nz`; `nazm check` exit 1:

```text
error[N0300]: argument 2 of `add` is `Int`, but this is `Str`
  --> 11-wrong-argument-type.nz:8:12
  |
8 |     add(1, "two")
  |            ^^^^^ argument 2 of `add` is `Int`, but this is `Str`
nazm: 1 error
```

#### 12. a value of one type returned or bound where another is declared.

`12-wrong-return-type.nz`; `nazm check` exit 1:

```text
error[N0300]: `n` is declared `Int`, but this is `Str`
  --> 12-wrong-return-type.nz:8:18
  |
8 |     let n: Int = name();
  |                  ^^^^^^ `n` is declared `Int`, but this is `Str`
nazm: 1 error
```

#### 13. comparing two strings with ==, the Java == versus equals trap.

`13-string-equality.nz`; `nazm check` exit 0:

```text
ok
```

`nazm run` exit status 1, no output.

#### 14. calling a function for its result and then throwing the result away.

`14-discarded-result.nz`; `nazm check` exit 0:

```text
ok
```

`nazm run` exit status 0, no output.

#### 15. control reaches the end of a function without a value, because of a stray semicolon.

`15-missing-return.nz`; `nazm check` exit 1:

```text
error[N0300]: `double` must produce an `Int`, but this body does not
  --> 15-missing-return.nz:3:26
  |
3 | fn double(x: Int) -> Int {
  |                          ^ `double` must produce an `Int`, but this body does not
  = at 3:22: declared `Int` here
  = help: a function's value is its final expression — one with no `;` after it — or it returns on every path
nazm: 1 error
```

#### 16. changing a binding that was not declared mutable.

`16-assign-to-immutable.nz`; `nazm check` exit 1:

```text
error[N0310]: `count` is not mutable
  --> 16-assign-to-immutable.nz:5:5
  |
5 |     count = count + 1;
  |     ^^^^^ `count` is not mutable
  = at 4:9: declared here
  = help: bindings are immutable unless written `let mut`
  = fix: make the binding mutable -> `mut count`
nazm: 1 error
```

#### 17. changing a parameter inside a function, as in Python or JavaScript.

`17-assign-to-parameter.nz`; `nazm check` exit 1:

```text
error[N0310]: `n` is not mutable
  --> 17-assign-to-parameter.nz:4:5
  |
4 |     n = n + 1;
  |     ^ `n` is not mutable
  = help: this is a parameter, and parameters are never mutable. Bind a local from it instead: `let mut n = n;`
nazm: 1 error
```

#### 18. a misspelled variable name.

`18-misspelled-name.nz`; `nazm check` exit 1:

```text
error[N0200]: `totl` is not defined
  --> 18-misspelled-name.nz:5:5
  |
5 |     totl + 1
  |     ^^^^ `totl` is not defined
nazm: 1 error
```

#### 19. using a value that may be absent as if it were always present.

`19-option-as-value.nz`; `nazm check` exit 1:

```text
error[N0304]: `+` cannot combine `Option[Int]` with `Int`
  --> 19-option-as-value.nz:17:17
   |
17 |     find(xs, 7) + 1
   |                 ^ `+` cannot combine `Option[Int]` with `Int`
   = at 17:5: this is `Option[Int]`
   = at 17:19: this is `Int`
nazm: 1 error
```

#### 20. a match that does not cover every variant.

`20-missing-match-arm.nz`; `nazm check` exit 1:

```text
error[N0343]: this `match` does not cover `Amber`
  --> 20-missing-match-arm.nz:10:5
   |
10 |     match l {
   |     ^^^^^^^^^ this `match` does not cover `Amber`
   = at 3:6: declared here
   = help: an enum is closed, so every variant of `Light` gets an arm — or a `_` covers the rest, which gives up being told when a variant is added
nazm: 1 error
```

#### 21. believing a copy is independent when two names share one sequence.

`21-use-after-move-alias.nz`; `nazm check` exit 0:

```text
ok
```

`nazm run` exit status 2, no output.

#### 22. reading past the end of a sequence.

`22-index-out-of-bounds.nz`; `nazm check` exit 0:

```text
ok
```

`nazm run` exit status 2, output:

```text
nazm: error[N0405]: this index is outside the sequence at 22-index-out-of-bounds.nz:7:5
```

#### 23. dividing by a value that turns out to be zero.

`23-division-by-zero.nz`; `nazm check` exit 0:

```text
ok
```

`nazm run` exit status 2, output:

```text
nazm: error[N0401]: division by zero at 23-division-by-zero.nz:5:8
```

#### 24. writing a file from main when main holds no IoCap.

`24-write-without-authority.nz`; `nazm check` exit 1:

```text
error[N0369]: the built-in `write_file` requires `IoCap` authority, and `main` holds no `IoCap` here
  --> 24-write-without-authority.nz:5:5
  |
5 |     write_file("out.txt", "hello\n");
  |     ^^^^^^^^^^ `write_file` is authorised by an `IoCap`
  = help: authority is a value: give `main` an `IoCap` parameter and have each caller pass one. The only source of one is `main`'s parameters
nazm: 1 error
```

#### 25. Python-style code: def, a colon, no braces.

`25-python-habits.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `fn` to start a function, found `def`
  --> 25-python-habits.nz:3:1
  |
3 | def double(x):
  | ^^^ expected `fn`
nazm: 1 error
```

#### 26. joining a string and a number with +.

`26-string-plus.nz`; `nazm check` exit 1:

```text
error[N0304]: `+` cannot combine `Str` with `Int`
  --> 26-string-plus.nz:5:20
  |
5 |     println("n = " + n)
  |                    ^ `+` cannot combine `Str` with `Int`
  = at 5:13: this is `Str`
  = at 5:22: this is `Int`
nazm: 1 error
```

#### 27. building a record and forgetting a field.

`27-missing-field.nz`; `nazm check` exit 1:

```text
error[N0334]: this `Point` does not give a value for `y`
  --> 27-missing-field.nz:9:13
  |
9 |     let p = Point(x: 1);
  |             ^^^^^^^^^^^ this `Point` does not give a value for `y`
  = at 3:8: declared here
  = help: every field is given a value when a record is built. There are no default values and no partial records
nazm: 1 error
```

#### 28. starting a task outside a scope.

`28-spawn-outside-scope.nz`; `nazm check` exit 1:

```text
error[N0320]: `spawn` is only valid inside a `scope`
  --> 28-spawn-outside-scope.nz:8:5
  |
8 |     spawn work(1);
  |     ^^^^^^^^^^^^^^ `spawn` is only valid inside a `scope`
  = help: a task outside a scope would be detached work, and nothing would join it; wrap it in `scope { … }`
nazm: 1 error
```

#### 29. giving a task a sequence that is shared storage.

`29-sequence-to-task.nz`; `nazm check` exit 1:

```text
error[N0321]: a `Ints` may not be passed to a task
  --> 29-sequence-to-task.nz:10:20
   |
10 |         spawn fill(xs);
   |                    ^^ a `Ints` may not be passed to a task
   = help: a task cannot be given this, because the task and the code that started it could both change it at the same time. `Ints`, `Strs` and every `Vec[T]` are handles to shared mutable storage with no synchronisation, and a record or enum containing one at any depth inherits that — as does a type parameter, about which nothing is known. For an enum it is every variant that counts, not the one the value currently holds: what a task is given is a value of a type, and the guarantee is about the type. Pass `Int`, `Bool` or `Str` values, a `Chan`, or a record or enum whose every field may cross
nazm: 1 error
```

#### 30. a file with no entry point.

`30-no-main.nz`; `nazm check` exit 1:

```text
error[N0204]: this program has no `main` function
  --> 30-no-main.nz:1:1
  |
1 | // Mistake: a file with no entry point.
  | ^ this program has no `main` function
  = help: `nazm run` evaluates `fn main() -> Int` in the file you named
nazm: 1 error
```

#### 31. two statements on one line with no semicolon between them.

`31-missing-semicolon.nz`; `nazm check` exit 1:

```text
error[N0100]: expected `;` after a `let` binding, found `let`
  --> 31-missing-semicolon.nz:4:15
  |
4 |     let a = 1 let b = 2;
  |               ^^^ expected `;`
nazm: 1 error
```
