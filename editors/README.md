# Nazm in an editor

Every answer an editor shows comes from the compiler, through `nazm lsp` (the Language Server Protocol on standard input and output): errors
and quick fixes as you type, definition, references, hover, completion, signature help, rename, symbols, call hierarchy, types and parameter
names beside the text, laying out as `nazm fmt` does, and colouring by what a name is. Nothing here knows the language.

| Editor | How |
| --- | --- |
| VS Code | [`vscode/`](vscode/README.md): an extension, built here and not in a marketplace |
| Neovim 0.11 or later | `vim.opt.runtimepath:append("…/editors/nvim")` in `init.lua`; `vim.g.nazm_path` before it where `nazm` is not on `PATH`. `vim.lsp.inlay_hint.enable(true)` shows the hints |
| Helix | [`helix/languages.toml`](helix/languages.toml), added to your own |
| Any other | a client that runs `nazm lsp` for files ending in `.nz` |

[`devcontainer/`](devcontainer) is a machine to write Nazm on, for VS Code's *Dev Containers*, GitHub Codespaces or `docker build`: the released
`nazm`, checked against the release's sums, with what it builds and debugs with. Copy the folder to your repository as `.devcontainer/`;
`NAZM_VERSION` in its `Dockerfile` names the release.

A server that meets something it cannot answer says so on standard error, which editors keep in a log, and goes on.
