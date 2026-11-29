## Context

The question is what a beginner needs from Nazm that Nazm does not give yet. Two things are in reach
without a beginner: what has been published, and what Nazm says when a beginner's usual mistake is
written down. Both are done by one reader. The result is a list of hypotheses and gaps, not findings
about people.

## 1. Sources and inclusion rules

A source is used only if all of these hold.

1. **It exists and was opened.** A work is cited only when it was found at a stable record (a DOI, a
   repository page, the publisher's or author's host). It is marked in the study as **read** (the full
   text was opened and the cited claim checked against it), **abstract** (only an abstract or record), or
   **cited from X** (not opened; the claim is taken from a named secondary source). A claim made from
   an abstract or second-hand is worded as the abstract or the secondary source worded it, never
   strengthened, and carries its mark.
2. **It concerns novices or beginners' tools.** Research on experts is excluded unless the sentence says
   so (the Rust study's participants are practising programmers and are described so).
3. **Numbers are copied, not computed.** Every figure is quoted from the source with its table or
   section; the study computes none except counting its own 31 programs.
4. **Public learner posts** are cited by link, and at most a phrase is quoted. No author name, handle
   or username is recorded. A post is used only as an anecdote of a stumbling place; the study never
   counts posts or infers a rate from them. Posts behind a login, in a private group or deleted are
   not used. Nothing is posted, asked or answered by the study.
5. **A language's documentation** is used for what the language asks of a first program and how its
   messages read, not as evidence of how beginners fare.
6. **A mark of absence is honest:** when no study or source was found, the cell says so; it never says
   "no problem".

The research set is the four works the holder named (Stefik and Siebert 2013, the error-message
research including Becker and Denny, Brown and Altadmri on Blackbox) plus what a search for each of the
five aspects found. The search was by web search and fetch on 2026-11-29; it is not a systematic
review and does not claim to be.

## 2. How the comparison is made

Six languages: Python, JavaScript with TypeScript, Java, Go, Rust, Nazm. Five aspects: syntax, error
messages, installing and the first program, the commonest mistakes, the hard ideas (types, mutation,
absence, concurrency, ownership). For each aspect the study states the evidence, then a table with one
row per language whose cells repeat only what a source says. Where the sources do not cover a language
the cell says so.

## 3. The Nazm check and the rubric

**The programs.** About twenty commonest novice mistakes were the target; 31 were written. Fourteen of
Blackbox's eighteen are covered (A, B, C, D, E, F, H, I, J, L, N, O, P, Q). M (a non-static method called
as static) has no Nazm counterpart, R (an interface not implemented) is only approximated by program 27
(a record built with a field missing; Nazm's traits were not tried), and G and K (a condition in braces,
a semicolon after a method header) were not written. The rest are the mistakes the literature names for
mutation, absence, aliasing, concurrency and the first program, and a few Nazm-specific ones (capabilities, a missing `main`). Each program is small, makes exactly one mistake,
begins with a header comment naming the mistake and its source, and is otherwise valid Nazm
(`docs/user/spec.md`, `docs/user/guide.md`). Each is run with `nazm check`, and, if it compiles, with
`nazm run`; the exact text is recorded.

**Actionable.** A diagnostic is judged on four yes/no questions about what a beginner who wrote that
program would see.

- **L, locates:** the primary span is on the cause or next to it. A span at the end of the file or on a
  later construct fails unless a label points back to the cause.
- **N, names:** the message says in words a first-course student would know what is wrong. A token
  expectation ("expected `{`, found `=`") that does not say what was meant fails; unexplained terms
  of art ("pattern", "handle to shared mutable storage") fail.
- **D, directs:** the message, a `help`, a `fix` or a `suggestion` says or makes obvious what to do
  next. Stating the types of an operator and stopping fails.
- **M, does not mislead:** nothing in the output would send a beginner to a wrong edit: no suggestion
  that is wrong in the common case, no follow-on error that points at a line that is fine.

**Verdicts.** *Actionable*: L, N, D, M all yes. *Partly*: M yes and at least two of L, N, D yes. *Not
actionable*: M no, or fewer than two of L, N, D. *No diagnostic*: nothing is said; the study then
records whether silence is deliberate and whether it needs one.

**Why this rubric.** It is built from what the cited work found a message needs to do: locate and use
familiar words (Marceau et al.), give context, a hint and a solution where the evidence supports it
(Becker et al., the guideline headings cited second-hand) while not proposing a fix that is wrong in
the common case (Marceau et al.). The two sources disagree on suggestions; M keeps the rubric from
rewarding a wrong suggestion, and D rewards a stated next step. The rubric is a judgement tool, not a
measurement.

**Priority.** A gap is ranked by its verdict and, where the mistake is one of Blackbox's, its rank in
Brown and Altadmri's Table I. Rank is Java frequency and is used as a proxy only.

## 4. Binary and reproducibility

The programs are checked with the existing cached release binary (`nazm 0.10.0`), as briefed, and the
check text is compared with a 0.11.0 build (identical for all 31). The study says which binary
produced which text. A later binary can change a diagnostic; the programs are kept so the check can be
re-run, and a message that changes is a reason to re-judge, not to trust the table.

## 5. Threats to validity

1. **No beginner took part.** Every verdict is the author's reading of text. A beginner may act on a
   message the rubric fails and fail on one it passes. The study cannot say which.
2. **One rater who knows the compiler.** Verdicts are not independent and not blind; the author wrote
   the programs, chose the mistakes and knows what each message means. Nothing was done to estimate
   agreement. A second reader, ideally not a Nazm developer, would be the first improvement.
3. **The rubric is invented here** (decisions-log, 2026-11-29). Its thresholds ("at least two of three")
   are a convenience. A different rubric would move some verdicts between *partly* and *actionable*.
4. **Java stands in for beginners.** Blackbox is Java in BlueJ, eighteen mistakes pre-selected from
   educators' lists, detected by a custom parser; it cannot show a mistake outside the list, and its
   frequencies are not Nazm's. Mistakes were mapped by analogy.
5. **Small and old experiments.** Stefik and Siebert's studies had 18 and 72 participants from one
   university, tiny programs and "preliminary" accuracy maps; the study uses them for direction, not
   size.
6. **Second-hand and abstract-only sources.** Several sources were not opened (marked). The error-message
   evidence, in particular, was read first-hand in one paper out of four.
7. **Selection in search and posts.** Search results favour what is well linked; posts are by people
   who posted, in English, mostly experienced programmers for Rust. The study draws no rate from them.
8. **Written mistakes are not made mistakes.** A program written to contain one mistake is cleaner than
   a beginner's, whose errors compound. Cascade effects (several errors at once) are seen only in
   three programs.
9. **A moving target.** Nazm's diagnostics change with releases; the table is a snapshot at one
   commit (origin/main 3cc6d070, binary above).
10. **Beginners of what?** The audience is not fixed (first-year students, career changers, experienced
    programmers new to Nazm). The sources cover mainly the first.

## 6. Not decided here

Whether Nazm should add suggestions (the Marceau against Becker disagreement), which of F1 to F15 to
build, and whether and how a study with real beginners should follow. Each follow-up is its own change
and review.
