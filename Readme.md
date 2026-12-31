# dotfiles

One look on three systems: **sway** (Wayland) and **i3** (X11) on Arch or Ubuntu, and
**AeroSpace + SketchyBar** on macOS. Same keys, same workspaces, same bar colours,
same shell, tmux, Vim / Neovim and git setup everywhere.
Based on [HardDie/My_linux_settings](https://github.com/HardDie/My_linux_settings)
(this repo was My_linux_settings before; `install.sh` cleans up the old links).

## Install

```sh
git clone https://github.com/darktime78/dotfiles ~/.dotfiles
cd ~/.dotfiles
./install.sh                     # Linux: sway + waybar   macOS: AeroSpace + SketchyBar
./install.sh --profile i3        # Linux: i3 + polybar instead (same look and keys)
./install.sh --profile terminal  # only zsh, tmux, vim / nvim, git (servers, WSL)
./install.sh --profile mac-studio  # macOS on the Mac Studio AI server (mac-studio-ai-server)
./install.sh --profile macbook     # Intel MacBook, macOS 13+ (the default there): below
```

On macOS a menu picks the parts, the first time (again: `--select`; remembered in
`~/.config/dotfiles/macos`). Numbers switch a part on or off, Enter goes on:

| Part | What | macos | mac-studio | terminal |
|---|---|:-:|:-:|:-:|
| `desktop` | AeroSpace, SketchyBar, borders, Ghostty, Zed (`Brewfile.desktop`) | x | x | |
| `dev` | cmake, ninja, ccache, googletest, gcovr, go, LLVM (libFuzzer, lldb-dap), tree-sitter, Python, lazygit, gh, git-lfs, OpenCode (`Brewfile.dev`) | x | x | |
| `defaults` | macOS settings: key repeat, no autocorrect, Finder (hidden files, extensions, list view), Dock, screenshots to `~/Pictures/Screenshots`, tap to click; with `desktop` also what AeroSpace wants (menu bar hidden, one Space across displays) | x | x | |
| `app:NAME` | one app each from `Brewfile.apps`: iterm2, docker-desktop, firefox, google-chrome, visual-studio-code, raycast, keka, stats, telegram | | docker-desktop | |

The base (`Brewfile`: git, neovim, vim, tmux, ripgrep, fd, fzf, jq, htop, clang-format, ykman,
Hack Nerd Font) is always there. Icons or powerline arrows as squares: `./install.sh --fonts`
installs / checks the font (Terminal.app / iTerm2: set Hack Nerd Font Mono in the profile). Homebrew 6+ installs nothing from a third-party tap it does not trust: install.sh
trusts only the chosen packages from them (AeroSpace, SketchyBar, borders), not whole taps. Without questions: `--yes`, `--with dev,app:iterm2`, `--without desktop`.
`macos-defaults restore` puts back every setting as it was before the first `macos-defaults apply`
(`macos-defaults list` shows now / ours). A part left out keeps its apps installed; a left-out
desktop loses its links.

| System | What install.sh does |
|---|---|
| Arch | pacman packages from `install/packages/arch*.txt`, missing ones from the AUR (yay) |
| Ubuntu 24.04+ | apt packages from `install/packages/ubuntu*.txt`, Hack Nerd Font download, Alacritty snap if apt's is too old |
| macOS | `brew bundle` with `install/packages/Brewfile` and the chosen parts (`Brewfile.desktop`, `.dev`, `.apps`): needs Apple's Command Line Tools (`xcode-select --install`: clang, swift, git, lldb) and Homebrew first |

Then on every system: links the config files, installs oh-my-zsh and its plugins,
makes zsh the login shell, writes the local files (below). Linux desktop: the keyboard
layout helper, rofi entries for the Docker apps, the weekly Docker image update timer,
a wallpaper and the lock screen picture.

* `--links-only`: no packages, no downloads. `--dry-run`: only show. `--unlink`: remove the links.
* The folder can have any name and place (`~/.dotfiles` here). To move it later:
  `mv ~/.dotfiles ~/somewhere && ~/somewhere/install.sh --links-only`; the links into the
  old place are replaced.
* Safe to run again, after every `git pull` too. Files in the way are moved to
  `~/.local/state/dotfiles/backup-DATE/`; broken links of the old stow layout are removed.
* Links are made per file, never per folder, so programs writing into `~/.config` never
  write into git.
* Start: on Linux log in on tty1 and sway / i3 starts (zsh reads
  `~/.config/dotfiles/profile`), or pick the session at a login screen. On macOS:
  `open -a AeroSpace` (it starts SketchyBar and the window borders).

### New Arch install, from the ISO

Encrypted disk (LUKS2, optional YubiKey to unlock it), then the base system, then
everything else:

```sh
curl -LO https://raw.githubusercontent.com/darktime78/dotfiles/master/install/arch-disk.sh
bash arch-disk.sh        # wipes one disk: EFI + LUKS2 (btrfs or ext4), mounted on /mnt
pacstrap -K /mnt base linux linux-firmware
curl -LO https://raw.githubusercontent.com/darktime78/dotfiles/master/install/arch-bootstrap.sh
bash arch-bootstrap.sh
```

Your own partitioning works too: mount root on `/mnt` and the EFI partition on
`/mnt/boot`, then `pacstrap` and the bootstrap. Details, YubiKey:
[yubikey/README.md](yubikey/README.md#a-new-encrypted-arch-install-with-the-yubikey).

It asks everything first (hostname, user, passwords, timezone, desktop: wayland / i3 /
none), then installs without stopping: fstab, pacman, locale, microcode and GPU drivers
(NVIDIA Pascal / Maxwell like the MX350 get the 580xx driver from the AUR), the
bootloader (systemd-boot or GRUB; LUKS, LVM, btrfs detected), the user, services, yay,
and runs `install.sh` for the desktop. Log: `/var/log/install_arch.log`.

## Layout

```
common/    every system: zsh, tmux, vim, nvim, git, alacritty, ghostty, clang-format
linux/     sway and i3: rofi, fontconfig, docker functions, systemd timer, ncmpcpp,
           scripts/.local/bin (lock, power menu, screenshots, bars, Docker apps ...)
wayland/   sway, waybar, mako
i3/        i3, polybar, dunst, picom, .xinitrc, system/ (touchpad, copied to /etc)
macos/     AeroSpace, SketchyBar
docker/    images/ (one folder per app) and update.sh
install/   arch-disk.sh, arch-bootstrap.sh, packages/ (lists per system and profile)
tools/     make_bars.py, check_parity.py, sync_upstream.py, subrepo.sh
docs/      keys.md, mac-studio.md, wine-games.md
yubikey/   YubiKey scripts for Arch, macOS, Windows (also its own repository)
arch-local-ai/  local Qwen for coding (autocomplete, OpenCode, offline Claude Code), own install.sh
           (also its own repository)
```

Each folder in `common/ linux/ wayland/ i3/ macos/` mirrors `$HOME`:
`wayland/sway/.config/sway/config` becomes `~/.config/sway/config`.

## Keys

All keys, bars and clicks: [docs/keys.md](docs/keys.md). The most used: `$mod+d`
launcher, `$mod+c` Docker apps, `$mod+1…0` workspaces, `$mod+Shift+e` power menu,
`$mod+m` hide the bars, `F12` screenshots. `$mod` is the Windows key (Option on macOS).

## Changing things

| What | Where |
|---|---|
| bar colours, icons, which module where (all three bars) | `tools/make_bars.py`, then run it: writes waybar, polybar and SketchyBar configs |
| keys and window rules | `wayland/sway/.config/sway/config` **and** `i3/i3/.config/i3/config`; `python3 tools/check_parity.py` tells you what differs |
| this machine only (screens, input) | `~/.config/sway/config.local`, `~/.config/i3/config.local`, `~/.xinitrc.local` |
| font size of this machine | `~/.config/alacritty/local.toml`, `~/.config/ghostty/local` |
| your git name and email | `~/.gitconfig.local` (install.sh asks) |
| LocalAI buttons on the bar (FIM, Router, Mac) | `~/.config/dotfiles/services.conf` |
| Docker apps | `~/.config/docker/dockerfunc`, then `docker-launchers` for rofi |
| what opens files on double-click (PCManFM, xdg-open) | `default-apps zed` (default if installed), `nvim`, `sublime`, `code`; `default-apps --show` |
| Zed editor settings | `~/.config/zed/settings.json`: written once from `install/templates/zed/`, then yours (Zed edits it too) |
| folder icons in PCManFM, file dialogs, rofi | `folder-color green` (default), `teal`, `'#5fa86f'`; `--dark` for a dark PCManFM |

Sway and i3 differ only where X11 needs other tools: polybar for waybar, dunst for mako,
`wm-idle` (xss-lock, xset, xautolock) for swayidle, picom for transparency. The scripts in
`~/.local/bin` (`wm-lock`, `wm-power-menu`, `wm-screenshot`, `wm-dnd`, `wm-bar` …) work
in both.

## What is installed, and from where

`dot-packages` (every system: Arch, Ubuntu, macOS with Homebrew or MacPorts) lists what you
installed on purpose with the time it went in, and whether it came from the dotfiles (the
lists in `install/packages`, `arch-bootstrap.sh`, `install.sh`, `install/pkg`) or not:

```sh
dot-packages today               # what came in today (on the Mac Studio: brew and casks)
dot-packages today separate      # only what you installed yourself
dot-packages since 2026-12-30    # also: since 3d, since 12h; yesterday
dot-packages missing             # in the dotfiles' lists, not installed here
dot-packages --all               # dependencies too; --tsv for scripts
```

The time is when the installed version went in (pacman, Homebrew and MacPorts keep only
that), so a package updated today counts as today.

## Black screen after waking up

```sh
sleep-check now          # black screen but tty2 (Ctrl+Alt+F2) works: run it there
sleep-check wake         # ... and this turns sway's screen on again (then Ctrl+Alt+F1)
sleep-check              # after a bad wake-up (power button, boot again): what went wrong
sleep-check fix psr      # Intel: panel self refresh off (black but lit screen)
sleep-check fix nvidia   # NVIDIA: keep video memory over sleep (install.sh does this)
sleep-check fix deep     # S3 sleep instead of s2idle, if the laptop has it
```

A picture on tty2 means the kernel's display driver and the panel are fine: sway didn't turn
its screen back on. Sway now does that after every wake-up (`after-resume`), and
`$mod+Escape` does it by hand, even while locked.

`sleep-check` shows the GPUs (which one drives the screen), sway's outputs (powered off?),
the sleep mode and the display errors
of the last wake-up from the previous boot's log, and says which fix fits. Fixes change the
kernel options (systemd-boot, GRUB or `/etc/kernel/cmdline`) and need a reboot;
`sleep-check undo psr|deep` takes them back. Sway's own log: `~/.local/state/sway/sway.log`
(the run before: `sway.log.old`). On laptops with NVIDIA, sway only uses the GPU of the
built-in screen (`start-sway`).

## System updates: kernel modules at full speed

On Arch `install.sh` sets up updates that build kernel modules (a new kernel, the NVIDIA
DKMS driver) to run at full speed and never through the user's tools:

| What | Where | Why |
|---|---|---|
| sudo gets the system PATH | `/etc/sudoers.d/20-secure-path` | yay runs `sudo pacman`; DKMS then ran the user's `build-limit` shims (hung for hours) |
| fast module compression | `/etc/dkms/framework.conf.d/dotfiles-fast.conf` | zstd `-3` on every thread instead of the highest level for the big NVIDIA module |
| performance profile, no sleep, lid ignored | pacman hook `10-update-full-speed` | while pacman / yay / paru run (at most 3 h); `powerprofilesctl set …` ends it |
| repo + AUR in one transaction | `yay --combinedupgrade` | new kernel + new driver: one module build and one initramfs, not two |

Builds of package managers and root always ignore `build-load` (all threads), see
`build-load`. Check during an update: `systemctl status update-full-speed`,
`powerprofilesctl list-holds`, `systemd-inhibit --list`. Undo: remove the files above,
`yay -Y --nocombinedupgrade --save`. The sudoers file is checked with `visudo` before it
goes in. Commands from `~/.local/bin` then need their full path under sudo.

## Docker apps

`$mod+c` lists every app in `~/.config/docker/dockerfunc`: Enter starts it, or stops a
running one. They are also in the normal launcher (`docker-launchers`).

```sh
docker-images-update --list                         # what would be built, in order
docker-images-update base firefox chromium telegram # build these (and their parents)
docker-images-update nvim-cpp                       # Neovim C++ IDE + LocalAI (docker/images/nvim-cpp)
```

The `docker-update.timer` rebuilds the images you have once a week, on AC power only.

### Firewall and VPN for containers

```sh
docker-firewall install   # install.sh asks; sudo
docker-firewall status    # firewall, the containers' mode and why, Docker DNS
docker-firewall test      # a container: DNS, internet, its public IP vs yours
docker-firewall counters  # SSH attempts, bans, dropped traffic, the last dropped attempts
docker-firewall unban IP  # trust IP (never banned) · reset (counters to 0)
```

On the bar, the traffic arrows (↓↑ since the reset) show the firewall in their tooltip: SSH
let in / over the limit, addresses banned now, dropped incoming traffic and Docker ports,
the containers' VPN mode (⛔ next to the numbers while they are blocked). A click opens all
counters and the last dropped attempts (asks for the sudo password).

- `/etc/nftables.conf`: from outside only SSH (port 22) gets in, Docker's published ports
  (`-p 8080:80`, which Docker opens to everyone) included; the host and its containers can
  still use them. More than 10 SSH attempts a minute from one address bans it for an hour
  (not the LAN, not `docker-firewall trust IP`). Counters for SSH let in / banned, other
  dropped traffic, published ports, pings; dropped attempts in `journalctl -k -g 'nft '`.
- No `flush ruleset`: reloading the firewall no longer wipes Docker's rules. Openings:
  `/etc/nftables.d/*.nft`, e.g. `add rule inet host allow tcp dport 8080 accept`, or for a
  published port `add rule inet host allow_forward tcp dport 80 accept` (the container's port).
- `docker-vpn-guard.service` follows AmneziaVPN (`amn0`, `tun0`, `tun2`): connected, the
  containers go through the VPN; connection lost while it should be on, they get no
  internet and no DNS (no leak; the LAN and other containers still work); no VPN, the
  normal network. That covers `--net host` containers too (Chromium, Firefox, Steam ...):
  every container runs in the cgroup `docker.slice`. Turn on AmneziaVPN's **kill switch**:
  then containers stay blocked for as long as the connection is lost (without it: 90 s
  while the app runs). The host itself is up to AmneziaVPN.
- `daemon.json`: DNS `1.1.1.1 8.8.8.8` (names resolve with and without the VPN; before, a
  container kept the VPN's DNS server after the VPN went off) and `cgroup-parent`
  `docker.slice`. Containers started before the install: start them again.

### Claude / Anthropic only through AmneziaVPN

`install/pkg/amnezia-claude-guard` (a pacman package, built by `install.sh` where
AmneziaVPN is installed): traffic to Claude / Anthropic from the host and from containers
leaves only through the VPN tunnel (`amn0*`, `tun0*`, `tun2*`, as docker-vpn-guard), else it
is rejected at once. Anthropic's published ranges are always closed, the other domains by
the addresses DNS gives. Its own table `inet claude_killswitch` sits next to the dotfiles'
`inet host` and `inet docker_vpn`; reloading `nftables.service` doesn't touch it, and a
`flush ruleset` from elsewhere is undone within a second.

IPv4 and IPv6 alike (3.1): Anthropic's IPv6 range and the domains' AAAA addresses, and the
NAT64 form of every Claude IPv4 address (`64:ff9b::/96`, `NAT64_PREFIXES`), so IPv6-only
networks with DNS64 don't get around it. A tunnel without IPv6 (AmneziaWG with only
`AllowedIPs = 0.0.0.0/0`): IPv6 to Claude is rejected and apps fall back to IPv4; the
service log and `status` show the route per family. `docker-firewall status` shows whether
the host and the containers have IPv6, `counters` the rejected packets per family.

```sh
sudo amnezia-claude-guard status            # active? tunnel? rejected packets
docker-firewall status                      # all of it: nftables, containers, Claude guard
sudoedit /etc/amnezia-claude-guard.conf     # VPN_IFACES, domains ... then:
sudo amnezia-claude-guard check-config && sudo systemctl reload amnezia-claude-guard
```

The bar's traffic tooltip counts the rejected attempts. A new version in the dotfiles is
built by the next `./install.sh`; remove: `sudo pacman -R amnezia-claude-guard`.
Its own README: `/usr/share/doc/amnezia-claude-guard/README.md`.

### Old Windows games (Wine)

```sh
docker-images-update wine                      # once
wine-game install homm3 ~/Downloads/HoMM3.iso  # disc -> drive D:, runs its setup
wine-game run homm3                            # or "homm3 (Wine)" in the launcher
```

Each game lives in `~/Games/NAME` with its own Wine prefix. Discs, patches, mods, window
mode, Russian editions: [docs/wine-games.md](docs/wine-games.md).

## Local AI (arch-local-ai)

Local Qwen models for coding on the laptop (i7-1065G7, MX350): autocomplete in Neovim,
OpenCode agents, chat, offline Claude Code in Docker, the control socket for the nvim-cpp
container, `localai model` to pick or download other models. It has its own installer, isn't
linked by `install.sh`, and is also its own repository (`tools/subrepo.sh push localai`):

```sh
cd arch-local-ai && ./install.sh        # packages, NVIDIA 580xx driver, models, services
localai status                          # what is running
localai uninstall                       # removes what it installed
```

Everything else: [arch-local-ai/README.md](arch-local-ai/README.md). With a Mac Studio at
home: [Laptop and Mac Studio together](#laptop-and-mac-studio-together).

## Intel MacBook (macOS 13+)

`./install.sh` on an Intel Mac takes the profile `macbook`: the same as the Arch laptop, with
local models and the Mac Studio when it answers. Tuned for an i7-10xx with 16 GB.

| | Arch laptop | Intel MacBook |
|---|---|---|
| packages | pacman | MacPorts. Homebrew stopped building Intel packages in 2026 |
| desktop | sway / i3 | AeroSpace, SketchyBar, Ghostty (no window borders) |
| llama.cpp | Vulkan on the MX350 + CPU | CPU only, built on the Mac for its own CPU (`+native`, AVX-512) |
| autocomplete | Qwen2.5-Coder 1.5B on the MX350 | Qwen2.5-Coder 0.5B on the CPU |
| agents, chat | Qwen3.5 4B, 9B | the same |
| services | systemd | launchd (`com.localai.*`, logs in `~/Library/Logs/localai`) |
| bar buttons | FIM, Router, Mac | the same three in SketchyBar |
| Claude Code offline in Docker (`claude-local`) | yes | no: Docker Desktop cannot pass the socket in |

```sh
xcode-select --install                     # Apple's compiler, git: wait for the window to finish
git clone git@github.com:darktime78/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh                     # MacPorts too; builds llama.cpp, downloads ~9 GB of models
localai doctor
# with the Mac Studio (its LAPTOP_IPS has this MacBook, ./install.sh key laptop-macbook there):
~/mac-studio-ai-server/clients/linux/setup-client.sh 192.168.1.20 sk-… alex
```

Without the models: `--without ai`. On battery: `localai start battery` (no autocomplete).

## Laptop and Mac Studio together

Step by step, how to use it, checks and fixes: [docs/mac-studio.md](docs/mac-studio.md).

The laptop runs [arch-local-ai](arch-local-ai/README.md); a Mac Studio at home runs
[mac-studio-ai-server](https://github.com/darktime78/mac-studio-ai-server) (big models in a
sandbox, Docker services, pf firewall). These dotfiles go on both, and the parts know each other:

| On the laptop | What it does with the Mac Studio |
|---|---|
| `localai studio` (arch-local-ai) | OpenCode, `claude-local` and `<leader>ae` use the Mac's Laguna / Qwen4 when it answers, the laptop's Qwen3.5 when it doesn't (train, Mac asleep, its engine stopped). Autocomplete stays on the MX350 |
| Neovim | statusline `󰚩 fim● qwen● mac●`; `<leader>aM` who answers now; `:LocalAI studio on\|off\|test`; `<leader>am` lists the Mac's models |
| bottom bar (waybar, polybar) | the **Mac** button: bright = agents on the Mac, grey = on the laptop; click switches; the tooltip says who answers |
| `mac-desktop` | the Mac's screen over an SSH tunnel (Remmina) |
| nvim-cpp container | follows by itself: it mounts the same OpenCode config and `localai.conf` |

| On the Mac Studio | |
|---|---|
| SketchyBar | **AI** item: the server's mode (`ai`, `glimmer`, `nano`, `flash`, `uncensored`, `creative`, `off`), `+ Splash` while its second engine (Inco AI's Splash) runs; click opens the web chat. Hidden on other Macs |
| Neovim | `<leader>am` lists "This Mac's AI server" after `./install.sh key nvim` in mac-studio-ai-server |
| shell, tmux, Neovim | the same keys as on the laptop (`./install.sh` here, profile `macos`) |

Setup, once:

```sh
# Mac Studio: Apple's tools, Homebrew, these dotfiles, then the server
xcode-select --install                            # clang, clang++, swift, lldb, git, make
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
git clone git@github.com:darktime78/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh --profile mac-studio       # menu: desktop, dev, macOS settings, apps (Docker Desktop on)
git clone git@github.com:darktime78/mac-studio-ai-server.git ~/mac-studio-ai-server
cd ~/mac-studio-ai-server && ./install.sh all     # the server (its README); Homebrew is already there
./install.sh key nvim                             # Neovim on the Mac sees the server
./install.sh key laptop-arch                      # prints the laptop's key (sk-…)

# laptop (Arch, with arch-local-ai installed)
~/mac-studio-ai-server/clients/linux/setup-client.sh 192.168.1.20 sk-… alex   # alex = your user on the Mac
localai studio test                               # "answered by: studio"
```

`setup-client.sh` sees arch-local-ai and changes nothing of it: it runs `localai studio setup`,
adds the agents `@analyst` `@architect` `@reviewer`, and writes `LLM_BASE_URL` / `LLM_API_KEY` to
`~/.zshrc.local` (`~/.zshrc` is a link into this repo and stays as it is).

**AmneziaVPN.** With the VPN on, the laptop may not reach the Mac's LAN address: then
`localai studio` simply uses the laptop's models (the Mac button turns grey). To keep the Mac
at home while on VPN, add its address (e.g. `192.168.1.20`) to AmneziaVPN's split tunnelling
as "not through the VPN". The firewall here needs nothing: it limits what comes in, and the
Mac Studio's own pf lets in only the laptops from its `LAPTOP_IPS`.

## YubiKey

Disk unlock and login with a YubiKey: `yubikey-setup` (Arch: LUKS2 at boot, login, lock
screen, sudo), `yubikey-setup-mac` (macOS login, FileVault on Apple silicon),
`yubikey/windows/yubikey-setup.ps1` (Windows 11: what Windows allows). They don't encrypt
a disk; they add the key to one that is encrypted already. Read
[yubikey/README.md](yubikey/README.md) first: two keys, and keep the passwords.
The folder is also its own repository (`tools/subrepo.sh push yubikey`, below).

## Folders that are their own repositories

`tools/subrepo.sh push NAME` sends a folder, with its history, to its own repository
(create it empty on GitHub first); `pull NAME` brings back changes made over there.

| NAME | Folder | Repository | Use it alone |
|---|---|---|---|
| `nvim` | `common/nvim/.config/nvim` | darktime78/nvim-cpp | `git clone …/nvim-cpp ~/.config/nvim` |
| `yubikey` | `yubikey` | darktime78/yubikey-setup | `git clone …/yubikey-setup && yubikey-setup/install.sh` |
| `localai` | `arch-local-ai` | darktime78/arch-local-ai | `git clone …/arch-local-ai && arch-local-ai/install.sh` |

Run `push` after changing the folder. (`tools/nvim-repo.sh` is the old name for `nvim`.)

## Only the Neovim config

The config lives in `common/nvim/.config/nvim` (also used by the nvim-cpp container).
For a machine that needs only Neovim, either:

* **its own repository**: `tools/subrepo.sh push nvim` (above), then anywhere:
  `git clone https://github.com/darktime78/nvim-cpp ~/.config/nvim`.
* **no second repository**: check out only that folder of the dotfiles:

  ```sh
  git clone --filter=blob:none --sparse https://github.com/darktime78/dotfiles ~/.dotfiles
  git -C ~/.dotfiles sparse-checkout set common/nvim
  ln -s ~/.dotfiles/common/nvim/.config/nvim ~/.config/nvim   # git pull keeps it up to date
  ```

## Upstream

New commits of HardDie's repo are brought into this layout with

```sh
python3 tools/sync_upstream.py --list   # what is new, and where each file goes here
python3 tools/sync_upstream.py          # apply them (git am -3, one commit each)
```

It rewrites the old paths (`zsh/dot-zshrc` → `common/zsh/.zshrc` …) and skips files
that have no place here. The last synced commit is in `.upstream-sync`.

## Checks

```sh
python3 tools/make_bars.py && git diff --stat   # generated bars up to date?
python3 tools/check_parity.py                   # sway and i3 the same?
./install.sh --dry-run                          # what install.sh would do here
```
