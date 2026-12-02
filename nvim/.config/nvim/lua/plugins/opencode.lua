return {
  "silvabyte/opencode.nvim",
  commit = "a40d5a4321ac",
  dependencies = { "nvim-lua/plenary.nvim" },
  event = "VeryLazy",
  opts = {
    server = { auto_start = false }, -- Use the existing V2 shared service.
    model = { provider = "openai", model_id = "gpt-6-luna" },
    completion = {
      auto_trigger = true,
      debounce = 200,
      accept_key = "<Tab>",
      dismiss_key = "<C-]>",
    },
    context = { use_treesitter = false, include_imports = false, max_tokens = 2000 },
    session = { auto_cleanup = false }, -- The V2 adapter cleans up only its own sessions.
    ui = { loading_indicator = "eol", loading_delay = 100 },
    voice = { enabled = false },
  },
  config = function(_, opts)
    require("config.opencode_completion_v2").setup()
    require("opencode").setup(opts)
    require("opencode.server").start()
    -- Upstream hardcodes Ctrl-] as a manual trigger after setting dismiss_key.
    vim.keymap.set("i", "<C-]>", function()
      require("opencode.completion").reset()
    end, { silent = true, desc = "Dismiss AI suggestion" })
    vim.keymap.set("i", "<C-j>", function()
      local completion = require("opencode.completion")
      if completion.has_suggestion() then
        completion.accept_word()
        return ""
      end
      return "<C-j>"
    end, { expr = true, silent = true, desc = "Accept AI suggestion word or newline" })
  end,
}
