local M = {}
local api = vim.api
local generation = 0
local last_context
local dismissed_context

local function context()
  return {
    win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(),
    cursor = api.nvim_win_get_cursor(0),
    tick = api.nvim_buf_get_changedtick(0),
  }
end

local function in_insert_mode()
  return vim.fn.mode() == 'i' and vim.bo.buftype == ''
end

function M.allow_cmp(manual)
  local column = api.nvim_win_get_cursor(0)[2]
  return (manual or api.nvim_get_current_line():sub(1, column):find('%S') ~= nil)
    and not vim.deep_equal(dismissed_context, context())
end

function M.setup()
  local cmp = require('cmp')
  local virtualtext = require('minuet.virtualtext')
  local config = require('minuet').config
  local requesting_virtual = false

  local function cancel()
    generation = generation + 1
    virtualtext.action.dismiss()
  end

  -- Minuet does not discard in-flight virtual text when its cursor context changes.
  local backend = require('minuet.backends.' .. config.provider)
  local complete = backend.complete
  backend.complete = function(ctx, callback)
    if not requesting_virtual then
      return complete(ctx, callback)
    end
    local requested_context, requested_generation = context(), generation
    return complete(ctx, function(data)
      if requested_generation == generation and in_insert_mode()
          and vim.deep_equal(requested_context, context()) and not cmp.visible() then
        callback(data)
      else
        callback(nil)
      end
    end)
  end

  local function request(action)
    if not in_insert_mode() or cmp.visible() then return end
    requesting_virtual = true
    action()
    requesting_virtual = false
  end

  local function schedule(delay)
    local scheduled_context, scheduled_generation = context(), generation
    vim.defer_fn(function()
      if scheduled_generation == generation and in_insert_mode()
          and vim.deep_equal(scheduled_context, context()) and not cmp.visible() then
        request(virtualtext.action.next)
      end
    end, delay)
  end

  local function changed()
    if not in_insert_mode() then return end
    local current = context()
    if vim.deep_equal(last_context, current) then return end
    last_context = current
    dismissed_context = nil
    cancel()
    if in_insert_mode() and not api.nvim_get_current_line():find('%S') then
      schedule(config.debounce)
    end
  end

  function M.close_menu()
    cmp.close()
    cancel()
    last_context = context()
    dismissed_context = last_context
    schedule(1000)
  end

  function M.open_menu()
    dismissed_context = nil
    cancel()
    cmp.complete()
  end

  cmp.event:on('menu_opened', function()
    dismissed_context = nil
    cancel()
  end)

  local group = api.nvim_create_augroup('LocalAICompletion', { clear = true })
  api.nvim_create_autocmd({ 'InsertEnter', 'CursorMovedI', 'TextChangedI', 'TextChangedP' }, {
    group = group,
    callback = function(event)
      -- InsertEnter runs before mode() reports insert mode, especially after o/O.
      if event.event == 'InsertEnter' then
        vim.schedule(changed)
      else
        changed()
      end
    end,
  })
  api.nvim_create_autocmd({ 'InsertLeave', 'BufLeave' }, {
    group = group,
    callback = function()
      last_context, dismissed_context = nil, nil
      cancel()
    end,
  })

  for _, name in ipairs({ 'next', 'prev' }) do
    local action = virtualtext.action[name]
    local key = config.virtualtext.keymap[name]
    if key then
      vim.keymap.set('i', key, function() request(action) end, {
        desc = '[minuet.virtualtext] ' .. name .. ' suggestion',
        silent = true,
      })
    end
  end
end

return M
