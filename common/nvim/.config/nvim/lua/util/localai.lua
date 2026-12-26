-- Local Qwen servers of arch-local-ai: ports, up/down state, running `localai`.
-- Works the same on the host and in the nvim-cpp container: there `localai` is a small
-- client that runs the command on the host through localai-ctl.service.
local M = {}
local uv = vim.uv or vim.loop

-- ---------------------------------------------------------------- ports
local function conf_value(key, pattern, default)
  local f = io.open(vim.fn.expand("~/.config/localai/localai.conf"), "r")
  if not f then
    return default
  end
  local val = default
  for line in f:lines() do
    local v = line:match("^%s*" .. key .. "%s*=%s*[\"']?(" .. pattern .. ")")
    if v then
      val = v
    end
  end
  f:close()
  return val
end

local function conf_port(key, default)
  return tonumber(conf_value(key, "%d+", default))
end

-- LOCALAI_FIM_URL / LOCALAI_URL (set by the container) win over localai.conf
local function endpoint(env, key, default)
  local u = os.getenv(env)
  if u and u ~= "" then
    local host, port = u:match("^https?://([^:/]+):(%d+)")
    if host then
      return (host == "localhost" and "127.0.0.1" or host), tonumber(port)
    end
  end
  return "127.0.0.1", conf_port(key, default)
end

M.fim_host, M.fim_port = endpoint("LOCALAI_FIM_URL", "FIM_PORT", 8012)
M.router_host, M.router_port = endpoint("LOCALAI_URL", "ROUTER_PORT", 8080)
M.fim_url = ("http://%s:%d"):format(M.fim_host, M.fim_port)
M.router_url = ("http://%s:%d"):format(M.router_host, M.router_port)

-- Mac Studio (`localai studio`, mac-studio-ai-server): chat and agents go to localai-studio,
-- which uses the Mac when it answers and the router above when it doesn't. Autocomplete
-- (fim) never goes there. In the container LOCALAI_URL still wins.
M.studio = { enabled = false }
if conf_value("STUDIO_ENABLED", "%d", "0") == "1" and (os.getenv("LOCALAI_URL") or "") == "" then
  local url = conf_value("STUDIO_URL", "[^\"' ]+", "")
  M.studio = {
    enabled = true,
    port = conf_port("STUDIO_PORT", 8090),
    url = url,
    host = url:match("^https?://([^:/]+)"),
    mac_port = tonumber(url:match("^https?://[^:/]+:(%d+)") or 4000),
  }
end
-- where chat requests go: localai-studio when the Mac Studio is on, else the router
M.chat_url = M.studio.enabled and ("http://127.0.0.1:%d"):format(M.studio.port) or M.router_url

-- ---------------------------------------------------------------- up / down
-- A TCP connect instead of curl: no process is started every few seconds.
M.state = { fim = false, router = false, mac = false }

local function probe(host, port, cb)
  local tcp, timer = uv.new_tcp(), uv.new_timer()
  local done = false
  local function finish(ok)
    if done then
      return
    end
    done = true
    timer:stop()
    timer:close()
    if not tcp:is_closing() then
      tcp:close()
    end
    cb(ok)
  end
  timer:start(1000, 0, function()
    finish(false)
  end)
  local ok = pcall(tcp.connect, tcp, host, port, function(err)
    finish(err == nil)
  end)
  if not ok then
    finish(false)
  end
end

-- what is probed and shown: the models picked in <leader>am (util/aimodels), by default the
-- local Qwen servers; a cloud endpoint is not probed
M.labels = { fim = "fim", router = "qwen" }

local function targets()
  local ok, t = pcall(function()
    return require("util.aimodels").targets()
  end)
  if ok then
    return t.fim, t.chat
  end
  return { label = "fim", host = M.fim_host, port = M.fim_port }, { label = "qwen", host = M.router_host, port = M.router_port }
end

function M.refresh(cb)
  local fim, chat = targets()
  M.labels = { fim = fim.label, router = chat.label }
  -- a TCP connect needs an address: with a host name in STUDIO_URL, localai-studio is probed
  local mac = M.studio.enabled and M.studio.host
  if mac and not mac:match("^%d+%.%d+%.%d+%.%d+$") then
    mac = "127.0.0.1"
  end
  local pending = mac and 3 or 2
  local function settle(key, up)
    M.state[key] = up
    pending = pending - 1
    if pending == 0 then
      vim.schedule(function()
        pcall(vim.cmd.redrawstatus)
        if cb then
          cb(M.state)
        end
      end)
    end
  end
  local function one(key, t)
    if not t.port then
      return settle(key, true) -- cloud endpoint
    end
    probe(t.host, t.port, function(up)
      settle(key, up)
    end)
  end
  one("fim", fim)
  one("router", chat)
  if mac then
    probe(mac, mac == "127.0.0.1" and M.studio.port or M.studio.mac_port, function(up)
      settle("mac", up)
    end)
  end
end

function M.start_polling(ms)
  if M._timer then
    return
  end
  M._timer = uv.new_timer()
  M._timer:start(0, ms or 15000, function()
    M.refresh()
  end)
end

-- statusline: 󰚩 fim● qwen●  (or the picked models' names) green = both up, yellow = one,
-- grey = none
-- with the Mac Studio on: 󰚩 fim● qwen● mac●  (mac○: agents use the laptop's models)
function M.statusline()
  local s = ("󰚩 %s%s %s%s"):format(M.labels.fim, M.state.fim and "●" or "○", M.labels.router, M.state.router and "●" or "○")
  if M.studio.enabled then
    s = s .. (" mac%s"):format(M.state.mac and "●" or "○")
  end
  return s
end

function M.statusline_color()
  local n = (M.state.fim and 1 or 0) + (M.state.router and 1 or 0)
  return { fg = n == 2 and "#859900" or n == 1 and "#b58900" or "#586e75" }
end

-- ---------------------------------------------------------------- running localai
local function exe()
  if vim.fn.executable("localai") == 1 then
    return "localai"
  end
  local p = vim.fn.expand("~/.local/bin/localai")
  if vim.fn.executable(p) == 1 then
    return p
  end
  vim.notify("`localai` not found: install arch-local-ai on the host", vim.log.levels.ERROR, { title = "LocalAI" })
end
M.exe = exe

-- short commands (start, stop, load …): result as a notification
function M.run(args, on_exit)
  local bin = exe()
  if not bin then
    return
  end
  vim.system(vim.list_extend({ bin }, args), { text = true }, function(r)
    local out = vim.trim((r.stdout or "") .. "\n" .. (r.stderr or "")):gsub("\27%[[%d;]*m", "")
    vim.schedule(function()
      vim.notify(out ~= "" and out or ("localai " .. table.concat(args, " ")), r.code == 0 and vim.log.levels.INFO
        or vim.log.levels.WARN, { title = "LocalAI" })
      M.refresh()
      if on_exit then
        on_exit(r)
      end
    end)
  end)
end

-- long output (status, doctor, logs, bench): floating terminal, q closes it
function M.term(args)
  local bin = exe()
  if not bin then
    return
  end
  Snacks.terminal.open(vim.list_extend({ bin }, args), {
    auto_close = false,
    win = { style = "float", border = "rounded", title = " localai " .. table.concat(args, " ") .. " " },
  })
end

-- OpenCode needs the router: start the servers when it is down
function M.ensure_router()
  -- only when chat runs on the local Qwen router (another model picked: nothing to start)
  local ok, c = pcall(function()
    return require("util.aimodels").current()
  end)
  if ok and c.chat.p.id ~= "localai" then
    return
  end
  M.refresh(function(state)
    if not state.router then
      vim.notify("Router is down, starting the local servers…", vim.log.levels.INFO, { title = "LocalAI" })
      M.run({ "start" })
    end
  end)
end

-- ---------------------------------------------------------------- :LocalAI
local SUB = {
  status = {}, models = {}, devices = {}, doctor = {}, stop = {}, restart = {}, chat = {},
  start = { "dev", "battery" },
  load = { "qwen-agent", "qwen-chat", "qwen-code" },
  unload = { "qwen-agent", "qwen-chat", "qwen-code" },
  gpu = { "fim", "intel", "agent", "all", "off" },
  logs = { "router", "fim" },
  bench = { "agent", "chat", "fim" },
  model = { "list", "scan", "use", "search", "add", "remove", "sampling", "info" },
  studio = { "status", "test", "on", "off", "mode", "setup" },
}
local QUICK = { start = true, stop = true, restart = true, load = true, unload = true, chat = true }
local STUDIO_QUICK = { on = true, off = true, mode = true }

function M.command(args)
  if #args == 0 then
    args = { "status" }
  end
  if QUICK[args[1]] or (args[1] == "gpu" and args[2]) or (args[1] == "studio" and STUDIO_QUICK[args[2] or ""]) then
    M.run(args)
  else
    M.term(args)
  end
end

function M.setup()
  vim.api.nvim_create_user_command("LocalAI", function(o)
    M.command(o.fargs)
  end, {
    nargs = "*",
    desc = "Control the local Qwen servers (localai)",
    complete = function(lead, line)
      local words = vim.split(line, "%s+", { trimempty = true })
      local n = #words + (line:match("%s$") and 1 or 0)
      local list = n <= 2 and vim.tbl_keys(SUB) or (SUB[words[2]] or {})
      table.sort(list)
      return vim.tbl_filter(function(s)
        return s:find(lead, 1, true) == 1
      end, list)
    end,
  })
  M.start_polling(15000)
end

return M
