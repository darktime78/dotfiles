-- The programs this config uses, and whether they are installed.
--
--   :Deps               table: what is there, what is missing, what each one is for
--   :Deps install       install the missing required ones (terminal: sudo pacman / apt / brew)
--   :Deps install all   also the optional ones
--   :checkhealth deps   the same as a health report (with versions)
--
-- On start, a missing required program is reported once (again only when the list of
-- missing ones changes).
local M = {}

local mac = vim.fn.has("mac") == 1

-- MacPorts (Intel Macs) names that differ from Homebrew's
local PORT = { llvm = "clang-22 lldb-22", googletest = "gtest", python = "python313" }

-- need: "required" (the editor or the C++ workflow breaks without it) or a feature name
-- bins: any one of them is enough. pkg: package per package manager (false: not packaged;
-- hint says how). min: lowest version.
M.list = {
  -- editor
  { name = "git", need = "required", bins = { "git" }, pkg = { pacman = "git", apt = "git", brew = "git" } },
  { name = "ripgrep", need = "required", bins = { "rg" }, what = "grep, pickers",
    pkg = { pacman = "ripgrep", apt = "ripgrep", brew = "ripgrep" } },
  { name = "fd", need = "required", bins = { "fd", "fdfind" }, what = "file pickers",
    pkg = { pacman = "fd", apt = "fd-find", brew = "fd" } },
  { name = "C compiler", need = "required", bins = { "cc", "gcc", "clang" }, what = "Treesitter parsers",
    pkg = { pacman = "gcc", apt = "build-essential", brew = false }, hint = "xcode-select --install" },
  { name = "tree-sitter", need = "required", bins = { "tree-sitter" }, what = "Treesitter parsers",
    pkg = { pacman = "tree-sitter-cli", apt = false, brew = "tree-sitter-cli" }, hint = "npm install -g tree-sitter-cli" },
  { name = "curl", need = "required", bins = { "curl" }, what = "Mason, plugins",
    pkg = { pacman = "curl", apt = "curl", brew = "curl" } },
  { name = "unzip", need = "required", bins = { "unzip" }, what = "Mason (clangd)",
    pkg = { pacman = "unzip", apt = "unzip", brew = "unzip" } },
  { name = "python3", need = "required", bins = { "python3" }, what = "Mason: clang-format, cmake-format, cmakelint",
    pkg = { pacman = "python", apt = "python3-venv", brew = "python" } },
  { name = "lazygit", need = "required", bins = { "lazygit" }, what = "<leader>gg",
    pkg = { pacman = "lazygit", apt = "lazygit", brew = "lazygit" } },
  -- C++ build / test / debug
  { name = "cmake", need = "required", bins = { "cmake" }, min = "3.21", what = "build, presets, ctest",
    pkg = { pacman = "cmake", apt = "cmake", brew = "cmake" } },
  { name = "ninja", need = "required", bins = { "ninja" }, what = "build",
    pkg = { pacman = "ninja", apt = "ninja-build", brew = "ninja" } },
  -- macOS: lldb-dap (Xcode's, or LLVM's from Homebrew) instead of gdb, which needs a signing
  -- certificate there; vim.g.dap_use_gdb = true to use a signed gdb anyway (plugins/dap.lua)
  mac and { name = "lldb-dap", need = "required", bins = { "lldb-dap" },
    file = { "/Library/Developer/CommandLineTools/usr/bin/lldb-dap",
      "/Applications/Xcode.app/Contents/Developer/usr/bin/lldb-dap", require("util.macllvm").bin("lldb-dap") },
    what = "debugger (F5, <leader>md)", pkg = { brew = "llvm" }, hint = "xcode-select --install" }
  or { name = "gdb", need = "required", bins = { "gdb" }, min = "14", what = "debugger (DAP needs gdb 14+)",
    pkg = { pacman = "gdb", apt = "gdb", brew = "gdb" } },
  { name = "binutils", need = mac and "Linux builds" or "required", bins = { "readelf" },
    what = "ccache / mold check, perf symbols (c++filt)",
    pkg = { pacman = "binutils", apt = "binutils", brew = false }, hint = "macOS: otool and nm (Xcode) instead" },
  { name = "ccache", need = "faster builds", bins = { "ccache" }, pkg = { pacman = "ccache", apt = "ccache", brew = "ccache" } },
  { name = "mold", need = "faster builds", bins = { "mold" }, pkg = { pacman = "mold", apt = "mold", brew = false },
    hint = "macOS: the system linker is used" },
  { name = "GoogleTest", need = "tests", file = { "/usr/include/gtest/gtest.h", "/usr/local/include/gtest/gtest.h",
    "/opt/homebrew/include/gtest/gtest.h", "/opt/local/include/gtest/gtest.h" }, what = "no GoogleTest download per project",
    pkg = { pacman = "gtest", apt = "libgtest-dev", brew = "googletest" } },
  { name = "clang++", need = "fuzzing", bins = mac and {} or { "clang++" }, what = "<leader>mz (libFuzzer, sanitizers)",
    file = mac and { require("util.macllvm").bin("clang++") } or nil,
    pkg = { pacman = "clang compiler-rt", apt = "clang", brew = "llvm" },
    hint = mac and "Apple's clang++ has no libFuzzer: brew install llvm" or nil },
  { name = "gcovr", need = "coverage", bins = { "gcovr" }, min = "7", pkg = { pacman = "gcovr", apt = "gcovr", brew = "gcovr" },
    hint = "pipx install gcovr" },
  { name = "perf", need = "profiling", bins = { "perf" }, pkg = { pacman = "perf", apt = "linux-tools-common", brew = false },
    hint = "Linux only" },
  { name = "flamegraph", need = "profiling", bins = { "inferno-flamegraph", "flamegraph.pl" }, what = "<leader>pf",
    pkg = { pacman = false, apt = false, brew = false }, hint = "cargo install inferno (or yay -S inferno)" },
  -- AI, terminal, clipboard
  { name = "opencode", need = "AI", bins = { "opencode" }, what = "<leader>o…, CodeCompanion chat",
    pkg = { pacman = false, apt = false, brew = "opencode" }, hint = "curl -fsSL https://opencode.ai/install | bash" },
  { name = "tmux", need = "AI", bins = { "tmux" }, what = "OpenCode in a tmux pane (<leader>ov)",
    pkg = { pacman = "tmux", apt = "tmux", brew = "tmux" } },
  { name = "clipboard", need = "clipboard", bins = { "wl-copy", "xclip", "xsel", "pbcopy" }, what = "\"+y to the system clipboard",
    pkg = { pacman = os.getenv("WAYLAND_DISPLAY") and "wl-clipboard" or "xclip",
      apt = os.getenv("WAYLAND_DISPLAY") and "wl-clipboard" or "xclip", brew = false } },
}

local function have_bin(d)
  for _, b in ipairs(d.bins or {}) do
    if vim.fn.executable(b) == 1 then
      return b
    end
  end
  for _, f in ipairs(d.file or {}) do
    if vim.uv.fs_stat(f) then
      return f
    end
  end
end

local function version(bin)
  local r = vim.system({ bin, "--version" }, { text = true }):wait(3000)
  local line = ((r and r.stdout or "") .. "\n"):match("[^\n]*") or ""
  return line:match("(%d+%.%d+%.?%d*)") or line:match("(%d+)")
end

local function older(v, min)
  local a, b = vim.split(v, ".", { plain = true }), vim.split(min, ".", { plain = true })
  for i = 1, math.max(#a, #b) do
    local x, y = tonumber(a[i]) or 0, tonumber(b[i]) or 0
    if x ~= y then
      return x < y
    end
  end
  return false
end

---@return {d: table, found: string?, ver: string?, old: boolean}[]
function M.scan(with_versions)
  local out = {}
  for _, d in ipairs(M.list) do
    local found = have_bin(d)
    local e = { d = d, found = found, old = false }
    if found and d.min and (with_versions or d.need == "required") and d.bins then
      e.ver = version(found)
      e.old = e.ver ~= nil and older(e.ver, d.min)
    end
    out[#out + 1] = e
  end
  return out
end

function M.manager()
  if mac and jit.arch == "x64" and vim.fn.executable("port") == 1 then
    return "port" -- Homebrew has no Intel packages any more
  end
  for _, m in ipairs({ "pacman", "apt", "brew" }) do
    if vim.fn.executable(m == "apt" and "apt-get" or m) == 1 then
      return m
    end
  end
end

---install command for these entries, and the ones that have no package
local function install_cmd(entries)
  local m, pkgs, by_hand = M.manager(), {}, {}
  for _, e in ipairs(entries) do
    local p = m and e.d.pkg and e.d.pkg[m == "port" and "brew" or m]
    if p and m == "port" then
      p = PORT[p] or p
    end
    if p then
      vim.list_extend(pkgs, vim.split(p, " "))
    else
      by_hand[#by_hand + 1] = e.d.name .. ": " .. (e.d.hint or "install it by hand")
    end
  end
  local cmd
  if #pkgs > 0 then
    -- one at a time: a name this system doesn't know doesn't stop the others
    local one = ({
      pacman = "sudo pacman -S --needed --noconfirm",
      apt = "sudo apt-get install -y",
      brew = "brew install",
      port = "sudo port -N install",
    })[m]
    cmd = ("%sfor p in %s; do %s \"$p\" || echo \"!! not installed: $p\"; done"):format(
      m == "brew" and "" or "sudo -v && ", table.concat(pkgs, " "), one)
  end
  return cmd, by_hand
end

local function missing(scan, all)
  return vim.tbl_filter(function(e)
    return (not e.found or e.old) and (all or e.d.need == "required")
  end, scan)
end

---:Deps — the table
function M.show()
  local scan = M.scan(true)
  local lines = { "Programs this Neovim config uses   (:Deps install · :Deps install all · :checkhealth deps)", "" }
  for _, e in ipairs(scan) do
    local mark = (not e.found) and "✗" or (e.old and "!" or "✓")
    local note = e.found and (e.old and ("version " .. e.ver .. ", needs " .. e.d.min) or e.found) or "missing"
    local what = e.d.what or ""
    if vim.fn.strchars(what) > 44 then
      what = vim.fn.strcharpart(what, 0, 43) .. "…"
    end
    lines[#lines + 1] = ("  %s %-12s %-14s %s%s  %s"):format(mark, e.d.name, e.d.need, what,
      string.rep(" ", 44 - vim.fn.strdisplaywidth(what)), note)
  end
  local cmd, by_hand = install_cmd(missing(scan, true))
  lines[#lines + 1] = ""
  if cmd then
    lines[#lines + 1] = "  i: install the missing ones (" .. (M.manager() or "?") .. ")"
  end
  for _, h in ipairs(by_hand) do
    lines[#lines + 1] = "  " .. h
  end
  if not cmd and #by_hand == 0 then
    lines[#lines + 1] = "  everything is installed"
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width + 2, vim.o.columns - 4)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", style = "minimal", border = "rounded", title = " Deps ",
    width = width, height = math.min(#lines, vim.o.lines - 4),
    row = math.floor((vim.o.lines - #lines) / 2 - 1), col = math.floor((vim.o.columns - width) / 2),
  })
  vim.wo[win].cursorline = true
  for _, k in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", k, "<cmd>close<cr>", { buffer = buf, nowait = true })
  end
  vim.keymap.set("n", "i", function()
    vim.cmd("close")
    M.install(true)
  end, { buffer = buf, desc = "Install the missing ones" })
end

---:Deps install [all] — in a terminal (sudo asks for the password there)
function M.install(all)
  local cmd, by_hand = install_cmd(missing(M.scan(true), all))
  if not cmd then
    vim.notify(#by_hand > 0 and ("No package for:\n" .. table.concat(by_hand, "\n")) or "Nothing to install",
      vim.log.levels.INFO, { title = "Deps" })
    return
  end
  vim.cmd("botright 15split")
  vim.cmd.terminal(cmd .. "; echo; echo '[done: press a key to close]'")
  vim.cmd("startinsert")
  if #by_hand > 0 then
    vim.notify("Not packaged here, install by hand:\n" .. table.concat(by_hand, "\n"), vim.log.levels.WARN, { title = "Deps" })
  end
end

---On start: report missing required programs once per change of that list.
function M.startup_check()
  if #vim.api.nvim_list_uis() == 0 then
    return
  end
  local miss = missing(M.scan(false), false)
  local names = vim.tbl_map(function(e)
    return e.d.name .. (e.old and (" (" .. e.ver .. " < " .. e.d.min .. ")") or "")
  end, miss)
  local key = table.concat(names, ",")
  local file = vim.fn.stdpath("state") .. "/deps-missing"
  local last = (vim.fn.filereadable(file) == 1) and (vim.fn.readfile(file)[1] or "") or ""
  if key == last then
    return
  end
  pcall(vim.fn.writefile, { key }, file)
  if #names > 0 then
    vim.notify(
      ("Missing for this config: %s\n:Deps shows what each is for, :Deps install installs them"):format(table.concat(names, ", ")),
      vim.log.levels.WARN, { title = "Deps" })
  end
end

---:checkhealth deps
function M.check()
  local h = vim.health
  local scan = M.scan(true)
  local groups, order = {}, {}
  for _, e in ipairs(scan) do
    if not groups[e.d.need] then
      groups[e.d.need] = {}
      order[#order + 1] = e.d.need
    end
    table.insert(groups[e.d.need], e)
  end
  for _, g in ipairs(order) do
    h.start(g == "required" and "Required" or ("Optional: " .. g))
    for _, e in ipairs(groups[g]) do
      local label = e.d.name .. (e.d.what and (" — " .. e.d.what) or "")
      local m = M.manager()
      local p = m and e.d.pkg and e.d.pkg[m]
      local advice = p and ((m == "brew" and "brew install " or (m == "apt" and "sudo apt install " or "sudo pacman -S ")) .. p)
        or e.d.hint
      if not e.found then
        (g == "required" and h.error or h.warn)(label .. ": missing", advice and { advice } or nil)
      elseif e.old then
        h.warn(("%s: version %s, needs %s"):format(label, e.ver, e.d.min), advice and { advice } or nil)
      else
        h.ok(label .. ": " .. e.found .. (e.ver and (" " .. e.ver) or ""))
      end
    end
  end
end

return M
