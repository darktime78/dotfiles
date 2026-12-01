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
  vim.ui.select({ "statistics", "reset statistics", "empty the cache" }, { prompt = "ccache" }, function(choice)
    if choice == "statistics" then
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

return M
