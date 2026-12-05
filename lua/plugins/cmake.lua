-- cmake-tools.nvim: configure / build / run / debug CMake targets & presets
return {
  {
    "Civitasv/cmake-tools.nvim",
    init = function()
      -- build load limits, ccache, mold for every build
      local ok_buildenv, buildenv = pcall(require, "util.buildenv")
      if ok_buildenv then
        buildenv.setup()
      else
        -- a file a newer dotfiles patch added, not linked yet (install.sh links one by one)
        vim.schedule(function()
          vim.notify("lua/util/buildenv.lua is missing: cd ~/.dotfiles && ./install.sh --links-only", vim.log.levels.WARN)
        end)
      end
      vim.api.nvim_create_user_command("CppFuzz", function(o)
        require("util.fuzz").command(o.fargs)
      end, { nargs = "?", desc = "Fuzz: [target] | crashes" })
      vim.api.nvim_create_user_command("CppAfterBuild", function(o)
        require("util.afterbuild").command(o.fargs)
      end, {
        nargs = "?",
        complete = function()
          return { "ask", "all", "never" }
        end,
        desc = "After a build: ask / run all tests / nothing",
      })
      vim.api.nvim_create_user_command("CppToolchain", function(o)
        require("util.buildenv").toolchain(o.fargs)
      end, { nargs = "?", complete = function() return { "fix", "project" } end, desc = "ccache / mold: status | fix | project (all build folders)" })
      vim.api.nvim_create_user_command("BuildTimes", function()
        require("util.buildenv").times()
      end, { desc = "Last build: where the time went" })
      vim.api.nvim_create_user_command("BuildLoad", function(o)
        require("util.buildenv").command(o.fargs)
      end, {
        nargs = "*",
        desc = "Build load: low | medium | high | max | jobs N | auto",
        complete = function()
          return { "low", "medium", "high", "max", "jobs", "auto" }
        end,
      })
      -- :CppInit [preset]: make a project ready for clangd, CMake, tests (util/project.lua)
      vim.api.nvim_create_user_command("CppInit", function(o)
        require("util.project").init(o.args)
      end, {
        nargs = "?",
        desc = "C++ project: configure + build + clangd + tests",
        complete = function()
          local g = require("util.gtest")
          local root = g.root()
          return root and vim.tbl_map(function(p)
            return p.name
          end, g.configure_presets(root)) or {}
        end,
      })
    end,
    config = function(_, opts)
      require("cmake-tools").setup(opts)
      -- every configure / build keeps clangd and the test summary in step
      require("util.project").hook_cmake_tools()
    end,
    opts = {
      cmake_command = "cmake",
      ctest_command = "ctest",
      cmake_use_preset = true, -- uses CMakePresets.json when present
      cmake_regenerate_on_save = true,
      cmake_generate_options = { "-DCMAKE_EXPORT_COMPILE_COMMANDS=1" },
      cmake_build_options = {},
      cmake_build_directory = "build/${variant:buildType}", -- used when there are no presets
      -- symlink compile_commands.json into the project root for clangd
      -- the root compile_commands.json link: CMake (project-template) and util/project.lua
      -- keep it; cmake-tools' own soft_link failed with EEXIST on every build
      cmake_compile_commands_options = { action = "none" },
      -- :CMakeDebug starts the launch target under GDB (native DAP, gdb >= 14)
      cmake_dap_configuration = {
        name = "cpp (gdb)",
        type = "gdb",
        request = "launch",
        stopAtBeginningOfMainSubprogram = false,
      },
      cmake_executor = { name = "quickfix", opts = {} }, -- build output -> quickfix (errors jumpable)
      cmake_runner = { name = "terminal", opts = {} }, -- program output -> terminal
      cmake_virtual_text_support = true,
    },
    keys = {
      { "<leader>mz", function() require("util.fuzz").fuzz() end, desc = "Fuzz: build the fuzz targets, run one" },
      { "<leader>mZ", function() require("util.fuzz").crashes() end, desc = "Fuzz findings: reproduce / minimize / debug" },
      { "<leader>mR", function() require("util.buildenv").times() end, desc = "Build times report (compile / link / slowest)" },
      { "<leader>mC", function() require("util.buildenv").ccache() end, desc = "ccache: statistics / reset / empty" },
      { "<leader>mL", "<cmd>BuildLoad<cr>", desc = "Build load (low … max: jobs, CPU, memory)" },
      { "<leader>mi", "<cmd>CppInit<cr>", desc = "Init project (configure, build, clangd, tests)" },
      { "<leader>mg", "<cmd>CMakeGenerate<cr>", desc = "Generate (configure)" },
      { "<leader>mb", "<cmd>CMakeBuild<cr>", desc = "Build" },
      { "<leader>mB", "<cmd>CMakeBuild!<cr>", desc = "Clean + build" },
      { "<leader>mr", "<cmd>CMakeRun<cr>", desc = "Run launch target" },
      { "<leader>md", "<cmd>CMakeDebug<cr>", desc = "Debug launch target (gdb)" },
      { "<leader>ma", ":CMakeLaunchArgs ", desc = "Set launch args", silent = false },
      { "<leader>mt", "<cmd>CMakeSelectBuildTarget<cr>", desc = "Select build target" },
      { "<leader>ml", "<cmd>CMakeSelectLaunchTarget<cr>", desc = "Select launch target" },
      { "<leader>my", "<cmd>CMakeSelectBuildType<cr>", desc = "Select build type" },
      { "<leader>mp", "<cmd>CMakeSelectConfigurePreset<cr>", desc = "Select configure preset" },
      { "<leader>mP", "<cmd>CMakeSelectBuildPreset<cr>", desc = "Select build preset" },
      { "<leader>mT", "<cmd>CMakeRunTest<cr>", desc = "Run CTest" },
      { "<leader>mc", "<cmd>CMakeClean<cr>", desc = "Clean" },
      { "<leader>ms", "<cmd>CMakeTargetSettings<cr>", desc = "Target settings" },
      { "<leader>mS", "<cmd>CMakeSettings<cr>", desc = "Project settings" },
      { "<leader>mo", "<cmd>CMakeOpenExecutor<cr>", desc = "Open build output" },
      { "<leader>mq", "<cmd>CMakeStopExecutor<cr>", desc = "Stop build" },
    },
  },

  -- show preset / build type + launch target in the statusline
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      table.insert(opts.sections.lualine_x, 1, {
        function()
          local cmake = require("cmake-tools")
          local cfg = (cmake.has_cmake_preset and cmake.has_cmake_preset() and cmake.get_configure_preset())
            or (cmake.get_build_type and cmake.get_build_type())
            or "?"
          local target = cmake.get_launch_target and cmake.get_launch_target() or nil
          return (" %s%s"):format(cfg, target and ("  " .. target) or "")
        end,
        cond = function()
          local ok, cmake = pcall(require, "cmake-tools")
          return package.loaded["cmake-tools"] ~= nil and ok and cmake.is_cmake_project()
        end,
      })
    end,
  },
}
