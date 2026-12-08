-- OpenCode's own TUI, wherever you want it, in the project folder:
--   Neovim split   <leader>ot / <C-.>   (opencode.nvim, as before)
--   tmux pane      <leader>ov            beside Neovim's pane (inside tmux)
--   tmux window    <leader>oW            its own window "oc:<project>"
--   terminal       <leader>oE            a new terminal window ($TERMINAL, ghostty, alacritty,
--                                         kitty, foot, wezterm)
--   <leader>oO     a list of all of them plus the CodeCompanion chat (OpenCode over ACP)
-- An existing pane / window is brought forward instead of starting a second one.
-- OpenCode v2 shares one background service: <leader>oa, go, … reach the TUI wherever it
-- runs. The model picked in <leader>am goes along (OPENCODE_CONFIG).
local M = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "OpenCode" })
end

local function root()
  local ok, g = pcall(require, "util.gtest")
  return (ok and g.root()) or vim.uv.cwd()
end

-- the local router (arch-local-ai) when the chat model is the local Qwen
local function ensure_router()
  pcall(function()
    require("util.localai").ensure_router()
  end)
end

---Environment the TUI needs from Neovim (the picked model)
local function env_pairs()
  local out = {}
  for _, name in ipairs({ "OPENCODE_CONFIG" }) do
    if (vim.env[name] or "") ~= "" then
      out[name] = vim.env[name]
    end
  end
  return out
end

local function tmux(args)
  local r = vim.system(vim.list_extend({ "tmux" }, args), { text = true }):wait(5000)
  return r.code == 0, vim.trim(r.stdout or ""), vim.trim(r.stderr or "")
end

function M.in_tmux()
  return (vim.env.TMUX or "") ~= "" and vim.fn.executable("tmux") == 1
end

local function tmux_env_args()
  local args = {}
  for k, v in pairs(env_pairs()) do
    vim.list_extend(args, { "-e", k .. "=" .. v })
  end
  return args
end

---A tmux pane next to Neovim's (an existing OpenCode pane in this window is selected)
function M.tmux_pane()
  if not M.in_tmux() then
    return notify("not inside tmux: <leader>oE opens a terminal window, <leader>ot a split", vim.log.levels.WARN)
  end
  ensure_router()
  local own = vim.env.TMUX_PANE
  local list = { "list-panes", "-F", "#{pane_id} #{pane_current_command}" }
  if own then
    vim.list_extend(list, { "-t", own })
  end
  local ok, panes = tmux(list)
  if ok then
    for line in panes:gmatch("[^\n]+") do
      local id, cmd = line:match("^(%S+) (%S+)")
      if cmd == "opencode" and id ~= own then
        tmux({ "select-pane", "-t", id })
        return
      end
    end
  end
  local args = { "split-window", "-h", "-l", "40%", "-c", root() }
  if own then
    vim.list_extend(args, { "-t", own })
  end
  vim.list_extend(args, tmux_env_args())
  args[#args + 1] = "opencode"
  local okc, _, err = tmux(args)
  if not okc then
    notify("tmux: " .. err, vim.log.levels.ERROR)
  end
end

---Its own tmux window "oc:<project>" (selected when it exists)
function M.tmux_window()
  if not M.in_tmux() then
    return notify("not inside tmux: <leader>oE opens a terminal window, <leader>ot a split", vim.log.levels.WARN)
  end
  ensure_router()
  local r = root()
  local name = "oc:" .. vim.fs.basename(r)
  local ok, wins = tmux({ "list-windows", "-F", "#{window_id} #{window_name}" })
  if ok then
    for line in wins:gmatch("[^\n]+") do
      local id, wname = line:match("^(%S+) (.+)$")
      if wname == name then
        tmux({ "select-window", "-t", id })
        return
      end
    end
  end
  local args = { "new-window", "-n", name, "-c", r }
  vim.list_extend(args, tmux_env_args())
  args[#args + 1] = "opencode"
  local okc, _, err = tmux(args)
  if not okc then
    notify("tmux: " .. err, vim.log.levels.ERROR)
  end
end

-- how each terminal emulator starts a command in a folder
local terminals = {
  ghostty = function(dir, cmd)
    return vim.list_extend({ "ghostty", "--working-directory=" .. dir, "-e" }, cmd)
  end,
  alacritty = function(dir, cmd)
    return vim.list_extend({ "alacritty", "--working-directory", dir, "-e" }, cmd)
  end,
  kitty = function(dir, cmd)
    return vim.list_extend({ "kitty", "--directory", dir }, cmd)
  end,
  foot = function(dir, cmd)
    return vim.list_extend({ "foot", "-D", dir }, cmd)
  end,
  wezterm = function(dir, cmd)
    return vim.list_extend({ "wezterm", "start", "--cwd", dir, "--" }, cmd)
  end,
}

---The terminal emulator to use: $TERMINAL, else the first one installed
function M.terminal()
  local own = vim.env.TERMINAL and vim.fs.basename(vim.env.TERMINAL) or nil
  if own and vim.fn.executable(vim.env.TERMINAL) == 1 then
    return own
  end
  for _, name in ipairs({ "ghostty", "alacritty", "kitty", "foot", "wezterm" }) do
    if vim.fn.executable(name) == 1 then
      return name
    end
  end
end

---A new terminal window with OpenCode
function M.terminal_window()
  local term = M.terminal()
  if not term then
    return notify("no terminal emulator found (set $TERMINAL)", vim.log.levels.WARN)
  end
  ensure_router()
  local dir = root()
  local cmd = terminals[term] and terminals[term](dir, { "opencode" }) or { vim.env.TERMINAL or term, "-e", "opencode" }
  local env = vim.fn.environ()
  for k, v in pairs(env_pairs()) do
    env[k] = v
  end
  local ok, job = pcall(vim.fn.jobstart, cmd, { cwd = dir, detach = true, env = env })
  if not ok or job <= 0 then
    notify("could not start " .. term, vim.log.levels.ERROR)
  end
end

---<leader>oO: where to open OpenCode
function M.menu()
  local items = {
    { "split", "Neovim split (OpenCode TUI)  <leader>ot" },
    { "chat", "CodeCompanion chat (OpenCode over ACP)  <leader>Cc" },
  }
  if M.in_tmux() then
    table.insert(items, 2, { "pane", "tmux pane beside Neovim  <leader>ov" })
    table.insert(items, 3, { "window", "tmux window oc:" .. vim.fs.basename(root()) .. "  <leader>oW" })
  end
  local term = M.terminal()
  if term then
    table.insert(items, #items, { "term", "new " .. term .. " window  <leader>oE" })
  end
  vim.ui.select(items, {
    prompt = "Open OpenCode in",
    format_item = function(it)
      return it[2]
    end,
  }, function(it)
    if not it then
      return
    end
    if it[1] == "split" then
      ensure_router()
      require("snacks.terminal").toggle("opencode", { win = { position = "right", width = 0.4, enter = false } })
    elseif it[1] == "pane" then
      M.tmux_pane()
    elseif it[1] == "window" then
      M.tmux_window()
    elseif it[1] == "term" then
      M.terminal_window()
    else
      ensure_router()
      vim.cmd("CodeCompanionChat Toggle")
    end
  end)
end

return M
