-- <leader>tC: coverage of the GoogleTest run, for any CMake project, shown in the gutter
-- plus the coverage summary.
--   * its own build folder (build/coverage, or the "coverage" preset's binaryDir), so the
--     normal build, clangd and the test summary keep theirs
--   * configure: the project's "coverage" preset if it has one (project-template), else
--     the project's preset (or plain cmake) with --coverage flags into build/coverage
--   * build everything, run ctest (failing tests still give a report), then gcovr (or
--     lcov) -> <build>/coverage.info + HTML, without build/, _deps/, tests and vendored code
-- Gaps -> tests: <leader>tm (util/missing_tests). Folder: vim.g.cpp_coverage_build_dir.
local M = {}

local function g()
  return require("util.gtest")
end

local function root()
  return g().root() or vim.uv.cwd()
end

local function has_coverage_preset(r)
  for _, p in ipairs(g().has_presets(r) and g().configure_presets(r) or {}) do
    if p.name == "coverage" then
      return true
    end
  end
  return false
end

---The coverage build folder of a project
function M.build_dir(r)
  r = r or root()
  local d = vim.g.cpp_coverage_build_dir
  if d then
    return d:sub(1, 1) == "/" and d or (r .. "/" .. d)
  end
  return (has_coverage_preset(r) and g().preset_binary_dir(r, "coverage")) or (r .. "/build/coverage")
end

---@param r string? project root (default: the current project)
function M.lcov_file(r)
  return M.build_dir(r) .. "/coverage.info"
end

---Load the report and show it
---@param show_summary boolean? open the summary window too (default vim.g.coverage_summary ~= false)
function M.load(show_summary)
  local file = M.lcov_file()
  if not vim.uv.fs_stat(file) then
    vim.notify("No coverage file: " .. file .. "\nRun <leader>tC first.", vim.log.levels.WARN)
    return false
  end
  local cov = require("coverage")
  if cov.load_lcov then
    cov.load_lcov(file, true)
  else
    vim.cmd("CoverageLoadLcov " .. vim.fn.fnameescape(file))
    vim.cmd("CoverageShow")
  end
  if show_summary ~= false and vim.g.coverage_summary ~= false then
    -- the summary needs the report parsed: give nvim-coverage a moment
    vim.defer_fn(function()
      pcall(vim.cmd, "CoverageSummary")
    end, 300)
  end
  return true
end

local q = vim.fn.shellescape

-- sources that are not the project's own code (gcovr regexes, relative to the root)
local EXCLUDE = {
  [[(.+/)?build[^/]*/]],
  [[(.+/)?cmake-build[^/]*/]],
  [[(.+/)?_deps/]],
  [[(.+/)?(tests?|fuzz|third_party|3rdparty|external|extern|vendor)/]],
  [[(.+/)?[^/]*_test\.(cpp|cc|cxx)$]],
  [[(.+/)?test_[^/]*\.(cpp|cc|cxx)$]],
}

---The shell script: configure, build, test, report
---@param r string root
---@param p string? the project's configure preset (nil: plain cmake)
function M.script(r, p)
  local b = M.build_dir(r)
  local configure
  if has_coverage_preset(r) and not vim.g.cpp_coverage_build_dir then
    configure = "cmake --preset coverage"
  else
    local flags = {
      "-DCMAKE_BUILD_TYPE=Debug",
      "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
      q("-DCMAKE_C_FLAGS=--coverage -O0 -g"),
      q("-DCMAKE_CXX_FLAGS=--coverage -O0 -g"),
      q("-DCMAKE_EXE_LINKER_FLAGS=--coverage"),
      q("-DCMAKE_SHARED_LINKER_FLAGS=--coverage"),
    }
    if p then
      -- the project's preset (generator, toolchain, options) into the coverage folder
      configure = ("cmake --preset %s -B %s %s"):format(q(p), q(b), table.concat(flags, " "))
    else
      local gen = (vim.fn.executable("ninja") == 1 and not vim.uv.fs_stat(b .. "/CMakeCache.txt")) and "-G Ninja " or ""
      configure = ("cmake -S . -B %s %s%s"):format(q(b), gen, table.concat(flags, " "))
    end
  end
  local excl = {}
  for _, e in ipairs(EXCLUDE) do
    excl[#excl + 1] = "--exclude " .. q(e)
  end
  return table.concat({
    "cd " .. q(r),
    configure .. " || exit 1",
    "cmake --build " .. q(b) .. " || exit 1",
    "find " .. q(b) .. " -name '*.gcda' -delete",
    "ctest --test-dir " .. q(b) .. " --output-on-failure; tests=$?",
    -- Clang writes gcov data that only llvm-cov reads
    "case \"$(grep -m1 '^CMAKE_CXX_COMPILER:' " .. q(b .. "/CMakeCache.txt") .. ")\" in *clang*) GCOV='llvm-cov gcov';; *) GCOV=gcov;; esac",
    "if command -v gcovr >/dev/null 2>&1; then",
    "  mkdir -p " .. q(b .. "/coverage-html"),
    "  gcovr --root . --gcov-executable \"$GCOV\" " .. table.concat(excl, " ")
      .. " --print-summary --lcov " .. q(b .. "/coverage.info")
      .. " --html-details " .. q(b .. "/coverage-html/index.html") .. " " .. q(b) .. " || exit 1",
    "elif command -v lcov >/dev/null 2>&1; then",
    "  tool=gcov; if [ \"$GCOV\" != gcov ]; then tool=" .. q(b .. "/llvm-gcov.sh")
      .. "; printf '#!/bin/sh\\nexec llvm-cov gcov \"$@\"\\n' > \"$tool\"; chmod +x \"$tool\"; fi",
    "  ign='--ignore-errors mismatch,unused,inconsistent'; lcov --version | grep -q 'version 1\\.' && ign=''",
    "  lcov --quiet $ign --capture --directory " .. q(b) .. " --base-directory . --gcov-tool \"$tool\" --output-file "
      .. q(b .. "/coverage.all") .. " || exit 1",
    "  lcov --quiet $ign --remove " .. q(b .. "/coverage.all")
      .. " '/usr/*' \"$PWD/build*\" \"$PWD/cmake-build*\" '*/_deps/*' '*/test/*' '*/tests/*' '*/fuzz/*' '*_test.cpp' '*_test.cc'"
      .. " '*/third_party/*' '*/external/*' '*/vendor/*' --output-file " .. q(b .. "/coverage.info") .. " || exit 1",
    "  lcov --summary " .. q(b .. "/coverage.info") .. " 2>&1 | sed -n 's/^ *\\(lines\\|functions\\|branches\\)\\.*: */\\1: /p'",
    "  command -v genhtml >/dev/null 2>&1 && genhtml --quiet " .. q(b .. "/coverage.info") .. " -o " .. q(b .. "/coverage-html") .. " >/dev/null 2>&1",
    "else",
    "  echo 'no gcovr or lcov: pacman -S gcovr (or lcov) / apt install gcovr / brew install gcovr'; exit 1",
    "fi",
    "[ $tests -eq 0 ] || echo 'some tests failed: the coverage is shown anyway'",
    "exit 0",
  }, "\n")
end

---Tests with coverage, then show it
---@param on_done fun()? after a successful run (e.g. the missing-tests helper)
function M.run(on_done)
  local r = root()
  if not vim.uv.fs_stat(r .. "/CMakeLists.txt") then
    return vim.notify("not in a CMake project", vim.log.levels.WARN, { title = "Coverage" })
  end
  g().ensure_preset(r, function(p)
    require("util.run").shell(M.script(r, p), "Coverage", function()
      if M.load() and on_done then
        on_done()
      end
    end, function(out)
      -- only the summary lines (gcovr / lcov) and a test failure note
      local lines = {}
      for line in out:gmatch("[^\n]+") do
        if line:match("^lines:") or line:match("^functions:") or line:match("^branches:") or line:match("^some tests failed") then
          table.insert(lines, line)
        end
      end
      return table.concat(lines, "\n") .. "\nMissing tests: <leader>tm"
    end)
  end)
end

return M
