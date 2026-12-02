-- Debug with an arguments file: the program's arguments (and environment, working
-- directory) in a file instead of typing them on every F5.
--   F5 -> "GDB: Launch with arguments file"      <leader>dA: pick / edit / debug now
--
-- The file (default <project>/.debug-args, any file can be picked; remembered per project):
--   # comment
--   --input data/sample.txt --verbose     arguments; quotes keep spaces: "a b" 'c d'
--   --level 3                             several lines are joined
--   env NAME=value                        environment variable for the program
--   cwd build/debug                       working directory (relative: to the project)
-- ${root} is the project folder, ~ the home folder.
local M = {}

local state_file = vim.fn.stdpath("data") .. "/debug-args.json"

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Debug arguments" })
end

local function root()
  local ok, g = pcall(require, "util.gtest")
  return (ok and g.root()) or vim.uv.cwd()
end

local function read_state()
  local f = io.open(state_file)
  if not f then
    return {}
  end
  local ok, s = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and type(s) == "table" and s or {}
end

---The project's arguments file (remembered, else <root>/.debug-args)
function M.file(r)
  r = r or root()
  return read_state()[r] or (r .. "/.debug-args")
end

function M.set_file(path, r)
  r = r or root()
  local s = read_state()
  s[r] = vim.fn.fnamemodify(path, ":p")
  vim.fn.mkdir(vim.fs.dirname(state_file), "p")
  local f = assert(io.open(state_file, "w"))
  f:write(vim.json.encode(s))
  f:close()
end

---Split a line like a shell: spaces separate, "…" and '…' keep them, \ escapes
function M.split(line)
  local out, cur, i, quote, has = {}, {}, 1, nil, false
  while i <= #line do
    local c = line:sub(i, i)
    if quote then
      if c == quote then
        quote = nil
      elseif c == "\\" and quote == '"' and i < #line then
        i = i + 1
        cur[#cur + 1] = line:sub(i, i)
      else
        cur[#cur + 1] = c
      end
    elseif c == '"' or c == "'" then
      quote, has = c, true
    elseif c == "\\" and i < #line then
      i = i + 1
      cur[#cur + 1], has = line:sub(i, i), true
    elseif c:match("%s") then
      if #cur > 0 or has then
        out[#out + 1] = table.concat(cur)
      end
      cur, has = {}, false
    else
      cur[#cur + 1], has = c, true
    end
    i = i + 1
  end
  if #cur > 0 or has then
    out[#out + 1] = table.concat(cur)
  end
  return out
end

---Read an arguments file: { args = {…}, env = {…} | nil, cwd = string | nil }
function M.parse(path, r)
  r = r or root()
  local res = { args = {} }
  local function expand(s)
    return (s:gsub("%${root}", function()
      return r
    end):gsub("^~", vim.env.HOME or "~"))
  end
  for _, raw in ipairs(vim.fn.readfile(path)) do
    local line = vim.trim(raw)
    if line ~= "" and not line:match("^#") then
      local name, value = line:match("^env%s+([%w_]+)=(.*)$")
      local dir = line:match("^cwd%s+(.+)$")
      if name then
        res.env = res.env or {}
        res.env[name] = expand(vim.trim(value))
      elseif dir then
        dir = expand(vim.trim(dir))
        res.cwd = dir:sub(1, 1) == "/" and dir or (r .. "/" .. dir)
      else
        for _, a in ipairs(M.split(line)) do
          res.args[#res.args + 1] = expand(a)
        end
      end
    end
  end
  return res
end

local template = {
  "# Arguments for debugging (F5 -> \"GDB: Launch with arguments file\", <leader>dA).",
  "# One or more lines of arguments; quotes keep spaces: \"a b\" 'c d'.",
  "# env NAME=value sets a variable, cwd <dir> the working directory (relative: project).",
  "# ${root} = the project folder.",
  "",
  "",
}

---Open the file for editing (created with a short template when new)
function M.edit(path)
  path = path or M.file()
  if not vim.uv.fs_stat(path) then
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(template, path)
  end
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.bo.filetype = "conf"
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
end

---For the DAP configuration: the parsed file, or nil after opening a new one to fill in
function M.load()
  local path = M.file()
  if not vim.uv.fs_stat(path) then
    vim.schedule(function()
      M.edit(path)
      notify("new arguments file: write the arguments, save, then F5 again")
    end)
    return nil
  end
  local res = M.parse(path)
  notify(("%s: %s"):format(vim.fn.fnamemodify(path, ":~:."), #res.args > 0 and table.concat(res.args, " ") or "(no arguments)"))
  return res
end

---<leader>dA: debug now with the file, edit it, or pick another one
function M.menu()
  local path = M.file()
  local exists = vim.uv.fs_stat(path) ~= nil
  local items = {
    { "debug", "Debug now with " .. vim.fn.fnamemodify(path, ":~:.") .. (exists and "" or " (new)") },
    { "edit", "Edit " .. vim.fn.fnamemodify(path, ":~:.") },
    { "pick", "Use another file…" },
  }
  vim.ui.select(items, {
    prompt = "Debug arguments",
    format_item = function(it)
      return it[2]
    end,
  }, function(it)
    if not it then
      return
    end
    if it[1] == "edit" then
      M.edit(path)
    elseif it[1] == "pick" then
      vim.ui.input({ prompt = "Arguments file: ", default = path, completion = "file" }, function(p)
        if p and vim.trim(p) ~= "" then
          M.set_file(vim.trim(p))
          if vim.uv.fs_stat(vim.fn.fnamemodify(vim.trim(p), ":p")) then
            notify("arguments file: " .. vim.trim(p))
          else
            M.edit(vim.fn.fnamemodify(vim.trim(p), ":p"))
          end
        end
      end)
    else
      if not exists then
        return M.edit(path)
      end
      M.debug()
    end
  end)
end

---Start GDB with the program (CMake launch target) and the file's arguments
function M.debug(program)
  local dap = require("dap")
  local res = M.load()
  if not res then
    return
  end
  program = program or require("util.target").program_path()
  if not program then
    return
  end
  dap.run({
    name = "GDB: arguments file",
    type = "gdb",
    request = "launch",
    program = program,
    args = res.args,
    env = res.env,
    cwd = res.cwd or root(),
  })
end

---The DAP configuration for the F5 list. nvim-dap evaluates the fields in any order, so
---each reads the (small) file itself; only `program` reports it or opens a new one.
function M.dap_config(program)
  local function quiet()
    local path = M.file()
    return vim.uv.fs_stat(path) and M.parse(path) or nil
  end
  return {
    name = "GDB: Launch with arguments file (.debug-args, <leader>dA)",
    type = "gdb",
    request = "launch",
    program = function()
      if not M.load() then
        return require("dap").ABORT
      end
      return program()
    end,
    args = function()
      local r = quiet()
      return r and r.args or {}
    end,
    env = function()
      local r = quiet()
      return r and r.env or nil
    end,
    cwd = function()
      local r = quiet()
      return r and r.cwd or root()
    end,
  }
end

return M
