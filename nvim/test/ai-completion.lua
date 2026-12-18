-- Run from the repository root: nvim --headless -u NONE -i NONE -l nvim/test/ai-completion.lua
package.path = vim.fn.getcwd() .. '/nvim/?.lua;' .. package.path
for _, path in ipairs(vim.fn.glob(vim.fn.stdpath('data') .. '/lazy/*', false, true)) do
  vim.opt.rtp:append(path)
end

local api = vim.api
local cmp = require('cmp')
local minuet = require('minuet')
local virtualtext = require('minuet.virtualtext')
local controller = require('core.ai-completion')
local mode, visible = 'i', false
local requests = {}
vim.fn.mode = function() return mode end
cmp.visible = function() return visible end
cmp.close = function() visible = false end
cmp.complete = function()
  visible = true
  cmp.event:emit('menu_opened', {})
end

minuet.setup({
  provider = 'openai_fim_compatible',
  debounce = 20,
  virtualtext = { show_on_completion_menu = false, keymap = {} },
  provider_options = { openai_fim_compatible = { api_key = function() return 'ollama' end } },
})
require('minuet.backends.openai_fim_compatible').complete = function(_, callback)
  requests[#requests + 1] = callback
end
controller.setup()
vim.o.virtualedit = 'onemore'

local function event(name)
  api.nvim_exec_autocmds(name, { group = 'LocalAICompletion' })
end

local function edit(line)
  api.nvim_buf_set_lines(0, 0, -1, false, { line })
  api.nvim_win_set_cursor(0, { 1, #line })
  event('TextChangedI')
end

local function pause(ms)
  vim.wait(ms, function() return false end, 5)
end

edit('    ')
assert(not controller.allow_cmp(), 'indentation must not trigger cmp')
assert(controller.allow_cmp(true), 'explicit menu requests must work on blank lines')
assert(vim.wait(200, function() return #requests == 1 end, 5))
requests[1]({ 'return value\nnext_line()', 'return other\nsecond_line()', 'return third\nthird_line()' })
assert(virtualtext.action.is_visible(), 'blank line must show virtual text')
local mark = api.nvim_buf_get_extmarks(0, virtualtext.ns_id, 0, -1, { details = true })[1]
assert(mark[4].virt_lines[1][1][1]:find('next_line()', 1, true), 'multiline preview missing')
virtualtext.action.next()
mark = api.nvim_buf_get_extmarks(0, virtualtext.ns_id, 0, -1, { details = true })[1]
assert(mark[4].virt_text[1][1] == 'return other', 'next candidate missing')
assert(mark[4].virt_lines[1][1][1]:find('(2/3)', 1, true), 'candidate count missing')
virtualtext.action.prev()
mark = api.nvim_buf_get_extmarks(0, virtualtext.ns_id, 0, -1, { details = true })[1]
assert(mark[4].virt_text[1][1] == 'return value', 'previous candidate missing')

edit('    cmp.vi')
assert(controller.allow_cmp(), 'typing code must enable cmp')
assert(not virtualtext.action.is_visible(), 'typing must hide virtual text')
pause(1100)
assert(#requests == 1, 'typing pause must not request virtual text')

visible = true
cmp.event:emit('menu_opened', {})
controller.close_menu()
assert(not controller.allow_cmp(), 'closed menu must stay closed at the same position')
assert(not controller.allow_cmp(true), 'late explicit requests must not reopen a dismissed menu')
pause(800)
assert(#requests == 1, 'menu dismissal must wait a full second')
assert(vim.wait(500, function() return #requests == 2 end, 5))
requests[2]({ 'sible()\nnext_line()' })
assert(virtualtext.action.is_visible(), 'manual close must lead to virtual text')

visible = true
cmp.event:emit('menu_opened', {})
assert(not virtualtext.action.is_visible(), 'cmp menu must hide virtual text')
controller.close_menu()
edit('    cmp.vis')
pause(1100)
assert(#requests == 2, 'typing must cancel dismissal timer')

visible = true
controller.close_menu()
controller.open_menu()
assert(controller.allow_cmp(true), 'explicit reopening must enable AI menu responses')
pause(1100)
assert(#requests == 2, 'reopened menu must cancel dismissal timer')
visible = false
cmp.event:emit('menu_closed', {})
pause(1100)
assert(#requests == 2, 'automatic menu closure must not start a timer')

edit('')
assert(vim.wait(200, function() return #requests == 3 end, 5))
edit('code')
requests[3]({ 'stale completion' })
assert(not virtualtext.action.is_visible(), 'late blank-line response must be discarded')

visible = true
controller.close_menu()
api.nvim_win_set_cursor(0, { 1, 2 })
event('CursorMovedI')
pause(1100)
assert(#requests == 3, 'cursor movement must cancel dismissal timer')

visible = true
controller.close_menu()
event('BufLeave')
pause(1100)
assert(#requests == 3, 'leaving the buffer must cancel dismissal timer')

visible = true
controller.close_menu()
mode = 'n'
event('InsertLeave')
pause(1100)
assert(#requests == 3, 'leaving insert mode must cancel dismissal timer')
print('PASS: blank-line preview, multiline display, typing mode, manual-close delay, cancellation, stale responses')
vim.cmd('qa!')
