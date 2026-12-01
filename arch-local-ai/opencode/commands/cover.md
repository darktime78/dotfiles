---
description: Write GoogleTests for lines the coverage report says never run
agent: build
---
Lines that the test suite never executes (from the gcovr/lcov report):

!`~/.local/bin/cpp-report coverage`

Write GoogleTest cases (TEST or TEST_F) in tests/ that execute these lines, following the style of
the existing tests. Prefer extending an existing test file for the same class. Then run
`~/.local/bin/cpp-report test` and make sure everything passes. $ARGUMENTS
