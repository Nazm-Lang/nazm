-- Nazm in Neovim 0.11 or later: `.nz` files, and the compiler's language server, `nazm lsp`. Put this folder on `runtimepath` (README.md).
-- `vim.g.nazm_path` names the `nazm` to run where it is not on PATH.
vim.filetype.add({ extension = { nz = "nazm" } })

vim.lsp.config("nazm", {
  cmd = { vim.g.nazm_path or "nazm", "lsp" },
  filetypes = { "nazm" },
  root_markers = { "nazm.toml", ".git" },
})
vim.lsp.enable("nazm")

vim.api.nvim_create_autocmd("FileType", {
  pattern = "nazm",
  callback = function(a)
    vim.bo[a.buf].commentstring = "// %s"
    vim.bo[a.buf].expandtab = true
    vim.bo[a.buf].shiftwidth = 4
  end,
})
