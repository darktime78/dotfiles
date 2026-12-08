-- Git on top of LazyVim's defaults (gitsigns hunks, lazygit via Snacks, git pickers):
--   * diffview.nvim   : side-by-side diffs, file/line/repo history, branch review, and a
--                       Meld-style 3-way merge (util/merge.lua): OURS | RESULT | THEIRS
--   * git-conflict.nvim: pick ours/theirs/both in conflict markers
--   * gitsigns extras : inline blame + word diff toggles
return {
  {
    "lewis6991/gitsigns.nvim",
    opts = {
      current_line_blame = false,
      current_line_blame_opts = { delay = 400, virt_text_pos = "eol" },
      current_line_blame_formatter = "<author>, <author_time:%Y-%m-%d> · <summary>",
      preview_config = { border = "rounded" },
    },
    keys = {
      { "<leader>gT", function() require("gitsigns").toggle_current_line_blame() end, desc = "Toggle inline blame" },
      { "<leader>gW", function() require("gitsigns").toggle_word_diff() end, desc = "Toggle word diff" },
    },
  },

  {
    "sindrets/diffview.nvim",
    cmd = {
      "DiffviewOpen", "DiffviewClose", "DiffviewFileHistory", "DiffviewToggleFiles",
      "DiffviewFocusFiles", "DiffviewRefresh",
    },
    init = function()
      local cmd = vim.api.nvim_create_user_command
      cmd("MergeTool", function() require("util.merge").open() end, { desc = "Resolve conflicts in the 3-way merge tool" })
      cmd("MergePractice", function() require("util.merge").practice() end, { desc = "Throwaway repository with conflicts to practise on" })
      vim.api.nvim_create_autocmd("User", {
        pattern = "GitConflictDetected",
        callback = function() require("util.merge").hint() end,
      })
    end,
    opts = function()
      local function m(fn, ...)
        local args = { ... }
        return function() require("util.merge")[fn](unpack(args)) end
      end
      -- Meld-style keys in every window of the merge tool (3- and 4-way layouts)
      local meld = {
        { "n", "<M-Left>", m("arrow", "left"), { desc = "Result: take LEFT (ours) · right pane: push into result" } },
        { "n", "<M-Right>", m("arrow", "right"), { desc = "Result: take RIGHT (theirs) · left pane: push into result" } },
        { "n", "<M-b>", m("both", false), { desc = "Keep both: ours, then theirs" } },
        { "n", "<M-B>", m("both", true), { desc = "Keep both: theirs, then ours" } },
        { "n", "<M-Up>", m("jump", -1), { desc = "Previous conflict (then change)" } },
        { "n", "<M-Down>", m("jump", 1), { desc = "Next conflict (then change)" } },
      }
      return {
        enhanced_diff_hl = true,
        view = {
          -- like Meld: ours | result | theirs side by side (g<C-x> cycles to other layouts)
          merge_tool = { layout = "diff3_horizontal", disable_diagnostics = true, winbar_info = true },
        },
        keymaps = { diff3 = meld, diff4 = meld },
      }
    end,
    config = function(_, opts)
      require("diffview").setup(opts)
      -- closing with unsaved changes: ask save / discard / cancel (util/merge.lua)
      vim.api.nvim_create_user_command("DiffviewClose", function()
        require("util.merge").close()
      end, { desc = "Close the diffview tab (asks about unsaved changes)" })
    end,
    keys = {
      { "<leader>gC", function() require("util.merge").open() end, desc = "Merge conflicts (3-way, Meld-style)" },
      { "<leader>gA", function() require("util.merge").resolved() end, desc = "Merge: file resolved (save, git add, next)" },
      { "<leader>gv", "<cmd>DiffviewOpen<cr>", desc = "Diffview: working tree" },
      { "<leader>gV", function() require("util.merge").close() end, desc = "Diffview: close" },
      { "<leader>gH", "<cmd>DiffviewFileHistory %<cr>", desc = "Diffview: file history" },
      { "<leader>gH", ":DiffviewFileHistory<cr>", mode = "x", desc = "Diffview: history of selected lines" },
      { "<leader>gR", "<cmd>DiffviewFileHistory<cr>", desc = "Diffview: repo history" },
      {
        "<leader>gM",
        function()
          vim.cmd("DiffviewOpen " .. require("util.ai_context").git_base() .. "...HEAD")
        end,
        desc = "Diffview: branch vs main (PR review)",
      },
    },
  },

  -- one key per everyday command (util/git.lua); LazyVim's gs status, gl log, gS stashes
  -- and lazygit (gg) stay
  {
    "folke/snacks.nvim",
    keys = {
      { "<leader>gm", function() require("util.git").menu() end, desc = "Git menu (all actions)" },
      { "<leader>gw", function() require("util.git").checkout() end, desc = "Switch branch (or new)" },
      { "<leader>gF", function() require("util.git").fetch() end, desc = "Fetch (all, prune)" },
      { "<leader>gu", function() require("util.git").pull() end, desc = "Pull" },
      { "<leader>gU", function() require("util.git").push() end, desc = "Push (sets upstream)" },
      { "<leader>gz", function() require("util.git").stash() end, desc = "Stash (with untracked)" },
      { "<leader>gZ", function() require("util.git").stash_list() end, desc = "Stashes: pop / apply / drop" },
    },
  },

  {
    "akinsho/git-conflict.nvim",
    version = "*",
    event = "LazyFile",
    -- in a conflicted file: co ours · ct theirs · cb both · c0 none · ]x / [x next / prev conflict
    opts = { default_mappings = true, disable_diagnostics = true },
    keys = {
      { "<leader>gx", "<cmd>GitConflictListQf<cr>", desc = "List conflicts (quickfix)" },
    },
  },
}
