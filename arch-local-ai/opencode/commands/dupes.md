---
description: Find duplicate files with fclones and plan a safe cleanup (never deletes anything)
agent: plan
---
Duplicate files report (fclones, files of 1 MiB and more; folder: $ARGUMENTS, or the home folder if empty):

!`~/.local/bin/dupes-report $ARGUMENTS`

Using only this report:
1. Say how much space can be freed and which kinds of files cause most of it (photos, videos,
   downloads, archives, backups, project copies …).
2. For each large group, say which copy to keep and why, judging by the paths: originals in
   Pictures/Documents/project folders beat copies in Downloads, "copy", "backup", "old", "(1)".
3. Give the cleanup as commands for me to run, preview first, and do not run them yourself:
   - `fclones move ~/dupes-trash --dry-run < ~/.cache/dupes/report.json`  (preview)
   - the same without `--dry-run` to move duplicates into ~/dupes-trash, which I delete later
   - `fclones remove --priority newest --dry-run < ~/.cache/dupes/report.json`  keeps the oldest copy
   - `fclones link --dry-run < ~/.cache/dupes/report.json`  keeps every path, stores the data once
     (hard links; only within one disk)
   If whole folders are copies of each other, say which folder can go instead.

Never delete, move or edit files yourself. Don't suggest touching files inside git repositories,
system folders or application data. $ARGUMENTS
