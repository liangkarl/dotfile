
return {
  {
    "milanglacier/minuet-ai.nvim",
    dependencies = { "hrsh7th/nvim-cmp" },
    config = function()
      require("minuet").setup({
        provider = "openai_fim_compatible",
        n_completions = 3,
        context_window = 512,
        context_ratio = 0.75,
        debounce = 300,
        throttle = 1000,
        request_timeout = 10,
        -- notify = "debug",
        add_single_line_entry = true,
        enable_predicates = {
          function()
            return require('core.ai-completion').allow_cmp()
          end,
        },

        virtualtext = {
          auto_trigger_ft = {},
          show_on_completion_menu = false,
          keymap = {
            accept = "<A-a>",
            next = "<A-]>",
            prev = "<A-[>",
            dismiss = "<A-e>",
          },
        },

        provider_options = {
          openai_fim_compatible = {
            api_key = function() return "ollama" end,
            name = "Ollama",
            end_point = "http://localhost:11434/v1/completions",
            model = "deepseek-coder-5.7b-q5-fim:latest",
            stream = true,
            optional = {
              max_tokens = 64,
              temperature = 0.4,
            },
          },
        },
        presets = {
          codegemma_2b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "codegemma-2b-q6-fim:latest",
                optional = { max_tokens = 64 },
              },
            },
          },
          qwen_1_5b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "qwen2.5-coder-1.5b-q6-fim:latest",
                optional = { max_tokens = 64 },
              },
            },
          },
          qwen_3b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "qwen2.5-coder-3b-q6-fim:latest",
                optional = { max_tokens = 64 },
              },
            },
          },
          wisp_1_5b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "wisp-2.1-1.5b-pro-q6-fim:latest",
                optional = { max_tokens = 64 },
              },
            },
          },
          deepseek_5_7b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "deepseek-coder-5.7b-q5-fim:latest",
                optional = { max_tokens = 64 },
              },
            },
          },
          mellum_4b = {
            request_timeout = 1.5,
            provider_options = {
              openai_fim_compatible = {
                model = "mellum-4b-dpo-q5-fim:latest",

                optional = { max_tokens = 64 },
              },
            },
          },
          multiline = {
            request_timeout = 5,
            provider_options = {
              openai_fim_compatible = { optional = { max_tokens = 256 } },
            },
          },
        },
      })

      local cmp = require("cmp")
      local source = require("minuet.cmp"):new()
      local complete = source.complete
      source.complete = function(self, params, callback)
        local prefix = params.context.cursor_before_line:sub(params.offset)
        complete(self, params, function(response)
          if not require('core.ai-completion').allow_cmp(params.context.option.reason == 'manual') then
            callback()
            return
          end
          if response then
            -- FIM returns only the continuation; cmp matches and replaces the typed prefix.
            for _, item in ipairs(response.items) do
              item.label = prefix .. item.label
              item.insertText = item.label
            end
            response.isIncomplete = true
          end
          callback(response)
        end)
      end
      for _, registered in pairs(cmp.get_registered_sources()) do
        if registered.name == "minuet" then
          cmp.unregister_source(registered.id)
        end
      end
      cmp.register_source("minuet", source)
      require('core.ai-completion').setup()
    end,
  },
}
