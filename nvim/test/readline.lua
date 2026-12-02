-- Run from the repository root: nvim --headless -u NONE -i NONE -l nvim/test/readline.lua
package.path = vim.fn.getcwd() .. '/nvim/?.lua;' .. package.path
local readline = require('core.readline')
readline.setup()
vim.o.swapfile = false
vim.o.clipboard = ''
vim.o.showmode = false

local checks = 0
local function equal(actual, expected, label)
  assert(vim.deep_equal(actual, expected), label .. ': expected ' .. vim.inspect(expected)
    .. ', got ' .. vim.inspect(actual))
  checks = checks + 1
end

-- Compare every character boundary with the actual customized Bash functions.
local lines = {
  '', 'foo_bar::baz  /tmp/a-b.txt', ' \talpha\t  beta  ', '...!!!',
  'café你好_12--α🙂　end', 'one\194\160two', 'a\204\129-b', 'a\rb\vc\fd \t ',
  'foo\nbar', 'foo  \n\t\n  bar::baz\n', '\n\n', '你好\n　α_12\n🙂',
}
local oracle = [=[
bind() { :; }
source "$1"
shift
for line in "$@"; do
    for ((point=0; point<=${#line}; point++)); do
        for movement in _word_move_back _word_move_forward _bigword_move_back _bigword_move_forward; do
            READLINE_LINE=$line
            READLINE_POINT=$point
            if [[ $movement == _bigword* ]]; then
                prefix=${line:0:point}
                READLINE_POINT=$(LC_ALL=C; printf '%d' "${#prefix}")
            fi
            "$movement"
            if [[ $movement == _bigword* ]]; then
                printf '%d\n' "$READLINE_POINT"
            else
                prefix=${line:0:READLINE_POINT}
                (LC_ALL=C; printf '%d\n' "${#prefix}")
            fi
        done
    done
done
]=]
local command = { '/bin/bash', '--noprofile', '--norc', '-c', oracle, 'readline-test',
  vim.fn.getcwd() .. '/bash/init/30_keymap.bash' }
vim.list_extend(command, lines)
local result = vim.system(command, { text = true, env = { LC_ALL = 'C.utf8' } }):wait()
assert(result.code == 0, result.stderr)
local expected = vim.split(vim.trim(result.stdout), '\n')
local index = 0
vim.o.virtualedit = 'all'
vim.bo.iskeyword = '@,48-57,_,:,-,/'
local function position(text, offset)
  local prefix = vim.split(text:sub(1, offset), '\n', { plain = true })
  return { #prefix, #prefix[#prefix] }
end

for _, line in ipairs(lines) do
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(line, '\n', { plain = true }))
  for character = 0, vim.fn.strchars(line) do
    local column = vim.str_byteindex(line, 'utf-32', character)
    for _, motion in ipairs({ { -1, false }, { 1, false }, { -1, true }, { 1, true } }) do
      vim.api.nvim_win_set_cursor(0, position(line, column))
      readline.move(motion[1], motion[2] and 'WORD' or 'segment')
      index = index + 1
      equal(vim.api.nvim_win_get_cursor(0), position(line, tonumber(expected[index])),
        string.format('Bash parity %q at %d, direction %d, WORD %s',
          line, column, motion[1], tostring(motion[2])))
    end
  end
end
equal(index, #expected, 'all oracle cases checked')
vim.o.virtualedit = ''

local snapshot
vim.keymap.set('i', '<F12>', function()
  snapshot = {
    mode = vim.api.nvim_get_mode().mode,
    lines = vim.api.nvim_buf_get_lines(0, 0, -1, false),
    cursor = vim.api.nvim_win_get_cursor(0),
    register = vim.fn.getreg('"'),
  }
end)

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'xt', false)
end

local function edit(text, column, keys, expected_lines, expected_cursor)
  vim.cmd('enew!')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, type(text) == 'table' and text or { text })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  snapshot = nil
  feed('i<Home>' .. string.rep('<Right>', column) .. keys .. '<F12><Esc>')
  assert(snapshot, 'insert-mode snapshot was not reached')
  equal(snapshot.mode, 'i', 'mapping stays in insert mode: ' .. keys)
  equal(snapshot.lines, expected_lines, 'edited text: ' .. keys)
  equal(snapshot.cursor, expected_cursor, 'insert cursor: ' .. keys)
end

edit('foo::bar  baz', 0, '<M-w>', { 'foo::bar  baz' }, { 1, 3 })
edit('foo::bar  baz', 3, '<M-w>', { 'foo::bar  baz' }, { 1, 5 })
edit('foo::bar  baz', 10, '<M-b>', { 'foo::bar  baz' }, { 1, 8 })
edit('foo::bar  baz', 8, '<M-W>', { 'foo::bar  baz' }, { 1, 13 })
edit('foo::bar  baz', 10, '<M-B>', { 'foo::bar  baz' }, { 1, 0 })
edit('foo::bar  baz', 3, '<M-d>', { 'foobar  baz' }, { 1, 3 })
equal(snapshot.register, '::', 'segment deletion is available to yank')
edit('foo::bar  baz', 3, '<M-d><M-v>', { 'foo::bar  baz' }, { 1, 5 })
edit('foo::bar  baz', 8, '<M-D>', { 'foo::bar' }, { 1, 8 })
edit('foo::bar  baz', 5, '<M-BS>', { 'foobar  baz' }, { 1, 3 })
edit('foo::bar  baz', 10, '<M-S-BS>', { 'baz' }, { 1, 0 })
edit('foo\vbar ', 8, '<M-S-BS>', { '' }, { 1, 0 })
edit('foo::bar  baz', 10, '<Esc>[127;4u', { 'baz' }, { 1, 0 })
edit('foo::bar  baz', 3, '<M-d><M-z>', { 'foo::bar  baz' }, { 1, 3 })
edit('foo', 3, '<M-d>', { 'foo' }, { 1, 3 })
edit('foo', 0, '<M-BS>', { 'foo' }, { 1, 0 })
edit('', 0, '<M-b><M-w><M-B><M-W><M-d><M-D><M-BS><M-S-BS>', { '' }, { 1, 0 })
edit('foo', 3, '<M-h>', { 'foo' }, { 1, 2 })
edit('foo', 2, '<M-l>', { 'foo' }, { 1, 3 })
edit({ 'abcd', 'wxyz' }, 4, '<M-j>', { 'abcd', 'wxyz' }, { 2, 4 })
edit({ 'abcd', 'wxyz' }, 4, '<M-j><M-k>', { 'abcd', 'wxyz' }, { 1, 4 })
edit('x', 0, 'abc<M-d><M-z>', { 'abcx' }, { 1, 3 })
edit('x', 0, 'abc<M-d><M-z><M-z>', { 'x' }, { 1, 0 })
edit('foo bar', 3, '<M-d><M-v><M-z>', { 'foobar' }, { 1, 3 })
local literal = '<Tab><CR>"\\'
vim.fn.setreg('"', literal, 'v')
edit('', 0, '<M-v>', { literal }, { 1, #literal })
edit({ 'foo', 'bar' }, 3, '<M-W><M-D>', { 'foo', 'bar' }, { 2, 3 })
edit({ 'foo  ', '', '\t  bar' }, 3, '<M-w>', { 'foo  ', '', '\t  bar' }, { 3, 3 })
edit({ 'foo', 'bar' }, 3, '<M-w><M-b>', { 'foo', 'bar' }, { 1, 3 })
edit({ 'foo', 'bar' }, 3, '<M-w><M-B>', { 'foo', 'bar' }, { 1, 0 })
edit({ 'foo', 'bar' }, 3, '<M-d>', { 'foobar' }, { 1, 3 })
equal(snapshot.register, '\n', 'newline deletion remains characterwise')
edit({ 'foo  ', '', '\t  bar' }, 3, '<M-d><M-v>', { 'foo  ', '', '\t  bar' }, { 3, 3 })
edit({ 'foo  ', '', '\t  bar' }, 3, '<M-w><M-BS>', { 'foobar' }, { 1, 3 })
edit({ 'foo', 'bar', 'baz' }, 3, '<M-D>', { 'foo', 'baz' }, { 1, 3 })
equal(snapshot.register, '\nbar', 'WORD deletion includes the newline')
edit({ 'foo', 'bar' }, 3, '<M-w><M-BS>', { 'foobar' }, { 1, 3 })
edit({ 'foo', 'bar' }, 3, '<M-w><M-S-BS>', { 'bar' }, { 1, 0 })
edit({ 'foo', 'bar' }, 3, '<M-d><M-z>', { 'foo', 'bar' }, { 1, 3 })
edit({ '你好', 'α🙂' }, 2, '<M-w><M-w><M-BS>', { '你好', '🙂' }, { 2, 0 })
edit({ '', '' }, 0, '<M-w><M-w><M-W><M-D>', { '', '' }, { 2, 0 })
edit({ '', '' }, 0, '<M-b><M-B><M-BS><M-S-BS>', { '', '' }, { 1, 0 })

local pairs = require('config.auto-pairs')
pairs.init()
equal(vim.g.AutoPairsShortcutBackInsert, '', 'AutoPairs shortcut disabled before loading')
local pairs_path = vim.fn.stdpath('data') .. '/lazy/auto.pairs'
if vim.fn.isdirectory(pairs_path) == 1 then
  vim.opt.runtimepath:append(pairs_path)
  vim.cmd('runtime plugin/auto-pairs.vim')
  vim.cmd('enew!')
  equal(vim.fn.maparg('<M-B>', 'i', false, true).buffer, 0, 'AutoPairs leaves Alt+B available')
  equal(vim.fn.maparg('<M-b>', 'i', false, true).buffer, 0, 'AutoPairs leaves Alt+b available')
end

print(string.format('Passed %d checks, including %d Bash word-motion comparisons', checks, index))
