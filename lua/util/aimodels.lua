-- AI models: find the models on this machine (local servers) and in the clouds you have a
-- key for, search and pick one, or add your own endpoint / model. <leader>am, :AIModels.
--
-- A model is used for
--   chat     llama.vim's <leader>ae (edit the selection) and OpenCode
--   fim      llama.vim's ghost-text autocomplete (llama.cpp servers: /infill)
-- Default (nothing picked): the local Qwen servers of arch-local-ai, as before.
--
-- Found automatically (asked for their model list, local ones only when running):
--   local  Qwen router + autocomplete (arch-local-ai), Ollama :11434, LM Studio :1234,
--          vLLM / other OpenAI-compatible :8000
--   Mac    the Mac Studio AI server: through `localai studio` (the "localai" entry), or
--          straight to it (LLM_BASE_URL on a laptop, ~/.aiserver on the Mac itself)
--   cloud  OpenAI, Anthropic, OpenRouter, Groq, Mistral, DeepSeek, Gemini: when the key is in
--          the environment (OPENAI_API_KEY, ANTHROPIC_API_KEY, …)
--   yours  any OpenAI-compatible endpoint added in the list ("+ Add an endpoint")
--   files  GGUF files on the disk that no server runs yet: "⊞ Model files on this computer"
--          puts one behind the local servers (util/aifiles.lua, `localai model`)
--
-- Saved in stdpath("data")/ai/models.json; typed API keys in ai/keys/<id>.key (mode 600).
-- OpenCode: once a chat model is picked, ai/opencode.json (providers + "model") is
-- generated and OPENCODE_CONFIG points to it (Neovim; zsh exports it for the terminal).
local M = {}

local dir = vim.fn.stdpath("data") .. "/ai"
local state_file = dir .. "/models.json"
M.opencode_file = dir .. "/opencode.json"

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "AI models" })
end

-- ---------------------------------------------------------------- state ----------------

local function read_json(path)
  local f = io.open(path)
  if not f then
    return nil
  end
  local text = f:read("*a")
  f:close()
  local ok, json = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  return ok and type(json) == "table" and json or nil
end

local function write_file(path, text, mode)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
  if mode then
    vim.uv.fs_chmod(path, mode)
  end
end

function M.state()
  return read_json(state_file) or {}
end

local function save(s)
  write_file(state_file, vim.json.encode(s))
end

-- ---------------------------------------------------------------- providers ------------

---Built-in endpoints: the local Qwen servers first, then other local servers, then clouds
local function builtin()
  local l = require("util.localai")
  local anthropic_headers = function(key)
    return { "x-api-key: " .. key, "anthropic-version: 2023-06-01" }
  end
  local list = {
    { id = "localai", name = l.studio.enabled and "Mac Studio, local Qwen when away (localai studio)" or "Local Qwen (router)", base = l.chat_url .. "/v1", where = "local" },
    { id = "localai-fim", name = "Local Qwen (autocomplete)", base = l.fim_url .. "/v1", where = "local", fim = true },
    { id = "ollama", name = "Ollama", base = "http://127.0.0.1:11434/v1", where = "local" },
    { id = "lmstudio", name = "LM Studio", base = "http://127.0.0.1:1234/v1", where = "local" },
    { id = "vllm", name = "vLLM / other :8000", base = "http://127.0.0.1:8000/v1", where = "local" },
    { id = "openai", name = "OpenAI", base = "https://api.openai.com/v1", key_env = "OPENAI_API_KEY", where = "cloud", opencode_id = "openai" },
    { id = "anthropic", name = "Anthropic", base = "https://api.anthropic.com/v1", key_env = "ANTHROPIC_API_KEY", where = "cloud", opencode_id = "anthropic", list_headers = anthropic_headers },
    { id = "openrouter", name = "OpenRouter", base = "https://openrouter.ai/api/v1", key_env = "OPENROUTER_API_KEY", where = "cloud", opencode_id = "openrouter" },
    { id = "groq", name = "Groq", base = "https://api.groq.com/openai/v1", key_env = "GROQ_API_KEY", where = "cloud", opencode_id = "groq" },
    { id = "mistral", name = "Mistral", base = "https://api.mistral.ai/v1", key_env = "MISTRAL_API_KEY", where = "cloud", opencode_id = "mistral" },
    { id = "deepseek", name = "DeepSeek", base = "https://api.deepseek.com/v1", key_env = "DEEPSEEK_API_KEY", where = "cloud", opencode_id = "deepseek" },
    { id = "gemini", name = "Google Gemini", base = "https://generativelanguage.googleapis.com/v1beta/openai", key_env = "GEMINI_API_KEY", where = "cloud", opencode_id = "google" },
  }
  -- Mac Studio AI server (github.com/darktime78/mac-studio-ai-server), straight to its router:
  --   a laptop set up by its setup-client (LLM_BASE_URL / LLM_API_KEY; with arch-local-ai the
  --   "localai" entry above already goes there through `localai studio`)
  --   the Mac Studio itself, after `./install.sh key nvim` there (key in ~/.aiserver/secrets)
  local llm = os.getenv("LLM_BASE_URL") or ""
  local mac_key = vim.fn.expand("~/.aiserver/secrets/devices/nvim")
  local mac
  if llm ~= "" and not l.studio.enabled then
    mac = { id = "aiserver", name = "Mac Studio AI server", base = (llm:gsub("/+$", "")), key_env = "LLM_API_KEY", where = "remote" }
  elseif vim.uv.fs_stat(mac_key) then
    mac = { id = "aiserver", name = "This Mac's AI server", base = "http://127.0.0.1:4000/v1", key_file = mac_key, where = "local" }
  end
  if mac then
    table.insert(list, 3, mac)
  end
  return list
end

---All endpoints: built-in + the ones you added
function M.providers()
  local list = builtin()
  for _, p in ipairs(M.state().custom or {}) do
    p.where = p.where or (p.base:match("^https?://127%.") or p.base:match("^https?://localhost")) and "local" or "remote"
    p.custom = true
    list[#list + 1] = p
  end
  return list
end

function M.provider(id)
  for _, p in ipairs(M.providers()) do
    if p.id == id then
      return p
    end
  end
end

---The provider's API key: from its environment variable or its key file
function M.key(p)
  if p.key_env and (vim.env[p.key_env] or "") ~= "" then
    return vim.env[p.key_env]
  end
  if p.key_file then
    local f = io.open(p.key_file)
    if f then
      local k = vim.trim(f:read("*a"))
      f:close()
      return k ~= "" and k or nil
    end
  end
end

local function server_root(base)
  return (base:gsub("/v1/?$", ""))
end

-- ---------------------------------------------------------------- current choice -------

---{ chat = { p, model }, fim = { p, model } }, the local Qwen servers when nothing is picked
function M.current()
  local s = M.state()
  local function pick(role, def_provider, def_model)
    local c = s[role]
    local p = c and M.provider(c.provider)
    if p then
      return { p = p, model = c.model, picked = true }
    end
    return { p = M.provider(def_provider), model = def_model, picked = false }
  end
  return {
    chat = pick("chat", "localai", vim.g.localai_chat_model or "qwen-agent"),
    fim = pick("fim", "localai-fim", ""),
  }
end

local function short(model)
  model = (model or ""):gsub("^.*/", ""):gsub("%.gguf$", ""):gsub(":latest$", "")
  return #model > 18 and (model:sub(1, 17) .. "…") or model
end

---Statusline labels and where to probe: { fim = { label, host, port }, chat = … };
---port nil = a cloud endpoint (not probed)
function M.targets()
  local c = M.current()
  local function t(sel, default_label)
    local host, port = sel.p.base:match("^http://([^:/]+):(%d+)")
    local label = sel.picked and short(sel.model) ~= "" and short(sel.model) or default_label
    return { label = label, host = host and (host == "localhost" and "127.0.0.1" or host), port = tonumber(port) }
  end
  return { fim = t(c.fim, "fim"), chat = t(c.chat, "qwen") }
end

-- ---------------------------------------------------------------- applying -------------

---llama.vim: chat endpoint + model, autocomplete endpoint + model, API key
function M.apply_llama()
  local c = M.current()
  local cfg = vim.g.llama_config or {}
  cfg.endpoint_inst = c.chat.p.base .. "/chat/completions"
  cfg.model_inst = c.chat.model or ""
  cfg.endpoint_fim = server_root(c.fim.p.base) .. "/infill"
  cfg.model_fim = c.fim.model or ""
  -- one key for both in llama.vim: the chat one (local llama.cpp servers ignore it)
  cfg.api_key = M.key(c.chat.p) or M.key(c.fim.p) or ""
  vim.g.llama_config = cfg
end

local function opencode_v2()
  if vim.g.ai_opencode_v2 ~= nil then
    return vim.g.ai_opencode_v2
  end
  if M._oc_v2 == nil then
    local ok, r = pcall(function()
      return vim.system({ "opencode", "--version" }, { text = true }):wait(5000)
    end)
    local major = ok and tonumber(((r.stdout or "") .. (r.stderr or "")):match("(%d+)%.%d+")) or 1
    M._oc_v2 = major >= 2
  end
  return M._oc_v2
end

local function oc_ref(p, model)
  return (p.opencode_id or ("nvim-" .. p.id)) .. "/" .. model
end

---OpenCode config: "model" + a provider entry for every endpoint OpenCode doesn't know
---(local servers, your own); clouds use OpenCode's own providers and their keys
function M.opencode_config(c, models_cache)
  local v2 = opencode_v2()
  local conf = { ["$schema"] = "https://opencode.ai/config.json", model = oc_ref(c.chat.p, c.chat.model) }
  local providers = {}
  for _, p in ipairs(M.providers()) do
    if not p.opencode_id then
      local ids = vim.deepcopy(models_cache[p.id] or p.models or {})
      if p.id == c.chat.p.id and not vim.tbl_contains(ids, c.chat.model) then
        table.insert(ids, 1, c.chat.model)
      end
      if #ids > 0 then
        local models = {}
        for i, id in ipairs(ids) do
          if i > 200 then
            break
          end
          models[id] = { name = id }
        end
        local keyref = p.key_env and ("{env:" .. p.key_env .. "}") or (p.key_file and ("{file:" .. p.key_file .. "}")) or nil
        if v2 then
          providers["nvim-" .. p.id] = {
            name = p.name,
            package = vim.g.ai_opencode_package or "@opencode/ai/providers/openai-compatible",
            settings = { baseURL = p.base, apiKey = keyref },
            models = models,
          }
        else
          providers["nvim-" .. p.id] = {
            npm = "@ai-sdk/openai-compatible",
            name = p.name,
            options = { baseURL = p.base, apiKey = keyref },
            models = models,
          }
        end
      end
    end
  end
  conf[v2 and "providers" or "provider"] = providers
  return conf
end

function M.write_opencode()
  local c = M.current()
  if not c.chat.picked then
    os.remove(M.opencode_file)
    vim.env.OPENCODE_CONFIG = nil
    return
  end
  if vim.fn.executable("opencode") == 0 and vim.g.ai_opencode_v2 == nil then
    return
  end
  local conf = M.opencode_config(c, M.state().models_cache or {})
  write_file(M.opencode_file, vim.json.encode(conf))
  vim.env.OPENCODE_CONFIG = M.opencode_file
end

---Use a model for a role ("chat" | "fim")
function M.use(role, p, model)
  local s = M.state()
  s[role] = { provider = p.id, model = model }
  save(s)
  M.apply_llama()
  if role == "chat" then
    M.write_opencode()
  end
  pcall(require("util.localai").refresh)
  local what = role == "chat" and "chat, <leader>ae and OpenCode" or "autocomplete"
  local extra = ""
  if role == "chat" and vim.fn.executable("opencode") == 1 then
    extra = "\nOpenCode: new sessions use it (restart a running one; in OpenCode /models switches too)"
  end
  notify(("%s: %s (%s)%s"):format(what, model, p.name, extra))
end

---Back to the local Qwen servers for both roles
function M.reset()
  local s = M.state()
  s.chat, s.fim = nil, nil
  save(s)
  M.apply_llama()
  M.write_opencode()
  pcall(require("util.localai").refresh)
  notify("back to the local Qwen servers (chat: qwen-agent, autocomplete: the FIM server)")
end

-- ---------------------------------------------------------------- discovery ------------

---Ask every endpoint for its models; cb(found, missing): found[p.id] = { {id, ctx, fim} },
---missing = { "Ollama: not running", "OpenAI: no OPENAI_API_KEY", … }
function M.discover(cb, only)
  local found, missing, pending = {}, {}, 0
  local providers = only and { only } or M.providers()
  local function done()
    pending = pending - 1
    if pending == 0 then
      -- remember the lists: OpenCode's config and the next picker open use them
      local s = M.state()
      s.models_cache = s.models_cache or {}
      for id, list in pairs(found) do
        s.models_cache[id] = vim.tbl_map(function(m)
          return m.id
        end, list)
      end
      save(s)
      cb(found, missing)
    end
  end
  pending = 1
  for _, p in ipairs(providers) do
    local key = M.key(p)
    if p.where == "cloud" and not key then
      missing[#missing + 1] = p.name .. ": no " .. (p.key_env or "API key")
    else
      pending = pending + 1
      local cmd = { "curl", "-sS", "--max-time", p.where == "local" and "2" or "10", "-H", "Accept: application/json" }
      if key then
        for _, h in ipairs(p.list_headers and p.list_headers(key) or { "Authorization: Bearer " .. key }) do
          vim.list_extend(cmd, { "-H", h })
        end
      end
      cmd[#cmd + 1] = p.base .. "/models"
      vim.system(cmd, { text = true }, function(r)
        local ok, json = pcall(vim.json.decode, r.stdout or "", { luanil = { object = true, array = true } })
        local list = {}
        if r.code == 0 and ok and type(json) == "table" then
          for _, m in ipairs(json.data or json.models or {}) do
            local id = type(m) == "table" and (m.id or m.name or m.model) or nil
            if type(id) == "string" then
              local ctx = m.context_length or m.max_model_len or m.max_context_length
                or (type(m.meta) == "table" and m.meta.n_ctx_train) or nil
              list[#list + 1] = { id = id, ctx = tonumber(ctx), fim = p.fim or m.owned_by == "llamacpp" }
            end
          end
        end
        vim.schedule(function()
          if #list > 0 then
            table.sort(list, function(a, b)
              return a.id < b.id
            end)
            found[p.id] = list
          else
            local why = r.code ~= 0 and (p.where == "local" and "not running" or "no answer")
              or (ok and type(json) == "table" and json.error and "error: " .. vim.inspect(json.error):sub(1, 60))
              or "no models"
            missing[#missing + 1] = p.name .. ": " .. why
          end
          done()
        end)
      end)
    end
  end
  done()
end

-- ---------------------------------------------------------------- adding your own ------

local function slug(s)
  return (s:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

---"+ Add an endpoint": name, base URL, key (env var name or the key itself), then its models
function M.add(on_added)
  vim.ui.input({ prompt = "Name (e.g. work gateway): " }, function(name)
    if not name or vim.trim(name) == "" then
      return
    end
    vim.ui.input({ prompt = "Base URL (OpenAI-compatible, e.g. http://host:8080/v1): ", default = "http://" }, function(base)
      if not base or not base:match("^https?://.+") then
        return notify("not a URL: " .. tostring(base), vim.log.levels.WARN)
      end
      base = base:gsub("/+$", ""):gsub("/chat/completions$", ""):gsub("/models$", "")
      vim.ui.input({ prompt = "API key: env variable name (ACME_API_KEY), the key itself, or empty: " }, function(key)
        local id = slug(name)
        local p = { id = id, name = vim.trim(name), base = base }
        key = key and vim.trim(key) or ""
        if key:match("^[A-Z_][A-Z0-9_]*$") then
          p.key_env = key
        elseif key ~= "" then
          p.key_file = dir .. "/keys/" .. id .. ".key"
          write_file(p.key_file, key .. "\n", tonumber("600", 8))
        end
        local s = M.state()
        s.custom = vim.tbl_filter(function(c)
          return c.id ~= id
        end, s.custom or {})
        table.insert(s.custom, p)
        save(s)
        M.discover(function(found)
          if found[id] then
            notify(("%s: %d models found"):format(p.name, #found[id]))
            if on_added then
              on_added(id)
            end
          else
            -- no model list there: name the model yourself
            vim.ui.input({ prompt = "No model list at " .. base .. "/models. Model name: " }, function(model)
              if model and vim.trim(model) ~= "" then
                local st = M.state()
                for _, c in ipairs(st.custom) do
                  if c.id == id then
                    c.models = { vim.trim(model) }
                  end
                end
                save(st)
                if on_added then
                  on_added(id)
                end
              end
            end)
          end
        end, M.provider(id))
      end)
    end)
  end)
end

---Remove one of your endpoints (and its key file)
function M.remove(id)
  local s = M.state()
  for _, c in ipairs(s.custom or {}) do
    if c.id == id and c.key_file then
      os.remove(c.key_file)
    end
  end
  s.custom = vim.tbl_filter(function(c)
    return c.id ~= id
  end, s.custom or {})
  if s.models_cache then
    s.models_cache[id] = nil
  end
  for _, role in ipairs({ "chat", "fim" }) do
    if s[role] and s[role].provider == id then
      s[role] = nil
    end
  end
  save(s)
  M.apply_llama()
  M.write_opencode()
end

-- ---------------------------------------------------------------- the picker -----------

local function choose_role(p, model, fim)
  local roles = { { "chat", "Chat: <leader>ae edits + OpenCode" } }
  if fim then
    roles[#roles + 1] = { "fim", "Autocomplete (ghost text)" }
    roles[#roles + 1] = { "both", "Both" }
  end
  if #roles == 1 then
    return M.use("chat", p, model)
  end
  vim.ui.select(roles, {
    prompt = model .. " for",
    format_item = function(r)
      return r[2]
    end,
  }, function(r)
    if not r then
      return
    end
    if r[1] == "both" then
      M.use("fim", p, model)
      M.use("chat", p, model)
    else
      M.use(r[1], p, model)
    end
  end)
end

local function type_model(found)
  local list = vim.tbl_filter(function(p)
    return found[p.id] or p.custom or (p.where == "cloud" and M.key(p))
  end, M.providers())
  if #list == 0 then
    list = M.providers()
  end
  vim.ui.select(list, {
    prompt = "Model on which endpoint?",
    format_item = function(p)
      return ("%-26s %s"):format(p.name, p.base)
    end,
  }, function(p)
    if not p then
      return
    end
    vim.ui.input({ prompt = "Model name on " .. p.name .. ": " }, function(model)
      if model and vim.trim(model) ~= "" then
        choose_role(p, vim.trim(model), p.fim)
      end
    end)
  end)
end

---Picker items (also used by the tests): models of every endpoint that answered
function M.items(found, missing)
  local c = M.current()
  local items = {}
  local function special(text, action, preview)
    items[#items + 1] = { text = text, action = action, preview = { text = preview, ft = "markdown" } }
  end
  special("+ Add an endpoint (your own server or service)…", "add",
    "# Add an endpoint\n\nAny OpenAI-compatible API: a llama.cpp / vLLM / Ollama server on another machine, a company gateway, a cloud service.\n\nAsked: name, base URL (…/v1), API key (an environment variable name, or the key itself: stored in `" .. dir .. "/keys`, mode 600).")
  special("✎ Type a model name (not in the list)…", "type", "# Type a model name\n\nPick the endpoint, then type the model id as the API knows it.")
  special("⊞ Model files on this computer (GGUF: downloads, LM Studio, Ollama…)", "files",
    "# Model files on this computer\n\nGGUF files that no server runs yet: Downloads, LM Studio, the Hugging Face cache, Ollama's models, or any folder (`localai model scan`).\n\nPick one to serve it with the local servers: autocomplete, agent, chat, Claude Code, or as your own router model. Also: search Hugging Face and download.")
  special("↺ Back to the local Qwen servers", "reset", "# Reset\n\nchat: qwen-agent on the router, autocomplete: the FIM server (arch-local-ai), as before any choice.")
  for _, p in ipairs(M.providers()) do
    for _, m in ipairs(found[p.id] or (p.custom and p.models and vim.tbl_map(function(id)
      return { id = id }
    end, p.models)) or {}) do
      local is_chat = c.chat.p.id == p.id and c.chat.model == m.id
      local is_fim = c.fim.p.id == p.id and (c.fim.model == m.id or (c.fim.model == "" and p.fim))
      local key = p.key_env and ("$" .. p.key_env) or (p.key_file and "key file") or "none"
      local lines = {
        "# " .. m.id,
        "",
        "- endpoint: **" .. p.name .. "** (" .. p.where .. ")  `" .. p.base .. "`",
      }
      if m.ctx then
        lines[#lines + 1] = "- context: " .. m.ctx .. " tokens"
      end
      vim.list_extend(lines, {
        "- autocomplete (llama.cpp /infill): " .. ((m.fim or p.fim) and "yes" or "no"),
        "- API key: " .. key,
        "- in use: " .. (is_chat and "chat " or "") .. (is_fim and "autocomplete" or "") .. ((is_chat or is_fim) and "" or "—"),
        "- OpenCode: `" .. oc_ref(p, m.id) .. "`" .. (p.opencode_id and (" (its own " .. p.name .. " provider)") or " (generated provider)"),
      })
      items[#items + 1] = {
        text = p.name .. " " .. m.id,
        provider = p,
        model = m.id,
        fim = m.fim or p.fim,
        mark = (is_chat and "C" or " ") .. (is_fim and "F" or " "),
        preview = { ft = "markdown", text = table.concat(lines, "\n") },
      }
    end
  end
  if #missing > 0 then
    special("· not found: " .. #missing .. " endpoints (see preview)", "none",
      "# Not found\n\n" .. table.concat(vim.tbl_map(function(s)
        return "- " .. s
      end, missing), "\n") .. "\n\nCloud services appear once their key is in the environment (e.g. in ~/.zshrc.local).")
  end
  return items
end

local function handle(item, found)
  if not item then
    return
  end
  if item.action == "add" then
    M.add(function()
      M.pick()
    end)
  elseif item.action == "type" then
    type_model(found)
  elseif item.action == "reset" then
    M.reset()
  elseif item.action == "files" then
    require("util.aifiles").pick()
  elseif item.provider then
    choose_role(item.provider, item.model, item.fim)
  end
end

---<leader>am: search and pick a model
function M.pick()
  notify("asking the endpoints for their models…")
  M.discover(function(found, missing)
    local items = M.items(found, missing)
    local ok_snacks = pcall(function()
      return Snacks.picker.pick
    end)
    if not ok_snacks or not Snacks or not Snacks.picker then
      return vim.ui.select(items, {
        prompt = "AI model",
        format_item = function(it)
          return (it.mark or "  ") .. " " .. it.text
        end,
      }, function(it)
        handle(it, found)
      end)
    end
    Snacks.picker.pick({
      title = "AI models  (C = chat, F = autocomplete)",
      items = items,
      preview = "preview",
      format = function(it)
        if not it.provider then
          return { { "   " }, { it.text, it.action == "none" and "Comment" or "Special" } }
        end
        return {
          { (it.mark or "  ") .. " ", "DiagnosticOk" },
          { ("%-26s "):format(it.provider.name), it.provider.where == "local" and "String" or "Comment" },
          { it.model, "Normal" },
          { it.fim and "  fim" or "", "Comment" },
        }
      end,
      confirm = function(picker, it)
        picker:close()
        vim.schedule(function()
          handle(it, found)
        end)
      end,
      actions = {
        remove_endpoint = function(picker, it)
          if it and it.provider and it.provider.custom then
            picker:close()
            if vim.fn.confirm("Remove the endpoint " .. it.provider.name .. "?", "&Remove\n&Cancel", 2) == 1 then
              M.remove(it.provider.id)
              notify("removed " .. it.provider.name)
            end
          end
        end,
      },
      win = { input = { keys = { ["<c-x>"] = { "remove_endpoint", mode = { "n", "i" }, desc = "Remove your endpoint" } } } },
    })
  end)
end

---:AIModels [add | files | reset | list]
function M.command(args)
  local sub = args[1]
  if sub == "files" then
    require("util.aifiles").pick()
  elseif sub == "add" then
    M.add()
  elseif sub == "reset" then
    M.reset()
  elseif sub == "list" then
    local c = M.current()
    notify(("chat: %s (%s)\nautocomplete: %s (%s)"):format(c.chat.model, c.chat.p.name, c.fim.model ~= "" and c.fim.model or "server default", c.fim.p.name))
  else
    M.pick()
  end
end

function M.setup()
  M.apply_llama()
  if M.current().chat.picked and vim.uv.fs_stat(M.opencode_file) then
    -- written again: the endpoints may have moved since (`localai studio on/off`)
    pcall(M.write_opencode)
    vim.env.OPENCODE_CONFIG = M.opencode_file
  end
  vim.api.nvim_create_user_command("AIModels", function(o)
    M.command(o.fargs)
  end, {
    nargs = "?",
    desc = "AI models: search / pick / add your own",
    complete = function()
      return { "add", "files", "reset", "list" }
    end,
  })
end

return M
