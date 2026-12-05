-- After a build from Neovim (<leader>mb, :CMakeBuild, the start screen, <leader>tg): run the
-- tests? Asked once the tests are mapped, only for a build folder that has tests.
--   Run all tests · Run the tests of this file · Run the last tests again · Not now
--   Always run all tests after a build · Never ask
-- :CppAfterBuild [ask | all | never] (no argument: show / pick) changes it; remembered in
-- stdpath("state")/cpp-after-build.json. The summary opens to show the results.
local M = {}

local state_file = vim.fn.stdpath("state") .. "/cpp-after-build.json"
local modes = { ask = true, all = true, never = true }

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "After build" })
end

---"ask" (default) | "all" | "never"
function M.mode()
  local f = io.open(state_file)
  if not f then
    return "ask"
  end
  local ok, s = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and type(s) == "table" and modes[s.mode] and s.mode or "ask"
end

function M.set(mode)
  if not modes[mode] then
    return notify("ask, all or never", vim.log.levels.WARN)
  end
  vim.fn.mkdir(vim.fs.dirname(state_file), "p")
  local f = assert(io.open(state_file, "w"))
  f:write(vim.json.encode({ mode = mode }))
  f:close()
  local text = { ask = "ask whether to run the tests", all = "run all tests", never = "don't run tests (and don't ask)" }
  notify("after a build: " .. text[mode] .. "\n(:CppAfterBuild ask | all | never)")
end

local function is_test_file(path)
  local base = vim.fs.basename(path or "")
  return base:match("^test_.+%.c[cxp+]*$") ~= nil or base:match("_test%.c[cxp+]*$") ~= nil
end

---Run tests: "all" (the project), "file" (this test file), "last" (neotest's last run)
function M.run(kind, root)
  local ok, neotest = pcall(require, "neotest")
  if not ok then
    return notify("neotest is not available", vim.log.levels.WARN)
  end
  if kind == "last" then
    neotest.run.run_last()
  elseif kind == "file" then
    neotest.run.run(vim.api.nvim_buf_get_name(0))
  else
    neotest.run.run(root or vim.uv.cwd())
  end
  -- the results as they come in
  pcall(neotest.summary.open)
end

---Called when a build from Neovim is done and its tests are mapped
function M.after_build(root)
  local mode = M.mode()
  if mode == "never" then
    return
  end
  if mode == "all" then
    return M.run("all", root)
  end
  local ok, neotest = pcall(require, "neotest")
  local items = { { "all", "Run all tests" } }
  local file = vim.api.nvim_buf_get_name(0)
  if is_test_file(file) then
    items[#items + 1] = { "file", "Run the tests of " .. vim.fs.basename(file) }
  end
  if ok and neotest.run.get_last_run and neotest.run.get_last_run() then
    items[#items + 1] = { "last", "Run the last tests again" }
  end
  vim.list_extend(items, {
    { "no", "Not now" },
    { "always", "Always run all tests after a build" },
    { "never", "Never ask (:CppAfterBuild ask brings this back)" },
  })
  vim.ui.select(items, {
    prompt = "Build done: run the tests?",
    format_item = function(it)
      return it[2]
    end,
  }, function(it)
    if not it or it[1] == "no" then
      return
    end
    if it[1] == "always" then
      M.set("all")
      return M.run("all", root)
    end
    if it[1] == "never" then
      return M.set("never")
    end
    M.run(it[1], root)
  end)
end

---:CppAfterBuild [ask | all | never]
function M.command(args)
  if args[1] then
    return M.set(args[1])
  end
  local now = M.mode()
  vim.ui.select({ "ask", "all", "never" }, {
    prompt = "After a build (now: " .. now .. ")",
    format_item = function(m)
      return ({ ask = "ask whether to run the tests", all = "run all tests", never = "nothing" })[m]
        .. (m == now and "  ✓" or "")
    end,
  }, function(m)
    if m then
      M.set(m)
    end
  end)
end

return M
