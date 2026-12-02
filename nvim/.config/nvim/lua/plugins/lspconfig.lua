local venv = os.getenv("VIRTUAL_ENV")

local function hollywood_navigation(command, label)
  return function()
    local bufnr = vim.api.nvim_get_current_buf()
    local client = vim.lsp.get_clients({
      bufnr = bufnr,
      name = "hollywood_lsp",
    })[1]
    if not client then
      return vim.notify("Hollywood LSP not attached")
    end

    client:request("workspace/executeCommand", {
      command = command,
      arguments = {
        vim.lsp.util.make_position_params(0, client.offset_encoding),
      },
    }, function(err, locations)
      if err then
        return vim.notify(err.message, vim.log.levels.ERROR)
      end
      if not locations or #locations == 0 then
        return vim.notify("No Hollywood " .. label .. " found")
      end
      local items = {}
      for _, item in ipairs(vim.lsp.util.locations_to_items(locations, client.offset_encoding)) do
        items[#items + 1] = {
          file = item.filename,
          pos = { item.lnum, item.col - 1 },
          text = item.filename .. ":" .. item.lnum .. " " .. item.text,
        }
      end

      Snacks.picker({
        title = "Hollywood " .. label,
        items = items,
        format = "file",
        preview = "file",
        confirm = "jump",
      })
    end, bufnr)
  end
end

return {
  {
    "mrcjkb/rustaceanvim",
    opts = {
      server = {
        default_settings = {
          ["rust-analyzer"] = {
            cargo = { allFeatures = false },
          },
        },
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
    dependencies = {
      "mason-org/mason-lspconfig.nvim",
    },
    opts = {
      inlay_hints = {
        enabled = false,
      },
      init_options = {},
      servers = {
        clangd = {
          cmd = {
            "clangd",
            "--background-index",
            "--clang-tidy",
            "--header-insertion=iwyu",
            "--completion-style=detailed",
            "--function-arg-placeholders",
            "--fallback-style={BasedOnStyle: LLVM, IndentWidth: 4, ContinuationIndentWidth: 4, TabWidth: 4, UseTab: Never, BreakBeforeBraces: Attach, ColumnLimit: 80, PointerAlignment: Right}",
          },
        },
        tsserver = false,
        markdownlint = false,
        ts_ls = false,
        vtsls = {
          enabled = false,
          settings = {},
        },
        html = {},
        gopls = {
          gofumpt = false,
          codelenses = {
            gc_details = false,
            generate = true,
            regenerate_cgo = true,
            run_govulncheck = true,
            test = true,
            tidy = true,
            upgrade_dependency = true,
            vendor = true,
          },
          hints = {
            assignVariableTypes = true,
            compositeLiteralFields = true,
            compositeLiteralTypes = true,
            constantValues = true,
            functionTypeParameters = true,
            parameterNames = true,
            rangeVariableTypes = true,
          },
          analyses = {
            unusedparams = true,
            nilness = true,
          },
          staticcheck = true,
          usePlaceholders = true,
          completeUnimported = true,
        },
        postgres_lsp = {},
        hollywood_lsp = {
          mason = false,
          cmd = { vim.fn.expand("~/.local/bin/hollywood-lsp") },
          filetypes = { "go" },
          root_markers = { "go.work", "go.mod", ".git" },
          keys = {
            {
              "<leader>fa",
              hollywood_navigation("hollywood.goToReceiver", "receivers"),
              desc = "Hollywood receivers",
            },
            {
              "<leader>fs",
              hollywood_navigation("hollywood.goToSender", "senders"),
              desc = "Hollywood senders",
            },
          },
        },
        robotcode = {
          cmd = { "robotcode", "language-server" },
          filetypes = { "robot", "resource" },
          root_markers = { "robot.toml", "pyproject.toml", "Pipfile", ".git" },
          cmd_env = venv and { PYTHONPATH = string.gsub(vim.fn.glob(venv .. "/lib/python*/site-packages"), "\n", ":") }
            or nil,
          get_language_id = function(_, _)
            return "robotframework"
          end,
        },
      },
      settings = {
        autoformat = false,
        format_on_save = false,
        format_on_insert_leave = false,
        format_on_insert_enter = false,
        format_on_file_open = false,
        experimental_flat_config = true,
      },
    },
  },
  {
    "pmizio/typescript-tools.nvim",
    dependencies = { "nvim-lua/plenary.nvim", "neovim/nvim-lspconfig" },
    opts = {
      settings = {
        complete_function_calls = true,
        include_completions_with_insert_text = true,
      },
    },
    config = function(_, opts)
      require("typescript-tools").setup(opts)
    end,
  },
}
