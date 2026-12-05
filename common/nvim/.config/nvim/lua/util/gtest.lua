-- CMake project setup for clangd and GoogleTest (neotest-gtest), without manual steps:
--   * first C/C++ file of an unconfigured CMake project -> `cmake --preset debug` once in
--     the background, then clangd restarts (correct C++20 flags and include paths)
--   * opening a test file of a built project -> its tests are mapped to the test
--     executable (neotest-gtest :ConfigureGtestAll, via ctest)
--   * <leader>tg -> configure + build + map in one go (run it after adding test files)
-- Off: vim.g.cmake_auto_configure = false (options.lua).
local M = {}

local done = {} -- per root: auto-configure / auto-map already tried this session

-- directories that never hold the project's own tests: build trees (GoogleTest's sources
-- and its 2500 self-tests sit in build/*/_deps), vendored code, tool caches
local skip_dirs = {
  build = true, out = true, _deps = true,
  third_party = true, ["3rdparty"] = true, thirdparty = true, external = true, extern = true,
  vendor = true, deps = true, subprojects = true, node_modules = true, venv = true,
}

---neotest discovery filter (neotest-gtest filter_dir): false = don't search this directory
---@param name string
---@param rel_path string relative to root
---@param root string
function M.filter_dir(name, rel_path, root)
  if skip_dirs[name] or name:match("^build[-_.]") or name:match("^cmake%-build") then
    return false
  end
  -- a build directory with any other name
  return vim.uv.fs_stat(root .. "/" .. rel_path .. "/CMakeCache.txt") == nil
end

local test_ext = { cpp = true, cppm = true, cc = true, cxx = true, ["c++"] = true } -- as neotest-gtest

local test_files_cache = {} -- root -> { at, files } (M.discovered)

---Has this build folder registered tests (CTestTestfile.cmake)? Top level first, then a
---short walk that skips _deps and CMakeFiles (a `**` glob there took 170 ms and more,
---on the main loop, when the first file opens)
function M.has_tests(dir)
  if vim.uv.fs_stat(dir .. "/CTestTestfile.cmake") then
    return true
  end
  if not vim.uv.fs_stat(dir) then
    return false
  end
  for name, kind in vim.fs.dir(dir, {
    depth = 4,
    skip = function(d)
      local base = vim.fs.basename(d)
      return base ~= "_deps" and base ~= "CMakeFiles" and base ~= "Testing" and base:sub(1, 1) ~= "."
    end,
  }) do
    if kind == "file" and vim.fs.basename(name) == "CTestTestfile.cmake" then
      return true
    end
  end
  return false
end

---The project's GoogleTest files (test_*.cpp / *_test.cpp outside build and vendor dirs)
---@param root string
---@return string[]
function M.test_files(root)
  local files = {}
  for name, kind in vim.fs.dir(root, {
    depth = 8,
    skip = function(rel)
      return not rel:match("^%.") and M.filter_dir(vim.fs.basename(rel), rel, root)
    end,
  }) do
    local base = vim.fs.basename(name)
    local stem, ext = base:match("^(.*)%.([^.]+)$")
    if kind == "file" and test_ext[ext] and (base:match("^test_") or stem:match("_test$")) then
      files[#files + 1] = root .. "/" .. name
    end
  end
  return files
end

---Top-level CMake project of a directory: the outermost CMakeLists.txt above it, not
---above the repository top (a .git directory; a submodule's .git file doesn't stop it).
---Folders between may have no CMakeLists.txt (root/sources/module1 with add_subdirectory).
---@param dir string
---@return string?
function M.root_dir(dir)
  local found = vim.fs.find("CMakeLists.txt", { upward = true, path = dir })[1]
  if not found then
    return nil
  end
  local root = vim.fs.dirname(found)
  local function repo_top(d)
    local st = vim.uv.fs_stat(d .. "/.git")
    return st and st.type == "directory"
  end
  while not repo_top(root) do
    local up = vim.fs.dirname(root)
    if up == root then
      break
    end
    local hit = vim.fs.find(function(name, path)
      return name == "CMakeLists.txt" or (name == ".git" and repo_top(path))
    end, { upward = true, path = up })[1]
    if not hit or vim.fs.basename(hit) ~= "CMakeLists.txt" then
      -- no CMakeLists.txt up to the repository top: the current one is the project
      if hit and vim.uv.fs_stat(vim.fs.dirname(hit) .. "/CMakeLists.txt") then
        root = vim.fs.dirname(hit)
      end
      break
    end
    root = vim.fs.dirname(hit)
  end
  return vim.uv.fs_realpath(root) or root
end

---Top-level CMake project of a file (default: the current buffer; from the test summary,
---a terminal, … the cwd)
---@param path string?
---@return string?
function M.root(path)
  local dir
  if path then
    dir = vim.fs.dirname(vim.fn.fnamemodify(path, ":p"))
  else
    local name = vim.api.nvim_buf_get_name(0)
    if vim.bo.buftype == "" and name ~= "" then
      dir = vim.fs.dirname(vim.fn.fnamemodify(name, ":p"))
    else
      dir = vim.uv.cwd()
    end
  end
  return M.root_dir(dir)
end

---neotest-gtest root: the top-level CMake project, else the usual markers
function M.test_root(dir)
  local r = M.root_dir(dir)
  if r then
    return r
  end
  local ok, lib = pcall(require, "neotest.lib")
  return ok and lib.files.match_root_pattern("compile_commands.json", "compile_flags.txt", ".git")(dir) or nil
end

-- ---------------------------------------------------------------- presets ---------------

local function read_json(path)
  local f = io.open(path)
  if not f then
    return nil
  end
  local text = f:read("*a")
  f:close()
  local ok, json = pcall(vim.json.decode, text)
  return ok and type(json) == "table" and json or nil
end

---CMakePresets.json + CMakeUserPresets.json and the files they include
local function preset_files(root)
  local out, seen = {}, {}
  local function add(path)
    if seen[path] then
      return
    end
    seen[path] = true
    local json = read_json(path)
    if not json then
      return
    end
    out[#out + 1] = json
    for _, inc in ipairs(json.include or {}) do
      add(inc:sub(1, 1) == "/" and inc or vim.fs.normalize(vim.fs.dirname(path) .. "/" .. inc))
    end
  end
  add(root .. "/CMakePresets.json")
  add(root .. "/CMakeUserPresets.json")
  return out
end

---@return table<string, table> by_name, table[] in file order
local function all_presets(root, kind)
  local by_name, order = {}, {}
  for _, json in ipairs(preset_files(root)) do
    for _, p in ipairs(json[kind] or {}) do
      if type(p) == "table" and p.name and not by_name[p.name] then
        by_name[p.name] = p
        order[#order + 1] = p
      end
    end
  end
  return by_name, order
end

---A preset field, following "inherits"
local function field(by_name, p, key, depth)
  depth = depth or 0
  if p[key] ~= nil or depth > 16 then
    return p[key]
  end
  local inherits = type(p.inherits) == "string" and { p.inherits } or p.inherits or {}
  for _, name in ipairs(inherits) do
    if by_name[name] then
      local v = field(by_name, by_name[name], key, depth + 1)
      if v ~= nil then
        return v
      end
    end
  end
end

function M.has_presets(root)
  return vim.uv.fs_stat(root .. "/CMakePresets.json") ~= nil or vim.uv.fs_stat(root .. "/CMakeUserPresets.json") ~= nil
end

---Configure presets one can pick (not hidden; `cmake --list-presets` decides when it can,
---so "condition" is honoured too)
---@return table[] presets ({ name, displayName, … })
function M.configure_presets(root)
  local _, order = all_presets(root, "configurePresets")
  local visible = vim.tbl_filter(function(p)
    return not p.hidden
  end, order)
  local ok, res = pcall(function()
    return vim.system({ "cmake", "--list-presets=configure" }, { cwd = root, text = true }):wait(5000)
  end)
  if ok and res.code == 0 then
    local listed = {}
    for name in (res.stdout or ""):gmatch('\n%s+"([^"]+)"') do
      listed[name] = true
    end
    if next(listed) then
      visible = vim.tbl_filter(function(p)
        return listed[p.name]
      end, visible)
    end
  end
  return visible
end

---binaryDir of a configure preset, expanded (nil if it has none or uses $env{…})
function M.preset_binary_dir(root, name)
  local by_name = all_presets(root, "configurePresets")
  local p = by_name[name]
  local dir = p and field(by_name, p, "binaryDir")
  if type(dir) ~= "string" then
    return nil
  end
  local vars = {
    sourceDir = root,
    presetName = name,
    sourceDirName = vim.fs.basename(root),
    sourceParentDir = vim.fs.dirname(root),
  }
  dir = dir:gsub("%${(%w+)}", function(v)
    return vars[v]
  end)
  if dir:find("%$") then
    return nil
  end
  if dir:sub(1, 1) ~= "/" then
    dir = root .. "/" .. dir
  end
  return vim.fs.normalize(dir)
end

---The build preset that goes with a configure preset (same name first)
function M.build_preset_for(root, conf)
  local by_name, order = all_presets(root, "buildPresets")
  local function fits(b)
    return b and not b.hidden and field(by_name, b, "configurePreset") == conf
  end
  if fits(by_name[conf]) then
    return conf
  end
  for _, b in ipairs(order) do
    if fits(b) then
      return b.name
    end
  end
end

local state_file = vim.fn.stdpath("state") .. "/cpp-presets.json"

---Remember the configure preset chosen for a project (also used by <leader>tC, :CppInit)
function M.remember_preset(root, name)
  local state = read_json(state_file) or {}
  if state[root] == name then
    return
  end
  state[root] = name
  local f = io.open(state_file, "w")
  if f then
    f:write(vim.json.encode(state))
    f:close()
  end
end

---cmake-tools' config when it manages this project (without loading the plugin)
local function cmake_tools(root)
  local cmake = package.loaded["cmake-tools"]
  if type(cmake) == "table" and cmake.get_config then
    local okc, cfg = pcall(cmake.get_config)
    if okc and cfg and tostring(cfg.cwd) == root then
      return cfg, cmake
    end
  end
end

---The configure preset in use: cmake-tools' one, the remembered one, "debug", or the only
---one. nil: no presets, or one has to be picked (M.ensure_preset asks).
function M.preset(root)
  if not M.has_presets(root) then
    return nil
  end
  local by_name, order = all_presets(root, "configurePresets")
  local cfg = cmake_tools(root)
  local state = read_json(state_file) or {}
  for _, name in ipairs({ cfg and cfg.configure_preset or false, state[root] or false, "debug" }) do
    if name and by_name[name] and not by_name[name].hidden then
      return name
    end
  end
  local visible = vim.tbl_filter(function(p)
    return not p.hidden
  end, order)
  return #visible == 1 and visible[1].name or nil
end

---Use a configure preset for this project: remembered, and cmake-tools follows it
function M.use_preset(root, name)
  M.remember_preset(root, name)
  local cfg = cmake_tools(root)
  if cfg then
    cfg.configure_preset = name
    cfg.build_preset = M.build_preset_for(root, name) or cfg.build_preset
  end
end

---Pick a configure preset from a list; on_pick(name) (not called when cancelled)
function M.pick_preset(root, on_pick)
  local list = M.configure_presets(root)
  if #list == 0 then
    return vim.notify("no configure presets in " .. root, vim.log.levels.WARN, { title = "CMake" })
  end
  vim.ui.select(list, {
    prompt = "CMake configure preset for " .. vim.fs.basename(root),
    format_item = function(p)
      return p.displayName and (p.name .. "  –  " .. p.displayName) or p.name
    end,
  }, function(choice)
    if choice then
      M.use_preset(root, choice.name)
      on_pick(choice.name)
    end
  end)
end

---cb(preset): the preset in use; asks when the project has presets but no "debug" one and
---none was chosen yet. cb(nil) for projects without presets (plain cmake).
function M.ensure_preset(root, cb)
  if not M.has_presets(root) then
    return cb(nil)
  end
  local p = M.preset(root)
  if p then
    return cb(p)
  end
  M.pick_preset(root, cb)
end

local preset = M.preset

---The build folder: the preset's binaryDir; cmake-tools' folder for projects without
---presets; else an existing build/Debug, build/debug, build, cmake-build-debug (build/debug)
function M.build_dir(root)
  local p = preset(root)
  if p then
    return M.preset_binary_dir(root, p) or (root .. "/build/" .. p)
  end
  local cfg, cmake = cmake_tools(root)
  if cfg and not M.has_presets(root) then
    local dir = tostring(cmake.get_build_directory() or "")
    -- cmake-tools expands its macros only when it generates: build/${variant:buildType}
    local variant = type(cfg.variant) == "table" and cfg.variant or {}
    dir = dir:gsub("%${variant:(%w+)}", function(v)
      return variant[v] or (v == "buildType" and "Debug") or ""
    end):gsub("%${kit%a*}", "")
    if dir ~= "" and dir ~= "nil" and not dir:find("${", 1, true) then
      return dir
    end
  end
  for _, d in ipairs({ "build/Debug", "build/debug", "build", "cmake-build-debug" }) do
    if vim.uv.fs_stat(root .. "/" .. d .. "/CMakeCache.txt") then
      return root .. "/" .. d
    end
  end
  return root .. "/build/debug"
end
local build_dir = M.build_dir

function M.configured(root)
  return vim.uv.fs_stat(build_dir(root) .. "/CMakeCache.txt") ~= nil
end

local configured = M.configured
local function restart_clangd()
  M.restart_clangd()
end

---Run commands one after another in root; on_done(ok)
-- builds started from Neovim that are still running (cmake-tools, <leader>tg); while one
-- runs, the test executables may be half written (util: guard_inventory)
local builds = { n = 0, since = 0 }

function M.build_started()
  builds.n, builds.since = builds.n + 1, vim.uv.now()
end

function M.build_done()
  builds.n = math.max(0, builds.n - 1)
end

---A build from Neovim is running (forgotten after 10 minutes: a stopped build)
function M.building()
  return builds.n > 0 and vim.uv.now() - builds.since < 600000
end

---neotest-gtest (2026-10 and later) lists the cases of TEST_P / TYPED_TEST by running the
---test executable (--gtest_list_tests) whenever it discovers the file: when the executable
---changes (its watcher, 250 ms after a rebuild) and when the summary opens. During a
---rebuild the linker still writes it -> "ETXTBSY: text file is busy", or it is just being
---replaced -> "ENOENT", and the summary shows "Google Test inventory unavailable for …
---nio/tasks.lua:186 …" (the generated cases also drop out of the tree). The listing now
---waits for a build from Neovim to end and for the file to stop changing, and retries.
function M.guard_inventory()
  local ok, inventory = pcall(require, "neotest-gtest.executables.inventory")
  if not ok or type(inventory) ~= "table" or type(inventory.list) ~= "function" or inventory._cpp_guarded then
    return
  end
  inventory._cpp_guarded = true
  local list = inventory.list
  local transient = { "ETXTBSY", "ENOENT", "text file is busy", "no such file", "exited with code" }
  local function is_transient(err)
    err = tostring(err)
    for _, t in ipairs(transient) do
      if err:find(t, 1, true) then
        return true
      end
    end
    return false
  end
  inventory.list = function(executable, opts)
    local nio = require("nio")
    local deadline = vim.uv.now() + 120000
    local function wait_stable()
      -- size and time unchanged for 400 ms (also for builds started in a terminal)
      local prev
      for _ = 1, 25 do
        local st = vim.uv.fs_stat(executable)
        local now = st and (st.size .. ":" .. st.mtime.sec .. "." .. st.mtime.nsec) or nil
        if now and now == prev then
          return
        end
        prev = now
        nio.sleep(400)
      end
    end
    local last_err
    for attempt = 1, 12 do
      while M.building() and vim.uv.now() < deadline do
        nio.sleep(300)
      end
      wait_stable()
      local okl, names = pcall(list, executable, opts)
      local st = vim.uv.fs_stat(executable)
      local fresh = st and (os.time() - st.mtime.sec) < 3
      if okl and not (#names == 0 and fresh and attempt < 3) then
        return names
      end
      last_err = okl and "no tests listed" or names
      if (okl == false and not is_transient(names)) or vim.uv.now() > deadline then
        break
      end
      nio.sleep(math.min(300 * attempt, 2000))
    end
    -- the plain reason, without nio's wrapper and traceback
    local reason = tostring(last_err):match("(E%u+: [^\n]*)") or tostring(last_err):match("^[^\n]*")
    error(reason, 0)
  end
end

local function chain(root, steps, on_done)
  M.build_started()
  local finish = on_done
  on_done = function(ok)
    M.build_done()
    return finish(ok)
  end
  local function step(i)
    if i > #steps then
      return on_done(true)
    end
    local s = steps[i]
    vim.notify(s.title .. " …", vim.log.levels.INFO, { title = "CMake" })
    vim.system(s.cmd, { cwd = root, text = true }, function(res)
      vim.schedule(function()
        if res.code ~= 0 then
          local out = ((res.stdout or "") .. (res.stderr or "")):gsub("%s+$", "")
          local tail = table.concat(vim.list_slice(vim.split(out, "\n"), math.max(1, #vim.split(out, "\n") - 15)), "\n")
          vim.notify(s.title .. " failed:\n" .. tail, vim.log.levels.ERROR, { title = "CMake" })
          return on_done(false)
        end
        step(i + 1)
      end)
    end)
  end
  step(1)
end

---@param p string? configure preset (nil: plain cmake)
local function configure_cmd(root, p)
  if p then
    return { "cmake", "--preset", p }
  end
  local cmd = { "cmake", "-S", ".", "-B", build_dir(root), "-DCMAKE_BUILD_TYPE=Debug", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" }
  if vim.fn.executable("ninja") == 1 and not vim.uv.fs_stat(build_dir(root) .. "/CMakeCache.txt") then
    vim.list_extend(cmd, { "-G", "Ninja" })
  end
  return cmd
end

local function build_cmd(root, p)
  local b = p and M.build_preset_for(root, p)
  if b then
    return { "cmake", "--build", "--preset", b }
  end
  return { "cmake", "--build", build_dir(root) }
end

---clangd reads compile_commands.json from the project root (CMakeLists.txt links it there
---in the template; for other projects we link it here)
---@param force boolean? also re-point an existing link (another build folder now)
function M.link_compile_db(root, force)
  local db = build_dir(root) .. "/compile_commands.json"
  local link = root .. "/compile_commands.json"
  if not vim.uv.fs_stat(db) then
    return false
  end
  local st = vim.uv.fs_lstat(link)
  if st and force and st.type == "link" and vim.uv.fs_readlink(link) ~= db then
    vim.uv.fs_unlink(link)
    st = nil
  end
  if not st then
    vim.uv.fs_symlink(db, link)
    return true
  end
  return false
end
local link_compile_db = M.link_compile_db

function M.restart_clangd()
  if #vim.lsp.get_clients({ name = "clangd" }) == 0 then
    return -- not running yet: it starts with the right flags anyway
  end
  if vim.fn.exists(":LspRestart") == 2 then
    vim.cmd("LspRestart clangd")
  elseif vim.fn.exists(":lsp") == 2 then
    vim.cmd("lsp restart clangd") -- Neovim 0.12
  else
    for _, c in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
      c:stop()
    end
    vim.defer_fn(function()
      vim.cmd("silent! doautocmd FileType")
    end, 500)
  end
end

local test_build_state = vim.fn.stdpath("state") .. "/cpp-test-builds.json"

---The build folder the tests run from: the current preset's when it has tests, else the one
---that had them last (a fuzz / release / coverage build has no GoogleTest executables, and
---mapping against it found nothing and warned about every test file on every build)
---@return string?
function M.test_build_dir(root)
  local candidates = { build_dir(root) }
  local remembered = (read_json(test_build_state) or {})[root]
  if remembered then
    candidates[#candidates + 1] = remembered
  end
  local dbg = M.has_presets(root) and M.preset_binary_dir(root, "debug")
  if dbg then
    candidates[#candidates + 1] = dbg
  end
  for _, d in ipairs({ "build/debug", "build/Debug", "build" }) do
    candidates[#candidates + 1] = root .. "/" .. d
  end
  for _, d in ipairs(candidates) do
    if vim.uv.fs_stat(d .. "/compile_commands.json") and M.has_tests(d) then
      if d ~= remembered then
        local st = read_json(test_build_state) or {}
        st[root] = d
        local f = io.open(test_build_state, "w")
        if f then
          f:write(vim.json.encode(st))
          f:close()
        end
      end
      return d
    end
  end
end

local last_mapped = {} -- root -> "n:missing" of the last quiet mapping (report changes only)

---Map test files to executables (needs a built project: ctest knows the tests then)
---@param tries integer? retries left while neotest is still discovering the test files
---@param opts { quiet: boolean?, on_done: fun(mapped: integer, missing: string[])? }?
---  quiet: after a build / on open: no warnings, a note only when the result changed;
---  <leader>tg is not quiet and lists what couldn't be mapped. on_done: after mapping.
function M.map_tests(tries, opts)
  tries = tries or 20
  opts = opts or {}
  -- neotest first: loading it (lazy.nvim) runs its config, which sets up neotest-gtest.
  -- Requiring neotest-gtest first loads neotest from inside it, and neotest's config then
  -- requires neotest-gtest again -> "loop or previous error", the summary broken for good.
  local okn, neotest_mod = pcall(require, "neotest")
  if not okn or type(neotest_mod) ~= "table" or not neotest_mod.state or not pcall(require, "neotest-gtest") then
    return
  end
  -- our mapping (M.map_with_ctest), not neotest-gtest's :ConfigureGtestAll: that one only
  -- looks for compile_commands.json next to the sources or in build/, so it misses preset
  -- build folders and modules (root/sources/module1); it also needs neotest-gtest >= 2026-10
  local ctest = { configure_all = M.map_with_ctest }
  -- neotest must have discovered the test files first: mapping only covers files that are
  -- in its positions tree, so wait until every test file of the project is there
  local nok, neotest = true, neotest_mod
  if tries == 20 then
    -- neotest discovers lazily (first summary / run): start it, or there is nothing to map
    local oknio, nio = pcall(require, "nio")
    if oknio and neotest.run and neotest.run.get_tree_from_args then
      local dir = M.root() or vim.uv.cwd()
      nio.run(function()
        pcall(neotest.run.get_tree_from_args, { dir })
      end)
    end
  end
  if nok and neotest.state and not M.discovered(neotest) then
    if tries > 0 then
      vim.defer_fn(function()
        M.map_tests(tries - 1, opts)
      end, 1000)
    end
    if tries > 1 then
      return
    end -- last try: map whatever is there
  end
  ctest.configure_all(opts)
end

---Run a command, stdout or nil. Inside a nio task it yields (vim.system():wait() can't
---be used there), elsewhere it waits.
local function run(cmd)
  local co, is_main = coroutine.running()
  local okr, r
  if co and not is_main and package.loaded["nio"] then
    local nio = package.loaded["nio"]
    okr, r = pcall(nio.wrap(function(cb)
      vim.system(cmd, { text = true }, cb)
    end, 1))
    nio.scheduler() -- back on the main loop for the Neovim API
  else
    okr, r = pcall(function()
      return vim.system(cmd, { text = true }):wait(30000)
    end)
  end
  return okr and r and r.code == 0 and r.stdout or nil
end

---compile_commands.json for file: the project's build first (a module may have an old
---build of its own), then a parent directory or its build/
local function find_db(file)
  local root = M.root(file)
  if root then
    local tb = M.test_build_dir(root)
    for _, c in ipairs({ tb and (tb .. "/compile_commands.json") or "", root .. "/compile_commands.json" }) do
      if vim.uv.fs_stat(c) then
        return c
      end
    end
  end
  for dir in vim.fs.parents(file) do
    for _, c in ipairs({ dir .. "/compile_commands.json", dir .. "/build/compile_commands.json" }) do
      if vim.uv.fs_stat(c) then
        return c
      end
    end
  end
end

---ctest --show-only: executable -> { "Suite.Test" = true }
local function ctest_exes(dir)
  local out = run({ "ctest", "--test-dir", dir, "--show-only=json-v1" })
  local okj, json = pcall(vim.json.decode, out or "")
  local exes = {}
  for _, t in ipairs(okj and json.tests or {}) do
    local cmd = t.command or {}
    for _, arg in ipairs(cmd) do
      local filter = arg:match("^%-%-gtest_filter=(.*)$")
      if filter and cmd[1] then
        local known = exes[cmd[1]] or {}
        exes[cmd[1]] = known
        known[filter] = true
        -- TEST_P / TYPED_TEST runtime names: Prefix/Suite.Test/0, Suite/0.Test
        local bare = (filter:gsub("/%d+$", "")) -- …/0 (TEST_P index)
        bare = (bare:gsub("^([%w_]+)/%d+%.", "%1.")) -- Suite/0.Test (TYPED_TEST)
        bare = (bare:gsub("^[%w_]+/", "")) -- Prefix/ (INSTANTIATE_TEST_SUITE_P)
        known[bare] = true
      end
    end
  end
  return exes
end

---The executable that runs a test file: compile db (file -> target, build dir) + ctest
---@param tests string[] "Suite.Test" names in the file
function M.resolve_executable(file, tests, cache)
  file = vim.uv.fs_realpath(file) or file
  local db = find_db(file)
  if not db then
    return nil, "no compile_commands.json"
  end
  if not cache.db[db] then
    local f = io.open(db)
    local okj, entries = pcall(vim.json.decode, f and f:read("*a") or "")
    if f then
      f:close()
    end
    local by_file = {}
    for _, e in ipairs(okj and entries or {}) do
      local cmd = e.command or table.concat(e.arguments or {}, " ")
      local src = e.file:sub(1, 1) == "/" and e.file or (e.directory .. "/" .. e.file)
      by_file[vim.uv.fs_realpath(src) or src] = { dir = e.directory, target = cmd:match("CMakeFiles/([^/]+)%.dir/") }
    end
    cache.db[db] = by_file
  end
  local entry = cache.db[db][file]
  if not entry then
    return nil, "not in " .. db .. " (build first)"
  end
  local exes = cache.ctest[entry.dir] or ctest_exes(entry.dir)
  if next(exes) == nil then
    -- tests registered elsewhere (add_test in another directory): ask the whole build
    local top = vim.fs.dirname(vim.uv.fs_realpath(db) or db)
    exes = cache.ctest[top] or ctest_exes(top)
    cache.ctest[top] = exes
  end
  cache.ctest[entry.dir] = exes
  local best, best_hits = nil, -1
  for exe, known in pairs(exes) do
    local hits = 0
    for _, t in ipairs(tests) do
      hits = hits + (known[t] and 1 or 0)
    end
    if vim.fs.basename(exe) == entry.target then
      hits = hits + 0.5 -- same name as the file's CMake target wins a tie
    end
    if hits > 0 and hits > best_hits then
      best, best_hits = exe, hits
    end
  end
  if not best then
    return nil, "no test executable in " .. entry.dir .. " runs its tests"
  end
  return best
end

---Map every test file in neotest-gtest's trees (for neotest-gtest versions without
---executables/ctest.lua; same result as its :ConfigureGtestAll)
function M.map_with_ctest(opts)
  opts = opts or {}
  local okn, neotest = pcall(require, "neotest")
  local okr, registry = pcall(require, "neotest-gtest.executables.global_registry")
  local oknio, nio = pcall(require, "nio")
  if not (okn and okr and oknio and type(neotest) == "table" and neotest.state) then
    return
  end
  nio.run(function()
    local prefix = "neotest-gtest:"
    local cache, mapped, missing = { db = {}, ctest = {} }, 0, {}
    for _, id in ipairs(neotest.state.adapter_ids()) do
      if vim.startswith(id, prefix) then
        local tree = neotest.state.positions(id)
        local reg = registry:for_dir(id:sub(#prefix + 1))
        for _, node in (tree and tree:iter_nodes() or function() end) do
          local data = node:data()
          if data.type == "file" then
            local tests = {}
            for _, child in node:iter_nodes() do
              local c = child:data()
              if c.type == "test" then
                local parts = vim.split(c.id, "::", { plain = true })
                tests[#tests + 1] = (parts[#parts - 1] or "") .. "." .. parts[#parts]
              end
            end
            local exe, why = M.resolve_executable(data.path, tests, cache)
            if exe then
              reg:update_executable(data.path, exe)
              mapped = mapped + 1
            else
              missing[#missing + 1] = vim.fs.basename(data.path) .. ": " .. why
            end
          end
        end
      end
    end
    vim.schedule(function()
      -- the caller's next step (e.g. "run the tests?" after a build): the mapping is done
      if opts.on_done then
        pcall(opts.on_done, mapped, missing)
      end
      local msg = ("mapped %d test file%s"):format(mapped, mapped == 1 and "" or "s")
      if opts.quiet then
        -- after a build: say something only when it changed, never warn
        local root = M.root() or vim.uv.cwd()
        local sig = mapped .. ":" .. #missing
        if last_mapped[root] == sig then
          return
        end
        last_mapped[root] = sig
        if #missing > 0 then
          msg = msg .. (" (%d not: <leader>tg lists them)"):format(#missing)
        end
        return vim.notify(msg, vim.log.levels.INFO, { title = "GoogleTest" })
      end
      if #missing > 0 then
        msg = msg .. "\nnot mapped: " .. table.concat(missing, "\n  ")
      end
      vim.notify(msg, #missing > 0 and vim.log.levels.WARN or vim.log.levels.INFO, { title = "GoogleTest" })
    end)
  end)
end

---Are all test files of the current project in neotest-gtest's positions tree?
function M.discovered(neotest)
  local root = M.root()
  local ids = vim.tbl_filter(function(id)
    return vim.startswith(id, "neotest-gtest:")
  end, neotest.state.adapter_ids())
  if #ids == 0 then
    return false
  end
  if not root then
    return true
  end
  -- the scan is cached a few seconds: this runs every second while neotest discovers
  local now = vim.uv.now()
  if not test_files_cache[root] or now - test_files_cache[root].at > 10000 then
    test_files_cache[root] = { at = now, files = M.test_files(root) }
  end
  for _, file in ipairs(test_files_cache[root].files) do
    local real, found = vim.uv.fs_realpath(file) or file, false
    for _, id in ipairs(ids) do
      local tree = neotest.state.positions(id)
      if tree and (tree:get_key(file) or tree:get_key(real)) then
        found = true
        break
      end
    end
    if not found then
      return false
    end
  end
  return true
end

---<leader>tg: configure (if needed) + build + map tests
function M.setup_project()
  local root = M.root()
  if not root then
    return vim.notify("not in a CMake project", vim.log.levels.WARN, { title = "CMake" })
  end
  M.ensure_preset(root, function(p)
    local steps = {}
    if not configured(root) then
      local cmd = configure_cmd(root, p)
      steps[#steps + 1] = { title = "Configure (" .. table.concat(cmd, " ") .. ")", cmd = cmd }
    end
    steps[#steps + 1] = { title = "Build", cmd = build_cmd(root, p) }
    chain(root, steps, function(ok)
      if not ok then
        return
      end
      link_compile_db(root, true)
      restart_clangd()
      M.map_tests(nil, {
        on_done = function()
          pcall(function()
            require("util.afterbuild").after_build(root)
          end)
        end,
      })
    end)
  end)
end

local told = {}

---Neovim's cwd follows the top-level CMake project of the file being edited, so cmake-tools
---(it builds the cwd's project) and the test summary see the whole project, also from a
---file in root/sources/module1. Only when the cwd is inside that project or not a CMake
---project at all. Off: vim.g.cmake_auto_cd = false.
local function follow_root(buf)
  if vim.g.cmake_auto_cd == false or vim.bo[buf].buftype ~= "" then
    return
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" or name:match("^%a+://") then
    return
  end
  local root = M.root(name)
  local cwd = vim.uv.cwd()
  if not root or root == cwd then
    return
  end
  local inside = vim.startswith(cwd, root .. "/")
  local other_project = vim.uv.fs_stat(cwd .. "/CMakeLists.txt") ~= nil
  if inside or not other_project then
    vim.cmd.cd(vim.fn.fnameescape(root))
    if not told[root] then
      told[root] = true
      vim.notify("cwd: " .. root .. " (top-level CMakeLists.txt)", vim.log.levels.INFO, { title = "CMake" })
    end
  end
end

local warm = {} -- parsed tree-sitter queries, kept alive (M.prewarm)

-- plugins that load with the first C/C++ file (lspconfig starts clangd, …)
local warm_plugins = {
  "nvim-lspconfig", "mason-lspconfig.nvim", "clangd_extensions.nvim", "gitsigns.nvim",
  "todo-comments.nvim", "mini.hipatterns", "mini.icons", "incline.nvim", "nvim-lint",
}

---Started in a CMake project: do the first-C++-file work in the background, a step per
---tick, while the dashboard / file picker is open: tree-sitter C++ queries (compiling them
---took ~60 % of opening the first file) and the plugins the first file loads. The first
---file then opens about as fast as the second. Off: vim.g.cpp_prewarm = false.
function M.prewarm()
  if vim.g.cpp_prewarm == false or not M.root_dir(vim.uv.cwd()) then
    return
  end
  local steps = {
    function()
      pcall(vim.treesitter.language.add, "cpp")
    end,
  }
  -- textobjects is the expensive one (~100 ms: LazyVim checks it for every new buffer)
  for _, q in ipairs({ "textobjects", "highlights", "injections", "folds", "indents", "locals" }) do
    steps[#steps + 1] = function()
      -- Neovim caches parsed queries weakly: keep them, or they are collected (and parsed
      -- again by the first buffer) before a file is opened
      local ok, query = pcall(vim.treesitter.query.get, "cpp", q)
      if ok and query then
        warm[#warm + 1] = query
      end
    end
  end
  steps[#steps + 1] = function()
    local ok, cfg = pcall(require, "lazy.core.config")
    if not ok then
      return
    end
    local names = vim.tbl_filter(function(name)
      local p = cfg.plugins[name]
      return p and not p._.loaded
    end, warm_plugins)
    if #names > 0 then
      pcall(require("lazy").load, { plugins = names })
    end
  end
  local i = 0
  local function next_step()
    i = i + 1
    if steps[i] and vim.api.nvim_buf_get_name(0):match("%.[ch]p?p?$") == nil then
      steps[i]()
      vim.defer_fn(next_step, 30)
    end
  end
  vim.defer_fn(next_step, 300)
end

---Autocommands: cwd = project root, configure once on the first C/C++ file, map tests
function M.setup()
  local group = vim.api.nvim_create_augroup("cmake_auto", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "VeryLazy",
    once = true,
    callback = function()
      M.prewarm()
    end,
  })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    pattern = { "*.cpp", "*.cc", "*.cxx", "*.c", "*.hpp", "*.h", "*.hh", "*.hxx", "*.ipp", "*.tpp", "CMakeLists.txt", "*.cmake" },
    callback = function(ev)
      follow_root(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = group,
    pattern = { "*.cpp", "*.cc", "*.cxx", "*.hpp", "*.h", "*.hh" },
    callback = function(ev)
      if vim.g.cmake_auto_configure == false or vim.fn.executable("cmake") == 0 then
        return
      end
      local root = M.root(vim.api.nvim_buf_get_name(ev.buf))
      if not root or done[root] then
        return
      end
      done[root] = true
      vim.schedule(function()
        M.ensure_preset(root, function(p)
          if configured(root) then
            link_compile_db(root)
            -- a built project: map its test files (quiet if nothing is built yet)
            if vim.fn.executable("ctest") == 1 and M.test_build_dir(root) then
              vim.defer_fn(function()
                M.map_tests(nil, { quiet = true })
              end, 2000)
            end
            return
          end
          local cmd = configure_cmd(root, p)
          chain(root, { { title = "First configure of " .. vim.fs.basename(root) .. (p and (" (" .. p .. ")") or ""), cmd = cmd } }, function(ok)
            if ok then
              link_compile_db(root, true)
              restart_clangd()
              vim.notify("clangd uses the build flags now. Tests: <leader>tg builds and maps them", vim.log.levels.INFO, { title = "CMake" })
            end
          end)
        end)
      end)
    end,
  })
end

return M
