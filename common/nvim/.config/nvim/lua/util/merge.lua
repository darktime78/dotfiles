-- Meld-style 3-way merge on top of diffview.nvim's merge tool (plugins/git.lua):
--
--   OURS (left, your branch) │ RESULT (middle, the file that is saved) │ THEIRS (right, incoming)
--
-- In the result:     Alt-← take the left version · Alt-→ take the right version
--                    Alt-b both (left then right) · Alt-B both (right then left)
-- In a side pane:    Alt-→ (left pane) / Alt-← (right pane) pushes that change into the result
-- Everywhere:        Alt-↑ / Alt-↓ previous / next conflict (then change) · <leader>gA resolved
--
-- Also: :MergeTool (<leader>gC) opens it during a merge / rebase / cherry-pick / stash pop,
-- `git mergetool` opens it for one file (common/git/.gitconfig), :MergePractice makes a
-- throwaway repository with conflicts to learn on.
local M = {}

local api = vim.api

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Merge" })
end

local function git(dir, args)
  local r = vim.system(vim.list_extend({ "git" }, args), { cwd = dir, text = true }):wait()
  return r.code == 0, vim.trim(r.stdout or ""), vim.trim(r.stderr or "")
end

local function repo_root()
  local name = api.nvim_buf_get_name(0)
  local dir = (vim.bo.buftype == "" and name ~= "") and vim.fs.dirname(name) or vim.uv.cwd()
  if not (dir and vim.uv.fs_stat(dir)) then
    dir = vim.uv.cwd()
  end
  local ok, out = git(dir, { "rev-parse", "--show-toplevel" })
  return ok and out or nil
end

local NEXT = {
  merge = "commit (lazygit <leader>gg, or git commit)",
  rebase = "git rebase --continue",
  ["cherry-pick"] = "git cherry-pick --continue",
  revert = "git revert --continue",
}

---What is in progress in `dir` and which files still have conflicts.
---@return string? op merge|rebase|cherry-pick|revert
---@return string[] files
function M.state(dir)
  local op
  for _, r in ipairs({ { "MERGE_HEAD", "merge" }, { "CHERRY_PICK_HEAD", "cherry-pick" }, { "REVERT_HEAD", "revert" }, { "REBASE_HEAD", "rebase" } }) do
    if git(dir, { "rev-parse", "-q", "--verify", r[1] }) then
      op = r[2]
      break
    end
  end
  if not op then
    for _, d in ipairs({ "rebase-merge", "rebase-apply" }) do
      local _, p = git(dir, { "rev-parse", "--git-path", d })
      if p ~= "" and vim.uv.fs_stat(p:sub(1, 1) == "/" and p or vim.fs.joinpath(dir, p)) then
        op = "rebase"
      end
    end
  end
  local _, out = git(dir, { "diff", "--name-only", "--diff-filter=U" })
  return op, out ~= "" and vim.split(out, "\n") or {}
end

local HELP = table.concat({
  "Left = OURS · middle = RESULT (saved) · right = THEIRS",
  "Middle: Alt-← / Alt-→ take left / right · Alt-b both · dx neither",
  "Sides: Alt-→ / Alt-← push into the middle",
  "Alt-↑ / Alt-↓ previous / next conflict · u undo (in the middle)",
  "<C-s> save · <leader>gA resolved (git add, next file) · g? all keys",
}, "\n")

---:MergeTool / <leader>gC: the conflicted files in diffview's merge tool.
---@param opts? {dir?: string, file?: string}
function M.open(opts)
  opts = opts or {}
  local dir = opts.dir or repo_root()
  if not dir then
    return notify("Not in a git repository", vim.log.levels.WARN)
  end
  local op, files = M.state(dir)
  if #files == 0 then
    if op then
      return notify(("%s in progress, no conflicts left. Next: %s"):format(op, NEXT[op]))
    end
    return notify("No merge conflicts here. They appear when git merge / rebase / cherry-pick / stash pop stops on a conflict.\n:MergePractice makes a repository to try it on.")
  end
  local cmd = "DiffviewOpen"
  if vim.fs.normalize(dir) ~= vim.fs.normalize(vim.uv.cwd()) then
    cmd = cmd .. " -C" .. vim.fn.fnameescape(dir)
  end
  if opts.file then -- one file (git mergetool): hide its *_BASE_/*_LOCAL_ temp files too
    cmd = cmd .. " -uno -- " .. vim.fn.fnameescape(opts.file)
  end
  -- diffview expands -C and paths with expand(), which drops anything matching 'wildignore'
  -- (options.lua ignores */build/* and */.cache/*)
  local wildignore = vim.o.wildignore
  vim.o.wildignore = ""
  local ok, err = pcall(vim.cmd, cmd)
  vim.o.wildignore = wildignore
  if not ok then
    return notify(tostring(err), vim.log.levels.ERROR)
  end
  local head = opts.file and (opts.file .. ": resolve, then <leader>gA (or close the view) to finish")
    or ("%d file%s with conflicts%s"):format(#files, #files == 1 and "" or "s", op and (" (" .. op .. ")") or "")
  if op == "rebase" then
    head = head .. "\nRebase: OURS (left) is the branch you rebase onto, THEIRS (right) is your commit"
  end
  notify(head .. "\n" .. HELP)
end

---The merge layout of the current diffview tab and the role of the current window.
local function ctx()
  local ok, lib = pcall(require, "diffview.lib")
  local view = ok and lib.get_current_view() or nil
  local layout = view and view.cur_layout
  if not (layout and layout.a and layout.b and layout.c and layout.get_main_win) then
    return nil
  end
  local cur, role = api.nvim_get_current_win(), nil
  for sym, name in pairs({ a = "ours", b = "result", c = "theirs", d = "base" }) do
    if layout[sym] and layout[sym].id == cur then
      role = name
    end
  end
  local main = layout:get_main_win()
  if not (main and main:is_valid() and main.file and main.file.bufnr) then
    return nil
  end
  return { view = view, layout = layout, main = main, role = role }
end

local function conflicts(c)
  local lines = api.nvim_buf_get_lines(c.main.file.bufnr, 0, -1, false)
  return require("diffview.vcs.utils").parse_conflicts(lines, c.main.id)
end

---Put the result window's cursor on the line matching the cursor in `side` (Vim's own
---diff alignment, via a short-lived 'cursorbind').
local function sync_cursor(side, main)
  local s, m = vim.wo[side].cursorbind, vim.wo[main].cursorbind
  vim.wo[side].cursorbind, vim.wo[main].cursorbind = true, true
  vim.cmd("normal! \27")
  vim.wo[side].cursorbind, vim.wo[main].cursorbind = s, m
end

---Take `side` ("ours"|"theirs"|"base") for the conflict or change at the cursor.
function M.take(side)
  local c = ctx()
  if not c then
    return notify("Only in the merge tool (<leader>gC)", vim.log.levels.WARN)
  end
  local from_side = c.role ~= "result"
  if from_side then
    sync_cursor(api.nvim_get_current_win(), c.main.id)
  end
  local actions = require("diffview.actions")
  local _, cur = conflicts(c)
  if cur then
    actions.conflict_choose(side)()
    return
  end
  -- not inside conflict markers: copy the diff hunk, like Meld's arrows
  local ok = pcall(function()
    if from_side then
      actions.diffput("local")()
    else
      actions.diffget(side)()
    end
  end)
  if not ok then
    notify("No conflict or change here to take", vim.log.levels.WARN)
  end
end

---Alt-← / Alt-→: in the result, take that side; in a side pane, push toward the middle.
function M.arrow(dir)
  local c = ctx()
  if not c then
    return vim.cmd("normal! " .. (dir == "left" and "do" or "dp"))
  end
  if c.role == "result" or c.role == nil then
    return M.take(dir == "left" and "ours" or "theirs")
  elseif c.role == "base" then
    return M.take("base")
  elseif (c.role == "ours" and dir == "right") or (c.role == "theirs" and dir == "left") then
    return M.take(c.role)
  end
  notify("Read-only side. Push toward the middle: Alt-→ in the left pane, Alt-← in the right pane")
end

---Alt-b / Alt-B: keep both versions of the conflict (ours first, or theirs first).
function M.both(theirs_first)
  local c = ctx()
  if not c then
    return
  end
  if c.role ~= "result" then
    sync_cursor(api.nvim_get_current_win(), c.main.id)
  end
  local _, cur = conflicts(c)
  if not cur then
    return notify("Cursor is not in a conflict", vim.log.levels.WARN)
  end
  local a, b = cur.ours.content or {}, cur.theirs.content or {}
  if theirs_first then
    a, b = b, a
  end
  local lines = vim.list_extend(vim.list_extend({}, a), b)
  api.nvim_buf_set_lines(c.main.file.bufnr, cur.first - 1, cur.last, false, lines)
  pcall(api.nvim_win_set_cursor, c.main.id, { math.max(cur.first, 1), 0 })
end

---Alt-↑ / Alt-↓: previous / next conflict; once none are left, previous / next change.
function M.jump(delta)
  local c = ctx()
  local r = c and require("diffview.actions").jumpto_conflict(delta, true)
  if not r then
    pcall(vim.cmd, "normal! " .. (delta > 0 and "]c" or "[c"))
  end
end

---Write `buf`; false (and a message) if it did not reach the disk (read-only, swap file, …).
local function save(buf)
  local ok, err = pcall(api.nvim_buf_call, buf, function()
    vim.cmd("silent update")
  end)
  if not ok or vim.bo[buf].modified then
    notify("Could not save " .. vim.fn.bufname(buf) .. (err and (": " .. tostring(err)) or (vim.bo[buf].readonly and ": the buffer is read-only (swap file?)" or "")), vim.log.levels.ERROR)
    return false
  end
  return true
end

local function markers_on_disk(path)
  local f = io.open(path, "r")
  if not f then
    return false
  end
  local text = f:read("*a")
  f:close()
  return text:find("\n<<<<<<< ") ~= nil or text:sub(1, 8) == "<<<<<<< " or text:find("\n>>>>>>> ") ~= nil
end

---<leader>gA: this file is resolved -> save, git add, open the next conflicted file.
function M.resolved()
  local c = ctx()
  if not c then
    return notify("Only in the merge tool (<leader>gC)", vim.log.levels.WARN)
  end
  local file = c.main.file
  local left = conflicts(c)
  if #left > 0 then
    local msg = ("%d conflict%s left in %s. Mark it resolved anyway?"):format(#left, #left == 1 and "" or "s", file.path)
    if vim.fn.confirm(msg, "&Yes\n&No", 2) ~= 1 then
      return
    end
  end
  if not save(file.bufnr) then
    return
  end
  if M._mergetool then
    return vim.cmd("DiffviewClose") -- git mergetool stages it when Neovim exits with 0
  end
  local top = c.view.adapter.ctx.toplevel
  local ok, _, err = git(top, { "add", "--", file.absolute_path })
  if not ok then
    return notify("git add failed: " .. err, vim.log.levels.ERROR)
  end
  local op, files = M.state(top)
  if #files == 0 then
    notify(("All conflicts resolved.%s"):format(op and (" Next: " .. NEXT[op]) or " Review with <leader>gv, then commit."))
    vim.cmd("DiffviewRefresh")
    return
  end
  notify(("%s resolved · %d file%s to go"):format(file.path, #files, #files == 1 and "" or "s"))
  vim.cmd("DiffviewRefresh")
  local view = c.view
  vim.defer_fn(function()
    local nextf = view.files and view.files.conflicting and view.files.conflicting[1]
    if nextf and view.set_file then
      pcall(function()
        require("diffview.async").void(function()
          view:set_file(nextf)
        end)()
      end)
    end
  end, 400)
end

---:DiffviewClose / <leader>gV. Closing a diffview tab that holds unsaved changes fails with
---E445 and leaves a half-closed view, so ask first: save, discard or stay.
function M.close()
  local ok, lib = pcall(require, "diffview.lib")
  local view = ok and lib.get_current_view() or nil
  if view and view.tabpage and api.nvim_tabpage_is_valid(view.tabpage) then
    local changed, names = {}, {}
    for _, w in ipairs(api.nvim_tabpage_list_wins(view.tabpage)) do
      local b = api.nvim_win_get_buf(w)
      if vim.bo[b].modified and vim.bo[b].buftype == "" and not changed[b] then
        changed[b] = true
        names[#names + 1] = vim.fn.fnamemodify(api.nvim_buf_get_name(b), ":.")
      end
    end
    if #names > 0 then
      local ch = vim.fn.confirm("Save changes to " .. table.concat(names, ", ") .. "?", "&Save\n&Discard\n&Cancel", 1)
      for b in pairs(changed) do
        if ch == 1 then
          if not save(b) then
            return
          end
        elseif ch == 2 then
          api.nvim_buf_call(b, function()
            vim.cmd("silent edit!")
          end)
        else
          return
        end
      end
    end
  end
  require("diffview").close()
end

---`git mergetool` (common/git/.gitconfig): Neovim is started on $MERGED from the repository
---top level. Closing the merge view quits; the exit code tells git whether it is resolved.
function M.mergetool()
  local file = vim.fn.argv(0) --[[@as string]]
  if file == "" then
    return notify("git mergetool passes the file name", vim.log.levels.ERROR)
  end
  M._mergetool = vim.fn.fnamemodify(file, ":p")
  M.open({ dir = vim.uv.cwd(), file = file })
  local group = api.nvim_create_augroup("util_merge_tool", { clear = true })
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "DiffviewViewClosed",
    callback = function()
      vim.schedule(function()
        local buf = vim.fn.bufnr(M._mergetool)
        if buf > 0 and vim.bo[buf].modified then
          local ch = vim.fn.confirm("Save " .. file .. "?", "&Save\n&Discard\n&Cancel", 1)
          if ch == 1 and not save(buf) then
            return M.open({ dir = vim.uv.cwd(), file = file })
          elseif ch == 3 then
            return M.open({ dir = vim.uv.cwd(), file = file })
          end
        end
        if markers_on_disk(M._mergetool) then
          local ch = vim.fn.confirm(file .. " still has conflict markers.", "&Leave it unresolved\n&Back to the merge", 2)
          if ch ~= 1 then
            return M.open({ dir = vim.uv.cwd(), file = file })
          end
        end
        vim.cmd("qa!")
      end)
    end,
  })
  -- however Neovim exits (:qa, :wqa, closing the terminal), never report a file that
  -- still has markers as merged
  api.nvim_create_autocmd("ExitPre", {
    group = group,
    callback = function()
      if markers_on_disk(M._mergetool) then
        vim.cmd("cquit 1")
      end
    end,
  })
end

local PRACTICE = {
  base = {
    ["calculator.cpp"] = [[
#include "calculator.h"

int Calculator::add(int a, int b) const {
    return a + b;
}

int Calculator::divide(int a, int b) const {
    return a / b;
}

int Calculator::percent(int value, int pct) const {
    return value * pct / 100;
}
]],
    ["calculator.h"] = [[
#pragma once

constexpr int kVersion = 1;

class Calculator {
public:
    int add(int a, int b) const;
    int divide(int a, int b) const;
    int percent(int value, int pct) const;
};
]],
  },
  -- main: overflow-safe add, version 2
  ours = {
    ["calculator.cpp"] = [[
#include "calculator.h"

#include <limits>

int Calculator::add(int a, int b) const {
    long long sum = static_cast<long long>(a) + b;
    return static_cast<int>(sum);
}

int Calculator::divide(int a, int b) const {
    return a / b;
}

int Calculator::percent(int value, int pct) const {
    return value * pct / 100;
}
]],
    ["calculator.h"] = [[
#pragma once

constexpr int kVersion = 2;

class Calculator {
public:
    int add(int a, int b) const;
    int divide(int a, int b) const;
    int percent(int value, int pct) const;
};
]],
  },
  -- feature: checked add, divide by zero guard (merges cleanly), version 3
  theirs = {
    ["calculator.cpp"] = [[
#include "calculator.h"

#include <stdexcept>

int Calculator::add(int a, int b) const {
    int sum = 0;
    if (__builtin_add_overflow(a, b, &sum)) throw std::overflow_error("add");
    return sum;
}

int Calculator::divide(int a, int b) const {
    if (b == 0) throw std::invalid_argument("divide by zero");
    return a / b;
}

int Calculator::percent(int value, int pct) const {
    return value * pct / 100;
}
]],
    ["calculator.h"] = [[
#pragma once

constexpr int kVersion = 3;

class Calculator {
public:
    int add(int a, int b) const;
    int divide(int a, int b) const;
    int percent(int value, int pct) const;
};
]],
  },
}

---:MergePractice: a throwaway repository (~/.local/state/nvim/merge-practice) where `git merge feature`
---stopped on conflicts, opened in the merge tool.
function M.practice()
  local dir = vim.fs.joinpath(vim.fn.stdpath("state"), "merge-practice")
  vim.fn.delete(dir, "rf")
  vim.fn.mkdir(dir, "p")
  local id = { "-c", "user.name=Practice", "-c", "user.email=practice@localhost", "-c", "commit.gpgsign=false" }
  local function g(args)
    return git(dir, vim.list_extend(vim.list_extend({}, id), args))
  end
  local function write(set)
    for name, text in pairs(PRACTICE[set]) do
      local f = assert(io.open(vim.fs.joinpath(dir, name), "w"))
      f:write(text)
      f:close()
    end
  end
  g({ "init", "-q", "-b", "main" })
  write("base")
  g({ "add", "." })
  g({ "commit", "-q", "-m", "Calculator" })
  g({ "switch", "-q", "-c", "feature" })
  write("theirs")
  g({ "commit", "-q", "-am", "feature: checked add, divide by zero, v3" })
  g({ "switch", "-q", "main" })
  write("ours")
  g({ "commit", "-q", "-am", "main: overflow-safe add, v2" })
  g({ "-c", "merge.conflictStyle=zdiff3", "merge", "-q", "feature" })
  local _, files = M.state(dir)
  if #files == 0 then
    return notify("Could not set up the practice merge in " .. dir, vim.log.levels.ERROR)
  end
  notify(table.concat({
    "Practice repository: " .. dir,
    "main changed add() and the version; feature changed them too and added a divide-by-zero",
    "guard (no conflict: git merged it already, it is in the middle). Resolve both files.",
  }, "\n"))
  M.open({ dir = dir })
end

---Once per conflicted file opened outside the merge tool: say how to resolve it.
function M.hint()
  local buf = api.nvim_get_current_buf()
  if vim.b[buf].merge_hinted or M._mergetool or vim.wo.diff then
    return
  end
  vim.b[buf].merge_hinted = true
  notify("This file has conflicts: <leader>gC opens the 3-way merge (Meld-style).\nOr resolve in place: co ours · ct theirs · cb both · c0 none · ]x next")
end

return M
