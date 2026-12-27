-- LLVM's own tools on macOS (Apple's clang has no libFuzzer, older Command Line Tools no
-- lldb-dap): Homebrew on Apple silicon, MacPorts (clang-22, lldb-22) on Intel.
local M = {}

---@param name string clang, clang++, lldb-dap
---@return string? full path
function M.bin(name)
  local dirs = { "/opt/homebrew/opt/llvm/bin", "/usr/local/opt/llvm/bin" }
  local ports = vim.fn.glob("/opt/local/libexec/llvm-*/bin", true, true)
  table.sort(ports, function(a, b)
    return (tonumber(a:match("llvm%-(%d+)")) or 0) > (tonumber(b:match("llvm%-(%d+)")) or 0)
  end)
  vim.list_extend(dirs, ports)
  for _, d in ipairs(dirs) do
    if vim.fn.executable(d .. "/" .. name) == 1 then
      return d .. "/" .. name
    end
  end
end

return M
