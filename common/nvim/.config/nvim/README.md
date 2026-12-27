# Neovim C/C++ IDE (LazyVim, craftzdog style)

A LazyVim-based config like [craftzdog/dotfiles-public](https://github.com/craftzdog/dotfiles-public)
(solarized-osaka, transparent, same basic keymaps) extended into a C++ workbench:

| Feature | Plugins / tools |
|---|---|
| LSP, clang-tidy, header/source switch | clangd + clangd_extensions (LazyVim `lang.clangd`) |
| CMake configure / build / run / debug, presets, targets | cmake-tools.nvim (LazyVim `lang.cmake`) |
| Debugging with breakpoints, registers, stack, disassembly | nvim-dap + GDB native DAP, nvim-dap-ui, nvim-dap-disasm |
| Classic gdb-dashboard | `:GdbDashboard` (gdb + dashboard in a terminal tab) |
| GoogleTest runner / debug a single test | neotest + neotest-gtest |
| Coverage of the tests in the gutter | gcov → gcovr (lcov) → nvim-coverage |
| Formatting on save | conform.nvim: clang-format, cmake-format, mbake |
| Snippets: classes, lambdas, templates, gtest | LuaSnip (`luasnippets/cpp.lua`) |
| Profiling: flamegraphs with filters, hotspot table, diff | perf + inferno / FlameGraph (`lua/util/perf.lua`) |
| Hot source lines highlighted in the editor | perfanno.nvim |
| Git: hunks, blame, lazygit, diffs, history, Meld-style 3-way merge, branch review | gitsigns, Snacks lazygit, diffview.nvim, git-conflict.nvim |
| AI pair programming with build / test / coverage / perf / git context | OpenCode + opencode.nvim |
| AI chat in a Neovim buffer (OpenCode over ACP, or the picked model) | CodeCompanion.nvim |
| Local autocomplete and local Qwen agent/chat (no cloud) | llama.vim + llama.cpp (arch-local-ai) |

## Layout

```
~/.config/nvim
├── init.lua
├── lua/config/{lazy,options,keymaps,autocmds}.lua
├── lua/plugins/{colorscheme,coding,editor,ui,cpp,cmake,dap,test,coverage,formatting,snippets,perf,git,opencode,codecompanion,localai}.lua
├── lua/util/{run,target,gdb_dashboard,gtest,project,coverage,missing_tests,perf,ai_context,discipline,localai,aimodels,aifiles,buildenv,git,fuzz,debugargs,afterbuild,opencode_tui,merge,deps}.lua
├── luasnippets/cpp.lua
└── extras/gdbinit.d/init          -> copy to ~/.gdbinit.d/init
project-template/                   -> sample CMake + GTest project to try everything
```

## Install

System packages (Debian/Ubuntu names; adjust for your distro):

```sh
sudo apt install neovim git ripgrep fd-find build-essential clang cmake ninja-build gdb python3-pip pipx
pipx install gcovr      # >= 7 (needs --lcov)
pipx install mbake      # Makefile formatter (optional)
pip install --user pygments   # syntax highlighting inside gdb-dashboard

# profiling
sudo apt install linux-tools-common linux-tools-$(uname -r)   # perf (Debian: linux-perf, Arch/Fedora: perf)
cargo install inferno           # inferno-collapse-perf / inferno-flamegraph / inferno-diff-folded
# or: git clone https://github.com/brendangregg/FlameGraph ~/FlameGraph
#     and set vim.g.flamegraph_dir = "~/FlameGraph" in lua/config/options.lua

# allow perf for normal users (persist it in /etc/sysctl.d/ if you like)
sudo sysctl kernel.perf_event_paranoid=1
sudo sysctl kernel.kptr_restrict=0     # only needed for kernel symbols

# git + AI
sudo apt install lazygit               # or: brew install lazygit / pacman -S lazygit
curl -fsSL https://opencode.ai/install | bash   # or: npm i -g opencode-ai
opencode auth login                    # pick a provider once
```

macOS (the dotfiles' `install.sh` does all of this: part `dev`, `install/packages/Brewfile.dev`):

```sh
xcode-select --install          # Apple's clang, clang++, swift, lldb, lldb-dap, git, make
brew install neovim git ripgrep fd cmake ninja ccache googletest gcovr clang-format \
  tree-sitter-cli python lazygit opencode llvm   # llvm: libFuzzer for <leader>mz (Apple's clang has none)
```

Intel Mac: MacPorts instead (`install/packages/macports-dev.txt`; `:Deps install` uses `port`
there): `clang-22` has libFuzzer, `lldb-22` has lldb-dap, which the tools of macOS 13 lack.

Debugging on macOS: every configuration here (F5, `<leader>md`, `<leader>dA`, fuzz findings) runs
**lldb-dap** instead of gdb: gdb from Homebrew runs on Apple silicon only after you sign it with a
certificate of your own. The REPL takes lldb commands (`<leader>dR` = `register read`,
`<leader>dM` = `memory read`); `:GdbDashboard` needs gdb. A signed gdb anyway:
`vim.g.dap_use_gdb = true` in `options.lua`.

**Check what is missing:** `:Deps` lists every program this config uses (required ones and
the optional ones per feature: faster builds, tests, fuzzing, coverage, profiling, AI,
clipboard), `i` there or `:Deps install` installs the missing required ones (`:Deps install
all`: the optional ones too; pacman, apt or brew, in a terminal), and `:checkhealth deps`
shows the same with versions. A missing required program is also reported once after start.

Requirements worth checking: **Neovim ≥ 0.10** (0.11 recommended), **gdb ≥ 14** (`gdb --version`;
the DAP interpreter appeared in 14), CMake ≥ 3.21 for the presets, and a Nerd Font in your terminal.
clangd, clang-format, cmake-format (cmakelang) and cmakelint are installed by Mason automatically.

```sh
mv ~/.config/nvim ~/.config/nvim.bak 2>/dev/null
cp -r nvim-cpp ~/.config/nvim

# gdb-dashboard
wget -P ~ https://github.com/cyrus-and/gdb-dashboard/raw/master/.gdbinit
mkdir -p ~/.gdbinit.d && cp ~/.config/nvim/extras/gdbinit.d/init ~/.gdbinit.d/init

nvim   # lazy.nvim bootstraps and installs everything; then run :checkhealth
```

## Try it on the sample project

```sh
cp -r ~/.config/nvim/project-template ~/demo && cd ~/demo && git init && nvim src/main.cpp
```

1. `<leader>mi` (`:CppInit`) configures the **debug** preset, builds, links compile_commands.json
   into the root, restarts clangd and maps the tests. (By hand: `<leader>mp` preset, `<leader>mg`
   configure, `<leader>mb` build; the same refresh runs after each of them.)
2. `<leader>ml` → choose `demo_app` as launch target, `<leader>mr` runs it.
3. Put the cursor on the `calc.push(...)` line, press **F9**, then **F5** (or `<leader>md` which
   builds first). dap-ui opens: Scopes (expand **Registers**), call stack, watches, breakpoints,
   REPL, console and disassembly. **F11** into `factorial` and watch the stack grow.
4. In the REPL you can type raw gdb commands: `info registers rip rsp`, `x/8xg $sp`, `info frame`.
5. `:GdbDashboard` (or `<leader>dG`) opens the classic gdb-dashboard in a new tab with your
   breakpoints copied over; `:GdbDashboard!` also runs the program.
6. Open `tests/calculator_test.cpp`, `<leader>tt` runs the file, `<leader>tr` the nearest test,
   `<leader>td` debugs it in gdb, `<leader>ts` opens the summary.
7. `<leader>tC` builds the **coverage** preset, runs the tests, writes
   `build/coverage/coverage.info` (+ HTML in `build/coverage/coverage-html/`) and shows covered /
   uncovered lines in the gutter plus the coverage summary. The `b == 0` branch of `divide`
   shows as uncovered.
   `<leader>tm` (`:GtestMissing`) lists the functions no test calls and offers: append
   `TEST()` stubs to the matching `tests/*_test.cpp` (they show as skipped until written),
   ask OpenCode to write the tests, or a quickfix list.
8. Profiling: `<leader>mp` → **profile** preset (RelWithDebInfo + frame pointers), `<leader>mb`,
   then `<leader>pr` and enter `--bench` as arguments. perf runs in a split; when it finishes the
   hotspot table opens and `count_primes_naive` is at the top in red.
9. `<leader>pf` opens the flamegraph SVG in your browser (click to zoom, Ctrl-F to search).
   `<leader>pi` shows the "hot leaves" icicle view, where the widest boxes on top are the
   functions that actually burn CPU.
10. `<leader>pF` → *Preset: only my code*. `std::sort` internals and libc disappear and their time is
    charged to `bench()`, so you see which of *your* functions cause the load.
11. `<leader>pl` loads the call graph into perfanno: hot lines in `calculator.cpp` get a red
    background gradient and a percentage; `<leader>pH` jumps between the hottest lines.
12. Change the code (e.g. call the sieve instead), rebuild, `<leader>pr` again, then `<leader>pd`
    for a differential flamegraph: red got slower, blue got faster.

## Keymaps

`<leader>` is Space. Everything from LazyVim still works (`<leader>ch` switches header/source,
`<leader>cf` formats, `gd`, `K`, …).

**CMake / make**

| Key | Action |
|---|---|
| `<leader>mi` | `:CppInit [preset]`: configure + build + clangd + tests (offers the template in an empty folder; a list of presets when there is no `debug` one) |
| `<leader>mg` | Generate (configure) |
| `<leader>mb` / `<leader>mB` | Build / clean + build |
| `<leader>mr` / `<leader>md` | Run / debug launch target (gdb) |
| `<leader>ma` | Set launch arguments |
| `<leader>mt` / `<leader>ml` | Select build target / launch target |
| `<leader>my` | Select build type (no presets) |
| `<leader>mp` / `<leader>mP` | Select configure preset / build preset |
| `<leader>mT` | Run CTest |
| `<leader>mc` | Clean |
| `<leader>ms` / `<leader>mS` | Target settings / project settings |
| `<leader>mo` / `<leader>mq` | Open build output / stop build |
| `<leader>mf` | Format whole project (clang-format + cmake-format on git files) |
| `<leader>mF` | Run `make format` |
| `:CppAfterBuild` | After a build (`<leader>mb`, `:CMakeBuild`, start screen, `<leader>tg`): **ask** whether to run the tests (all / this file / last run / not now / always / never ask), run **all**, or **never** |
| `<leader>mz` / `<leader>mZ` | Fuzz (build the fuzz targets, run one) / its findings: reproduce, minimize, debug (`:CppFuzz`) |

**Debugging** (plus LazyVim's `<leader>d…`: `db` breakpoint, `dB` conditional, `dC` run to cursor,
`du` toggle UI, `de` eval, `dr` REPL, `dt` terminate)

| Key | Action |
|---|---|
| `F5` / `Shift-F5` | Start-continue / stop |
| `F9` | Toggle breakpoint |
| `F10` / `F11` / `F12` | Step over / into / out |
| `<leader>dA` | Debug with an **arguments file** (`.debug-args`): debug now, edit it, or pick another file; also `F5` → "Launch with arguments file" |
| `<leader>dR` | `info registers` into the REPL |
| `<leader>dS` | Backtrace into the REPL |
| `<leader>dM` | Examine memory (`x/32xb <addr>`, default `$sp`) |
| `<leader>dF` | Floating Scopes window (locals + registers) |
| `<leader>dD` | Disassembly view |
| `<leader>dG` | gdb-dashboard tab |

**Tests and coverage** (plus LazyVim's `tt` file, `tr` nearest, `tT` all, `td` debug nearest,
`ts` summary, `to` output, `tw` watch)

| Key | Action |
|---|---|
| `<leader>tC` | Coverage for any CMake project (own `build/coverage`, or the `coverage` preset): build, ctest, gcovr / lcov, gutter + summary |
| `<leader>tm` | Missing tests from coverage: stubs / OpenCode / list (`:GtestMissing`) |
| `<leader>tg` | GoogleTest without cmake-tools: configure + build + map tests |
| `<leader>tL` | Load the last coverage report |
| `<leader>tc` | Toggle coverage signs |
| `<leader>tv` | Coverage summary popup |
| `<leader>tX` | Clear coverage |

**Profiling** (`<leader>p`)

| Key | Action |
|---|---|
| `<leader>pr` | `perf record` the launch target (asks for arguments) |
| `<leader>pA` | `perf record -p PID` for N seconds (attach to a running process) |
| `<leader>ph` | Hotspot table (self % / total %, red ≥ 5 %, yellow ≥ 1 %) |
| `<leader>pf` | Filtered flamegraph → SVG in the browser |
| `<leader>pi` | Hot leaves: reversed icicle graph |
| `<leader>pd` | Differential flamegraph, previous recording → current |
| `<leader>pF` / `<leader>pX` | Filter menu / reset filters |
| `<leader>pl` / `<leader>pL` | perfanno: load call graph / flat profile into the source |
| `<leader>pt` | Toggle source annotations |
| `<leader>pa` | Annotate current function (visual: selection) |
| `<leader>pH` / `<leader>ps` | Hottest source lines / hottest symbols picker |
| `<leader>pc` | Hottest callers of the current function |
| `<leader>pe` / `<leader>pn` | Pick perf event / cycle percent ↔ sample counts |

In the hotspot table: `<CR>` jumps to the function (LSP workspace symbol), `s`/`t` sort by
self/total, `f` filters, `F` flamegraph, `H` hot leaves, `r` refresh, `q` close.

## Merging (like Meld, `<leader>gC`)

A conflict happens when both branches changed the same lines. Git merges everything else
itself and stops with the conflicted files marked `UU`. `merge`, `rebase`, `cherry-pick`,
`revert` and `stash pop` all stop this way. `<leader>gC` (`:MergeTool`, or `git mergetool` in a
shell, or `M` → *open external merge tool* in lazygit) opens the merge tool:

```
 Files       │ OURS (left)            │ RESULT (middle)            │ THEIRS (right)
 Conflicts   │ your branch / HEAD     │ the file on disk: what     │ the branch coming in
  U a.cpp    │ read-only              │ you save and commit        │ read-only
```

The middle starts as git's merge: every change that didn't conflict is already in it,
and each conflict sits between markers (`zdiff3` style, so the original base text is shown too):

```
<<<<<<< HEAD           ← ours
||||||| base           ← how it was before both changes
=======
>>>>>>> feature        ← theirs
```

| Key | Where | Action |
|---|---|---|
| `Alt-↓` / `Alt-↑` | anywhere | Next / previous conflict (when none are left: next / previous change) |
| `Alt-←` / `Alt-→` | middle | Take the left (ours) / right (theirs) version of the conflict or change at the cursor |
| `Alt-→` | left pane | Push this change into the middle (Meld's arrow) |
| `Alt-←` | right pane | Push this change into the middle |
| `Alt-b` / `Alt-B` | middle | Keep both: ours then theirs / theirs then ours |
| `dx` | middle | Delete the conflict (keep neither) |
| `<leader>cO` / `<leader>cT` / `dX` | middle | Whole file: ours / theirs / neither |
| `u`, `<C-r>` | middle | Undo / redo (side panes are read-only; undo in the middle) |
| `<C-s>` | middle | Save |
| `<leader>gA` | anywhere | File done: save, `git add`, open the next conflicted file |
| `g<C-x>` / `g?` / `<leader>e` | anywhere | Other layouts (result below, 4-way with base) / all keys / file panel |

You can also simply edit the middle like any file: fix the code by hand, delete the
markers. A typical session:

1. `Alt-↓` to the first conflict. Read the three versions side by side.
2. Pick one with `Alt-←`/`Alt-→`, keep both with `Alt-b`, or edit the middle by hand
   (often the right answer is a mix of both).
3. Repeat until `Alt-↓` says there are no conflicts, build and run the tests if you can
   (`<leader>mb`), then `<leader>gA`. The next file opens.
4. When no files are left: `merge` → commit (`<leader>gg`, or `git commit`); `rebase` →
   `git rebase --continue` (the next commit may conflict again); `cherry-pick` / `revert` →
   `--continue`. Changed your mind? `git merge --abort` (or `rebase --abort`) restores everything.

**Which side is which.** In a merge, OURS is the branch you are on and THEIRS is the branch
you merge in. In a **rebase** it is reversed: OURS is the branch you rebase onto and THEIRS is
your own commit being replayed. The window titles show the commit of each side.

**`git mergetool`** (set up in `common/git/.gitconfig`) opens one file at a time in the same
view; `<leader>gA` or closing the view finishes the file. Quitting with conflict markers still in
the file leaves it unresolved, so git never stages a half-merged file. To use another tool, set
`merge.tool` in `~/.gitconfig.local`.

**Practice:** `:MergePractice` makes a throwaway repository
(`~/.local/state/nvim/merge-practice`) where merging `feature` into `main` stopped with conflicts
in two C++ files, and opens the merge tool on it. Running it again starts over.

Small conflicts without the 3-way view: open the file, then `co`/`ct`/`cb`/`c0` take
ours / theirs / both / none in place and `]x` jumps to the next conflict (git-conflict.nvim).
Opening a conflicted file shows a reminder of both ways.

To compare any two files Meld-style: `nvim -d a b` (or `:vert diffsplit b`). Then `]c`/`[c` move
between changes, `do` takes the other side's version, `dp` puts yours into the other side.

## Arguments file for debugging (`<leader>dA`)

Instead of typing the arguments on every `F5`: `<leader>dA` → "Debug now" (or `F5` →
"GDB: Launch with arguments file"). The file is `<project>/.debug-args` unless you pick
another one (remembered per project); a new one opens with a short template.

```
# comment
--input "${root}/data/my file.txt" --name 'two words'   quotes keep spaces
--level 3                                               several lines are joined
env DEMO_LEVEL=high                                     environment for the program
cwd data                                                working directory (relative: project)
```

The program is the CMake launch target (`<leader>ml`), as for the other GDB launches.

## Fuzzing (`<leader>mz`)

libFuzzer (clang) feeds a target random inputs; AddressSanitizer and UBSan stop at the first
problem and the input that caused it is kept.

* project-template: `fuzz/<name>_fuzz.cpp` (example: `fuzz/calculator_fuzz.cpp`, seeds in
  `fuzz/corpus/calculator_fuzz/`), the `fuzz` preset (clang, RelWithDebInfo, ASan + UBSan,
  no GoogleTest, its own `build/fuzz`; clangd and the test summary stay on the debug build).
  By hand: `cmake --preset fuzz && cmake --build --preset fuzz`, then
  `build/fuzz/calculator_fuzz -max_total_time=60 fuzz/corpus/calculator_fuzz`.
* other projects: their own `fuzz` preset, else `build/fuzz` with clang, sanitizer coverage
  and the usual options (`ENABLE_FUZZING`, `BUILD_FUZZERS`, `FUZZING`) on; a target is any
  source with `LLVMFuzzerTestOneInput` that the project links with `-fsanitize=fuzzer`.
* `<leader>mz` builds, picks the target, fuzzes for `vim.g.cpp_fuzz_seconds` (60; 0 = until
  Ctrl-C) in a terminal at low priority. New inputs go to `build/fuzz/corpus/<target>`
  (the seeds in the project stay as they are), findings to `build/fuzz/artifacts/<target>/`.
* `<leader>mZ`: the findings (crash / leak / timeout / oom), newest first → reproduce it,
  **debug it in GDB** (the input as argument; stops where it crashes), minimize it, delete.
* Needs `compiler-rt` (clang's libFuzzer and sanitizers; install.sh installs it). macOS:
  Homebrew's `llvm` (`/opt/homebrew/opt/llvm/bin/clang++`, also over the `fuzz` preset's clang++). The template's
  example finds the calculator's real bugs: signed overflow in `add()` (UBSan) and
  `divide(INT64_MIN, -1)`. Other engines (OSS-Fuzz): `-DFUZZ_ENGINE=$LIB_FUZZING_ENGINE`.

## Profiling filters

Filters apply to the hotspot table and all flamegraphs. They are saved per project in
`build/perf/filters.json`. Set them from the menu (`<leader>pF`) or directly, e.g.
`:PerfFilter hide ^std::` or `:PerfFilter focus ^demo::Calculator::` (Tab completes keys).
Regexes are Vim very-magic (`\v`), so `|`, `()`, `+`, `?` work without backslashes, and a literal
`<` or `>` needs a backslash.

They run in this order on every sampled stack:

| Filter | Effect | Typical use |
|---|---|---|
| `process` | keep stacks whose process (first frame) matches | `^demo_app$` when attaching to a busy system |
| `hide_kernel` | drop kernel frames | on by default |
| `focus` | re-root stacks at the first matching frame, drop the rest | `^bench` to zoom into one code path |
| `hide` | remove matching frames; their time goes to the caller | `^std::` to charge STL time to your code |
| `merge_recursion` | collapse `f;f;f` into `f` | recursive algorithms |
| `include` / `exclude` | keep / drop whole stacks matching | `include ^demo::`, `exclude malloc` |
| `reverse`, `inverted` | leaf→root order, icicle layout | find the leaf functions that burn CPU |
| `minwidth`, `colors` | flamegraph pruning (px) and palette | `minwidth 1` for huge profiles |
| `min_percent` | hide small rows in the hotspot table | default 0.5 % |

Presets in the menu: **only my code** (hides `std::`, `__gnu_cxx::`, libc, loader and kernel
frames; set `vim.g.perf_project_regex = "^demo::"` to also require your namespace), **hot leaves**,
**recursion merged** and **reset**.

Options in `lua/config/options.lua`: `vim.g.perf_frequency` (499 Hz), `vim.g.perf_call_graph`
(`dwarf`; `fp` is much cheaper when the whole program has frame pointers), `vim.g.perf_after_record`
(`hotspots`, `flamegraph`, `annotate` or `none`), `vim.g.perf_hot_percent` / `perf_warm_percent`.

Files: `perf.data` (and `perf.data.old`, kept by perf for the diff) live in the project root so
perfanno finds them; collapsed stacks and SVGs go to `build/perf/`.

**Git** (LazyVim already gives you `]h`/`[h` hunks, `<leader>gh…` stage/reset/preview hunk,
`<leader>gb` blame line, `<leader>gg` lazygit, `<leader>gs` status, `<leader>gl` log, `<leader>gB` open in browser)

| Key | Action |
|---|---|
| `<leader>gv` / `<leader>gV` | Diffview of the working tree / close it (unsaved changes: save, discard or stay) |
| `<leader>gH` | File history (in visual mode: history of the selected lines) |
| `<leader>gR` | Repository history |
| `<leader>gM` | Branch vs main in Diffview, for reviewing a PR before pushing |
| `<leader>gC` / `<leader>gA` | Resolve merge conflicts in the Meld-style 3-way merge / mark the file resolved (below) |
| `<leader>gx` | List merge conflicts in quickfix |
| `<leader>gm` | Git menu: every action below by name |
| `<leader>gw` | Switch branch (local or remote, newest first; `+ new branch`); changes in the way → offers to stash them |
| `<leader>gF` / `<leader>gu` / `<leader>gU` | Fetch (all, prune) / pull / push (the first push of a branch sets its upstream) |
| `<leader>gz` / `<leader>gZ` | Stash (with new files, optional message) / pick a stash: pop, apply, drop, show diff |
| `co` `ct` `cb` `c0`, `]x` `[x` | In a conflicted file: take ours / theirs / both / none, next / previous conflict |
| `<leader>gT` / `<leader>gW` | Toggle inline blame / word diff |

Merge conflicts: `<leader>gC`, see [Merging](#merging-like-meld-leadergc).

**OpenCode** (`<leader>o`)

| Key | Action |
|---|---|
| `<leader>oa` | Ask about the cursor position or selection (`@this`) |
| `<leader>oA` / `<leader>os` | Free-form ask / pick from all prompts and commands |
| `<leader>ot`, `Ctrl-.` | Toggle the OpenCode split |
| `go{motion}`, `goo`, visual `go` | Send a range / the line to the prompt (dot-repeatable) |
| `<leader>oe` / `<leader>or` | Explain this / review it as modern C++ (UB, lifetimes, copies, const) |
| `<leader>ob` | Fix the errors of the last CMake build (`@quickfix`) |
| `<leader>oT` | Write GoogleTests for this function or selection |
| `<leader>oc` | Write tests for lines the coverage report marks as never executed (`@uncovered`) |
| `<leader>op` | Optimize this using the perf profile (`@hotspots`) |
| `<leader>od` / `<leader>oB` | Review uncommitted changes (`@diff`) / the whole branch vs main (`@branch`) |
| `<leader>om` | Commit message from the staged diff (`@staged`) |
| `<leader>on` `oS` `ou` `oU` `oi` | New session · select session · undo · redo · interrupt |
| `<leader>oO` | Choose where to open OpenCode: Neovim split, tmux pane, tmux window, new terminal window, CodeCompanion chat |
| `<leader>ov` | OpenCode TUI in a tmux pane beside Neovim (40 %, reused if one is already open) |
| `<leader>oW` | OpenCode TUI in a tmux window `oc:<project>` (selected if it exists) |
| `<leader>oE` | OpenCode TUI in a new terminal window (`$TERMINAL`, else ghostty, alacritty, kitty, foot, wezterm) |

In the perf hotspot table, `a` asks OpenCode to optimize the function under the cursor. In a
`gitcommit` buffer (`git commit` with Neovim as editor), `<localleader>m` runs `opencode run`
and inserts the generated message at the top; review it, then `:wq`.

When OpenCode wants to edit a file, the proposed change opens as a diff: `da` accepts all,
`dr` rejects, `]c`/`[c` move between changes, `q` closes. Accepted edits reload the buffer.

Context placeholders you can type in any ask (Tab completes them):

| Placeholder | Content |
|---|---|
| `@this`, `@buffer`, `@buffers`, `@visible` | cursor / selection, current buffer, open buffers, visible text |
| `@diagnostics`, `@quickfix` | clangd / clang-tidy diagnostics, build errors from cmake-tools |
| `@hotspots` | top 15 rows of the perf hotspot table with the active filters |
| `@uncovered` | never-executed lines from `build/coverage/coverage.info` (current file, else all) |
| `@diff`, `@staged`, `@branch` | `git diff HEAD`, `git diff --cached`, `git diff <main>...HEAD` + commit list |

All of these start OpenCode in the project root with the model picked by `<leader>am`
(`OPENCODE_CONFIG`). OpenCode v2 runs one background service per user, so a TUI in a tmux pane
or another terminal still gets the prompts sent by the `<leader>o…` keys (they are routed by
directory). Outside tmux, `<leader>ov`/`<leader>oW` say so; use `<leader>oE` or `<leader>ot`.

**CodeCompanion** (`<leader>C`): a chat buffer next to the code, using OpenCode as an agent over
ACP (`opencode acp`: same tools, permissions and model as the TUI).

| Key | Action |
|---|---|
| `<leader>Cc` / `<leader>Cn` | Toggle the chat (OpenCode over ACP) / start a new one |
| `<leader>Cl` | Chat straight with the model picked by `<leader>am` (HTTP, no agent tools) |
| `<leader>Cs` (visual) | Add the selection to the chat |
| `<leader>Ca` | Action palette (explain, fix, tests, …) |
| `<leader>Ci` | `:CodeCompanion <prompt>` inline edit, with the picked model |

In the chat: `<CR>` (normal mode) or `<C-s>` sends, `#{buffer}` adds the buffer, `/` opens slash
commands, `ga` changes the adapter or model, `?` lists all keys. ACP adapters only work in the chat
buffer, so inline edits and `:CodeCompanionCmd` use the picked model over HTTP. CodeCompanion
v20+ needs Neovim 0.12; on 0.11 the config pins v19.27.0 (same keys and options).

Typical loops: build fails → `<leader>ob`; tests pass but coverage has red bars → `<leader>oc`;
profile shows a red hotspot → `a` in the table or `<leader>op` on the function; before pushing →
`<leader>oB`, then `<leader>gM` to read the diff yourself.

## A new CMake project (project-template)

In an empty folder (or any CMake project root) run `:CppInit` / `<leader>mi`: it offers to
copy the template, sets cmake-tools to that root and the **debug** preset, configures,
builds, links `compile_commands.json`, restarts clangd and maps the tests in the summary.
After that the cmake-tools commands keep it so: every configure (also a preset or build type
switch) re-links the database and restarts clangd when it changed, every build re-maps the
tests, so the test summary keeps working across rebuilds. The coverage and profile presets
don't touch the root database. New `tests/*_test.cpp` files are built without editing
CMakeLists.txt.

**Projects with modules** (`root/CMakeLists.txt` + `root/sources/module1/CMakeLists.txt`): the
project is the outermost CMakeLists.txt (up to the repository top; folders without one in
between are fine). Opening a file of the project moves Neovim's cwd there, so cmake-tools
(`<leader>mb` builds the cwd's project) and the test summary work on the whole project from
any module; tests of every module are found and mapped to their executables
(`out/dev/sources/module1/module1_tests`). Off: `vim.g.cmake_auto_cd = false`.

**Presets:** `debug` when CMakePresets.json has it, else the one picked before (with
`<leader>mp` or the list) or the only one; otherwise a list asks once per project (also
for the background configure, `<leader>tg` and `<leader>tC`). The build folder is the
preset's `binaryDir`, the build preset the one whose `configurePreset` matches.
CMakeUserPresets.json and `include` are read too.

**Coverage** (`<leader>tC`) needs no project setup: the project's preset (or plain cmake) is
configured into `build/coverage` with `--coverage`, everything is built, ctest runs (failing
tests still give a report), then gcovr (or lcov) writes `build/coverage/coverage.info` and
HTML, without tests, build folders, `_deps/` and vendored code. A `coverage` preset (the
template) is used as it is. `<leader>tm` then puts stubs into the module's own
`tests/<name>_test.cpp`.

Without `:CppInit`: copy `project-template/`, open any `.cpp` file: the first time, `cmake --preset debug` runs
in the background (GoogleTest is downloaded), then clangd restarts with the real flags.
Until then `compile_flags.txt` gives clangd C++20 and `include/`, so there are no false
errors. `<leader>tg` builds and maps the GoogleTest files to `unit_tests`; after that the
usual `<leader>tt` / `<leader>tr` / `<leader>ts` keys run them. Opening a test file of a
built project maps it by itself. Off: `vim.g.cmake_auto_configure = false`.

The test summary only searches the project's own sources: build trees (`build*/`,
`cmake-build-*/`, any folder with a `CMakeCache.txt`), `_deps/` and vendored folders
(`third_party/`, `external/`, …) are skipped, otherwise GoogleTest's own ~2500 tests
from `build/*/_deps` land in the summary and can't be run. Tests are mapped once neotest
has found every `tests/*_test.cpp`; if a test still says it has no executable, `<leader>tg`.

## Local AI (Qwen on this laptop)

arch-local-ai sets up llama.cpp, the models and OpenCode on Arch Linux. With it running
(on the host, or the nvim-cpp container talking to the host):

- **Autocomplete:** grey ghost text while typing, from Qwen2.5-Coder-1.5B on the MX350. `Tab`
  accepts all, `Shift-Tab` one line, `Ctrl-Right` one word, `<leader>at` toggles it.
  `vim.g.localai_fim = false` in `options.lua`: suggestions only when you press `Ctrl-F`.
- **OpenCode:** every `<leader>o…` key uses the local Qwen3.5-4B agent; the router is
  started first if it is down. Tab in OpenCode switches to the `chat` agent (Qwen3.5-9B).
- **Controls:** `<leader>a…` or `:LocalAI start|stop|status|logs|bench|chat`. The status line
  shows `󰚩 fim● qwen●` (green: both up, yellow: one, grey: none).
- **Mac Studio** (`localai studio`, [mac-studio-ai-server](https://github.com/darktime78/mac-studio-ai-server)):
  `<leader>ae`, OpenCode and the chat go through `localai-studio`, so they use the Mac's
  Laguna / Qwen4 at home and the laptop's Qwen when the Mac is away; autocomplete stays local.
  The status line adds `mac●` (the Mac answers) or `mac○`. `<leader>aM` shows who answers
  now; `:LocalAI studio on|off|test|mode auto|studio|local`.

### Other models: search, pick, add your own (`<leader>am`, `:AIModels`)

`<leader>am` asks every endpoint for its models and lists them in a searchable picker
(preview: endpoint, context size, key, OpenCode name; `C` = used for chat, `F` = autocomplete):

| Found | How |
|---|---|
| Local Qwen router + autocomplete server (arch-local-ai) | always (when running) |
| Mac Studio AI server | through `localai studio` (the local Qwen entry turns into "Mac Studio, local Qwen when away"); straight to it when `LLM_BASE_URL` / `LLM_API_KEY` are set (its `setup-client.sh` on a laptop without arch-local-ai); on the Mac Studio itself after `./install.sh key nvim` there |
| Ollama `:11434`, LM Studio `:1234`, vLLM / other OpenAI-compatible `:8000` | when running |
| OpenAI, Anthropic, OpenRouter, Groq, Mistral, DeepSeek, Gemini | when the key is set: `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `OPENROUTER_API_KEY`, `GROQ_API_KEY`, `MISTRAL_API_KEY`, `DEEPSEEK_API_KEY`, `GEMINI_API_KEY` (e.g. in `~/.zshrc.local`) |
| Your own endpoints | `+ Add an endpoint`: name, base URL (`…/v1`), key as an env variable name or the key itself (kept in `~/.local/share/nvim/ai/keys/`, mode 600); `Ctrl-X` in the list removes one |
| Model **files** no server runs yet | `⊞ Model files on this computer` (or `:AIModels files`): GGUF files in Downloads, LM Studio, the Hugging Face cache, Ollama's models, `MODEL_SEARCH_DIRS` (`localai model scan`, arch-local-ai). Pick one → autocomplete, agent, chat, Claude Code, or your own router model (`localai model use / add` in a terminal, with its checks). Also: search Hugging Face and download, or scan the whole disk |

Picking a model asks what for: **chat** (`<leader>ae` edits and OpenCode), **autocomplete**
(llama.cpp servers, which have `/infill`), or both. `✎ Type a model name` takes a model the
list doesn't show; `↺ Back to the local Qwen servers` (or `:AIModels reset`) undoes it all.
llama.vim switches at once; the status line shows the picked models (`󰚩 coder● gpt-5●`,
cloud endpoints aren't probed). OpenCode gets `~/.local/share/nvim/ai/opencode.json`
(`model` + providers for local / your endpoints; clouds use OpenCode's own providers and
keys) through `OPENCODE_CONFIG`, in Neovim and in zsh — only after a chat model is picked,
so until then OpenCode keeps its own settings. A running OpenCode keeps its model until
restarted (or `/models` in it). Project `opencode.json` files still win.

Local models read prompts slowly, so `vim.g.ai_context_max_chars = 8000` caps `@diff`, `@branch`
and `@uncovered` (raise it if you point OpenCode at a cloud model).

## craftzdog's plugins and how they are used here

`lua/plugins/coding.lua`, `editor.lua` and `ui.lua` follow the files of the same name in
craftzdog's config. His Telescope keys are mapped onto Snacks, LazyVim's built-in picker, so
there is one fast picker everywhere; Telescope is only loaded for his `sf` file browser.

| Plugin (his file) | What it does | Daily use | Here |
|---|---|---|---|
| LazyVim + lazy.nvim | Distribution and plugin manager | `:Lazy` update/sync, `:LazyExtras` toggle extras | Base of this config |
| solarized-osaka.nvim | His theme, transparent | — | Same |
| snacks.nvim | Picker, dashboard, lazygit, zen, notifier, terminal | `;f` `;r` `\\` `;;` `;e` `;s` | His keys + C++ ones (below) |
| telescope + file-browser (editor) | Fuzzy finder and floating file manager | `sf`, then `N` new, `r` rename, `d` delete, `h` parent, `.` hidden, `/` filter | Only `sf` |
| flash.nvim (LazyVim) | Jump anywhere with labels | `s` + 2 chars, `S` select a Tree-sitter node (a whole `if`, class, lambda), `r` remote in operator mode | Default |
| inc-rename.nvim (coding) | LSP rename with live preview | `<leader>rn` (or `<leader>cr`) on a symbol, type the new name | Added, works with clangd across files |
| mini.bracketed (coding) | More `]`/`[` motions | `]n`/`[n` syntax node, `]i` indent scope, `]j` jumps, `]o` old files, `]u` undo states | Added; targets already owned by LazyVim, diff mode and git-conflict are off |
| dial.nvim (coding) | Smart increment | `+`/`-` on numbers, hex, dates, `true` | Added with C++ and CMake cycles: `public/protected/private`, `int8_t…int64_t`, `unique_ptr/shared_ptr`, `EXPECT_EQ/ASSERT_EQ`, `TEST/TEST_F`, `&&`/`\|\|`, `==`/`!=`, `ON/OFF`, build types |
| close-buffers.nvim (editor) | Delete many buffers | `<leader>bh` hidden, `<leader>bu` nameless | Added (his keys were `<leader>t…`, taken by tests) |
| git.nvim (editor) | Blame window, open on GitHub | `<leader>gb`, `<leader>go` | Covered by gitsigns / Snacks: `<leader>gb` blame line, `<leader>go` open in browser |
| noice.nvim (ui) | Cmdline, messages, notifications UI | `:Noice` history | His routes: hide clangd's "No information available"; desktop notifications while Neovim is unfocused (long builds, coverage, perf, OpenCode) |
| bufferline.nvim (ui) | Top line | `<Tab>`/`<S-Tab>` | Tabs mode like his, so the gdb-dashboard tab is visible |
| incline.nvim (ui) | Floating file name per window | — | Added, plus error/warning counts per window |
| lualine.nvim (ui) | Statusline | — | `solarized_dark`, plus CMake target and OpenCode status |
| zen-mode.nvim (ui) | Distraction-free view | `<leader>z` | Same key, via `Snacks.zen()` |
| render-markdown.nvim (ui) | Pretty Markdown | — | Optional: uncomment the markdown extra in `lazy.lua` |
| codecompanion.nvim (codecompanion) | AI chat buffer, inline edits, actions | `<leader>C…` | Added: OpenCode over ACP for chat, the `<leader>am` model for inline |
| copilot.lua (coding) | Inline AI completion | `<Tab>` accept | Optional extra in `lazy.lua`; OpenCode covers AI here |
| blink.cmp, mason, treesitter, lspconfig | Completion, tool installer, syntax, LSP | — | Same, configured for clangd / CMake |
| mini.hipatterns (extra) | Highlights hex colours and TODO/FIXME | — | Same |
| nvim-highlight-colors (editor) | Colour previews in CSS | — | Skipped, web-only |
| eslint, prettier, typescript, tailwind, rust extras | His web/Rust stack | — | Skipped; `lang.json` kept because SchemaStore validates `CMakePresets.json` |
| `craftzdog.discipline` (his module) | Warns when you hold `h/j/k/l` | — | `lua/util/discipline.lua`, opt-in with `vim.g.cowboy = true` |

His keymaps and where they landed:

| Keys | Action | Notes |
|---|---|---|
| `;f` `;r` | Find files (with hidden) / live grep | |
| `\\` | Buffers | |
| `;;` | Resume the last picker | Great after a grep: jump to a result, `;;`, next result |
| `;e` | Diagnostics of all buffers | |
| `;t` | Help tags | |
| `;s` / `;S` | Symbols in file / project (clangd) | His `;s` used Tree-sitter; clangd symbols are better for C++ |
| `;c` / `;o` | Incoming / outgoing calls | C++ call hierarchy from clangd |
| `;q` | Quickfix list (build errors) | New |
| `;h` | Switch header / source | New |
| `sf` | File browser at the current file | |
| `te` / `tw`, `<Tab>` / `<S-Tab>` | New tab / close tab, cycle tabs | |
| `ss` / `sv`, `sh` `sj` `sk` `sl` | Split, move between windows | Share the `s` prefix with flash, so plain `s` waits `timeoutlen`; `vim.g.craftzdog_window_keys = false` removes them |
| `<C-w>` + arrows | Resize window | |
| `<C-j>` | Next diagnostic with float | |
| `<leader>i` | Toggle inlay hints | Off by default like his; shows parameter names and deduced `auto` types |
| `x` | Delete char without yanking | |
| `<C-a>` | Select all | |
| `<leader>z` | Zen mode | |

Not ported because they clash with the C++ groups: his `<leader>d`/`<leader>c` (delete/change
without yank) would break `<leader>d…` debug and `<leader>c…` code, and `<leader>p` (paste
register 0) is the profiling group. Use built-in `P` in visual mode to paste without losing the
register. His `dw` remap (delete word backwards) is also left out, as it changes a core motion.
With `;` mapped as a prefix, repeat `f`/`t` jumps by pressing `f`/`t` again (flash does this).

## Snippets (`luasnippets/cpp.lua`)

Expand with Tab, jump with Tab/Shift-Tab, cycle choices with **Ctrl-l**. Class names default to
the file name in PascalCase (`my_widget.hpp` → `MyWidget`).

| Trigger | Expands to |
|---|---|
| `class`, `classr5`, `classmo`, `iface`, `struct` | class, rule-of-five, move-only, abstract interface, struct |
| `tclass`, `tfn`, `tvar`, `tspec` | class template, function template, variadic + forwarding, specialization |
| `concept`, `treq` | C++20 concept, constrained template |
| `lam`, `laml`, `glam`, `tlam`, `iife`, `sortl` | lambda (capture and specifier are choices), named, generic, template lambda, IIFE, sort comparator |
| `main`, `ns`, `once`, `forr`, `fori` | misc |
| `test`, `testf`, `fixture`, `gtmain` | GoogleTest |

## Formatting

On save: `.c/.cpp/.h/.hpp` → clang-format (nearest `.clang-format`, else Google style), `CMakeLists.txt` /
`*.cmake` → cmake-format (`.cmake-format.yaml`), `Makefile` → mbake. Toggle autoformat with
`<leader>uf`. The template also has `format` / `format-check` CMake targets and a `Makefile` with
`make format` for CI or for `<leader>mF`.

## Builds that don't freeze the system (adjustable load)

`cmake --build`, `ninja`, `make` and `ctest` (terminal, cmake-tools, `<leader>tg`, `<leader>tC`,
`:CppInit`) go through `bin/build-limit`: its shims are first in PATH (`~/.zshrc`,
`lua/util/buildenv.lua`). Each build runs with the current **load profile**:

| Profile | Jobs | Priority | Memory (Linux, soft / hard) | For |
|---|---|---|---|---|
| `low` | ¼ of the threads | nice 19, CPU weight 10 | 40 % / 55 % | working while it builds |
| `medium` (default) | ½ | nice 10, CPU weight 30 | 60 % / 75 % | everyday |
| `high` | all but one | nice 5, CPU weight 60 | 75 % / 85 % | faster, still usable |
| `max` | all | none | no limit | when you are away |

Jobs are also capped at one per 1.5 GB of the profile's memory. On Linux with a systemd
user session the build gets its own cgroup (`systemd-run --user --scope`): above the soft
limit it is slowed down and reclaimed instead of the whole system swapping, at the hard
limit only the build is killed. On macOS (or without systemd) jobs + nice.

| Change it | |
|---|---|
| `<leader>mL` / `:BuildLoad` | list of profiles; `:BuildLoad low`, `:BuildLoad jobs 6`, `:BuildLoad auto` |
| `build-load` (terminal) | show; `build-load high`, `build-load jobs 6`, `build-load jobs auto` |
| `BUILD_LOAD=low cmake --build build` | one build only (`BUILD_LOAD=off`: no limits) |

Takes effect from the next build (stored in `~/.config/build-load`). An explicit `-j` wins.

**System builds run at full speed**, whatever the profile: anything built as root (`sudo`,
and pacman hooks such as DKMS rebuilding kernel modules during an update) and package builds
(`makepkg`, `yay`, `paru`). They get every thread, no nice, no cgroup, and nothing added
(no ccache launcher, no timing summary). `BUILD_LOAD=…` given on the command line still
applies; `BUILD_SYSTEM_FULL=0` puts them under the profile too. `install.sh` also adds
`/etc/makepkg.conf.d/jobs.conf` (`MAKEFLAGS="-j$(nproc)"`) for package builds that don't go
through the shims.

**Where the build time goes:** every `cmake --build` / `ninja` ends with a summary from
Ninja's log, and `build-times` (terminal) or `<leader>mR` / `:BuildTimes` shows the full
report of the last build:

```
wall 13.3 s (ninja 13.3 s) · 17 steps · 1 jobs · ccache 0 hits / 8 misses
           steps   busy (wall)    CPU (sum)    avg
compile        8       12.92 s      12.92 s    1.61 s
link           7        0.38 s       0.38 s    0.05 s
by target:  gtest 5.18 s ███████…   gmock 2.22 s   unit_tests 2.18 s …
slowest compiles:  5.12 s src/gtest-all.cc (gtest) …    links:  0.10 s unit_tests …
GoogleTest itself took 74 % of the compile time: with the gtest package installed …
```

busy = wall time while at least one step of that kind ran (what you wait for); CPU = all
steps added up (what parallel jobs share). Kept in `<build folder>/.build-times.txt`;
`BUILD_TIMES=0` turns it off. Makefile builds: total time only.

**ccache** (compile cache): every CMake configure gets `-DCMAKE_{C,CXX}_COMPILER_LAUNCHER=ccache`
through build-limit, so build folders made before ccache use it too (one full build, then
hits). A clean rebuild of the template: 10.2 s → 0.4 s. Settings in
`~/.config/ccache/ccache.conf` (20 GB, compressed, paths relative to `$HOME`); `<leader>mC`
shows the hit rate, resets it or empties the cache (`ccache -s` in the terminal). An explicit
launcher (sccache …) is kept; `BUILD_CCACHE=0` turns it off.

**Are they used?** After a build Neovim checks the build folder once per session: ccache as
compiler launcher (`CMakeCache.txt`) and mold — or lld without mold — as linker (`readelf -p
.comment` of the newest executable). If not, a note says which one and why (not installed:
the pacman command; installed but this folder was configured before: `:CppToolchain fix`
reconfigures it with both and keeps its other options). `:CppToolchain` and `<leader>mC` show
the status; `vim.g.cpp_toolchain_check = false` turns the note off. On the start screen of a
CMake project, **`m` — Build tools: ccache + mold** (`:CppToolchain project`) lists every
configured build folder (✓ / ✗ needs ccache + mold), fixes all or one, and installs the tools
when they are missing.

ccache and mold do different jobs, use both: ccache skips compiling files that didn't change
(most of a build's time and memory), mold makes the link step, which runs on every build,
several times faster with much less memory.

Also: `mold` (or lld) as linker when installed; the
project-template uses the installed GoogleTest (`gtest`) instead of compiling it in every
build folder, and links at most 2 at once; clangd indexes at low priority with half the
threads and keeps preambles on disk. Packages: `pacman -S ccache mold gtest` (install.sh
installs them). Launchers and LDFLAGS are read when a build folder is first configured:
`rm -rf build out` once. `ccache -s` shows the hit rate.

## Notes

* Started inside a CMake project, Neovim prepares the first C++ file in the background
  while the dashboard / picker is open: the tree-sitter C++ queries (`textobjects` alone
  took ~100 ms on the first buffer) and the plugins the first file loads (lspconfig,
  clangd_extensions, gitsigns, …). Opening the first file: ~190 ms → ~30 ms (measured).
  clangd still needs about a second for its first parse of a GoogleTest file; that runs
  in the background. Off: `vim.g.cpp_prewarm = false`.
* cmake-tools works on the current directory: opening a file of a CMake project moves the cwd
  to its top-level CMakeLists.txt (`vim.g.cmake_auto_cd = false` turns that off; then start
  Neovim in the project root).
* The DAP adapter starts gdb with `-nh` so `~/.gdbinit` (gdb-dashboard) does not write into the
  DAP stream. Pretty printers for the STL still load through gdb's auto-load.
* neotest-gtest needs the test executable built. If it cannot work out which binary belongs to a
  test file, open the summary (`<leader>ts`), put the cursor on the file or directory and run
  `:ConfigureGtest` to point it at `build/debug/unit_tests`. `TEST_P` is not supported by the adapter.
* Coverage with Clang works too: the template switches gcovr to `llvm-cov gcov` automatically.
* perf with `--call-graph dwarf` records large files and `perf script` takes a while on long
  runs; the collapsed stacks are cached until `perf.data` changes, so changing filters is instant.
  Lower `vim.g.perf_frequency` or switch to `fp` with the profile preset for long runs.
* If stacks stop at libstdc++/libc with `fp`, that library was built without frame pointers; use
  `dwarf`.
* opencode.nvim's `main` branch targets OpenCode v2. If you run OpenCode v1, uncomment
  `version = "*"` in `lua/plugins/opencode.lua`. Run `:checkhealth opencode` after setup.
* OpenCode reads files from disk, so save before asking. `@diff`/`@staged`/`@branch` are capped at
  24 000 characters each.
* `Ctrl-.` is not sent by every terminal; `<leader>ot` always works.
* CodeCompanion's chat needs `opencode` on `PATH` (`opencode acp`). Run `:checkhealth codecompanion`
  after setup. `<leader>ov`/`<leader>oW` need Neovim to run inside tmux.
* `<leader>gM` and `@branch` diff against `origin/HEAD` (or `origin/main`, `main`, `master`); set
  `vim.g.git_main_branch` to override.
* neotest-gtest lists the cases of `TEST_P` / `TYPED_TEST` by running the test executable
  (after a rebuild, when the summary opens). During a rebuild that file is still being
  written, which gave "Google Test inventory unavailable … ETXTBSY … nio/tasks.lua:186" and
  dropped the cases from the summary; the listing now waits for the build and the file.
* Test mapping runs after builds without warnings: a build without tests (fuzz, release
  without `BUILD_TESTS`, …) leaves it on the last build that had tests; `<leader>tg` maps on
  request and lists files it couldn't map.
* The codelldb configurations from LazyVim's clangd extra are still available below the GDB
  ones in the F5 picker if you ever want LLDB.
