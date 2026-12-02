-- Compatibility adapter for silvabyte/opencode.nvim's legacy HTTP client.
-- Keep its ghost-text UI and acceptance logic, but use V2's transient generate
-- endpoint: no agent loop, no growing message history, no separate OAuth proxy.
local M = {}
local sessions, cache = {}, {}
local current_job, generation = nil, 0
local healthy = false

local function api(method, path, body, callback, opts)
  opts = opts or {}
  local cmd = { "opencode", "api", method, path }
  if body then
    vim.list_extend(cmd, { "--data", vim.json.encode(body) })
  end
  return vim.system(cmd, { text = true, timeout = opts.timeout or 10000, cwd = opts.cwd }, function(result)
    vim.schedule(function()
      local ok, response = pcall(vim.json.decode, result.stdout or "")
      if result.code ~= 0 or (ok and response._tag) then
        callback(false, ok and response.message or vim.trim(result.stderr or "OpenCode API failed"))
      elseif result.stdout == "" then
        callback(true, {}) -- DELETE/PATCH return 204.
      elseif ok then
        callback(true, response.data or response)
      else
        callback(false, "Invalid OpenCode API response")
      end
    end)
  end)
end

local function cancel()
  generation = generation + 1
  if current_job then
    current_job:kill(15)
    current_job = nil
  end
end

function M.setup()
  local client = require("opencode.client")
  local config = require("opencode.config")
  local server = require("opencode.server")
  local completion = require("opencode.completion")
  local timer
  local upstream_reset = completion.reset
  completion.reset = function()
    if timer then
      timer:stop()
      timer:close()
      timer = nil
    end
    upstream_reset()
  end

  -- The CLI handles shared-service discovery and authentication; don't read or
  -- duplicate OpenCode's service registration or OAuth credentials in Neovim.
  server.start = function()
    api("get", "/api/info", nil, function(ok)
      healthy = ok
      if not ok then
        vim.notify("OpenCode completion: shared service unavailable", vim.log.levels.WARN)
      end
    end)
    return true
  end
  server.stop = function() end -- Never stop the user's shared service.
  server.is_running = function() return healthy end
  server.is_healthy = server.is_running
  server.get_url = function() return "OpenCode V2 shared service" end
  server.refresh_status = function(callback)
    api("get", "/api/info", nil, function(ok)
      healthy = ok
      if callback then callback(ok) end
    end)
  end
  client.cancel = cancel
  client.clear_cache = function() cache = {} end
  client.clear_session_pool = function()
    cancel()
    for _, session in pairs(sessions) do
      if session.id then
        -- Only remove sessions created by this adapter, not other OpenCode work.
        local cmd = { "opencode", "api", "delete", "/api/session/" .. session.id }
        vim.system(cmd, { text = true }):wait(2000)
      end
    end
    sessions = {}
  end

  client.get_completion = function(context, callback)
    cancel()
    local request_generation = generation
    local bufnr = vim.api.nvim_get_current_buf()
    local tick = vim.api.nvim_buf_get_changedtick(bufnr)
    local cursor = vim.api.nvim_win_get_cursor(0)
    local function valid()
      return generation == request_generation
        and vim.api.nvim_get_current_buf() == bufnr
        and vim.api.nvim_buf_is_valid(bufnr)
        and vim.api.nvim_buf_get_changedtick(bufnr) == tick
        and vim.deep_equal(vim.api.nvim_win_get_cursor(0), cursor)
        and vim.fn.mode():match("^[iR]") ~= nil
        and config.get_completion().enabled
    end
    local prompt = client._build_completion_prompt(context)
    local root = context.project_root or vim.fn.getcwd()
    local model = config.get_model()
    local key = vim.fn.sha256(root .. model.provider .. model.model_id .. prompt)
    if cache[key] and os.time() - cache[key].time < 30 then
      callback(true, cache[key].items)
      return
    end

    local function generate(session_id)
      if not valid() then return end
      current_job = api("post", "/api/session/" .. session_id .. "/generate", { prompt = prompt }, function(ok, response)
        if not valid() then return end
        current_job = nil
        if not ok then
          healthy = false
          -- Bounded failure: don't recursively recreate sessions/retry forever.
          require("opencode.utils").debug("V2 completion failed", { error = response })
          callback(false, response)
          return
        end
        healthy = true
        local text = response.text or ""
        -- Remove only Markdown wrappers, not meaningful code whitespace.
        text = text:gsub("^```[^\n]*\n", ""):gsub("\n```%s*$", "")
        local items = text ~= "" and { { text = text, type = "completion" } } or {}
        if vim.tbl_count(cache) >= 50 then cache = {} end
        cache[key] = { time = os.time(), items = items }
        callback(true, items)
      end, { cwd = root, timeout = 8000 })
    end

    local session = sessions[root]
    if session and session.id then
      generate(session.id)
    elseif not session then
      session = {}
      sessions[root] = session
      -- Session creation isn't cancelled when typing resumes, so its ID can be
      -- reused/cleaned up instead of leaking an abandoned session per keystroke.
      api("post", "/api/session", {
        title = "Neovim inline completion",
        agent = "nvim-completion",
        model = { providerID = model.provider, id = model.model_id, variant = "low" },
        location = { directory = root },
        permissions = { { action = "*", resource = "*", effect = "deny" } },
      }, function(ok, response)
        if not ok then
          sessions[root] = nil
          if valid() then callback(false, response) end
          return
        end
        session.id = response.id
        api("patch", "/api/session/" .. session.id, { archived = true }, function() end)
        generate(session.id)
      end, { cwd = root })
    end
  end

  -- Replace upstream's competing prefetch/autocomplete jobs with one debounced
  -- request. Cancel immediately on edits, movements, dismiss, or buffer leave.
  completion.setup_autocmds = function()
    local group = vim.api.nvim_create_augroup("OpenCodeCompletion", { clear = true })
    local function reset()
      completion.reset()
    end
    vim.api.nvim_create_autocmd({ "TextChangedI", "TextChangedP" }, {
      group = group,
      callback = function()
        reset()
        if not config.get_completion().enabled or not config.get_completion().auto_trigger then return end
        local bufnr = vim.api.nvim_get_current_buf()
        if vim.bo[bufnr].buftype ~= "" then return end
        timer = vim.defer_fn(function()
          timer = nil
          if vim.api.nvim_get_current_buf() == bufnr and vim.fn.mode():match("^[iR]") then
            completion.request()
          end
        end, config.get_completion().debounce)
      end,
    })
    vim.api.nvim_create_autocmd({ "InsertLeave", "BufLeave" }, { group = group, callback = reset })
    vim.api.nvim_create_autocmd("CursorMovedI", {
      group = group,
      callback = function()
        if not completion.has_suggestion() then cancel() end
      end,
    })
    completion._setup_keymaps()
  end
end

return M
