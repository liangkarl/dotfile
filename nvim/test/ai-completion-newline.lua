-- Run from the repository root:
-- nvim --headless -u NONE -i NONE -c 'luafile nvim/test/ai-completion-newline.lua'
package.path = vim.fn.getcwd() .. '/nvim/?.lua;' .. package.path
for _, path in ipairs(vim.fn.glob(vim.fn.stdpath('data') .. '/lazy/*', false, true)) do
  vim.opt.rtp:append(path)
end

require('config.nvim-cmp').config()
require('minuet').setup({
  provider = 'openai_fim_compatible',
  debounce = 20,
  virtualtext = { show_on_completion_menu = false, keymap = {} },
  provider_options = { openai_fim_compatible = { api_key = function() return 'ollama' end } },
})
local requests = 0
require('minuet.backends.openai_fim_compatible').complete = function(_, callback)
  requests = requests + 1
  vim.defer_fn(function() callback({ 'return value\nnext_line()' }) end, 10)
end
require('core.ai-completion').setup()

local api = vim.api
local cases = { 'o', 'O', 'A<CR>', 'i' }
local function input(keys)
  api.nvim_input(api.nvim_replace_termcodes(keys, true, false, true))
end

local function run(index)
  if index > #cases then
    print('PASS: real o, O, Enter, and insert-on-blank-line trigger multiline virtual text')
    vim.cmd('qa!')
    return
  end
  api.nvim_buf_set_lines(0, 0, -1, false, { index == 4 and '' or 'def example():' })
  api.nvim_win_set_cursor(0, { 1, 0 })
  local before = requests
  input(cases[index])
  vim.defer_fn(function()
    local ok, err = pcall(function()
      assert(vim.fn.mode() == 'i', 'real insert mode not entered')
      assert(requests > before, cases[index] .. ': missing virtual-text request')
      local marks = api.nvim_buf_get_extmarks(0, require('minuet.virtualtext').ns_id, 0, -1, { details = true })
      assert(#marks > 0 and marks[1][4].virt_lines, cases[index] .. ': missing multiline preview')
      assert(not require('cmp').visible(), cases[index] .. ': unexpected cmp menu')
    end)
    if not ok then
      api.nvim_err_writeln(tostring(err))
      vim.cmd('cquit 1')
      return
    end
    input('<Esc>')
    vim.defer_fn(function() run(index + 1) end, 50)
  end, 250)
end

vim.schedule(function() run(1) end)
