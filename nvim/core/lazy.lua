-----------------------------------------------------------
-- Plugin manager configuration file
-----------------------------------------------------------

-- Plugin manager: lazy.nvim
-- URL: https://github.com/folke/lazy.nvim
-- https://lazy.folke.io/

--[[
For information about installed plugins see the README:
neovim-lua/README.md: Plugins
https://github.com/brainfucksec/neovim-lua?tab=readme-ov-file#plugins
--]]

local m = require('core.utils')

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out, "WarningMsg" },
      { "\nPress any key to exit..." },
    }, true, {})
    vim.fn.getchar()
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazypath)

-- Use a protected call so we don't error out on first use
local status_ok, lazy = pcall(require, 'lazy')
if not status_ok then
  return
end

require("lazy").setup({
  -- Integration Development Environment

  -- Start-up screen
  require('config.vim-startify'),

  -- Status line (button)
  require('config.lualine'),

  require('config.bufferline'),
  require('config.vuffers'),

  require('config.symbol-list'),

  -- Layout

  -- Enhanced functions
  require('config.nvim-treesitter'),
  require('config.vim-polyglot'),
  require('config.auto-pairs'),
  require('config.vim-doge'),
  require('config.yanky'),
  require('config.scope'),
  require('config.trouble'),
  require('config.nvim-bqf'),
  require('config.bufresize'),
  require('config.edgy'),
  require('config.maximizer'),
  require('config.glance'),

  -- jump list
  require('config.jumppack'),
  require('config.vim-tmux-clipboard'),
  require('config.close-buffers'),

  require('config.stickybuf'),
  require('config.nvim-scrollbar'),
  require('config.guess-indent'),
  require('config.nvim-lastplace'),
  require('config.mini'),
  -- FIXME: replace with new matchup plugin
  -- require('config.vim-matchup'),
  require('config.hlsearch'),
  require('config.flash'),
  require('config.alternate-toggler'),

  -- Formatter
  require('config.vim-clang-format'),

  -- LSP plugin
  require('core.lspconfig'),
  require('config.dropbar'),

  -- Debug Tools
  require('config.nvim-dap'),

  -- Git
  require('config.tig-explorer'),
  require('config.gitsigns'),
  require('config.neogit'),
  require('config.diffview'),

  -- Theme
  require('config.theme'),
  require('config.noice'),

  -- Fuzzy Finder
  require('config.telescope'),

  -- Terminal
  -- NOTE: Remove it as change to tmux console
  require('config.codex'),

  -- Integration Development Environment
  require('config.vim-startuptime'),

  -- Autocompletion
  require('config.nvim-cmp'),
  require('config.minuet'),

  -- require('config.tabnine-nvim'),
  require('config.nvim-ufo'),
  require('config.editorconfig'),

  -- Keymaps
  require("core.which-key")
})
