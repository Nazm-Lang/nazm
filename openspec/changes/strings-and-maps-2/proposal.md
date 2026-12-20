## Why

0.13's milestone M5 (strings and maps, round 2). Word frequency, `bench/compare/nazm/words.nz`
(2,000,000 words of a 5,000-word vocabulary, `gen_words.py`), ran 1.69 times as long as Rust's
`words.rs` in the language study's quiet window; the target is 1.3. Round 1 (PR #140, performance
log 2026-12-19) took instructions retired from 963.6M to 871.2M and peak memory from 22.0 to
8.9 MB; Rust's program retires 648.6M on the same input.

Where a word's instructions go on `main` (`2d4123d8`), read from the `-O2` binary's disassembly and
counted with programs that stop part way (`host-run`, instructions retired): every byte is scanned
twice, once for the line's end and once for the word's, at six or seven instructions a byte (the
split alone is 98 instructions a word); and the map's probe reads the slot, then the entry's hash,
then its key, three dependent loads.

## What changes

1. **The map's slot holds the hash's top bits** (`@std/hashmap`): a used slot is the entry's
   position in its low 48 bits and the top 15 bits of the entry's hash above them, so a probe
   compares those bits without reading `hashes`. A position is below 2^48 because its hash alone
   takes eight bytes. Where each key goes, the table's size and growth, and so every map's order,
   are unchanged.
2. **The byte scan** (runtime ABI 65): `pipeline build` (never a build compared with the seed)
   replaces the loop `while i < m && str_byte(s, i) != b { i = i + 1 }` by one operation,
   `str_scan`, which keeps the loop's checks — an index outside `s` stops the program at the same
   index, with the same message and position — and calls the runtime's `nz.str_scan`, which reads
   eight bytes at a time where they lie inside the string and finds the first `b` among them at
   once. `@std/file`'s newline search and `@std/text`'s one-byte split are such loops.

No program's output, failure or exit status changes; no language rule changes.

## Impact

- `library/std/hashmap.nz` (and `compiler/stdlib_data.nz`, generated);
  `xtask/mutations/mutations.toml` (four mutants repointed at the lines that carry their rules)
- `toolchain/pipeline/scan.nz` (new), `main.nz`, `ops.nz`, `rtbox.nz` (runtime ABI 65, the
  runtime table and parts), `rtext.nz` (`nz.str_scan` in the `Strings` text, its inventory entry),
  `tests/expected.txt`
- `docs/user/stability.md` (runtime ABI 65), `docs/internal/performance-log.md`
