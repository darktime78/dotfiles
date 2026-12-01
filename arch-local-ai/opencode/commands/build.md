---
description: Build with CMake and fix compiler / linker errors
agent: build
---
Build report:

!`~/.local/bin/cpp-report build`

If it says BUILD OK, reply with that and list any warnings worth fixing. Otherwise fix the errors
in order (the first error often causes the rest), then run `~/.local/bin/cpp-report build` again
until it builds. Keep each change minimal. $ARGUMENTS
