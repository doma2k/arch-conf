-- Lean Neovim config (no plugin manager) — deployed as ~/.config/nvim/init.lua.
-- Sensible defaults + built-in LSP for the toolchain we install (clangd, rust-
-- analyzer). Intentionally minimal; drop in kickstart.nvim later if you want more.

vim.g.mapleader = " "
vim.g.maplocalleader = " "

local o = vim.opt
o.number = true
o.relativenumber = true
o.mouse = "a"
o.clipboard = "unnamedplus"      -- wl-clipboard is installed
o.expandtab = true
o.shiftwidth = 2
o.tabstop = 2
o.smartindent = true
o.ignorecase = true
o.smartcase = true
o.termguicolors = true
o.undofile = true
o.signcolumn = "yes"
o.scrolloff = 5
o.wrap = false

local k = vim.keymap.set
k("n", "<leader>w", "<cmd>write<cr>", { desc = "Save" })
k("n", "<leader>q", "<cmd>quit<cr>", { desc = "Quit" })
k("n", "<leader>e", "<cmd>Explore<cr>", { desc = "Files (netrw)" })
k("n", "<esc>", "<cmd>nohlsearch<cr>")

-- Built-in LSP (Neovim 0.11+). clangd from `clang`, rust-analyzer from rustup.
if vim.lsp and vim.lsp.config then
  vim.lsp.config("clangd", { cmd = { "clangd" }, filetypes = { "c", "cpp", "objc" } })
  vim.lsp.config("rust_analyzer", { cmd = { "rust-analyzer" }, filetypes = { "rust" } })
  vim.lsp.enable({ "clangd", "rust_analyzer" })

  vim.api.nvim_create_autocmd("LspAttach", {
    callback = function(ev)
      local b = { buffer = ev.buf }
      k("n", "gd", vim.lsp.buf.definition, b)
      k("n", "gr", vim.lsp.buf.references, b)
      k("n", "K", vim.lsp.buf.hover, b)
      k("n", "<leader>rn", vim.lsp.buf.rename, b)
      k("n", "<leader>ca", vim.lsp.buf.code_action, b)
      k("n", "<leader>f", function() vim.lsp.buf.format() end, b)
    end,
  })
end
