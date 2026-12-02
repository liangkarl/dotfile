local M = {}
local m = require('core.utils')
local ffi = require('ffi')

-- Vim's [:alnum:] only covers ASCII; Bash uses the locale's POSIX classes.
ffi.cdef('int iswalnum(unsigned int); int iswspace(unsigned int);')

local function character_class(character)
  if ffi.C.iswspace(character) ~= 0 then
    return 'space'
  elseif character == 95 or ffi.C.iswalnum(character) ~= 0 then
    return 'word'
  end
  return 'symbol'
end

local function word_target(direction, kind)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, column = cursor[1], cursor[2]
  local line = vim.api.nvim_get_current_line()
  local text = direction < 0 and line:sub(1, column) or line:sub(column + 1)
  local class, in_word

  -- Match the Bash functions, independently of the buffer's 'iskeyword'.
  local function consume(character)
    if kind == 'segment' then
      local next_class = character_class(character)
      class = class or next_class
      return class == next_class
    end

    -- WORD uses LC_ALL=C; unix-word-rubout separates only on space and tab.
    local space = character == 32 or character == 9
      or (kind == 'WORD' and character >= 10 and character <= 13)
    if space and in_word then
      return false
    end
    in_word = in_word or not space
    return true
  end

  while true do
    local characters = vim.fn.str2list(text, true)
    local first = direction < 0 and #characters or 1
    local last = direction < 0 and 1 or #characters
    for index = first, last, direction do
      local character = characters[index]
      if not consume(character) then
        return cursor, { row, column }
      end
      column = column + direction * #vim.fn.nr2char(character)
    end

    local next_row = row + direction
    if next_row < 1 or next_row > vim.api.nvim_buf_line_count(0) or not consume(10) then
      return cursor, { row, column }
    end
    row = next_row
    line = vim.api.nvim_buf_get_lines(0, row - 1, row, false)[1]
    column = direction < 0 and #line or 0
    text = line
  end
end

function M.move(direction, kind)
  local _, target = word_target(direction, kind)
  vim.api.nvim_win_set_cursor(0, target)
end

function M.delete(direction, kind)
  local cursor, target = word_target(direction, kind)
  if cursor[1] == target[1] and cursor[2] == target[2] then
    return
  end

  local first, last = cursor, target
  if direction < 0 then
    first, last = target, cursor
  end
  local removed = vim.api.nvim_buf_get_text(0, first[1] - 1, first[2], last[1] - 1, last[2], {})
  vim.api.nvim_buf_set_text(0, first[1] - 1, first[2], last[1] - 1, last[2], { '' })
  vim.fn.setreg('"', table.concat(removed, '\n'), 'v')
  vim.api.nvim_win_set_cursor(0, first)
end

function M.setup()
  m.noremap('i', ALT_('h'), '<Left>', 'Move left')
  m.noremap('i', ALT_('l'), '<Right>', 'Move right')
  m.noremap('i', ALT_('j'), '<Down>', 'Move down')
  m.noremap('i', ALT_('k'), '<Up>', 'Move up')

  local words = {
    { 'b', 'move', -1, 'segment', 'Move backward by segment' },
    { 'w', 'move', 1, 'segment', 'Move forward by segment' },
    { 'B', 'move', -1, 'WORD', 'Move backward by WORD' },
    { 'W', 'move', 1, 'WORD', 'Move forward by WORD' },
    { 'd', 'delete', 1, 'segment', 'Delete next segment' },
    { 'D', 'delete', 1, 'WORD', 'Delete next WORD' },
    { 'BS', 'delete', -1, 'segment', 'Delete previous segment' },
    { 'S-BS', 'delete', -1, 'unix', 'Delete previous WORD' },
  }
  for _, word in ipairs(words) do
    local rhs = string.format('<C-g>u<Cmd>lua require("core.readline").%s(%d, %s)<CR>',
      word[2], word[3], vim.inspect(word[4]))
    m.noremap('i', ALT_(word[1]), rhs, word[5])
    if word[1] == 'S-BS' then
      -- kitty.conf sends this legacy sequence even when the terminal supports CSI u.
      m.noremap('i', '\27[127;4u', rhs, word[5])
    end
  end

  m.noremap('i', ALT_('z'), '<Cmd>undo<CR>', 'Undo')
  m.noremap('i', ALT_('v'), '<C-g>u<C-r><C-o>"', 'Yank deleted text')
end

return M
