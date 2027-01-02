-- The setup in a real Neovim:
--   NAZM=…/nazm NAZM_NVIM=editors/nvim FILE=…/p.nz nvim --headless -u NONE -S editors/nvim/test.lua
local ok, why = pcall(function()
  vim.cmd("filetype on") -- which `-u NONE` turns off
  vim.g.nazm_path = vim.env.NAZM
  dofile(vim.env.NAZM_NVIM .. "/plugin/nazm.lua")
  vim.cmd.edit(vim.env.FILE)
  assert(vim.bo.filetype == "nazm", "a .nz file is " .. vim.bo.filetype)
  assert(vim.wait(20000, function() return #vim.lsp.get_clients({ bufnr = 0 }) == 1 end), "no server")
  local function ask(method, more)
    local p = vim.tbl_extend("force", { textDocument = vim.lsp.util.make_text_document_params() }, more)
    local got = vim.lsp.buf_request_sync(0, method, p, 20000)
    local _, one = next(got or {})
    return one and one.result
  end
  local all = { start = { line = 0, character = 0 }, ["end"] = { line = 99, character = 0 } }
  assert(#ask("textDocument/inlayHint", { range = all }) == 2, "the hints")
  vim.lsp.buf.format({ timeout_ms = 20000 })
  assert(vim.api.nvim_buf_get_lines(0, 2, 3, false)[1] == "    let x = twice(4)", "laying out")
end)
io.stdout:write(ok and "nvim: every check passed\n" or ("FAILED: " .. tostring(why) .. "\n"))
vim.cmd(ok and "qa!" or "cq!")
