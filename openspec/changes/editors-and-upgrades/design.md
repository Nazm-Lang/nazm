# Design

- **A1. Hints are the checker's.** A binding's type is shown as messages show it; none where it is written, unknown, or named by the value
  beside it. A parameter's name stands before plain numbers, texts and truth values alone: a named argument says enough.
- **A2. Nothing ends the server but its stream.** What it does not know it says on standard error. `NAZM_LSP_STRICT=1` ends it there, for the
  comparison with the seed's server, which must not take silence for agreement.
- **B1. The colouring is generated** from `compiler/lex.nz`'s keywords and `compiler/sema.nz`'s types, and CI holds the file to it. What a name
  is, the server says (semantic tokens).
- **C1. No protection of Docker's is given up** to debug: lldb leaves address randomisation on.
- **D1. The version is asked for.** `List[T]` and `[1, 2]` are right now and meant something else; no error is there to carry a repair.
- **D2. The rules are the command's, not the checker's**: its diagnostics stay the seed's, byte for byte.
- **D3. An edit is automatic only where its effect is known.** A name bound twice is renamed only if the checker says what every later use
  of it is; one it did not read would silently mean the first.
- **D4. Rounds.** An edit can let the checker read further, so the command asks again until a round writes nothing.
