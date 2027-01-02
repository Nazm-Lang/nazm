# Editors and upgrades

Step 12 of the fix plan.

## Why

The language server had no inlay hints and no formatting, and ended, with all an editor showed, at any question it did not know. The VS Code
client had no colouring, said nothing useful without a `nazm`, and could not be packaged. Nothing else had a setup. And a program written
for an earlier Nazm was brought here by hand, from the release records.

## What

- **A. The language server**: inlay hints, `textDocument/formatting`, `documentHighlight`; a question it cannot answer is answered with nothing.
- **B. Editors**: the VS Code extension complete and packaged, Neovim, Helix. Publishing it is the holder's to do.
- **C. A dev container** with the released toolchain.
- **D. `nazm fix --from VERSION`**: the edits each breaking change since 0.9 asks for.
