-- Model files on this computer: GGUF files no server runs yet (downloads, LM Studio, the
-- Hugging Face cache, Ollama's models), found by `localai model scan` of arch-local-ai.
-- Picking one puts it behind the local servers:
--   autocomplete  the FIM server (llama.vim's ghost text)       localai model use fim PATH
--   agent / chat  the router's qwen-agent / qwen-chat (OpenCode) localai model use agent PATH
--   code          the router's qwen-code (Claude Code in claude-local)
--   own model     a new router id next to the roles            localai model add ID PATH
-- Then it is a normal local model: <leader>am lists it under the local router.
-- Opened from <leader>am ("⊞ Model files on this computer") or :AIModels files.
local M = {}

local FIELDS = { "path", "size", "name", "arch", "params", "quant", "ctx", "fim", "tools", "think", "source" }

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "AI model files" })
end

local function L()
  return require("util.localai")
end

local function human(bytes)
  bytes = tonumber(bytes) or 0
  if bytes >= 1024 ^ 3 then
    return ("%.1f GB"):format(bytes / 1024 ^ 3)
  end
  return ("%d MB"):format(bytes / 1024 ^ 2)
end

---Rows of `localai model scan --tsv`
function M.parse(out)
  local models = {}
  for line in (out or ""):gmatch("[^\n]+") do
    local cols = vim.split(line, "\t", { plain = true })
    if #cols >= #FIELDS then
      local m = {}
      for i, f in ipairs(FIELDS) do
        m[f] = cols[i]
      end
      m.fim, m.tools, m.think = m.fim == "1", m.tools == "1", m.think == "1"
      models[#models + 1] = m
    end
  end
  return models
end

local function preview(m)
  local can = {}
  if m.fim then
    can[#can + 1] = "autocomplete (FIM)"
  end
  if m.tools then
    can[#can + 1] = "tool calling (agents)"
  end
  if m.think then
    can[#can + 1] = "thinking"
  end
  return table.concat({
    "# " .. m.name,
    "",
    "- file: `" .. m.path .. "`",
    "- found in: " .. m.source,
    "- size: " .. human(m.size) .. (m.params ~= "" and ("  ·  " .. m.params .. " parameters") or "") .. (m.quant ~= "" and ("  ·  " .. m.quant) or ""),
    "- architecture: " .. m.arch .. (m.ctx ~= "" and ("  ·  trained context " .. m.ctx) or ""),
    "- can do: " .. (#can > 0 and table.concat(can, ", ") or "chat only"),
    "",
    "Enter: serve it as autocomplete, agent, chat, Claude Code model, or as your own router model.",
  }, "\n")
end

local function slug(s)
  return (s:lower():gsub("%.gguf$", ""):gsub("[^%w._-]+", "-"):gsub("^-+", ""):gsub("-+$", ""))
end

---What to use a file for, then let localai do it (in a terminal: its checks and warnings show)
function M.choose(m)
  local roles = {}
  local function add(id, text)
    roles[#roles + 1] = { id = id, text = text }
  end
  if m.fim then
    add("fim", "Autocomplete in Neovim (FIM server, ghost text)")
  end
  if m.tools then
    add("agent", "Agent: OpenCode build / plan  (router qwen-agent)")
  end
  add("chat", "Chat: OpenCode chat + browser chat  (router qwen-chat)")
  if m.tools then
    add("code", "Claude Code in claude-local  (router qwen-code)")
  end
  add("own", "My own router model, next to the roles (keeps them as they are)")
  vim.ui.select(roles, {
    prompt = m.name .. " →",
    format_item = function(r)
      return r.text
    end,
  }, function(r)
    if not r then
      return
    end
    if r.id ~= "own" then
      return L().term({ "model", "use", r.id, m.path })
    end
    vim.ui.input({ prompt = "Router id: ", default = slug(vim.fs.basename(m.path):gsub("^ollama:", "")) }, function(id)
      if id and vim.trim(id) ~= "" then
        L().term({ "model", "add", vim.trim(id), m.path })
      end
    end)
  end)
end

local function items(models)
  local list = {
    { special = "search", text = "⇣ Search Hugging Face and download…", preview = { ft = "markdown", text = "# Hugging Face\n\nSearch GGUF models by name, pick a file (size and whether it fits your RAM / GPU are shown), download it into the localai models folder and use it.\n\nRuns `localai model search` in a terminal." } },
    { special = "all", text = "↻ Search the whole disk (slower)", preview = { ft = "markdown", text = "# Whole disk\n\n`localai model scan --all`: your home folder, /mnt, /media, /opt, /srv, /data." } },
  }
  for _, m in ipairs(models) do
    list[#list + 1] = { model = m, text = m.name .. " " .. m.path .. " " .. m.source, preview = { ft = "markdown", text = preview(m) } }
  end
  return list
end

---Pick a model file; opts.all: search the whole disk
function M.pick(opts)
  opts = opts or {}
  local bin = L().exe and L().exe()
  if not bin then
    return
  end
  notify("looking for GGUF files" .. (opts.all and " on the whole disk" or "") .. " …")
  local cmd = { bin, "model", "scan", "--tsv" }
  if opts.all then
    cmd[#cmd + 1] = "--all"
  end
  vim.system(cmd, { text = true }, function(r)
    vim.schedule(function()
      if r.code ~= 0 then
        local err = vim.trim((r.stderr or "") .. (r.stdout or "")):gsub("\27%[[%d;]*m", "")
        return notify("localai model scan failed:\n" .. err
          .. "\n(needs the arch-local-ai with `localai model`; in the nvim-cpp container the host's localai-ctl must allow `model`)", vim.log.levels.ERROR)
      end
      local list = items(M.parse(r.stdout))
      local function handle(it)
        if not it then
          return
        elseif it.special == "search" then
          L().term({ "model", "search" })
        elseif it.special == "all" then
          M.pick({ all = true })
        else
          M.choose(it.model)
        end
      end
      if not (Snacks and Snacks.picker) then
        return vim.ui.select(list, { prompt = "Model file", format_item = function(it)
          return it.text
        end }, handle)
      end
      Snacks.picker.pick({
        title = "Model files on this computer  (fim = autocomplete, tools = agents)",
        items = list,
        preview = "preview",
        format = function(it)
          if it.special then
            return { { "  " }, { it.text, "Special" } }
          end
          local m = it.model
          return {
            { ("%-34s "):format(m.name:sub(1, 34)), "Normal" },
            { ("%8s "):format(human(m.size)), "Number" },
            { ("%-7s %-8s "):format(m.params, m.quant), "Comment" },
            { (m.fim and "fim " or "    ") .. (m.tools and "tools " or "      "), "DiagnosticOk" },
            { m.source, "Comment" },
          }
        end,
        confirm = function(picker, it)
          picker:close()
          vim.schedule(function()
            handle(it)
          end)
        end,
      })
    end)
  end)
end

return M
