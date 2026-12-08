-- CodeCompanion (olimorris/codecompanion.nvim): a chat buffer in Neovim.
--   chat     OpenCode over ACP (Agent Client Protocol: `opencode acp`): OpenCode's agent
--            with its tools, its model and permissions, in a Neovim buffer — you send
--            buffers, selections, #{…} variables and /commands from Neovim
--   inline   :CodeCompanion <prompt> (and <leader>Ci) edits the buffer in place; ACP agents
--            only chat, so this uses the model picked in <leader>am (default: local Qwen)
-- Keys: <leader>C… (below). OpenCode's own TUI: <leader>oO (split, tmux, terminal window).
-- The model: OpenCode's config, or the one picked in <leader>am (OPENCODE_CONFIG) — the
-- `opencode acp` process starts from Neovim, so it gets the same.
-- :checkhealth codecompanion checks the setup.

-- the chat model picked in <leader>am, split into what the openai_compatible adapter wants
local function picked()
  local ok, a = pcall(require, "util.aimodels")
  if not ok then
    local l = require("util.localai")
    return { url = l.router_url, path = "/v1", model = "qwen-chat", key = nil }
  end
  local c = a.current().chat
  local url = c.p.base:match("^(https?://[^/]+)") or c.p.base
  return { url = url, path = c.p.base:sub(#url + 1), model = c.model, key = a.key(c.p) }
end

local function ensure_router()
  pcall(function()
    require("util.localai").ensure_router()
  end)
end

return {
  {
    "olimorris/codecompanion.nvim",
    -- v20 needs Neovim 0.12; on 0.11 the last release for it (same setup, OpenCode ACP too)
    tag = vim.fn.has("nvim-0.12") == 0 and "v19.27.0" or nil,
    dependencies = { "nvim-lua/plenary.nvim", "nvim-treesitter/nvim-treesitter" },
    cmd = { "CodeCompanion", "CodeCompanionChat", "CodeCompanionActions", "CodeCompanionCmd" },
    keys = {
      { "<leader>Cc", function() ensure_router() vim.cmd("CodeCompanionChat Toggle") end, mode = { "n", "x" }, desc = "Chat: OpenCode (ACP)" },
      { "<leader>Cn", function() ensure_router() vim.cmd("CodeCompanionChat") end, desc = "New chat" },
      { "<leader>Ca", "<cmd>CodeCompanionActions<cr>", mode = { "n", "x" }, desc = "Actions (prompts, chats)" },
      { "<leader>Cs", "<cmd>CodeCompanionChat Add<cr>", mode = "x", desc = "Add the selection to the chat" },
      { "<leader>Ci", ":CodeCompanion ", mode = { "n", "x" }, desc = "Inline edit (picked model)" },
      { "<leader>Cl", function() ensure_router() vim.cmd("CodeCompanionChat adapter=picked") end, desc = "Chat with the picked model (no agent)" },
    },
    opts = {
      interactions = {
        chat = { adapter = "opencode" },
        inline = { adapter = "picked" },
        cmd = { adapter = "picked" },
      },
      adapters = {
        acp = {
          opencode = function()
            return require("codecompanion.adapters").extend("opencode", {
              commands = { default = { "opencode", "acp" } },
              -- a local model may still be loading on the first request
              defaults = { timeout = 60000 },
            })
          end,
        },
        http = {
          -- the model picked in <leader>am, read on every request (the local Qwen router
          -- by default; Ollama, LM Studio, a cloud model, your own endpoint)
          picked = function()
            return require("codecompanion.adapters").extend("openai_compatible", {
              name = "picked",
              formatted_name = "Picked model (<leader>am)",
              env = {
                url = function()
                  return picked().url
                end,
                api_key = function()
                  return picked().key or "none"
                end,
                chat_url = function()
                  return picked().path .. "/chat/completions"
                end,
                models_endpoint = function()
                  return picked().path .. "/models"
                end,
              },
              schema = {
                model = {
                  default = function()
                    return picked().model
                  end,
                },
              },
            })
          end,
        },
      },
      display = {
        chat = { window = { layout = "vertical", position = "right", width = 0.4 } },
      },
    },
  },

  {
    "folke/which-key.nvim",
    optional = true,
    opts = { spec = { { "<leader>C", group = "CodeCompanion (OpenCode ACP)", icon = { icon = "󰭹 ", color = "purple" } } } },
  },
}
