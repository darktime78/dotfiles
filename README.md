# Local Qwen for coding, testing and chat — Arch Linux

Fully local AI for the `nvim-cpp` Neovim config and OpenCode, tuned for an
**Intel i7-1065G7, 16 GB RAM, NVIDIA MX350 2 GB** laptop. Nothing leaves the machine.

| Role | Model | Runs on | Port | Used by |
|---|---|---|---|---|
| Autocomplete (ghost text) | Qwen2.5-Coder-1.5B Q6_K (FIM) | MX350 via Vulkan | 8012 | llama.vim in Neovim |
| Agent: edit, build, test | Qwen3.5-4B UD-Q4_K_XL, thinking off | CPU (or Iris iGPU) | 8080 | OpenCode `build`, `plan`, `tester` |
| Chat | Qwen3.5-9B UD-Q4_K_XL, thinking on | CPU | 8080 | OpenCode `chat`, browser chat |
| Claude Code, offline | Qwen3.5-4B, 128K context (`qwen-code`) | CPU | socket | `claude-local` (Docker, no network) |

One `llama-server` in router mode serves both Qwen3.5 models and loads whichever one is asked
for. By default only one is in RAM at a time.

Why this split:
- **MX350 → autocomplete only.** The 1.5B model fits in its 2 GB, so suggestions don't fight the
  agent for the CPU.
- **CPU → Qwen3.5.** The MX350's memory bandwidth is no better than system RAM, so the bigger
  models run just as fast on the CPU, and the CPU has the RAM to hold them.
- **9B is the ceiling.** Qwen3.6-35B-A3B and Qwen3.6-27B need 17 GB or more, so they don't fit in 16 GB.

## Install

```sh
git clone https://github.com/darktime78/arch-local-ai && cd arch-local-ai
#   (or in the dotfiles: cd ~/.dotfiles/arch-local-ai; the main copy lives there)
./install.sh --dry-run      # see every command first
./install.sh --zram         # install; --zram adds compressed swap in RAM (recommended at 16 GB)
                            # add --docker for the offline Claude Code container
reboot                      # only if the NVIDIA driver was switched
localai status
localai studio setup http://MAC-IP:4000   # optional: agents on the Mac Studio at home (see below)
```

install.sh copies the scripts and settings into your home folder, it doesn't link them: after a
`git pull` that changed `arch-local-ai/`, run `./install.sh` again (your edited `localai.conf`
is kept).

What `install.sh` does. It asks before every system change; `--yes` skips the questions.

1. **Packages from the official repos:**
   - llama.cpp and its Vulkan backend: `llama-cpp`, `ggml-vulkan` (Arch ships the GPU backends
     as separate `ggml-*` packages; without `ggml-vulkan` llama.cpp only uses the CPU).
   - Vulkan drivers and tools: `vulkan-intel`, `vulkan-tools`.
   - `opencode`, `neovim`.
   - The C++ tools the Neovim config uses: cmake, ninja, gdb, clang, gcovr.
   - Kernel headers for each installed kernel.
2. **NVIDIA driver.** The MX350 is a Pascal GPU. Arch's NVIDIA 590 packages no longer support
   Pascal, so the script removes them and installs `nvidia-580xx-dkms` and `nvidia-580xx-utils`
   from the AUR. This needs `paru` or `yay`. CUDA 13 can't build for Pascal either, which is why
   everything here uses llama.cpp's **Vulkan** backend instead of CUDA.
3. **Scripts and services:**
   - `localai`, `localai-fim`, `localai-router` and `cpp-report` go to `~/.local/bin`.
   - Settings go to `~/.config/localai/`.
   - Two systemd **user** services start at login.
4. **OpenCode config:** `~/.config/opencode/opencode.jsonc` plus the `/test`, `/build`, `/cover`
   and `/review` commands. Any existing OpenCode config is backed up first.
5. **Models (about 11 GB):** downloaded from Hugging Face into `~/.local/share/localai/models`.

Until you reboot after a driver switch, autocomplete runs a 0.5B model on the CPU instead.

## Daily use

### In Neovim

| Key | Action |
|---|---|
| (typing in insert mode) | Grey ghost text from the local model; `Tab` accepts it all, `Shift-Tab` one line |
| `<leader>at` | Turn autocomplete on/off |
| `<leader>aa` | Status: services, loaded models, RAM, GPU |
| `<leader>ad` | Doctor: checks the autocomplete really runs on the MX350, with a live test |
| `<leader>as` / `<leader>aS` | Start everything / battery mode (no autocomplete, the MX350 sleeps) |
| `<leader>ax` / `<leader>ar` | Stop all / restart |
| `<leader>ag` / `<leader>ac` | Preload the 4B agent / 9B chat model before you need it |
| `<leader>al` / `<leader>aL` | Logs of the router / autocomplete server |
| `<leader>ab` | Benchmark CPU vs iGPU vs MX350 |
| `<leader>aw` | Browser chat (llama.cpp web UI) |
| `:LocalAI …` | The same as a command, with completion |

The status line shows `󰚩 fim● qwen●`: green when both servers are up, yellow when one is up,
grey when both are down.

All the `<leader>o…` OpenCode keys from before now talk to the local model:
- `<leader>oa`: ask about the code under the cursor.
- `<leader>ob`: fix build errors.
- `<leader>oT`: write tests.
- `<leader>oc`: write tests for uncovered lines.
- `<leader>op`: optimize using the perf profile.
- `<leader>od`: review uncommitted changes.
- `<leader>om`: commit message.

If the router is down when OpenCode starts from Neovim, it is started for you.

### OpenCode

Press **Tab** in OpenCode to switch agents:

| Agent | Model | For |
|---|---|---|
| `build` (default) | 4B | Changing code, running builds and tests |
| `plan` | 4B | Planning without edits |
| `chat` | 9B, thinking | Questions about C++, design, explaining code. Reads files, never edits |
| `@tester` (subagent) | 4B | "Build, run tests, fix failures" loop; the build agent can call it |

Slash commands run the build or tests **before** the model sees the prompt. The model starts
with the result instead of spending slow tool calls to get it, and on this laptop that's the
biggest speed-up:

| Command | What it does |
|---|---|
| `/test` | Build and run GoogleTest, then fix failures one by one |
| `/build` | Build and fix compiler or linker errors |
| `/cover` | Write tests for the lines the coverage report says never run (run `<leader>tC` first) |
| `/review` | Read-only review of uncommitted changes |

Copy `AGENTS.md` into each project root and adjust it. A small model follows "run `cpp-report test`
after every change" much better than it guesses your conventions.

Permissions: cmake, ctest, ninja, make, clang-format, `cpp-report` and read-only git commands run
without asking. Other shell commands ask first. `rm -rf`, `git push`, `git reset --hard` and
`sudo` are denied.

### MCP servers

MCP gives the agent tools and live data it doesn't have: a tracker, Home Assistant, current library docs.
Not needed for code, builds, tests or git: OpenCode reads files and runs commands itself. Every server
takes context, so add only what you use, and pick the Mac's `coder`: the laptop's 4B with 32K struggles.

```sh
opencode mcp add --global time -- uvx mcp-server-time                    # a program on this laptop
opencode mcp add --global ha --url http://HA-IP:8123/api/mcp/assist      # Home Assistant, then:
opencode mcp auth ha                                                     # log in, in the browser
opencode mcp list                                                        # connected?
```

They live in `~/.config/opencode/opencode.jsonc`; `install.sh` carries them over when it replaces the file.
Off for a while: `"disabled": true` in the server's block. Forbid a tool: a last rule in `permissions`,
`{ "action": "ha_*", "resource": "*", "effect": "deny" }`. A local server runs with your rights: install only
ones you trust. When to use it, the web chat and safety: `docs/MCP.md` in mac-studio-ai-server.

### Chat outside the editor

- **Browser:** `localai chat` opens http://127.0.0.1:8080. Pick `qwen-chat` there.
- **Terminal:** run `opencode`, then press Tab to switch to the `chat` agent.

### Who uses the MX350

The MX350 has 2 GB of video memory, enough for **one** job. `localai gpu` chooses which:

| Command | MX350 | Autocomplete | Agent (OpenCode) and `claude-local` |
|---|---|---|---|
| `localai gpu fim` (default) | Autocomplete | MX350 | CPU |
| `localai gpu intel` (best when the iGPU wins `localai bench`) | Autocomplete | MX350 | Intel iGPU, whole models in shared RAM (chat too) |
| `localai gpu agent` | Agent, as many layers as fit | Intel iGPU | Partly MX350 |
| `localai gpu all` | Agent, chat, `claude-local`, as many layers as fit | Intel iGPU | Partly MX350 |
| `localai gpu off` | Unused, sleeps (battery) | Intel iGPU | CPU |
| `localai gpu` | Show the current choice | | |

With the default, **OpenCode not using the MX350 is expected**. `nvidia-smi` shows about
1.5 GB used by the autocomplete server and no extra load while OpenCode answers.

`localai gpu agent` moves the slowest part of OpenCode, reading the long prompt, partly onto the
card. Compare first: `localai bench agent` shows an "MX350" row next to CPU and iGPU (look at
pp512). Chat (9B) stays on the CPU in every mode, because almost none of it fits in 2 GB.

The Intel iGPU has no memory of its own. Mesa's Vulkan driver lets it use up to 3/4 of RAM (about
11–12 GB here), so the whole 9B fits. It doesn't add memory: a model on the iGPU still takes the
same RAM, and generation speed stays close to the CPU because both read the same RAM. What
improves is prompt reading, and the CPU stays free for compiling. Intel's Vulkan driver is less
tested with llama.cpp than NVIDIA's, so check that answers look sane after switching; if they turn
into garbage, set `CACHE_TYPE=f16` or go back with `localai gpu fim`.

`localai doctor` checks the whole chain:
1. Vulkan sees the GPUs.
2. The NVIDIA driver answers.
3. **llama.cpp** sees the MX350 (this is the step that matters).
4. The autocomplete log shows the device and how many layers went onto the GPU.
5. A live completion runs, with its speed.
6. The MX350's memory use is shown, and the result is summarised in one line.

## Choosing models (`localai model`)

The servers aren't tied to the Qwen files `install.sh` downloads. Any GGUF model on the disk,
from Hugging Face or from Ollama can take a role:

| role | used by | needs |
|---|---|---|
| `fim` | autocomplete in Neovim (llama.vim) | FIM tokens (Qwen2.5-Coder, StarCoder2, CodeGemma, DeepSeek-Coder …) |
| `agent` | OpenCode build / plan (`qwen-agent`) | tool calling in the chat template, ≥ 32k context |
| `chat` | OpenCode chat, browser chat (`qwen-chat`) | — |
| `code` | Claude Code in claude-local (`qwen-code`) | tool calling, ≥ 110k context |

```bash
localai model                       # which model each role uses, and your own models
localai model scan                  # GGUF files on this computer, numbered
localai model scan --all            # … on the whole disk (home, /mnt, /media, /opt, /srv, /data)
localai model use fim               # pick from a list (fzf with a preview, or numbers)
localai model use agent 3           # number 3 of the last scan
localai model use chat ~/Downloads/gemma-3-12b-it-Q4_K_M.gguf --ctx 16384
localai model use chat ollama:qwen2.5-coder:7b       # Ollama's file, run by llama.cpp (Ollama itself isn't needed)
localai model use agent hf:unsloth/Qwen3.5-4B-GGUF:Q5_K_M   # download from Hugging Face, then use
localai model search qwen coder     # search Hugging Face, pick a file (size + "fits RAM/GPU"), download
localai model add gemma ~/Downloads/gemma-3-4b-it-Q4_K_M.gguf --device intel   # an extra router model
localai model remove gemma
localai model info 3                # what a file can do: FIM, tools, thinking, trained context
localai model sampling              # the sampling each role and own model gets (see below)
```

- **Where it looks:** the models folder, llama.cpp's cache (`-hf` downloads), the Hugging Face
  cache, Ollama (`~/.ollama`, and the system service's `/var/lib/ollama` if you may read it),
  LM Studio, GPT4All, Jan, `~/models`, `~/Downloads`, plus `MODEL_SEARCH_DIRS="dir1:dir2"` from
  `localai.conf` or the environment. What a file can do is read from the file itself (GGUF
  metadata; cached, so later scans are quick).
- **Checks:** a model without FIM tokens isn't taken for `fim`, one without tool calling isn't
  taken for `agent` / `code` (`--force` overrides). A context larger than the model was
  trained for is lowered to the trained one. You also get a warning when a file is too big
  for the MX350 (autocomplete) or for your RAM.
- **Settings:** `localai.conf` keeps the choice: `AGENT_MODEL` is a file name in the models
  folder, an absolute path, or `ollama:NAME:TAG`. The affected server restarts by itself.
- **Own models** (`localai model add`) go to `~/.config/localai/extra-models.ini` as extra
  router presets. The browser chat and `<leader>am` in Neovim list them. OpenCode needs one
  entry by hand; the command prints it.
- **In Neovim:** `<leader>am` → "⊞ Model files on this computer" lists the same files and
  runs `localai model use / add` for the one you pick.
- **Sampling follows the model.** Each family gets its maker's settings, picked from the GGUF
  (architecture, name, file name) when the router starts. Details below.
- Gated models on Hugging Face (Llama, Gemma): `export HF_TOKEN=hf_…` before downloading.

### Sampling per model (`localai model sampling`)

Models want different sampling: Qwen3.5 runs best at `temp 0.7, top-k 20`, LFM3 at `temp 0.1`,
Gemma at `temp 1.0, top-k 64`. `~/.config/localai/sampling.conf` has one line per family, and
the router applies the matching line to each role and to your own models:

| profile | matches | settings | from |
|---|---|---|---|
| `qwen` | Qwen | models.ini.in's per-role values (thinking for chat, non-thinking for agent and code) | Qwen |
| `lfm` | LFM3, LFM2 | temp 0.1, top-k 50, repeat-penalty 1.1; needs llama.cpp b11960+ | Liquid AI |
| `minicpm` | MiniCPM5 | temp 1.0, top-p 0.95, repeat-penalty 1.15 (prefer Q8_0 files) | OpenBMB |
| `granite` | Granite 4.2 | temp 1.0, top-p 0.95 | IBM |
| `gemma` | Gemma 4 | temp 1.0, top-p 0.95, top-k 64 | Google |
| `default` | anything else | temp 0.7, top-p 0.95, top-k 40, min-p 0.05 | generic |

```bash
localai model sampling                      # what each role and own model gets
localai model use agent LFM3-1.7B-Q4_K_M.gguf   # switches to the lfm settings by itself
localai model sampling chat granite         # force a profile
localai model sampling code "temp=0.3 top-k=30" # your own values
localai model sampling agent auto           # back to "by family" (the default)
localai model sampling agent template       # models.ini.in's values, whatever the model
localai model add mini MiniCPM5-2B-Q8_0.gguf --sampling minicpm
```

- `localai model use` resets a role to `auto`, so a new model never keeps the previous one's
  settings (`--sampling` picks something else). It prints the settings, the maker's note,
  and warns when your llama.cpp is older than the family needs.
- A new family: add a line to `sampling.conf` (`name | regex | key=value … | note`). The first
  line whose pattern matches wins. `install.sh` updates the file unless you edited it.
- Autocomplete is not affected: llama.vim sends its own sampling with each request.
- Thinking stays per role (`enable_thinking`: on for chat, off for agent and code), which Qwen
  and Granite follow; other families ignore it.

## Claude Code offline in Docker (`claude-local`)

Claude Code runs in a container that has **no network at all**. Its one channel is a Unix
socket to the local llama.cpp router, and llama.cpp answers Claude Code's Anthropic-style
requests itself (`/v1/messages`). Nothing reaches Anthropic or the internet.

```
 container (--network none)                    │  host
 claude → 127.0.0.1:8080 → socat → llm.sock ───┼→ localai-sock → llama-server :8080 (qwen-code, 128K)
 your project folder, same path as on the host │  socket: mode 600, owned by you
```

### Setup

```sh
./install.sh --docker      # Docker, socat, the socket service, and builds the image
# (or later:  sudo pacman -S docker socat && claude-local build)
# log out and back in once so the docker group applies
claude-local check         # proves: only loopback, no routes, no DNS, no HTTPS out, model answers
```

Building is the only step that uses the network: Arch packages, googletest sources and the
Claude Code native installer. `CLAUDE_LOCAL_VERSION=latest claude-local build` picks a release
channel or a version; rebuild to update, since the container itself never updates.

### Use

```sh
cd ~/projects/demo
claude-local                    # interactive Claude Code on the local model
claude-local --yolo             # skip permission prompts (no network, only this folder is mounted)
claude-local -p "run the tests and fix the failure"   # one-shot
claude-local shell              # bash in the same container, e.g. to run cmake by hand
claude-local reset              # forget its settings, sessions and trusted folders
```

What the container can reach:

| | Access |
|---|---|
| Your project folder | Read-write, at the same absolute path as on the host. The CMake cache and `compile_commands.json` stay valid on both sides |
| `claude-local-config` volume | Claude Code settings, sessions, trusted folders |
| `/tmp` | 1 GB in RAM, cleared on exit |
| The model | Only through `llm.sock` (owned by you, mode 600) to `127.0.0.1:8080` |
| Network, DNS, other files, `~/.ssh`, Docker socket | None |

It also runs with your UID, no Linux capabilities, `no-new-privileges`, 4 GB of memory
(`CLAUDE_LOCAL_MEMORY`) and at most 1024 processes.

Inside the container:
- **C++ tools:** cmake, ninja, gcc and clang, gdb, `cpp-report`.
- **Offline googletest:** projects that download googletest with `FetchContent` (like the
  `nvim-cpp` template) get a copy baked into the image, so they configure and build without
  network. Other downloaded dependencies need a configured build directory from the host first.
- **Permissions:** `settings.json` allows build, test and read-only git commands without asking.
  It denies `WebFetch`, `WebSearch`, `curl`, `wget` and `git push`.

### Why a 128K context and the 4B model

Claude Code assumes a 200K context window for model names it doesn't know. Its auto-compact
setting can't go below 100K. So the `qwen-code` preset gives the 4B model a 128K window, and the
image sets `CLAUDE_CODE_AUTO_COMPACT_WINDOW=100000`, which makes Claude Code summarise the
conversation before the window overflows. Qwen3.5 keeps a KV cache in only a quarter of its
layers, so this costs about 2–3 GB of RAM on top of the weights.

For a smarter but roughly half as fast agent, set `CODE_MODEL` to the 9B file in `localai.conf`.

### Speed

Claude Code's own instructions and tool list are larger than OpenCode's. On this CPU the first
answer of a session can take **5–10 minutes**; later turns reuse the cached prompt. The image sets
`CLAUDE_CODE_ATTRIBUTION_HEADER=0`, so the start of every request is identical and that cache
actually gets reused. Requests may take up to 30 minutes (`API_TIMEOUT_MS`) before Claude Code
gives up. Keep one session per task, and prefer short, specific requests. OpenCode with `/test`
and `/build` stays the faster option on this laptop.

### Notes

- **Rootless Docker** maps your UID to another one, so the container can't open the socket. Use
  normal Docker, or Podman: `claude-local` uses Podman with `--userns=keep-id` when Docker isn't
  installed.
- **Not working in this container:** web search and web fetch, MCP servers that need the
  internet, plugins from the marketplace, and `/login`. Login isn't needed, because the model is
  local.
- **Test the model endpoint by hand:**
  `curl -s 127.0.0.1:8080/v1/messages -H 'content-type: application/json' -d '{"model":"qwen-code","max_tokens":20,"messages":[{"role":"user","content":"hi"}]}'`.
  It needs a llama.cpp build from 2026 or later.

## Neovim in Docker (`nvim-cpp` container)

The servers stay on the host. The `nvim-cpp` container (`nvimcpp`) uses them like this:

```
 container (--net host)                         │  host
 llama.vim     → 127.0.0.1:8012/infill ─────────┼→ localai-fim
 OpenCode      → 127.0.0.1:8080/v1 ─────────────┼→ localai-router
 localai CMD   → /run/localai-ctl/ctl.sock ─────┼→ localai-ctl → localai CMD (allowlist)
 OpenCode config, /test /build …, cpp-report    │  ~/.config/opencode, ~/.local/bin/cpp-report (read-only)
 ports                                          │  ~/.config/localai/localai.conf (read-only)
```

- **Ports and models:** the container reads `FIM_PORT` and `ROUTER_PORT` from your `localai.conf`,
  so nothing is configured twice.
- **OpenCode:** your `opencode.jsonc` (agents, permissions) and the `/test` `/build` `/cover`
  `/review` commands are mounted read-only; `cpp-report` too, at the same path.
- **`localai` inside the container:** `systemctl`, `journalctl`, `nvidia-smi` and `llama-server`
  don't exist there, so the container's `localai` sends the command to `localai-ctl.service`
  on the host. That socket (mode 600, only your user) runs the real `localai`, but only:
  `status models devices doctor start [dev|battery] stop restart load|unload qwen-agent|qwen-chat|qwen-code
  gpu [fim|intel|agent|all|off] logs [fim|router] bench [agent|chat|fim] chat`, and
  `model [list]`, `model scan [--tsv] [--all]`, `model info|use ROLE|add ID MODEL`, `model remove ID`
  with MODEL a `.gguf` path without spaces, a file name, `ollama:NAME:TAG` or a scan number
  (Neovim's `<leader>am` → "⊞ Model files on this computer" uses these; the paths are the
  host's). `model search` and picking from a list need a terminal: run them on the host.
  Anything else is refused, so OpenCode running shell commands in the container can't use it to
  run arbitrary programs on the host. (Mounting the systemd bus would have allowed exactly that.)
- **`localai stop` / `restart`** never stop `localai-ctl`, so the container can always start the
  servers again.
- **`localai chat`** from the container opens the web UI in the browser on the host.
- **Neovim keys** (`<leader>a…`, `Tab` for ghost text, the statusline) work the same in the
  container and on the host.

Setup on the host: `./install.sh` (re-running is safe) installs and enables `localai-ctl.service`.
Check: `localai status` shows a `localai-ctl` row with the socket path.

## Intel MacBook (macOS 13+)

`./install.sh` on an Intel Mac runs `install-macos.sh`: MacPorts instead of pacman, launchd
instead of systemd, the same `localai`, OpenCode settings and models. Everything runs on the CPU:

- llama.cpp is built on the Mac for its own CPU (`port install ggml -metal +native`, about 15
  minutes): the ready-made package has no AVX-512. `localai doctor` says which one you have.
- autocomplete is the 0.5B model (`PULL_ROLES` in `localai.conf` leaves the 1.5B out).
- no `claude-local`, `localai gpu`, zram or driver steps.
- services: `~/Library/LaunchAgents/com.localai.{router,fim,studio}.plist`; logs:
  `localai logs router` or `~/Library/Logs/localai`.
- how it works: `bin/localai-darwin.sh` gives the scripts `systemctl`, `journalctl`, `free` …
  for launchd, and MacPorts' bash and GNU tools.

## Mac Studio over the home network (`localai studio`)

With a Mac Studio running [mac-studio-ai-server](https://github.com/darktime78/mac-studio-ai-server)
at home, the agents and `claude-local` use its far bigger models (Laguna S 2.1 for code, Qwen4 for
the rest), and this laptop's own models whenever the Mac isn't reachable: on the train, with the
Mac asleep, or its engine stopped (`mode off`). **Autocomplete always stays on the MX350**: a suggestion has
to come back in under a second, and the round trip over Wi-Fi would cost more than it saves.

```
 OpenCode, nvim-cpp container ──┐
 claude-local (Unix socket) ────┴→ localai-studio :8090 ─┬→ Mac Studio :4000   when it answers
                                                         └→ localai-router :8080  otherwise
 llama.vim (autocomplete) ──────→ localai-fim :8012 on the MX350, never through the Mac
```

### Setup

On the Mac Studio, make a key for this laptop (the Mac's firewall already lets the laptops from
`LAPTOP_IPS` reach port 4000):

```sh
./install.sh key laptop-arch            # prints sk-…
```

On the laptop:

```sh
localai studio setup http://192.168.1.20:4000      # asks for the key (or give it as the 2nd word)
localai studio                                     # who answers OpenCode and claude-local now
localai studio test                                # one request: "answered by: studio" or "local"
```

`setup` saves the key in `~/.config/localai/studio.key` (mode 600), checks that the Mac answers
and accepts it, starts `localai-studio.service`, points OpenCode's `local` provider at it and moves
the `claude-local` socket over. Nothing else changes: the agents, slash commands, permissions and
Neovim keys stay as they are.

### How it decides

- Every 15 seconds at most (`STUDIO_CHECK_SECONDS`) it asks the Mac's `/health/liveliness`. A
  request that can't reach the Mac, or that its router turns down with a 5xx before answering
  (its engine stopped, `mode off` on the Mac), goes to the local router straight away: a lost
  Wi-Fi costs one slow answer, not an error.
- On the way to the Mac the model names are translated (`STUDIO_MAP`): `qwen-agent` → `coder`,
  `qwen-chat` → `assistant`, `qwen-code` → `coder`. These entries work wherever the
  answer comes from.
- Whatever key a client sent is replaced by the laptop's device key.
- The other way round, a client that asked for a Mac Studio name (Neovim's `<leader>am` lists
  them: `coder`, `assistant`, `gemma` …) gets the local stand-in while the Mac is away:
  `coder` → `qwen-agent`, `assistant`, `home`, `gemma` → `qwen-chat` (`STUDIO_FALLBACK_MAP`).
  Names with no stand-in (`uncensored`, your fine-tuned `ft-…`) fail instead of quietly
  getting another model.
- `localai studio mode studio` uses only the Mac (requests fail when it's away: good for checking
  that you really get the big model), `mode local` only the laptop, `mode auto` both (default).
- `localai studio models` lists what the Mac has loaded behind each alias and writes these real names
  into OpenCode's `/models`; the service also does it every minute, so after `./install.sh mode nano`
  on the Mac the new name shows up by itself (OpenCode re-reads its config).
  `STUDIO_MODELS_SECONDS=0` in `localai.conf` stops that;
- `localai studio off` goes back to this laptop only (OpenCode straight to the router again;
  `localai-studio` keeps running as a plain pass-through, so a config written while it was on
  still works); `localai studio on` returns.

### claude-local through the Mac

The container still has `--network none`. Its only channel is the same Unix socket; with the Mac
Studio on, the socket leads to `localai-studio` instead of the router, and from there only to the
Mac's router or back to the local one. The first answer of a session comes in seconds instead of
5–10 minutes. `claude-local check` proves the container has no network either way.

### Context sizes

The `qwen-agent` and `qwen-chat` entries stay at the local models' limits (32K agent, 16K chat), so the
same session keeps working when it falls back. The Mac's own entries (`coder`, `assistant`) have its
full context, 128K and 256K: pick them for long sessions at home. While the Mac is away the local
models answer them too, and a session that outgrew their context fails until it is back.

### From the `nvim-cpp` container

It mounts the same `opencode.jsonc`, so OpenCode in the container follows. `localai studio` and
`localai studio test` work there through `localai-ctl`; `setup`, `on`, `off` and `mode` only on
the host, so the key never enters the container.

## Finding duplicate files (`dupes-report`, `/dupes`)

`fclones` does the search; the model only reads a short summary and plans the cleanup.
Nothing is deleted unless you run the cleanup command yourself.

```bash
dupes-report ~/Downloads ~/Pictures /mnt/disk    # scan, print the groups that waste most space
DUPES_MIN=100KiB DUPES_TOP=50 dupes-report ~      # smaller files, longer list
```

In OpenCode: `/dupes ~/Pictures /mnt/disk` runs the same scan with the read-only plan agent, which says
what takes the space, which copy to keep, and gives the commands. Then, by hand:

```bash
r=~/.cache/dupes/report.json
fclones move ~/dupes-trash --dry-run < $r     # preview
fclones move ~/dupes-trash < $r               # move extra copies away; check, then rm -r ~/dupes-trash
fclones link --dry-run < $r                   # or hard-link copies (same disk only), keeps all paths
```

`dupes-report` refuses `/`, `/usr`, `/etc`, `/boot` and `/var/lib`: duplicates there belong to packages.
It skips `.git`, `node_modules`, `.cache` and build folders.

## What speed to expect

These are estimates for this CPU and memory; run `localai bench` to see your real numbers.

| | Generation | Reading the prompt |
|---|---|---|
| Autocomplete 1.5B on the MX350 | ~25–35 tok/s | fast; a suggestion in ~0.5–1.5 s |
| Agent 4B on 4 CPU cores | ~7–11 tok/s | ~40–90 tok/s |
| Chat 9B on 4 CPU cores | ~4–6 tok/s | ~20–40 tok/s |

**The first OpenCode message in a session is the slow one.** OpenCode's own instructions and tool
list are about 10,000 tokens, so the agent needs roughly **2–4 minutes** to read them on the CPU.
After that llama.cpp keeps them cached, so each turn only reads what's new: usually 10–60 seconds
before the answer starts.

To keep it fast:
- **Keep one session open** per task instead of starting new ones.
- **Prefer the slash commands** (`/test`, `/build`) and `<leader>oa` on a selection over vague
  "look at the project" requests.
- **Use the `chat` agent for questions.** It has no tools, so its prompt is much shorter.
- **Plug in and pick the performance profile.** Generation drops a lot at the 15 W battery limit:
  `powerprofilesctl set performance`, if you use power-profiles-daemon.
- **Try the iGPU.** If `localai bench` shows a clearly higher prompt speed (pp512) on the Intel
  iGPU, set `AGENT_DEVICE="intel"` in `~/.config/localai/localai.conf` and run `localai restart`.
  Intel's Vulkan driver on Ice Lake can be unreliable, so check that answers still look right.

## Memory budget (16 GB)

| | RAM |
|---|---|
| Desktop, Neovim, clangd, browser | ~4–6 GB |
| Agent 4B + 32k context | ~3.5 GB |
| *or* chat 9B + 16k context | ~6.5 GB |
| *or* Claude Code: 4B + 128K context (`qwen-code`) | ~5–6 GB, plus up to 4 GB for builds in the container |
| Autocomplete | ~0.3 GB (weights live in the MX350's VRAM) |

Models unload after 20 idle minutes (`IDLE_SECONDS`). `MODELS_MAX=2` keeps both Qwen models in RAM
so switching agents is instant, at about 10 GB. Only do that with zram on and the browser closed.

## Settings — `~/.config/localai/localai.conf`

After editing, run `localai restart`.

| Setting | Default | Change it when… |
|---|---|---|
| `AGENT_DEVICE`, `CHAT_DEVICE` | `none` (CPU) | `localai bench` says the iGPU (`intel`) is faster. For the MX350 use `localai gpu agent` |
| `*_NGL` | `auto` | Layers on the GPU. `auto` lets llama.cpp fit as many as the free memory allows; a number disables that |
| `FIT_TARGET` | 192 | MiB llama.cpp leaves free on each GPU when fitting (its default, 1024, is half the MX350). Raise it on out-of-memory errors |
| `FIM_DEVICE` | `auto` (MX350) | You have no NVIDIA driver: `intel` uses the iGPU, `none` the CPU |
| `AGENT_CTX` | 32768 | Lower it to save RAM. Keep the `limit.context` in `opencode.jsonc` equal |
| `CODE_MODEL`, `CODE_CTX` | 4B, 131072 | 9B for a smarter offline Claude Code; keep `CODE_CTX` ≥ 110000 |
| `MODELS_MAX` | 1 | 2 = no reload when switching agent ↔ chat |
| `THREADS`, `THREADS_BATCH` | 4 / 8 | Try 4 / 4 if the laptop gets hot |
| `CACHE_TYPE` | `q8_0` | `f16` if a model starts producing garbage |
| `IDLE_SECONDS` | 1200 | `-1` keeps models loaded |

To try another model:
1. Download the GGUF file into `~/.local/share/localai/models`.
2. Set `AGENT_MODEL` or `CHAT_MODEL` to its file name.
3. Run `localai restart`.

When Qwen releases a 4B/9B in a newer series, this is the only change needed.

## Troubleshooting

| Symptom | Check |
|---|---|
| OpenCode doesn't use the MX350 | Expected: the agent runs on the CPU and the MX350 does autocomplete. Check with `localai doctor`; move the agent with `localai gpu agent` |
| `nvidia-smi` shows "CUDA Version: 13.0" | That's the newest CUDA the driver supports, not something installed. Nothing here uses CUDA (Vulkan instead); don't install the `cuda` package for this |
| `localai devices`: "no Vulkan devices", but `vulkaninfo` lists the GPUs | The Vulkan backend for llama.cpp is missing: `sudo pacman -S ggml-vulkan`, then `localai restart` |
| `localai devices` shows no NVIDIA | Reboot after the driver install. Then check `nvidia-smi` and `vulkaninfo --summary`. Autocomplete falls back to the CPU in the meantime |
| Autocomplete never appears | Run `localai logs fim` and `curl 127.0.0.1:8012/health`. If the MX350 ran out of memory, set `FIM_CTX=2048` |
| OpenCode says "connection refused" | Run `localai status`, then `localai logs router` |
| OpenCode rejects the config | This file uses the OpenCode **v2** format (`providers`, `package`/`settings`, `agents`, rule-list `permissions`). On OpenCode 1.x, upgrade (`sudo pacman -Syu opencode`) |
| Router says it doesn't know a preset key | Your llama.cpp is too old for one of the options: update `llama-cpp`, or delete that line from `~/.config/localai/models.ini.in` |
| Answers are slow to start | That's prompt reading (see above). Keep the session open; use `/test` and `/build` |
| Tool calls fail or loop | The 4B model is at its limit: split the task, or use `/test` and `/build`, which need fewer tool calls |
| `localai studio` says off right after a successful `setup` | `~/.config/localai/localai.conf` was missing or not yours. Update, `sudo chown "$USER"` the file, run `setup` again |
| No Mac Studio models in OpenCode's `/models` | `localai studio models` prints the reason. A key without `gemma` doesn't show it: make one on the Mac with `./install.sh key NAME coder,assistant,gemma` |
| `localai studio test`: `answered by: local` | The Mac isn't reachable: its IP, `LAPTOP_IPS` there, a VPN here. The server repository has `clients/linux/check-connection.sh` |
| `localai` in the container: "control socket missing" | On the host: `systemctl --user enable --now localai-ctl`, then restart the container |
| `claude-local`: "No model socket" | `localai start`, then `systemctl --user status localai-sock` |
| `claude-local`: permission denied on docker | Log out and back in after `install.sh --docker` (docker group) |
| Claude Code: "prompt is too long" / context errors | Keep `CODE_CTX` at 110000 or more and run `localai restart`; start a new session |
| `Tab` should jump in snippets instead | Set `vim.g.localai_fim_accept = "<M-a>"` in `lua/config/options.lua` |

## Uninstall

```sh
localai uninstall --dry-run   # see what would go
localai uninstall             # asks about each part
localai uninstall --purge     # everything, including the ~11 GB of models and your edited settings
```

| Removed | When |
|---|---|
| Services, `localai*`, `cpp-report`, `claude-local`, OpenCode config and commands, Docker build files | Always (your previous OpenCode config is restored from its backup) |
| Files you edited since install (e.g. `localai.conf`) | Asked; `--yes` keeps them, `--purge` deletes them |
| Models, the `claude-local` image and volume | Asked; `--yes` keeps them, `--purge` deletes them |
| Packages install.sh added (llama-cpp, ggml-vulkan, opencode, …) | Only with `--packages`, after confirming the list. Kernel headers stay while the NVIDIA DKMS driver is installed |

Never undone automatically: the NVIDIA driver (removing it can leave the laptop without its GPU
driver), zram, docker group membership, the Neovim config and `AGENTS.md` in your projects. The
summary at the end prints the command for each. Running it again is safe.

## Files

```
install.sh                    installer (asks before system changes, --dry-run)
uninstall.sh                  remove it again: --dry-run, --yes, --purge, --packages (also: localai uninstall)
bin/localai                   control: start|stop|restart|status|doctor|gpu|logs|models|load|unload|devices|bench|pull|chat|model
bin/localai-fim               autocomplete server launcher (picks the MX350, falls back to the CPU)
bin/localai-router            router launcher (fills models.ini from the settings)
bin/localai-lib.sh            shared helpers: settings, Vulkan devices, Hugging Face downloads
bin/localai-sock              Unix-socket bridge to the router for the offline container
bin/localai-ctl               control socket: allowlisted localai commands for the nvim-cpp container
bin/claude-local              offline Claude Code: run|--yolo|-p|check|shell|build|reset
bin/cpp-report                build|test|coverage|diff reports for OpenCode commands
bin/dupes-report              duplicate files summary (fclones) for /dupes
bin/localai-studio            Mac Studio first, local router when it is away (OpenCode, claude-local)
bin/localai-models            GGUF scanner (disk, Ollama, LM Studio, HF cache) + Hugging Face search
config/localai.conf           your settings  -> ~/.config/localai/
config/models.ini.in          model presets  -> ~/.config/localai/
config/sampling.conf          sampling per model family -> ~/.config/localai/
systemd/*.service             user services  -> ~/.config/systemd/user/
opencode/opencode.jsonc       OpenCode v2 config -> ~/.config/opencode/
opencode/commands/*.md        /test /build /cover /review /dupes
opencode/AGENTS.md            per-project rules template
docker/Dockerfile             offline Claude Code image (Arch, C++ toolchain, googletest source)
docker/entrypoint.sh          in-container socket forward, first-run config, `check`
docker/offline.cmake          FetchContent googletest from the image instead of the network
docker/settings.json          Claude Code permissions inside the container
```
