-- Debugging with GDB's native DAP (gdb >= 14); on macOS the same configurations run lldb-dap:
--   * breakpoints in the source (F9 / <leader>db, conditional <leader>dB)
--   * dap-ui: Scopes (Locals + *Registers* from gdb), Call stack, Watches,
--     Breakpoints, REPL (accepts raw gdb commands), program console, Disassembly
--   * :GdbDashboard -> classic gdb-dashboard in a terminal tab
--   * arguments from a file: F5 "Launch with arguments file", <leader>dA (util/debugargs.lua)
local function program()
  return require("util.target").program_path() or require("dap").ABORT
end

local function cwd()
  return "${workspaceFolder}"
end

-- macOS: gdb needs its own signing certificate there, lldb-dap (Xcode's Command Line Tools,
-- or Homebrew's LLVM) does not. It runs every "gdb" configuration below, so F5, <leader>md,
-- the arguments file and fuzz findings work the same. vim.g.dap_use_gdb = true: a signed gdb.
local mac = vim.fn.has("mac") == 1 and not vim.g.dap_use_gdb

local function lldb_dap()
  local p = vim.fn.exepath("lldb-dap")
  if p ~= "" then
    return p
  end
  local r = vim.system({ "xcrun", "-f", "lldb-dap" }, { text = true }):wait(3000)
  p = (r and r.code == 0) and vim.trim(r.stdout or "") or ""
  if p ~= "" then
    return p
  end
  return require("util.macllvm").bin("lldb-dap") or "lldb-dap"
end

-- LLVM's own lldb-dap starts programs through Apple's signed debugserver
local function lldb_env()
  for _, base in ipairs({ "/Library/Developer/CommandLineTools/Library", "/Applications/Xcode.app/Contents/SharedFrameworks" }) do
    for _, dir in ipairs({ "/PrivateFrameworks", "" }) do
      local p = base .. dir .. "/LLDB.framework/Versions/A/Resources/debugserver"
      if vim.uv.fs_stat(p) then
        -- nvim-dap hands this to uv.spawn: a "K=V" list that replaces the whole environment
        local list = { "LLDB_DEBUGSERVER_PATH=" .. p }
        for k, v in pairs(vim.fn.environ()) do
          if k ~= "LLDB_DEBUGSERVER_PATH" then
            list[#list + 1] = k .. "=" .. v
          end
        end
        return list
      end
    end
  end
end

-- gdb's launch / attach fields in lldb-dap's words
local function gdb_to_lldb(config, on_config)
  local c = vim.deepcopy(config)
  if type(c.env) == "table" and not vim.islist(c.env) then
    local list = {}
    for k, v in pairs(c.env) do
      list[#list + 1] = k .. "=" .. tostring(v)
    end
    c.env = list
  end
  if c.stopAtBeginningOfMainSubprogram then
    c.initCommands = vim.list_extend(c.initCommands or {}, { "breakpoint set --name main --one-shot true" })
  end
  c.stopAtBeginningOfMainSubprogram = nil
  if c.request == "attach" and type(c.target) == "string" then
    c.attachCommands = { "gdb-remote " .. c.target } -- gdbserver / debugserver on host:port
    c.target = nil
  end
  on_config(c)
end

return {
  {
    "mfussenegger/nvim-dap",
    opts = function()
      local dap = require("dap")

      if mac then
        dap.adapters.gdb = { type = "executable", command = lldb_dap(), options = { env = lldb_env() }, enrich_config = gdb_to_lldb }
      else
        dap.adapters.gdb = {
          type = "executable",
          command = "gdb",
          -- -nh: skip ~/.gdbinit so gdb-dashboard does not write into the DAP stream
          args = { "--interpreter=dap", "-q", "-nh", "--eval-command", "set print pretty on" },
        }
      end

      local gdb_configs = {
        {
          name = "GDB: Launch (CMake launch target)",
          type = "gdb",
          request = "launch",
          program = program,
          args = {},
          cwd = cwd(),
          stopAtBeginningOfMainSubprogram = false,
        },
        {
          name = "GDB: Launch with arguments",
          type = "gdb",
          request = "launch",
          program = program,
          args = function()
            return vim.split(vim.fn.input("Arguments: "), "%s+", { trimempty = true })
          end,
          cwd = cwd(),
        },
        {
          name = "GDB: Launch and stop at main",
          type = "gdb",
          request = "launch",
          program = program,
          cwd = cwd(),
          stopAtBeginningOfMainSubprogram = true,
        },
        {
          name = "GDB: Attach to process",
          type = "gdb",
          request = "attach",
          pid = function()
            return require("dap.utils").pick_process()
          end,
          cwd = cwd(),
        },
        {
          name = "GDB: Attach to gdbserver :1234",
          type = "gdb",
          request = "attach",
          target = "localhost:1234",
          program = program,
          cwd = cwd(),
        },
      }

      -- arguments, environment, working directory from a file (util/debugargs.lua), third
      local ok_args, debugargs = pcall(require, "util.debugargs")
      if ok_args then
        table.insert(gdb_configs, 3, debugargs.dap_config(program))
      end

      -- GDB configs first; keep codelldb configs from the clangd extra after them
      for _, lang in ipairs({ "c", "cpp" }) do
        dap.configurations[lang] = vim.list_extend(vim.deepcopy(gdb_configs), dap.configurations[lang] or {})
      end
    end,
    keys = {
      -- Visual Studio / CLion style function keys
      { "<F5>", function() require("dap").continue() end, desc = "Debug: Start / Continue" },
      { "<S-F5>", function() require("dap").terminate() end, desc = "Debug: Stop" },
      { "<F17>", function() require("dap").terminate() end, desc = "Debug: Stop (S-F5)" },
      { "<F9>", function() require("dap").toggle_breakpoint() end, desc = "Debug: Toggle breakpoint" },
      { "<leader>dA", function() require("util.debugargs").menu() end, desc = "Debug with arguments file (pick / edit)" },
      { "<F10>", function() require("dap").step_over() end, desc = "Debug: Step over" },
      { "<F11>", function() require("dap").step_into() end, desc = "Debug: Step into" },
      { "<F12>", function() require("dap").step_out() end, desc = "Debug: Step out" },

      -- raw gdb views, printed into the dap-ui REPL
      { "<leader>dR", function() require("dap").repl.execute(mac and "register read" or "info registers") end, desc = "GDB: registers" },
      { "<leader>dS", function() require("dap").repl.execute("bt") end, desc = "GDB: backtrace" },
      {
        "<leader>dM",
        function()
          local addr = vim.fn.input("Examine memory at: ", "$sp")
          if addr ~= "" then
            require("dap").repl.execute((mac and "memory read -s1 -fx -c32 " or "x/32xb ") .. addr)
          end
        end,
        desc = "GDB: examine memory",
      },
      { "<leader>dD", "<cmd>DapDisasm<cr>", desc = "Disassembly view" },
      { "<leader>dG", "<cmd>GdbDashboard<cr>", desc = "gdb-dashboard (terminal tab)" },
      {
        "<leader>dF",
        function()
          require("dapui").float_element("scopes", { enter = true, width = 90, height = 40 })
        end,
        desc = "Float scopes (locals + registers)",
      },
    },
  },

  {
    "rcarriga/nvim-dap-ui",
    dependencies = {
      "nvim-neotest/nvim-nio",
      { url = "https://codeberg.org/Jorenar/nvim-dap-disasm.git", name = "nvim-dap-disasm" },
    },
    opts = {
      floating = { border = "rounded" },
      controls = { enabled = true, element = "repl" },
      layouts = {
        {
          position = "left",
          size = 50,
          elements = {
            { id = "scopes", size = 0.50 }, -- Locals + Registers (gdb)
            { id = "stacks", size = 0.25 }, -- call stack / threads
            { id = "watches", size = 0.15 },
            { id = "breakpoints", size = 0.10 },
          },
        },
        {
          position = "bottom",
          size = 14,
          elements = {
            { id = "repl", size = 0.35 }, -- type gdb commands here: x/8xg $sp, info frame …
            { id = "console", size = 0.25 },
            { id = "disassembly", size = 0.40 },
          },
        },
      },
    },
    config = function(_, opts)
      local dap, dapui = require("dap"), require("dapui")

      local ok_disasm, disasm = pcall(require, "dap-disasm")
      if not ok_disasm then
        ok_disasm, disasm = pcall(require, "nvim-dap-disasm")
      end
      if not ok_disasm then
        for _, layout in ipairs(opts.layouts) do
          layout.elements = vim.tbl_filter(function(e)
            return e.id ~= "disassembly"
          end, layout.elements)
        end
      end

      dapui.setup(opts)
      if ok_disasm then
        -- must be set up after dap-ui so it can register its element
        disasm.setup({ dapui_register = true, dapview_register = false, repl_commands = true })
      end

      dap.listeners.after.event_initialized["dapui_config"] = function()
        dapui.open({})
      end
      dap.listeners.before.event_terminated["dapui_config"] = function()
        dapui.close({})
      end
      dap.listeners.before.event_exited["dapui_config"] = function()
        dapui.close({})
      end
    end,
  },
}
