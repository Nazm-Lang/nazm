# Nazm for VS Code

What you see in a `.nz` file is the compiler's own answer, through its language server `nazm lsp`, across a package's dependencies as
`nazm check` sees them: errors and quick fixes as you type, definition, references, hover, completion, signature help, rename, symbols, call
hierarchy, the types and parameter names you did not write (inlay hints), and laying out (*Format Document*, or `editor.formatOnSave`).
Colouring and snippets work without a `nazm`.

- **`nazm.path`** names the `nazm` to run, if it is not on `PATH`. Where it does not start, the extension says so and offers both remedies.
- **Nazm: Run this file** and **Nazm: Restart the language server** are in the command palette.

**Debugging** goes through an existing LLDB debug adapter (for example CodeLLDB): build with
`nazm build --debug`, which carries DWARF line tables and Nazm function names (N48, N58), and launch
the executable. `launch.example.json` and `tasks.example.json` hold a launch configuration and the build task for
`.vscode/launch.json` and `.vscode/tasks.json`. There is no Nazm debug adapter; a breakpoint is a
Nazm function or a `.nz` line.

## Building it

It is not in a marketplace. In this folder:

```sh
npm ci && node node_modules/esbuild/install.js
npm run package                      # nazm.vsix
code --install-extension nazm.vsix
```

`npm test` colours a sample and every Nazm file of the repository, and, where `NAZM` names a `nazm`, opens a file in a real VS Code (`VSCODE`
names an installed one; otherwise one is fetched). `gen-grammar.py` writes the colouring from the compiler's own keywords and types.
