# Laptop + Mac Studio: set up, use, check

The laptop's side. The server's own docs are in
[mac-studio-ai-server/docs](https://github.com/darktime78/mac-studio-ai-server) (folder `docs`, in Russian):
`SETUP.md`, `HOWTO.md`, `TROUBLESHOOTING.md`. `192.168.1.20` below is the Mac's IP.

## Set up

1. On the Mac Studio: this laptop's IP in `LAPTOP_IPS` (`config/server.env`), its `~/.ssh/id_ed25519.pub`
   as a line of `config/authorized_keys`, then

   ```sh
   ./install.sh system && ./install.sh firewall     # answer y within 120 s
   ./install.sh key laptop-arch                      # prints sk-…, a different key for each device
   ```

2. On the laptop:

   ```sh
   localai studio setup http://192.168.1.20:4000     # asks for the key
   ```

   `clients/linux/setup-client.sh` of the server repository does the same and adds the certificate for
   the web chat, `mac-desktop` and the agents `@analyst` `@architect` `@reviewer`.

**Check:** `localai studio` shows the Mac's address, `localai studio test` says `answered by: studio`.

## Use

| To | Do |
|---|---|
| see what the Mac has loaded | `localai studio models` |
| pick a model in OpenCode | `/models`: the real names, kept up to date by itself |
| pick a model in Neovim | `<leader>am`; who answers now: `<leader>aM` |
| change the model behind `coder` / `assistant` | on the Mac: `./install.sh mode ai`, `nano`, `nano all`, `glimmer`, `flash` |
| use only this laptop | `localai studio off`, back: `localai studio on` |
| make sure the big model answers | `localai studio mode studio` (fails when the Mac is away), normal: `mode auto` |
| replace the key or the Mac's address | `localai studio setup …` again |
| chat in a browser | `https://192.168.1.20` |
| see the Mac's screen | `mac-desktop` |

`coder` is for code, `assistant` for documents and chat. In `/models`, *"… · Mac Studio, else … · laptop"*
is the safe default: it keeps to the laptop's context size, so a session goes on when the Mac disappears.
The *"… · Mac Studio (coder)"* entries have the full context; a long session there needs the Mac.

## Check

```sh
~/mac-studio-ai-server/clients/linux/check-connection.sh 192.168.1.20   # everything, with the reason
localai studio && localai studio test
opencode --version                                                      # must be 2.x
```

## Not working

| Symptom | Fix |
|---|---|
| `setup` succeeds, `localai studio` still says off | `~/.config/localai/localai.conf` is missing or owned by root: update these dotfiles, `sudo chown "$USER" ~/.config/localai/localai.conf`, `setup` again |
| `answered by: local` | The Mac isn't reachable: run `check-connection.sh`. With a VPN on, exclude the Mac's IP |
| The key is refused | `./install.sh key NEW-NAME` on the Mac, `localai studio setup …` here |
| No Mac models in `/models` | `localai studio models` gives the reason; "has no … lines": `arch-local-ai/install.sh --no-models` |
| No `gemma` | Normal keys have `coder` and `assistant` only: `./install.sh key laptop-gemma coder,assistant,gemma` on the Mac |
| OpenCode rejects its config | It is 1.x: `sudo pacman -Syu opencode` |
| `Permission denied (publickey)` | Wrong user (`whoami` on the Mac), or the key isn't in `config/authorized_keys` there (then `./install.sh system`) |
| Web chat: connection reset, but port 4000 works | On the Mac: Docker Desktop → Settings → Advanced → Allow privileged port forwarding to external machines |

## Updating these dotfiles

```sh
cd ~/.dotfiles && git pull
git am ~/Downloads/NAME.patch          # only when you got a patch; trouble: git am --abort
git push origin master
tools/subrepo.sh push localai          # copies arch-local-ai/ to its own repository
arch-local-ai/install.sh --no-models   # puts the new version into place, keeps localai.conf
```
