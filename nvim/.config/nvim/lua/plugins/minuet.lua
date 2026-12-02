return {
  "milanglacier/minuet-ai.nvim",
  enabled = false,
  -- Set up before FileType so the initial buffer also gets auto triggering.
  lazy = false,
  opts = {
    provider = "openai_compatible",
    n_completions = 1,
    context_window = 8000,
    debounce = 300,
    throttle = 1000,
    request_timeout = 5,
    enable_predicates = {
      function()
        return vim.g.ai_completion_enabled ~= false and vim.bo.buftype == ""
      end,
    },
    virtualtext = {
      auto_trigger_ft = { "*" },
      auto_trigger_ignore_ft = { "help", "gitcommit", "gitrebase" },
      keymap = { dismiss = "<C-]>" },
    },
    provider_options = {
      openai_compatible = {
        name = "CLIProxyAPI",
        end_point = vim.env.AI_COMPLETION_ENDPOINT or "http://127.0.0.1:8317/v1/chat/completions",
        api_key = function()
          if vim.env.LOCAL_AI_PROXY_TOKEN then
            return vim.env.LOCAL_AI_PROXY_TOKEN
          end
          local path = vim.fn.expand("~/.local/share/cliproxyapi/client-token")
          if vim.fn.filereadable(path) == 1 then
            return vim.trim(vim.fn.readfile(path)[1] or "")
          end
          return ""
        end,
        model = "gpt-6-luna",
        stream = true,
        optional = { reasoning_effort = "none", max_completion_tokens = 128 },
      },
    },
  },
  config = function(_, opts)
    require("minuet").setup(opts)
    vim.keymap.set("i", "<Tab>", function()
      local action = require("minuet.virtualtext").action
      if action.is_visible() then
        vim.schedule(action.accept)
        return ""
      end
      return "\t"
    end, { expr = true, silent = true, desc = "Accept AI suggestion or Tab" })
    vim.keymap.set("i", "<C-j>", function()
      return require("config.ai_completion").accept_word()
    end, { expr = true, replace_keycodes = false, silent = true, desc = "Accept AI suggestion word" })
  end,
}
