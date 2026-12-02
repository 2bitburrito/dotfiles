return {
  "MeanderingProgrammer/render-markdown.nvim",
  dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-mini/mini.nvim" }, -- if you use the mini.nvim suite
  ---@module 'render-markdown'
  ---@type render.md.UserConfig
  opts = {},
  config = function(_, opts)
    local markdown = require("render-markdown")
    markdown.setup(opts)
    -- Newer Snacks expects render(), which this installed renderer lacks.
    -- Keep normal document rendering and use Snacks highlighting for previews.
    if type(markdown.render) ~= "function" then
      markdown.render = function(preview)
        require("snacks.picker.util.markdown").render_fallback(preview.buf)
      end
    end
  end,
}
