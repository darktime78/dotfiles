-- One-key git for the everyday commands (plugins/git.lua keys): branch checkout, fetch,
-- pull, push, stash. Runs in the background, shows git's output, then reloads the open
-- buffers and the gitsigns signs. lazygit (<leader>gg) stays for everything else.
local M = {}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Git" })
end

local function repo_dir()
  local name = vim.api.nvim_buf_get_name(0)
  local dir = (vim.bo.buftype == "" and name ~= "") and vim.fs.dirname(name) or vim.uv.cwd()
  local git = vim.fs.find(".git", { upward = true, path = dir })[1]
  return git and vim.fs.dirname(git) or nil
end

local function refresh()
  vim.cmd("silent! checktime") -- files changed by pull / checkout / stash
  local ok, gs = pcall(require, "gitsigns")
  if ok and gs.refresh then
    pcall(gs.refresh)
  end
end

---git <args> in the repository; on_done(ok, output)
function M.run(args, title, on_done)
  local dir = repo_dir()
  if not dir then
    return notify("not in a git repository", vim.log.levels.WARN)
  end
  notify(title .. " …")
  vim.system(vim.list_extend({ "git" }, args), { cwd = dir, text = true }, function(res)
    vim.schedule(function()
      local out = vim.trim((res.stdout or "") .. "\n" .. (res.stderr or ""))
      local ok = res.code == 0
      if on_done and on_done(ok, out) == false then
        return -- handled
      end
      notify(title .. (ok and "" or " failed") .. (out ~= "" and (":\n" .. out) or ": done"), ok and vim.log.levels.INFO or vim.log.levels.ERROR)
      refresh()
    end)
  end)
end

local function current_branch(dir)
  local r = vim.system({ "git", "branch", "--show-current" }, { cwd = dir, text = true }):wait()
  return vim.trim(r.stdout or "")
end

---Switch to a branch; a remote one gets a local tracking branch. Uncommitted changes in
---the way -> offers to stash them first.
local function switch(name)
  local remote_name = name:match("^remotes/[^/]+/(.+)$") or name:match("^origin/(.+)$")
  local args = remote_name and { "switch", remote_name } or { "switch", name }
  M.run(args, "Switch to " .. (remote_name or name), function(ok, out)
    if ok or not out:match("would be overwritten") then
      return
    end
    if vim.fn.confirm("Uncommitted changes are in the way. Stash them and switch?", "&Stash and switch\n&Cancel", 2) == 1 then
      M.run({ "stash", "push", "--include-untracked", "-m", "before switching to " .. (remote_name or name) }, "Stash", function(sok)
        if sok then
          M.run(args, "Switch to " .. (remote_name or name))
        end
      end)
    end
    return false
  end)
end

---<leader>gk: pick a branch (local and remote) and switch to it; "+ new branch" creates one
function M.checkout()
  local dir = repo_dir()
  if not dir then
    return notify("not in a git repository", vim.log.levels.WARN)
  end
  local r = vim.system({ "git", "branch", "--all", "--sort=-committerdate", "--format=%(refname:short)\t%(committerdate:relative)\t%(subject)" }, { cwd = dir, text = true }):wait()
  local current = current_branch(dir)
  local items, seen = { { name = "+ new branch", new = true } }, {}
  for line in (r.stdout or ""):gmatch("[^\n]+") do
    local name, when, subject = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    if name and name ~= current and not name:match("/HEAD$") and name ~= "origin" then
      local short = name:match("^origin/(.+)$")
      -- a remote branch that exists locally too is listed once (local)
      if not (short and seen[short]) then
        seen[name] = true
        items[#items + 1] = { name = name, when = when, subject = subject }
      end
    end
  end
  vim.ui.select(items, {
    prompt = "Switch branch (now: " .. current .. ")",
    format_item = function(it)
      return it.new and it.name or ("%-40s %-16s %s"):format(it.name, it.when, it.subject)
    end,
  }, function(choice)
    if not choice then
      return
    end
    if choice.new then
      vim.ui.input({ prompt = "New branch from " .. current .. ": " }, function(name)
        if name and vim.trim(name) ~= "" then
          M.run({ "switch", "-c", vim.trim(name) }, "New branch " .. vim.trim(name))
        end
      end)
    else
      switch(choice.name)
    end
  end)
end

function M.fetch()
  M.run({ "fetch", "--all", "--prune", "--tags" }, "Fetch")
end

function M.pull()
  M.run({ "pull" }, "Pull")
end

---Push; the first push of a new branch also sets its upstream (origin)
function M.push()
  local dir = repo_dir()
  if not dir then
    return notify("not in a git repository", vim.log.levels.WARN)
  end
  local up = vim.system({ "git", "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}" }, { cwd = dir, text = true }):wait()
  if up.code == 0 then
    M.run({ "push" }, "Push")
  else
    M.run({ "push", "--set-upstream", "origin", "HEAD" }, "Push (new branch → origin/" .. current_branch(dir) .. ")")
  end
end

---Stash everything (also new files), with an optional message
function M.stash()
  vim.ui.input({ prompt = "Stash message (empty: WIP): " }, function(msg)
    if msg == nil then
      return
    end
    local args = { "stash", "push", "--include-untracked" }
    if vim.trim(msg) ~= "" then
      vim.list_extend(args, { "-m", vim.trim(msg) })
    end
    M.run(args, "Stash")
  end)
end

---Pick a stash: pop / apply / drop
function M.stash_list()
  local dir = repo_dir()
  if not dir then
    return notify("not in a git repository", vim.log.levels.WARN)
  end
  local r = vim.system({ "git", "stash", "list", "--format=%gd\t%cr\t%gs" }, { cwd = dir, text = true }):wait()
  local items = {}
  for line in (r.stdout or ""):gmatch("[^\n]+") do
    local ref, when, msg = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    if ref then
      items[#items + 1] = { ref = ref, when = when, msg = msg }
    end
  end
  if #items == 0 then
    return notify("no stashes")
  end
  vim.ui.select(items, {
    prompt = "Stash",
    format_item = function(it)
      return ("%-10s %-16s %s"):format(it.ref, it.when, it.msg)
    end,
  }, function(it)
    if not it then
      return
    end
    vim.ui.select({ "pop", "apply", "drop", "show diff" }, { prompt = it.ref .. ": " .. it.msg }, function(action)
      if action == "show diff" then
        if vim.fn.exists(":DiffviewOpen") == 2 then
          vim.cmd("DiffviewOpen " .. it.ref .. "^.." .. it.ref)
        else
          vim.cmd("tabnew | setlocal buftype=nofile filetype=diff | silent read !git stash show -p " .. it.ref)
        end
      elseif action == "drop" then
        if vim.fn.confirm("Drop " .. it.ref .. " (" .. it.msg .. ")?", "&Drop\n&Cancel", 2) == 1 then
          M.run({ "stash", "drop", it.ref }, "Stash drop")
        end
      elseif action then
        M.run({ "stash", action, it.ref }, "Stash " .. action)
      end
    end)
  end)
end

---<leader>gm: every git action in one list (with its key)
function M.menu()
  local actions = {
    { "Switch branch / new branch", "gw", M.checkout },
    { "Fetch (all remotes, prune)", "gF", M.fetch },
    { "Pull", "gu", M.pull },
    { "Push (first push sets upstream)", "gU", M.push },
    { "Stash changes (with untracked)", "gz", M.stash },
    { "Stashes: pop / apply / drop / diff", "gZ", M.stash_list },
    { "Status (changed files)", "gs", function() Snacks.picker.git_status() end },
    { "Log", "gl", function() Snacks.picker.git_log() end },
    { "Diff of the working tree", "gv", function() vim.cmd("DiffviewOpen") end },
    { "Resolve merge conflicts (3-way, Meld-style)", "gC", function() require("util.merge").open() end },
    { "Practise merging (throwaway repo)", "gC", function() require("util.merge").practice() end },
    { "lazygit (everything else)", "gg", function() Snacks.lazygit() end },
  }
  vim.ui.select(actions, {
    prompt = "Git",
    format_item = function(a)
      return ("%-44s <leader>%s"):format(a[1], a[2])
    end,
  }, function(a)
    if a then
      a[3]()
    end
  end)
end

return M
