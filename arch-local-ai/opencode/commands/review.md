---
description: Review uncommitted changes (read-only)
agent: plan
---
Review these uncommitted changes:

!`~/.local/bin/cpp-report diff`

Report, most serious first: bugs, undefined behaviour, lifetime and ownership problems, missing
error handling, and changes that need a test. For each point give the file, the line and a concrete
fix. Skip style nits unless clang-format would not catch them. $ARGUMENTS
