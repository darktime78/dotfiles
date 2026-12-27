#!/usr/bin/env bash
# relink.sh: link config files that are new in this repo (after git am / pull / checkout).
# Run by the git hooks in .githooks (install.sh sets core.hooksPath); quiet unless it
# linked something or failed. By hand: tools/relink.sh   Off: DOTFILES_NO_RELINK=1.
[[ -n ${DOTFILES_NO_RELINK:-} ]] && exit 0
repo=$(cd "$(dirname "$0")/.." && pwd)
log=${TMPDIR:-/tmp}/dotfiles-relink.log
if "$repo/install.sh" --links-only --yes >"$log" 2>&1; then
	n=$(sed -n 's/.*[^0-9]\([0-9][0-9]*\) new link(s).*/\1/p' "$log" | tail -n 1) # no \b: BSD sed (macOS) lacks it
	[[ ${n:-0} -gt 0 ]] && echo "dotfiles: linked $n new file(s) into your home (log: $log)"
else
	echo "dotfiles: linking new files failed — see $log, or run ./install.sh --links-only" >&2
fi
exit 0 # never fail the git command
