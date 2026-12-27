-- Fuzzing with libFuzzer (clang): <leader>mz builds the fuzz targets and fuzzes one,
-- <leader>mZ lists what it found (reproduce, minimize, debug in GDB, delete). :CppFuzz.
--
-- Build: the project's "fuzz" preset (project-template: clang, libFuzzer, ASan + UBSan),
-- else build/fuzz with clang, sanitizer coverage and ASan/UBSan for everything and the usual
-- fuzz options switched on (ENABLE_FUZZING, BUILD_FUZZERS, FUZZING) — the project's own
-- CMake still has to define its fuzz targets (link them with -fsanitize=fuzzer).
-- Targets: sources with LLVMFuzzerTestOneInput in that build.
-- Run (a terminal, nice 10): <target> -max_total_time=<s> <build>/corpus/<target> [seeds]
--   seeds: fuzz/corpus/<target> in the project (read only; new inputs go to the build's)
--   findings: <build>/artifacts/<target>/crash-… leak-… timeout-… oom-…
-- Time: vim.g.cpp_fuzz_seconds (60); 0 = until stopped (Ctrl-C in the terminal).
local M = {}

local q = vim.fn.shellescape

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Fuzzing" })
end

local function g()
  return require("util.gtest")
end

local function has_fuzz_preset(root)
  if not g().has_presets(root) then
    return false
  end
  for _, p in ipairs(g().configure_presets(root)) do
    if p.name == "fuzz" then
      return true
    end
  end
  return false
end

---The fuzz build folder of a project
function M.build_dir(root)
  if has_fuzz_preset(root) then
    return g().preset_binary_dir(root, "fuzz") or (root .. "/build/fuzz")
  end
  return root .. "/build/fuzz"
end

---clang and clang++ that have libFuzzer: Apple's do not, so on macOS LLVM from Homebrew or MacPorts
local function fuzz_cc()
  if vim.fn.has("mac") == 1 then
    local cc, cxx = require("util.macllvm").bin("clang"), require("util.macllvm").bin("clang++")
    if cc and cxx then
      return cc, cxx
    end
    return nil
  end
  if vim.fn.executable("clang++") == 1 then
    return "clang", "clang++"
  end
end
M.fuzz_cc = fuzz_cc

---Shell commands that configure and build the fuzz targets
function M.build_script(root)
  local b = M.build_dir(root)
  local cc, cxx = fuzz_cc()
  if has_fuzz_preset(root) then
    -- macOS: the preset's clang++ is Apple's (no libFuzzer); -D wins over the preset
    local llvm = (vim.fn.has("mac") == 1 and cxx) and (" -DCMAKE_C_COMPILER=%s -DCMAKE_CXX_COMPILER=%s"):format(q(cc), q(cxx)) or ""
    return ("cd %s && cmake --preset fuzz%s && cmake --build %s"):format(q(root), llvm, q(b))
  end
  local flags = "-fsanitize=fuzzer-no-link,address,undefined -fno-omit-frame-pointer -g"
  local gen = (vim.fn.executable("ninja") == 1 and not vim.uv.fs_stat(b .. "/CMakeCache.txt")) and " -G Ninja" or ""
  return table.concat({
    "cd " .. q(root) .. " &&",
    "cmake -S . -B " .. q(b) .. gen,
    "-DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_C_COMPILER=" .. q(cc or "clang") .. " -DCMAKE_CXX_COMPILER=" .. q(cxx or "clang++"),
    q("-DCMAKE_C_FLAGS=" .. flags), q("-DCMAKE_CXX_FLAGS=" .. flags),
    q("-DCMAKE_EXE_LINKER_FLAGS=-fsanitize=address,undefined"),
    "-DENABLE_FUZZING=ON -DBUILD_FUZZERS=ON -DFUZZING=ON -DBUILD_TESTS=OFF",
    "&& cmake --build " .. q(b),
  }, " ")
end

local fuzz_src_cache = {}

---Fuzz targets of a build: { name, exe, source }
function M.targets(root)
  local b = M.build_dir(root)
  local f = io.open(b .. "/compile_commands.json")
  if not f then
    return {}
  end
  local ok, db = pcall(vim.json.decode, f:read("*a"))
  f:close()
  if not ok or type(db) ~= "table" then
    return {}
  end
  local found, seen = {}, {}
  for _, e in ipairs(db) do
    local src = e.file:sub(1, 1) == "/" and e.file or (e.directory .. "/" .. e.file)
    if fuzz_src_cache[src] == nil then
      local sf = io.open(src)
      fuzz_src_cache[src] = sf and (sf:read("*a"):find("LLVMFuzzerTestOneInput", 1, true) ~= nil) or false
      if sf then
        sf:close()
      end
    end
    local cmd = e.command or table.concat(e.arguments or {}, " ")
    local target = cmd:match("CMakeFiles/([^/]+)%.dir/")
    if fuzz_src_cache[src] and target and not seen[target] then
      seen[target] = true
      local exe = vim.fs.find(function(name, path)
        return name == target and not path:find("CMakeFiles", 1, true)
      end, { path = b, type = "file", limit = 1 })[1]
      if exe and vim.fn.executable(exe) == 1 then
        found[#found + 1] = { name = target, exe = exe, source = src }
      end
    end
  end
  table.sort(found, function(a, c)
    return a.name < c.name
  end)
  return found
end

local function terminal(cmd, root, title)
  local ok = pcall(function()
    Snacks.terminal.open(cmd, {
      cwd = root,
      auto_close = false,
      interactive = true,
      win = { position = "bottom", height = 0.4, title = title },
    })
  end)
  if not ok then
    vim.cmd("botright split | resize 15")
    vim.fn.termopen(cmd, { cwd = root })
    vim.cmd.startinsert()
  end
end

---Fuzz one target in a terminal
function M.run(root, t, seconds)
  seconds = seconds or tonumber(vim.g.cpp_fuzz_seconds) or 60
  local b = M.build_dir(root)
  local work = b .. "/corpus/" .. t.name
  local artifacts = b .. "/artifacts/" .. t.name .. "/"
  vim.fn.mkdir(work, "p")
  vim.fn.mkdir(artifacts, "p")
  local cmd = { "nice", "-n", "10", t.exe, "-print_final_stats=1", "-artifact_prefix=" .. artifacts }
  if seconds > 0 then
    table.insert(cmd, "-max_total_time=" .. seconds)
  end
  cmd[#cmd + 1] = work
  local seeds = root .. "/fuzz/corpus/" .. t.name
  if vim.fn.isdirectory(seeds) == 1 then
    cmd[#cmd + 1] = seeds
  end
  terminal(cmd, root, " fuzz: " .. t.name .. " ")
  notify(("%s: %s; findings: <leader>mZ"):format(t.name, seconds > 0 and (seconds .. " s") or "until Ctrl-C"))
end

local function pick_target(root, targets, cb)
  if #targets == 1 then
    return cb(targets[1])
  end
  vim.ui.select(targets, {
    prompt = "Fuzz target",
    format_item = function(t)
      return ("%-28s %s"):format(t.name, vim.fn.fnamemodify(t.source, ":."))
    end,
  }, function(t)
    if t then
      cb(t)
    end
  end)
end

---<leader>mz: build the fuzz targets, then fuzz one
function M.fuzz(target_name)
  local root = g().root()
  if not root then
    return notify("not in a CMake project", vim.log.levels.WARN)
  end
  if not fuzz_cc() then
    local how = vim.fn.has("mac") == 1 and "brew install llvm, or on Intel sudo port install clang-22 (Apple's clang has no libFuzzer)"
      or "sudo pacman -S clang compiler-rt"
    return notify("libFuzzer needs clang: " .. how, vim.log.levels.ERROR)
  end
  require("util.run").shell(M.build_script(root), "Fuzz build", function()
    local targets = M.targets(root)
    if #targets == 0 then
      return notify(
        "no fuzz targets in " .. M.build_dir(root) .. "\nA target is a source with LLVMFuzzerTestOneInput, linked with -fsanitize=fuzzer"
          .. (has_fuzz_preset(root) and "" or " (project-template: fuzz/<name>_fuzz.cpp)"),
        vim.log.levels.WARN
      )
    end
    if target_name then
      for _, t in ipairs(targets) do
        if t.name == target_name then
          return M.run(root, t)
        end
      end
      return notify("no fuzz target " .. target_name, vim.log.levels.WARN)
    end
    pick_target(root, targets, function(t)
      M.run(root, t)
    end)
  end, function(out)
    return out:match("[^\n]*$") or "built"
  end)
end

---Findings of all targets, newest first: { file, target, kind, time }
function M.findings(root)
  local b = M.build_dir(root)
  local list = {}
  for _, t in ipairs(M.targets(root)) do
    local dir = b .. "/artifacts/" .. t.name
    for name, kind in (vim.fn.isdirectory(dir) == 1 and vim.fs.dir(dir) or function() end) do
      local what = name:match("^(%a+)%-")
      if kind == "file" and what and vim.tbl_contains({ "crash", "leak", "timeout", "oom", "slow" }, what) then
        local st = vim.uv.fs_stat(dir .. "/" .. name)
        list[#list + 1] = { file = dir .. "/" .. name, target = t, kind = what, time = st and st.mtime.sec or 0, size = st and st.size or 0 }
      end
    end
  end
  table.sort(list, function(a, c)
    return a.time > c.time
  end)
  return list
end

---<leader>mZ: reproduce / minimize / debug / delete a finding
function M.crashes()
  local root = g().root()
  if not root then
    return notify("not in a CMake project", vim.log.levels.WARN)
  end
  local list = M.findings(root)
  if #list == 0 then
    return notify("no findings in " .. M.build_dir(root) .. "/artifacts (fuzz first: <leader>mz)")
  end
  vim.ui.select(list, {
    prompt = "Fuzzing findings",
    format_item = function(f)
      return ("%-8s %-22s %s  %d B  %s"):format(f.kind, f.target.name, vim.fs.basename(f.file):sub(1, 18), f.size, os.date("%m-%d %H:%M", f.time))
    end,
  }, function(f)
    if not f then
      return
    end
    local actions = {
      { "repro", "Reproduce: run the target on this input once" },
      { "debug", "Debug in GDB with this input (breakpoints, stack at the crash)" },
      { "min", "Minimize: the smallest input with the same crash" },
      { "del", "Delete" },
    }
    vim.ui.select(actions, {
      prompt = vim.fs.basename(f.file),
      format_item = function(a)
        return a[2]
      end,
    }, function(a)
      if not a then
        return
      end
      if a[1] == "repro" then
        terminal({ f.target.exe, f.file }, root, " reproduce: " .. f.target.name .. " ")
      elseif a[1] == "debug" then
        -- the input as the program's argument: libFuzzer runs it once
        require("dap").run({
          name = "GDB: fuzz finding",
          type = "gdb",
          request = "launch",
          program = f.target.exe,
          args = { f.file },
          env = { ASAN_OPTIONS = "abort_on_error=1", UBSAN_OPTIONS = "abort_on_error=1:print_stacktrace=1" },
          cwd = root,
        })
      elseif a[1] == "min" then
        local out = f.file .. ".min"
        terminal({ f.target.exe, "-minimize_crash=1", "-runs=20000", "-exact_artifact_path=" .. out, f.file }, root, " minimize ")
        notify("minimized input: " .. vim.fn.fnamemodify(out, ":~:."))
      elseif a[1] == "del" then
        os.remove(f.file)
        notify("deleted " .. vim.fs.basename(f.file))
      end
    end)
  end)
end

---:CppFuzz [target | crashes]
function M.command(args)
  if args[1] == "crashes" or args[1] == "findings" then
    M.crashes()
  else
    M.fuzz(args[1])
  end
end

return M
