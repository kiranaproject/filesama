# filesama — Project Rules

## Object Pascal Coding Conventions

All code in this project must adhere strictly to the following conventions:
- **Compiler & Dialect**: Built with the Blaise Compiler (`0.16.0+`). Do not add `{$mode objfpc}{$H+}`, `class function`/`class procedure` (use `static`), or FPC-only RTL units (`BaseUnix`, `Unix`, `IniFiles`, `fpjson`, `fpcunit`).
- **Mandatory `()`**: Every zero-parameter procedure, function, constructor, or destructor declaration and call site must have `()`.
- **Unit Filenames & Declarations**: Unit filenames are lowercase dot-separated (`filesama.<subsystem>.pas`), while the unit name declared inside the header is PascalCase (`unit FileSama.<Subsystem>;`).
- **Formatting**: 2 spaces indent, no tabs, `begin` on a new line aligned with controlling keyword.
- **Comments**: Use `//` line comments; never use nested `{}` block comments.
- **Memory & ARC Lifecycle**:
  - `TFtFTMLForm` subclasses resolve widgets and wire UI hooks inside `AfterConstruction()` after `inherited AfterConstruction()`, never inside `Create()`.
  - Under ARC, window/widget callback cycles prevent `Destroy()` from firing on `.Free()` alone. Persist settings and release timers, thumbnail listeners, `FWatcher`, and `FOpsClient` in an idempotent `Cleanup()` helper invoked by both `Close()` and `Destroy()`.

## Build & Tool Invariants

- **`project.xml`** is the only project descriptor used by PasBuild (`pasbuild.json` does not exist).
- **FTML Embedding**: Regenerate `src/main/pascal/filesama.res.pas` via `./build.sh ftml` after editing files under `src/main/ftml/`.
- **Build & Test**: Compile with `./build.sh blaise` and run `DISPLAY=:0 ./build.sh test` (`blaise.testing` runner in `src/test/pascal/TestRunner.pas`).
- **Background IPC Daemon**: `TFileOpsIpcClient.EnsureServerRunning` must detach (`c_setsid()`, fd `0..2` redirected, fds `3..255` closed) so `--operations` does not hold test runner pipes open.

## Linux Windowing & Display Server Policy

- **Strictly X11/XCB Only (No Wayland)**:
  - `filesama` is built on native X11/XCB and `florialib`. Never reference, propose, or insert Wayland into code, architecture, or documentation.
