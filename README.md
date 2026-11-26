# Emacs config

A fast, modern, VSCode-flavored Emacs setup. Built around `use-package`,
tree-sitter, `eglot` (LSP), `vertico`/`corfu` completion, and Catppuccin.
Works equally well in the GUI and the terminal (`emacs -nw`).

**Demo video:** [Remote C++ Development Over SSH: No GUI Required](https://www.youtube.com/watch?v=HLhSy1cB6Lw) — IntelliSense, symbol navigation, refactoring, and debugging, all running over a plain SSH session.

## First launch

The very first start downloads ~30 packages from ELPA/MELPA, so it takes a
minute. **Let it finish.** Every launch afterward is fast (typically well
under a second; the echo area prints the exact startup time).

If anything looks off on the first run, just restart Emacs once — packages
are compiled lazily and a second start settles everything.

## What makes it fast

- GC is paused during startup and managed adaptively by `gcmh` afterward.
- The file-name handler list is nulled during startup and restored after.
- UI chrome (menu/tool/scroll bars) is killed *before* the first frame, with
  the background pre-painted to avoid a white flash.
- Packages load lazily — on a keypress, a command, or a file type — so almost
  nothing runs at startup.

## Standard-editor (VSCode-style) keys

| Key | Action |
|-----|--------|
| `M-Backspace` / `C-Backspace` | Delete word left — **does not copy to clipboard** |
| `M-d` / `C-Delete` | Delete word right (also no copy) |
| `C-c` / `C-x` / `C-v` | Copy / cut / paste when a region is selected (CUA) |
| `C-/` / `C-M-/` | Undo / redo (linear, like VSCode). Not `C-z` — that backgrounds Emacs in a terminal |
| `C-a` / `Home` | Smart Home: first non-whitespace, then column 0 |
| `M-↑` / `M-↓` | Move line/region up / down |
| `M-S-↑` / `M-S-↓` | Duplicate line up / down |
| `M-;` | Toggle comment on the line/region |
| `C-=` / `C-+` | Expand / shrink selection by semantic unit |
| `C-%` | Jump to the matching paren/bracket/brace/quote; press again to jump back |
| Type with a region active | Replaces the selection |

Word motion (`M-f` / `M-b` and `M-Backspace`) already matches macOS VSCode's
Option-arrow/Option-Delete stops, so no remap was needed there.

The matching delimiter is also highlighted automatically as you move over
it (`show-paren-mode`, no key needed) — `C-%` is for actually jumping there.
It's powered by `smartparens`, so it understands real delimiter pairs per
language (e.g. it won't misfire on C++ template `<>`, which aren't a real
pair) instead of naively matching characters. `C-%` also extends the
selection if one is active (`C-SPC` first, then `C-%`) — deliberately not
on a `C-c`/`C-x`/`C-v` prefix, since cua-mode hijacks those three specific
keys to fire copy/cut/paste immediately whenever a region is active, which
makes any `C-c <letter>` binding unreachable in that moment.

## Multiple cursors (VSCode-style)

| Key | Action |
|-----|--------|
| `C-d` | Select word, then add the next occurrence (VSCode `Cmd-D`) |
| `C-c C-d` | Add a cursor at **all** occurrences |
| `C->` / `C-<` | Add cursor at next / previous occurrence |
| `C-S-↑` / `C-S-↓` | Add a cursor on the line above / below |
| `C-S-click` | Add/remove a cursor at the click |
| `C-c C-SPC` | One cursor per line of the selection |

## Finding things

| Key | Action |
|-----|--------|
| `C-s` | Search lines in this buffer (`consult-line`) |
| `C-x b` | Switch buffer (with preview) |
| `C-c f` | Search the whole project (`ripgrep` — install `rg`) |
| `C-c r` | Recent files |
| `M-y` | Browse the kill ring |
| `M-g g` / `M-g i` | Go to line / jump to symbol or heading |
| `C-;` | Jump to any visible character (avy) |
| `C-.` | Context actions on the thing at point (embark) |

## IDE features (LSP via eglot)

eglot starts **automatically** when you open a file *and* its language server
is installed. Nothing pops up for languages whose server you don't have.

| Key (in code buffers) | Action |
|-----|--------|
| `C-c l l` | Start/connect eglot manually |
| `C-c l r` | Rename symbol |
| `C-c l a` | Code actions / quick-fixes |
| `C-c l f` | Format buffer |
| `C-c l d` | Show documentation |
| `C-c l s` | Search workspace symbols |
| `M-n` / `M-p` | Next / previous diagnostic |
| `C-c !` | List all diagnostics |

**Symbol navigation (xref):**

| Key | Action |
|-----|--------|
| `M-.` | Jump to definition (`<F12>` also works, VSCode-style) |
| `M-?` | Find references — list every place a symbol is used |
| `M-,` | **Go back** — return to exactly where you invoked `M-.` / `M-?` from |
| `C-M-,` | Go forward (undoes a `M-,` if you backed up too far) |

These are stock Emacs bindings, not remapped by this config. With eglot
attached, `M-.`/`M-?` use the language server's real symbol data instead of
a text search, so "definition" and "references" are accurate even across
files. Each jump pushes a marker, so you can chase a call three definitions
deep and then tap `M-,` three times to retrace your steps back out.

**Looking up documentation for a symbol:**

| Key | Action |
|-----|--------|
| *(resting on a symbol)* | eldoc shows its signature/type in the echo area automatically — no key needed |
| `C-c l h` | Force that signature into the echo area right now |
| `C-c l d` | Same info in a scrollable buffer (`eldoc-doc-buffer`) — better for long docs |
| `C-c C-d` | `helpful-at-point` — full docs for whatever's under the cursor: docstring, source, references |
| `C-h f` / `C-h v` | `helpful-callable` / `helpful-variable` — describe any function/variable by name |

**Closing a help/doc window when you're done:** don't switch to it and hit
`q` — from wherever you are, `C-c <left>` (`winner-undo`) restores the
window layout to before it popped up. This is generic, not doc-specific: it
undoes the last window-layout change, so it also works for compile output,
grep results, magit status, etc.

Install the server binaries you want (examples):

```
pip install pyright                              # Python
npm i -g typescript typescript-language-server   # JS / TS / JSX / TSX
rustup component add rust-analyzer               # Rust
go install golang.org/x/tools/gopls@latest       # Go
# clangd (C/C++), jdtls (Java), bash-language-server, yaml-language-server, etc.
```

Tree-sitter grammars are fetched on demand the first time you open a file in
a language (Emacs will ask). Say yes once per language.

## Coding agents (Claude Code and pi)

`C-c a c` starts Claude Code, `C-c a p` starts pi, and `C-c a a` opens the
agent picker. On first use, Emacs installs the selected ACP adapter (and the
pi CLI if missing) under `~/.emacs.d/var/agent-tools/`, then reuses it offline.
The first install needs internet access and may briefly block Emacs.
No global npm installs, sudo, or shell startup edits are needed.

**System prerequisite on Linux, macOS, and Windows:** Node.js **22+ with npm**
([Node LTS installer](https://nodejs.org)). Emacs checks this and reports a
clear error if it is missing or too old; it does not change your system's
Node installation. GUI Emacs also checks common Homebrew and Windows Node
locations and `~/.local/bin`. Nonstandard Node installations must be on the
PATH inherited by Emacs. Restart Emacs after installing Node.

JavaScript entry points are launched directly with Node, avoiding Windows
`.cmd` process-launch problems. The private npm bin directory is added to both
Emacs's `exec-path` and child processes' `PATH`. Existing custom agent commands
are left alone; remote/TRAMP hosts must be provisioned separately.

Authenticate Claude Code / pi once using their normal login flow. On Windows,
Claude Code also requires [Git for Windows](https://git-scm.com/download/win)
(Git Bash). Credentials are not installed or copied by this configuration.
Installation failures appear in `*agent-tools-install*`; retry the agent
command after fixing the reported problem. To refresh managed tools, delete
`var/agent-tools/` and start the agent again. Tools are not upgraded on every
launch.

### Agent dashboard (`C-c a d`)

`C-c a d` opens an attention queue over every running agent: one row per
session, sorted blocked first, then working, then ready, with a count header
and the agent, project and session title. It refreshes every two seconds
while on screen. Modelled on `herd dash` (see `~/dotfiles/herd`), including
the sticky "who" and "where" selections, which persist in
`var/my-agent-dash.eld`.

| Key | Action |
|---|---|
| `n` / `p`, `j` / `k` | select an agent |
| `RET`, `mouse-1` | jump to the selected agent |
| `1`-`9` | jump to agent #N |
| `o` | show the agent in another window, staying in the dashboard |
| `s` | type a task; it starts an agent and sends the task |
| `w` | set *who* — which agent new agents use |
| `W` | set *where* — the working directory for new agents |
| `TAB` | cycle *where* through directories agents already run in |
| `i` | interrupt the selected agent |
| `x` | close the selected agent |
| `g` | refresh |
| `q` | quit |
| `?` | key summary |

`C-c a n` spawns an agent with a task from anywhere, without opening the
dashboard first.

Bootstrap tests (no network needed):

```sh
emacs -Q --batch -l tests/my-agent-tools-test.el -f ert-run-tests-batch-and-exit
emacs -Q --batch -l tests/my-agent-dash-test.el -f ert-run-tests-batch-and-exit
```

## C / C++ development

clangd gives you completion, diagnostics, rename, go-to-def, and hover; the
keys below add building, debugging, and clang-format-on-save.

### C/C++ prerequisites

Emacs only drives these tools — you need the binaries installed. **Check what
Emacs can currently find with `C-c c ?`** (`M-x my/cpp-doctor`); it lists every
tool as ✓ found or ✗ missing.

**macOS install:**

```sh
xcode-select --install          # clang, lldb, make (if you don't have them)
brew install llvm cmake ripgrep # clangd, clang-format, clang-tidy, lldb-dap, cmake, rg
```

`lldb-dap` (the debugger adapter) is the one people trip on. It is **not** part
of Apple's Command Line Tools — it comes with Homebrew's `llvm`. Homebrew keeps
`llvm` "keg-only," so the binary lives at:

```
/opt/homebrew/opt/llvm/bin/lldb-dap   # Apple Silicon
/usr/local/opt/llvm/bin/lldb-dap      # Intel
```

…which is **not on your PATH by default**. This config already adds those
directories (and imports your shell PATH via `exec-path-from-shell`), so after
`brew install llvm` just **restart Emacs** and run `C-c c ?` to confirm
`lldb-dap` shows ✓. If you started Emacs from the Dock/Finder, restarting is
what lets it see the newly installed tools.

**Linux install:**

```sh
sudo apt install clangd clang-format clang-tidy cmake gdb ripgrep
sudo apt install lldb    # for lldb-cmake -- see recommendation below
```

Then `C-c d d` → pick `lldb-cmake` or `gdb-cmake` (see **Debugging** below for
why `lldb-cmake` is the one to actually use on Linux).

**Ubuntu's `lldb-dap` binary is versioned, with no unversioned symlink** —
e.g. `/usr/bin/lldb-dap-18`, never a bare `/usr/bin/lldb-dap`. This is
inconsistent with `lldb`/`lldb-server`/`lldb-argdumper`, which the separate
`lldb` apt package **does** symlink unversioned (checked directly:
`update-alternatives --list lldb-dap` → "no alternatives registered", vs.
`lldb -> lldb-18` which works fine). `my/lldb-dap-path` handles this: it
searches PATH for any `lldb-dap-N` and picks the highest N, so it needs no
edits when Ubuntu ships lldb-dap-19, -20, etc. — it was verified against
lldb-dap-18 (Ubuntu 24.04 "noble") but doesn't hardcode that version.

clangd is tuned with `--background-index --clang-tidy --header-insertion=iwyu`
and PCH in memory. clang-format runs on save (apheleia) and honors a
`.clang-format` file in your project.

The build/debug commands find the project root by searching **upward** for the
nearest `CMakeLists.txt`, so they work from any file in the tree — e.g. with
`src/main.cpp` open, `C-c c g` still configures at the project top, not in
`src/`. (`C-c c g` echoes the detected "CMake root" in the minibuffer.) No
`.git` or project marker is required.

**Typical workflow for a CMake project** (also the pre-flight checklist to
run once before demoing or debugging):

1. `C-c c ?` — confirm clangd/cmake/lldb-dap are all found (`my/cpp-doctor`).
   Do this first — everything below assumes the toolchain is actually there.
2. `C-c c g` — configure into `./build` at the CMake root (exports
   `compile_commands.json`, `CMAKE_BUILD_TYPE=Debug`).
3. `C-c c j` — write a `.clangd` file pointing at `build/` so clangd gets
   exact compile flags (run once per project; then `C-c l l` to reconnect).
   **Required** for `M-.` to resolve into STL/system headers correctly.
4. `C-c c b` — **build only**, no debugger: `cmake --build build -j` in a
   plain compile buffer. `C-c c r` rebuilds (repeats last command), `C-c c k`
   kills it. Use this when you just want to check for compile errors — see
   below for `C-c d d`, which builds *and* launches the debugger.

For plain Makefiles just use `C-c c c` and type `make` (it remembers it for
`C-c c r`). The compile buffer is colorized and auto-scrolls to the first error
(`M-n` / `M-p` jump between them).

**Debugging** (DAP via `dape`, works with lldb or gdb). `C-c d d` **builds
and launches the debugger** — if you just want to build, use `C-c c b`
instead (see above). Once a session starts, `C-c d <key>` is really just a
launcher — after any one of them runs, Emacs's `repeat-mode` lets you press
the **bare letter** again with no prefix, so most of a session is just
tapping single keys.

**Most used** — these are also the ones shown live in the mode line while a
repeat streak is active:

| Key (`C-c d …`, or bare once repeating) | Action |
|-----|--------|
| `n` | Step over |
| `s` | Step into |
| `o` | Step out |
| `c` | Continue |
| `b` | Toggle breakpoint |
| `C` | Conditional breakpoint at point (prompts `Condition:`) |
| `e` | Evaluate expression at point / minibuffer |

**Everything else** (still repeatable, just left off the mode-line hint to
keep it short):

| Key | Action |
|-----|--------|
| `C-c d d` | Start — pick an lldb or gdb configuration |
| `C-c d B` | Remove all breakpoints |
| `C-c d r` / `C-c d p` / `C-c d q` | Restart / pause / quit |
| `C-c d i` / `C-c d R` | Info windows (locals, stack) / debug REPL |

A repeat streak ends the moment you press a key that isn't in the map (the
mode-line hint disappears then too — nothing is shown outside a streak).
Full key list for any repeat map, dape's or otherwise: `M-x describe-repeat-maps`.

At the `C-c d d` prompt pick one of the ready-made configs:

- **`lldb-cmake`** — uses `lldb-dap`. Works on both macOS and Linux (via the
  `apt install lldb` above) — **use this one on Linux too**, not `gdb-cmake`.
- **`gdb-cmake`** (Linux) — uses `gdb --interpreter=dap` (gdb ≥ 14). Kept
  around, but gdb 15.1 (Ubuntu 24.04) has two confirmed DAP bugs that make
  it unreliable here: `launch` doesn't wait for `configurationDone` before
  running, so breakpoints often lose the race against a fast program and
  never bind; and evaluating an uninitialized local (e.g. a `std::vector`
  before its constructor runs) can hang gdb's DAP command loop
  *permanently* — not slow, stuck — which under load can take the whole
  machine down with it. Both were confirmed by talking to gdb's DAP
  interpreter directly, bypassing Emacs. Neither exists in `lldb-dap`.

Both **build the project first** (`cmake --build build`), then debug the
executable found under `build/` automatically — no more LLDB's bogus `a.out`
default. If `build/` has more than one executable, you'll be asked which to
debug; if it has none, you'll be prompted for a path (build first with
`C-c c b`). The plain built-in `dape` configs still exist if you want to point
at an adapter/program manually.

**Conditional breakpoint example** — say you're chasing a bug that only shows
up on the 100th iteration of a loop:

```c
for (int i = 0; i < 1000; i++) {
    process(i);       // <- put point on this line
}
```

1. Put point on the `process(i)` line and press `C-c d C`.
2. At the `Condition:` prompt, type `i == 100` and hit Enter.
3. `C-c d c` (continue) — execution now runs freely and only stops when
   `i` reaches 100, instead of you stepping through 99 boring iterations
   or babysitting a plain breakpoint.
4. To clear it, put point back on the line, press `C-c d C` again, and
   submit an empty string.

Works with any boolean expression the debuggee's language understands —
`ptr == NULL`, `count > threshold`, `strcmp(name, "bob") == 0`, etc. Combine
with `C-c d w` (watch an expression) to see it update live in the Watch panel
as you continue/step.

**Extras:** `C-c x d` disassembles the function at point (needs `objdump`).
`C-c l f` formats on demand, `C-c l a` runs clang-tidy/clangd quick-fixes,
`C-c l r` renames across the project.

## Markdown

Full GitHub-flavored Markdown with **native syntax highlighting inside fenced
code blocks** — each ` ``` ` block is highlighted by that language's real major
mode. Common tag spellings are aliased (`sh`, `py`, `js`, `c++`, `yml`, …) so
highlighting works regardless of how you label the fence. `M-x markdown-live-preview-mode`
needs `pandoc` if you want HTML preview.

## Completion / IntelliSense

In-buffer completion is Corfu, tuned to feel like VSCode:

- **Auto-popup fires only in code.** Programming and config buffers get
  suggestions automatically (after 2 characters, a 0.15s pause). In Markdown,
  Org, plain text, and other non-code buffers it never pops up on its own —
  press `TAB` (or `M-TAB`) to complete on demand. This is what stopped the
  chattiness in prose.
- **Top item is preselected**, and both `Enter` and `Tab` accept it.
- **Kind icons** appear on the left in the GUI (run `M-x nerd-icons-install-fonts`
  once). The icon gutter is why candidates now line up cleanly under the cursor
  instead of looking offset. In a terminal, icons are omitted (install a Nerd
  Font in your terminal if you want them there too).
- A small **documentation panel** slides out beside the popup after a short
  delay.

Tweakables in `init.el` (the `corfu` block): `corfu-auto-delay`,
`corfu-auto-prefix`, and `corfu-popupinfo-delay`. To also auto-complete in a
prose mode, you can add `(setq-local corfu-auto t)` to that mode's hook.

## Terminal use

Designed for `emacs -nw`: mouse click/scroll/select is on, the Corfu
completion popup renders in text mode, and `clipetty` syncs every kill to your
system clipboard over SSH/tmux via OSC-52. Use a true-color terminal for the
best Catppuccin rendering.

## Theme

Catppuccin **Mocha** by default. `M-x my/toggle-light-dark` flips to the
built-in **Modus Operandi** light theme. Change the flavor by setting
`catppuccin-flavor` (`mocha`, `macchiato`, `frappe`, `latte`) in `init.el`.

For GUI icons run once: `M-x nerd-icons-install-fonts`.

## Windows

Primarily built for Linux and macOS, but native Windows Emacs works for
everything except mail. A few things differ:

- **`HOME`.** Set a user `HOME` environment variable (for example,
  `C:\Users\you`). Without it, Emacs looks for `~/.emacs.d` under
  `%APPDATA%`.
- **Mail is skipped.** mu/mu4e has no native Windows build. The config
  detects that, prints `mu4e: not installed ... mail disabled`, and loads
  everything else. For mail, run Emacs under WSL or over SSH on a Linux box.
- **Tree-sitter grammars** are compiled on demand, which needs a C compiler
  on `PATH`. Install MSYS2's mingw gcc (`pacman -S mingw-w64-ucrt-x86_64-gcc`
  and add `C:\msys64\ucrt64\bin` to `PATH`), or put prebuilt grammar DLLs in
  `var/treesit/`.
- **Tools** (clangd, lldb-dap, rg, gpg) aren't found at the Unix/Homebrew paths
  the config adds. Put them on `PATH` instead:
  `winget install LLVM.LLVM BurntSushi.ripgrep.MSVC GnuPG.Gpg4win`.
- **Nerd Fonts:** `M-x nerd-icons-install-fonts` only downloads the font
  files on Windows. Install them yourself (right-click → Install), then
  restart Emacs.

## Files

- `early-init.el` — pre-frame startup tuning.
- `init.el` — everything else, organized into commented sections.
- `cpp-demo/` — a small CMake project for exercising the C/C++ workflow.
- `var/`, `etc/` — auto-managed by `no-littering` (backups, history, custom).

## License

Released under the [MIT License](LICENSE).
