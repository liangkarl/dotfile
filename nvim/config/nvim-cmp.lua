-- Enable some language servers with the additional completion capabilities
-- offered by nvim-cmp
-- LSP list:
--   ccls -> c/c++
--   rust_analyzer -> rust
--   pyright -> python
--   tsserver -> typescript

  -- autocompletion seems better in clangd, instead of ccls
  -- Try to switch multi LSP in config
  -- xavierd/clang_complete
return { -- Autocomplete framework
  'hrsh7th/nvim-cmp',
  -- load cmp on InsertEnter
  -- event = "InsertEnter",
  dependencies = {
    -- Snippet engine with LSP backend
    'neovim/nvim-lspconfig',
    'hrsh7th/cmp-nvim-lsp',
    'williamboman/mason-lspconfig.nvim',

    { -- Interface between nvim-cmp and luasnip
      'L3MON4D3/LuaSnip',
      build = "make install_jsregexp",
      dependencies = { "rafamadriz/friendly-snippets" },
      -- event = "InsertEnter",
      config = function ()
        require("luasnip.loaders.from_vscode").lazy_load()
      end,
    },
    'saadparwaiz1/cmp_luasnip',

    -- Snippet engine of buffer words
    'hrsh7th/cmp-buffer',
    { -- AI assist for completion
      'tzachar/cmp-tabnine',
      build = './install.sh',
      dependencies = { 'hrsh7th/nvim-cmp' },
      config = function ()
        local tabnine = require('cmp_tabnine.config')

        tabnine:setup({
          max_lines = 1000,
          max_num_results = 20,
          sort = true,
          run_on_every_keystroke = true,
          snippet_placeholder = '..',
          ignored_file_types = {
            -- default is not to ignore
            -- uncomment to ignore in lua:
            -- lua = true
          },
          show_prediction_strength = false,
          min_percent = 0
        })
      end
    },

    'onsails/lspkind.nvim',
  },
  config = function()
    local cmp = require('cmp')
    local luasnip = require('luasnip')
    local lspkind = require('lspkind')
    local cap = vim.lsp.protocol.make_client_capabilities()

    -- Set completeopt to have a better completion experience
    vim.o.completeopt = 'menuone,noselect'

    cap = require('cmp_nvim_lsp').default_capabilities(cap)

    cmp.setup {
      preselect = cmp.PreselectMode.None,
      completion = { keyword_length = 1, },
      performance = { fetching_timeout = 2000, },
      formatting = {
        format = lspkind.cmp_format({
          -- Reference: https://github.com/onsails/lspkind.nvim
          mode = 'symbol_text', -- show only symbol annotations
          maxwidth = 65, -- prevent the popup from showing more than provided characters (e.g 50 will not show more than 50 characters)
          ellipsis_char = '...', -- when popup menu exceed maxwidth, the truncated part would show ellipsis_char instead (must define maxwidth first)
          show_labelDetails = true, -- show labelDetails in menu. Disabled by default
          -- Debug purpose: show source name
          before = function(entry, vim_item)
            vim_item.menu = entry.source.name
                        return vim_item
          end,
          -- before = function(entry, vim_item)
          --   local source = entry.source.name == 'minuet' and 'Ollama' or entry.source.name
          --   vim_item.menu = '' .. source .. ']'
          --   return vim_item
          -- end,
          symbol_map = {
            Codeium = "",
          }
        })
      },
      snippet = {
        expand = function(args)
          luasnip.lsp_expand(args.body)
        end,
      },
      mapping = {
        ["<Tab>"] = cmp.mapping(function(fallback)
          if cmp.visible() then
            cmp.select_next_item()
          elseif luasnip.expand_or_jumpable() then
            luasnip.expand_or_jump()
          else
            fallback()
          end
        end, { "i", "s" }),

        ["<S-Tab>"] = cmp.mapping(function(fallback)
          if cmp.visible() then
            cmp.select_prev_item()
          elseif luasnip.jumpable(-1) then
            luasnip.jump(-1)
          else
            fallback()
          end
        end, { "i", "s" }),

        ['<C-p>'] = cmp.mapping(function(fallback)
          if cmp.visible() then
            require('core.ai-completion').close_menu()
          else
            require('core.ai-completion').open_menu()
          end
        end, { "i", "s" }),

        ['<C-e>'] = cmp.mapping(function(fallback)
          if cmp.visible() then
            require('core.ai-completion').close_menu()
          else
            fallback()
          end
        end, { "i", "s" }),

        ['<cr>'] = cmp.mapping.confirm {
          behavior = cmp.ConfirmBehavior.Replace,
          -- Let the replace work only the menu item was selected
          select = false,
        },
      },
      sources = {
        {
          name = 'minuet',
          keyword_pattern = [[\S\+]],
          keyword_length = 1,
          -- Minuet also returns full suggestions; reserve those for virtual text.
          entry_filter = function(entry)
            local item = entry:get_completion_item()
            local text = (item.textEdit and item.textEdit.newText) or item.insertText or item.label
            return not text:find('[\r\n]')
          end,
        },
        { name = 'nvim_lsp' },
        { name = 'luasnip' },
        { name = 'buffer' },
      },
    }

    vim.lsp.config("*", {
      capabilities = cap,
    })
  end,
}
