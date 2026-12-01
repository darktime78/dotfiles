# AGENTS.md — copy into the root of a C++ project

OpenCode reads this file in every session. Small local models follow short, explicit rules much
better than they infer conventions, so keep this file short and concrete. Edit it per project.

## Project
- C++20, CMake (>= 3.21) with presets in `CMakePresets.json`: `debug`, `release`, `coverage`, `profile`.
- Sources in `src/`, public headers in `include/<project>/`, GoogleTest tests in `tests/`.

## Commands
- Build: `cmake --preset debug && cmake --build --preset debug`
- Test: `ctest --preset debug --output-on-failure`
- Short report for agents: `~/.local/bin/cpp-report build|test|coverage|diff`
- Format: `clang-format -i <files>` (style in `.clang-format`)

## Rules
- Make the smallest change that solves the task. Don't reformat or rename unrelated code.
- After any code change, run `~/.local/bin/cpp-report test` and fix what fails.
- New behaviour needs a test in `tests/` (one `TEST` per behaviour, names like `Calculator.DividesByZero`).
- Prefer the standard library, RAII and value types; no raw `new`/`delete`.
- Don't edit `build/`, `_deps/` or generated files. Don't add dependencies without asking.
