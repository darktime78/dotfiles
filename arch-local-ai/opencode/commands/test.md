---
description: Build, run the GoogleTest suite and fix failures (local model friendly)
agent: build
---
Build and test report for this CMake project:

!`~/.local/bin/cpp-report test`

If it says the tests passed, reply with that one line and stop.

Otherwise fix the failures, one at a time:
1. Read only the source and test files named in the failure.
2. Make the smallest correct fix in the code under test. Change a test only if the test is wrong.
3. Run `~/.local/bin/cpp-report test` again.

Stop after the tests pass or after three attempts on the same failure, then summarise the changes.
$ARGUMENTS
