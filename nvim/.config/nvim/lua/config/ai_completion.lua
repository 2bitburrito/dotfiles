local M = {}

function M.toggle()
  local opencode = require("opencode")
  opencode.toggle()
  if not opencode.get_config().completion.enabled then
    opencode.completion.reset()
  end
end

return M
