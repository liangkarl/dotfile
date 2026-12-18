return {
  'dnlhc/glance.nvim',
  config = function()
    local glance = require('glance')
    local enter_list = glance.actions.enter_win('list')

    local function toggle_zoom()
      if vim.w.glance_layout then
        vim.api.nvim_win_set_config(0, vim.w.glance_layout)
        vim.w.glance_layout = nil
        return
      end

      local layout = vim.api.nvim_win_get_config(0)
      if layout.relative == '' then return end

      vim.w.glance_layout = layout
      vim.api.nvim_win_set_config(0, {
        relative = 'editor', row = 0, col = 0,
        width = vim.o.columns, height = vim.o.lines - vim.o.cmdheight - 1,
        zindex = layout.zindex + 1,
      })
    end

    local function switch_to_list()
      if vim.w.glance_layout then toggle_zoom() end
      enter_list()
    end

    glance.setup({
      mappings = {
        list = {
          ['<leader>\\'] = glance.actions.enter_win('preview'),
          ['q'] = glance.actions.close,
        },
        preview = {
          ['q'] = glance.actions.close,
          ['<C-w>z'] = toggle_zoom,
          ['<leader>\\'] = switch_to_list,
          ['<leader>l'] = switch_to_list,
        },
      },
    })
  end,
}
