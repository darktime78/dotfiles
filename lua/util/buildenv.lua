-- Builds that don't freeze the system, with an adjustable load (bin/build-limit):
--   * the shims dir (cmake ctest ninja make -> build-limit) goes first in Neovim's PATH,
--     so cmake-tools, <leader>tg, <leader>tC and :CppInit builds run with the load profile
--     (jobs, nice, and on Linux a systemd scope with CPU and memory limits)
--   * :BuildLoad [low|medium|high|max|jobs N|auto] / <leader>mL switch it; the terminal's
--     `build-load` is the same setting (~/.config/build-load), it applies from the next build
--   * ccache: launcher for every configure (build-limit; also old build folders), its config
--     ~/.config/ccache/ccache.conf, statistics on <leader>mC; mold (or lld) as linker
-- Launchers and LDFLAGS are read when a build folder is first configured: rm -rf it once.
local M = {}

local bin = vim.fn.stdpath("config") .. "/bin"
local shims = (vim.env.XDG_DATA_HOME or (vim.env.HOME .. "/.local/share")) .. "/build-limit/shims"

local function prepend_path(dir)
  local path = vim.env.PATH or ""
  if not vim.tbl_contains(vim.split(path, ":", { plain = true }), dir) then
    vim.env.PATH = dir .. ":" .. path
  end
end

---Create the shims (symlinks to bin/build-limit); false where that can't work (Windows)
local function ensure_shims()
  local limiter = bin .. "/build-limit"
  if vim.fn.has("win32") == 1 or vim.fn.executable(limiter) == 0 then
    return false
  end
  vim.fn.mkdir(shims, "p")
  for _, tool in ipairs({ "cmake", "ctest", "ninja", "make" }) do
    local link = shims .. "/" .. tool
    if vim.uv.fs_readlink(link) ~= limiter then
      os.remove(link)
      vim.uv.fs_symlink(limiter, link)
    end
  end
  return true
end

function M.setup()
  local env = vim.env
  prepend_path(bin) -- build-load, build-limit
  if ensure_shims() then
    prepend_path(shims)
  elseif (env.CMAKE_BUILD_PARALLEL_LEVEL or "") == "" then
    -- no limiter: at least fewer jobs (threads - 1, one per 2 GB)
    local gib = math.floor(vim.uv.get_total_memory() / 1073741824)
    env.CMAKE_BUILD_PARALLEL_LEVEL = tostring(math.max(1, math.min(vim.uv.available_parallelism() - 1, math.floor(gib / 2))))
  end
  if vim.fn.executable("ccache") == 1 then
    local conf = vim.env.HOME .. "/.config/ccache/ccache.conf"
    if (env.CCACHE_CONFIGPATH or "") == "" and vim.uv.fs_stat(conf) then
      env.CCACHE_CONFIGPATH = conf
    end
    for _, lang in ipairs({ "C", "CXX" }) do
      local var = "CMAKE_" .. lang .. "_COMPILER_LAUNCHER"
      if (env[var] or "") == "" then
        env[var] = "ccache"
      end
    end
  end
  if vim.fn.has("mac") == 0 and (env.LDFLAGS or "") == "" then
    if vim.fn.executable("mold") == 1 then
      env.LDFLAGS = "-fuse-ld=mold"
    elseif vim.fn.executable("ld.lld") == 1 then
      env.LDFLAGS = "-fuse-ld=lld"
    end
  end
end

---<leader>mC: ccache statistics, reset them, or empty the cache
function M.ccache()
  if vim.fn.executable("ccache") == 0 then
    return vim.notify("ccache is not installed: sudo pacman -S ccache", vim.log.levels.WARN, { title = "ccache" })
  end
  local function show(args, title)
    local r = vim.system(vim.list_extend({ "ccache" }, args), { text = true }):wait()
    vim.notify(vim.trim((r.stdout or "") .. (r.stderr or "")), r.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR, { title = title })
  end
  local status = M.status()
  vim.ui.select({ "statistics", "reset statistics", "empty the cache", "use ccache + mold in this build folder" }, {
    prompt = table.concat(status, "  "),
  }, function(choice)
    if choice == "use ccache + mold in this build folder" then
      local dir = M.current_dir()
      if dir then
        M.fix(dir)
      end
    elseif choice == "statistics" then
      show({ "--show-stats" }, "ccache")
    elseif choice == "reset statistics" then
      show({ "--zero-stats" }, "ccache")
    elseif choice == "empty the cache" and vim.fn.confirm("Empty the ccache cache?", "&Empty\n&Cancel", 2) == 1 then
      show({ "--clear" }, "ccache")
    end
  end)
end

---<leader>mR / :BuildTimes: the last build's time report (compile / link / other, by target,
---slowest files, ccache) in a split; q closes it
function M.times()
  local times = bin .. "/build-times"
  if vim.fn.executable(times) == 0 then
    return vim.notify("no " .. times, vim.log.levels.ERROR, { title = "Build times" })
  end
  local g = require("util.gtest")
  local root = g.root()
  local dir = root and g.build_dir(root) or nil
  local args = { times }
  if dir and vim.uv.fs_stat(dir .. "/.build-times.txt") then
    args[2] = dir
  elseif root then
    args[2] = root
  end
  local r = vim.system(args, { text = true }):wait()
  if r.code ~= 0 then
    return vim.notify(vim.trim(r.stderr or "no report"), vim.log.levels.WARN, { title = "Build times" })
  end
  vim.cmd("botright new")
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(vim.trim(r.stdout), "\n"))
  vim.bo[buf].buftype, vim.bo[buf].bufhidden, vim.bo[buf].modifiable = "nofile", "wipe", false
  vim.bo[buf].filetype = "buildtimes"
  vim.api.nvim_win_set_height(0, math.min(vim.api.nvim_buf_line_count(buf) + 1, math.floor(vim.o.lines * 0.6)))
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, nowait = true })
  -- headings and times stand out
  vim.fn.matchadd("Title", [[\v^(Build times.*|by target.*|slowest compiles|links|other steps.*)$]])
  vim.fn.matchadd("Number", [[\v\d+\.\d+ s]])
  vim.fn.matchadd("WarningMsg", [[\v^GoogleTest itself.*]])
end

---build-load with args; the result as a notification
local function build_load(args)
  if vim.fn.executable(bin .. "/build-load") == 0 then
    return vim.notify("no " .. bin .. "/build-load", vim.log.levels.ERROR, { title = "Build load" })
  end
  local r = vim.system(vim.list_extend({ bin .. "/build-load" }, args), { text = true }):wait()
  local out = vim.trim((r.stdout or "") .. (r.stderr or ""))
  vim.notify(out, r.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR, { title = "Build load" })
  return out
end

M.profiles = {
  { "low", "a quarter of the threads, nice 19, memory 40 % / 55 % — work while it builds" },
  { "medium", "half the threads, nice 10, memory 60 % / 75 % (default)" },
  { "high", "all threads but one, nice 5, memory 75 % / 85 %" },
  { "max", "every thread, no limits — when you are away" },
  { "jobs", "a fixed number of jobs (keeps the profile's limits)" },
  { "auto", "jobs from the profile again" },
}

---:BuildLoad [profile | jobs N | auto]; no argument: a list
function M.command(args)
  if #args > 0 then
    if args[1] == "auto" then
      return build_load({ "jobs", "auto" })
    end
    return build_load(args)
  end
  local now = vim.trim(vim.system({ bin .. "/build-load" }, { text = true }):wait().stdout or "")
  vim.ui.select(M.profiles, {
    prompt = now ~= "" and now or "Build load",
    format_item = function(p)
      return ("%-7s %s"):format(p[1], p[2])
    end,
  }, function(p)
    if not p then
      return
    end
    if p[1] == "jobs" then
      vim.ui.input({ prompt = "Jobs (of " .. vim.uv.available_parallelism() .. " threads): " }, function(n)
        if n and n:match("^%d+$") then
          build_load({ "jobs", n })
        end
      end)
    elseif p[1] == "auto" then
      build_load({ "jobs", "auto" })
    else
      build_load({ p[1] })
    end
  end)
end

-- ---------------------------------------------------------------- toolchain check -------
-- After a build: does this build folder use ccache and the fast linker (mold, else lld)?
-- Once per folder and session a note with the fix (:CppToolchain fix, <leader>mC).
-- Off: vim.g.cpp_toolchain_check = false.

local function read_cache(dir)
  local f = io.open(dir .. "/CMakeCache.txt")
  if not f then
    return nil
  end
  local cache = {}
  for line in f:lines() do
    local k, v = line:match("^([%w_]+):[%w_]+=(.*)$")
    if k then
      cache[k] = v
    end
  end
  f:close()
  return cache
end

---The fast linker this machine has: "mold", "lld" or nil (macOS: nil, ld64 is fine)
function M.fast_linker()
  if vim.fn.has("mac") == 1 then
    return nil
  end
  if vim.fn.executable("mold") == 1 then
    return "mold"
  end
  if vim.fn.executable("ld.lld") == 1 then
    return "lld"
  end
end

---The newest executable of a build folder (ELF), for its linker note
local function newest_exe(dir)
  local best, best_t
  for name, kind in vim.fs.dir(dir, {
    depth = 4,
    skip = function(d)
      local b = vim.fs.basename(d)
      return b ~= "CMakeFiles" and b ~= "_deps" and b ~= "Testing" and b:sub(1, 1) ~= "."
    end,
  }) do
    if kind == "file" and not name:match("%.%w+$") then
      local path = dir .. "/" .. name
      local st = vim.uv.fs_stat(path)
      if st and vim.fn.executable(path) == 1 and (not best_t or st.mtime.sec > best_t) then
        local f = io.open(path, "rb")
        local magic = f and f:read(4)
        if f then
          f:close()
        end
        if magic == "\127ELF" then
          best, best_t = path, st.mtime.sec
        end
      end
    end
  end
  return best
end

---Which linker linked the newest executable: "mold" | "lld" | "ld" | nil (unknown)
local function linked_with(dir)
  local exe = newest_exe(dir)
  if not exe or vim.fn.executable("readelf") == 0 then
    return nil, exe
  end
  local r = vim.system({ "readelf", "-p", ".comment", exe }, { text = true }):wait(5000)
  local out = (r.stdout or ""):lower()
  if out:find("mold", 1, true) then
    return "mold", exe
  elseif out:find("lld", 1, true) then
    return "lld", exe
  end
  return "ld", exe
end

---{ ccache = { ok, why }, linker = { ok, why, want } } for a configured build folder
function M.check(dir)
  local cache = read_cache(dir)
  if not cache then
    return nil
  end
  local res = {}
  local launcher = (cache.CMAKE_CXX_COMPILER_LAUNCHER or "") .. (cache.CMAKE_C_COMPILER_LAUNCHER or "")
  if vim.fn.executable("ccache") == 0 then
    res.ccache = { ok = false, why = "ccache is not installed (sudo pacman -S ccache)", installed = false }
  elseif launcher:find("ccache", 1, true) then
    res.ccache = { ok = true }
  else
    res.ccache = { ok = false, why = "ccache is not used by this build folder", installed = true }
  end
  local want = M.fast_linker()
  if vim.fn.has("mac") == 1 then
    res.linker = { ok = true }
  elseif not want then
    res.linker = { ok = false, why = "mold is not installed (sudo pacman -S mold)", installed = false }
  else
    local flags = (cache.CMAKE_EXE_LINKER_FLAGS or "") .. " " .. (cache.CMAKE_SHARED_LINKER_FLAGS or "")
    local by_flag = flags:match("%-fuse%-ld=(%w+)") or ((cache.CMAKE_LINKER_TYPE or ""):lower() ~= "" and (cache.CMAKE_LINKER_TYPE):lower())
    local used, exe = linked_with(dir)
    used = used or by_flag
    if used == "mold" or used == "lld" or by_flag == "mold" or by_flag == "lld" then
      res.linker = { ok = true, used = used }
    else
      res.linker = {
        ok = false,
        want = want,
        installed = true,
        why = ("%s is not used by this build folder (%s linked with %s)"):format(want, exe and vim.fs.basename(exe) or "it", used or "the default linker"),
      }
    end
  end
  return res
end

local told = {}

---After a build: a note when ccache or the fast linker is missing (once per folder)
function M.check_after_build(dir)
  if vim.g.cpp_toolchain_check == false or not dir or told[dir] then
    return
  end
  local res = M.check(dir)
  if not res then
    return
  end
  local lines = {}
  local fixable = false
  for _, key in ipairs({ "ccache", "linker" }) do
    local r = res[key]
    if r and not r.ok then
      lines[#lines + 1] = "• " .. r.why
      fixable = fixable or r.installed
    end
  end
  told[dir] = true
  if #lines == 0 then
    return
  end
  if fixable then
    lines[#lines + 1] = "Fix: :CppToolchain fix (reconfigures " .. vim.fn.fnamemodify(dir, ":~:.") .. ", keeps its options)"
  end
  lines[#lines + 1] = "Status: <leader>mC · off: vim.g.cpp_toolchain_check = false"
  vim.notify(table.concat(lines, "\n"), vim.log.levels.WARN, { title = "Build: ccache / mold" })
end

---Reconfigure a build folder with ccache and the fast linker, keeping its cache options
function M.fix(dir, on_done)
  local cache = read_cache(dir)
  if not cache then
    return vim.notify("not configured: " .. dir, vim.log.levels.WARN, { title = "Build: ccache / mold" })
  end
  local args = { "cmake", dir }
  if vim.fn.executable("ccache") == 1 then
    vim.list_extend(args, { "-DCMAKE_C_COMPILER_LAUNCHER=ccache", "-DCMAKE_CXX_COMPILER_LAUNCHER=ccache" })
  end
  local want = M.fast_linker()
  if want then
    for _, kind in ipairs({ "EXE", "SHARED", "MODULE" }) do
      local key = "CMAKE_" .. kind .. "_LINKER_FLAGS"
      local old = vim.trim((cache[key] or ""):gsub("%-fuse%-ld=%S+", ""))
      args[#args + 1] = "-D" .. key .. "=" .. vim.trim(old .. " -fuse-ld=" .. want)
    end
  end
  vim.notify("reconfigure " .. vim.fn.fnamemodify(dir, ":~:.") .. " …", vim.log.levels.INFO, { title = "Build: ccache / mold" })
  vim.system(args, { text = true }, function(r)
    vim.schedule(function()
      told[dir] = nil
      if r.code ~= 0 then
        local out = ((r.stdout or "") .. (r.stderr or "")):gsub("%s+$", "")
        return vim.notify("reconfigure failed:\n" .. out:sub(-800), vim.log.levels.ERROR, { title = "Build: ccache / mold" })
      end
      vim.notify(("done: %s%s. The next build compiles and links with them (once fully)."):format(
        vim.fn.executable("ccache") == 1 and "ccache" or "",
        want and ((vim.fn.executable("ccache") == 1 and " + " or "") .. want) or ""
      ), vim.log.levels.INFO, { title = "Build: ccache / mold" })
      if on_done then
        on_done()
      end
    end)
  end)
end

function M.current_dir()
  local g = require("util.gtest")
  local root = g.root()
  return root and g.build_dir(root) or nil
end

---Status lines for a build folder (also in <leader>mC)
function M.status(dir)
  dir = dir or M.current_dir()
  local res = dir and M.check(dir)
  if not res then
    return { "no configured build folder" }
  end
  local function line(name, r, ok_text)
    return (r.ok and "✓ " or "✗ ") .. name .. ": " .. (r.ok and ok_text or r.why)
  end
  return {
    vim.fn.fnamemodify(dir, ":~:."),
    line("ccache", res.ccache, "used"),
    line("linker", res.linker, (res.linker.used or "fast linker") .. " used"),
  }
end


---Configured build folders of a project (build/*, out/*, cmake-build-*, build itself)
function M.build_dirs(root)
  local dirs, seen = {}, {}
  local function add(d)
    d = vim.fs.normalize(d)
    if not seen[d] and vim.uv.fs_stat(d .. "/CMakeCache.txt") then
      seen[d] = true
      dirs[#dirs + 1] = d
    end
  end
  add(root .. "/build")
  for name, kind in vim.fs.dir(root) do
    if kind == "directory" and (name == "build" or name == "out" or name:match("^build[-_.]") or name:match("^cmake%-build")) then
      add(root .. "/" .. name)
      for sub, k2 in vim.fs.dir(root .. "/" .. name) do
        if k2 == "directory" and sub ~= "_deps" then
          add(root .. "/" .. name .. "/" .. sub)
        end
      end
    end
  end
  table.sort(dirs)
  return dirs
end

---Dashboard button / :CppToolchain project: ccache + mold for every build folder of the
---current project — status, fix all or one, install what is missing
function M.project_menu()
  local g = require("util.gtest")
  local root = g.root_dir(vim.uv.cwd()) or g.root()
  local title = { title = "Build tools: ccache + mold" }
  if not root then
    return vim.notify("not in a CMake project", vim.log.levels.WARN, title)
  end
  local linker = M.fast_linker()
  local missing = {}
  if vim.fn.executable("ccache") == 0 then
    missing[#missing + 1] = "ccache"
  end
  if vim.fn.has("mac") == 0 and not linker then
    missing[#missing + 1] = "mold"
  end
  local items, broken = {}, {}
  for _, dir in ipairs(M.build_dirs(root)) do
    local res = M.check(dir) or {}
    local bad = {}
    if res.ccache and not res.ccache.ok and res.ccache.installed then
      bad[#bad + 1] = "ccache"
    end
    if res.linker and not res.linker.ok and res.linker.installed then
      bad[#bad + 1] = res.linker.want or "linker"
    end
    local rel = dir:sub(#root + 2)
    if #bad > 0 then
      broken[#broken + 1] = dir
      items[#items + 1] = { kind = "fix", dir = dir, text = ("✗ %-22s needs %s"):format(rel, table.concat(bad, " + ")) }
    else
      local used = res.linker and res.linker.used or linker
      items[#items + 1] = { kind = "ok", dir = dir, text = ("✓ %-22s ccache + %s"):format(rel, used or "linker") }
    end
  end
  if #broken > 1 then
    table.insert(items, 1, { kind = "all", text = ("Use ccache + %s in all %d build folders that need it"):format(linker or "mold", #broken) })
  end
  if #missing > 0 then
    table.insert(items, 1, { kind = "install", text = "Install " .. table.concat(missing, " + ") .. " (sudo pacman -S --needed …, in a terminal)" })
  end
  if #items == 0 then
    return vim.notify(vim.fs.basename(root) .. " has no build folder yet: new ones get ccache + "
      .. (linker or "mold") .. " by themselves (CMake build: b)", vim.log.levels.INFO, title)
  end
  vim.ui.select(items, {
    prompt = ("%s: ccache + %s"):format(vim.fs.basename(root), linker or "mold"),
    format_item = function(it)
      return it.text
    end,
  }, function(it)
    if not it then
      return
    end
    if it.kind == "install" then
      local cmd = "sudo pacman -S --needed " .. table.concat(missing, " ")
      local ok = pcall(function()
        Snacks.terminal.open(cmd, { auto_close = false, win = { position = "bottom", height = 0.3 } })
      end)
      if not ok then
        vim.cmd("botright split | terminal " .. cmd)
      end
    elseif it.kind == "all" then
      local i = 0
      local function next_dir()
        i = i + 1
        if broken[i] then
          M.fix(broken[i], next_dir)
        end
      end
      next_dir()
    elseif it.kind == "fix" then
      M.fix(it.dir)
    else
      vim.notify(table.concat(M.status(it.dir), "\n"), vim.log.levels.INFO, title)
    end
  end)
end

---:CppToolchain [fix | project]
function M.toolchain(args)
  if args[1] == "project" then
    return M.project_menu()
  end
  local dir = M.current_dir()
  if args[1] == "fix" then
    if dir then
      M.fix(dir)
    end
    return
  end
  vim.notify(table.concat(M.status(dir), "\n"), vim.log.levels.INFO, { title = "Build: ccache / mold" })
end

return M
