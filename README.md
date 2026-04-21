# Codex Desktop for Intel Mac

Run [OpenAI Codex Desktop](https://github.com/openai/codex) on Intel (x86_64) Mac.

> **Codex Desktop officially supports only Apple Silicon (ARM).** This project provides scripts and patches to repackage it for Intel Mac.

> **Note**: This project is built upon [Miscend/codex-rebuilder](https://github.com/Miscend/codex-rebuilder)
> with additional fixes for Intel GPU rendering, native module compilation, EPIPE errors, and UX improvements.
> Full credit to the original authors for the core repackaging framework.

## Features

- ✅ Full Codex Desktop GUI on Intel Mac
- ✅ Native module support (better-sqlite3, node-pty) via prebuilt binaries
- ✅ CSS fixes for Intel GPU rendering issues (backdrop-filter white blocks)
- ✅ EPIPE error handling for Finder-launched Electron
- ✅ Auto-collapse behavior fix for conversation turns
- ✅ Performance-optimized launch wrapper

## What We Fixed Beyond codex-rebuilder

[Miscend/codex-rebuilder](https://github.com/Miscend/codex-rebuilder) handles the core ARM → x64 Electron runtime swap. However, running the result on Intel Mac still hits several issues that we independently diagnosed and fixed:

| # | Issue | Root Cause | Our Fix |
|---|-------|-----------|---------|
| 1 | **Intel GPU white blocks** | `backdrop-filter:blur()` cannot be composited correctly on Intel UHD integrated GPUs, causing opaque white overlays | Identified via Chrome DevTools remote debugging (`--remote-debugging-port=9222`); CSS patch replaces all `backdrop-filter:blur(...)` with `none` and removes `color-mix(..., transparent)` |
| 2 | **better-sqlite3 compile failure** | Apple Clang 14 (Xcode 14.x) lacks C++20 `std::source_location`, causing native module build to fail | Bypassed source compilation entirely — use `prebuild-install` to fetch precompiled x64 binaries for the target Electron ABI |
| 3 | **EPIPE crash on Finder launch** | When launched from Finder/Spotlight, `stdout` is not a TTY; Electron writes to a broken pipe and crashes with `write EPIPE` | Launch wrapper sets `ELECTRON_NO_ATTACH_CONSOLE=1` before exec, plus `fix-epipe.js` catches remaining EPIPE signals |
| 4 | **`--disable-gpu` crashes the app** | Using this common "fix" triggers a fatal fallback rendering path in Electron on Intel Mac | Documented as a **known pitfall** — the correct fix is the CSS patch, not GPU disabling |
| 5 | **Auto-collapse of completed turns** | `LocalConversationThread` component runs a `useEffect` that sets `collapsed: true` on all finished turns when a new turn appears | JS patch in the bundled source: `collapsed:!0` → `collapsed:!1` |
| 6 | **Background tab throttling** | Electron throttles timers and rendering when the window loses focus, causing sluggish reconnection | Launch wrapper adds `--disable-renderer-backgrounding` and `--disable-background-timer-throttling` flags |

> **TL;DR** — codex-rebuilder gives you an x64 Electron shell; this project makes it actually usable on Intel Mac by fixing rendering, stability, and UX issues.

## Prerequisites

- macOS 10.15+ on Intel (x86_64) Mac
- [Homebrew](https://brew.sh/)
- Node.js 18+ (`brew install node`)
- Codex CLI (`brew install --cask codex`)

## Quick Start

### Option 1: One-click rebuild (recommended)

```bash
git clone https://github.com/FYuan-Chan/codex-intel-mac.git
cd codex-intel-mac
chmod +x scripts/rebuild.sh
./scripts/rebuild.sh
```

The script will automatically:
1. Download official ARM Codex Desktop
2. Replace Electron runtime with x64 version
3. Install x64 native modules
4. Apply all CSS/JS patches
5. Configure launch wrapper
6. Sign and install to `/Applications`

### Option 2: Manual steps

1. **Get the base Codex.app** using [Miscend/codex-rebuilder](https://github.com/Miscend/codex-rebuilder):
   ```bash
   # Follow codex-rebuilder instructions to get an x64 Codex.app
   ```

2. **Apply CSS fixes** (for Intel GPU rendering):
   ```bash
   ./scripts/fix-css.sh /Applications/Codex.app
   ```

3. **Apply collapse fix** (prevents completed turns from auto-collapsing):
   ```bash
   ./scripts/fix-collapse.sh /Applications/Codex.app
   ```

4. **Verify the launch wrapper** includes EPIPE prevention:
   ```bash
   cat /Applications/Codex.app/Contents/MacOS/Codex
   # Should contain: ELECTRON_NO_ATTACH_CONSOLE=1
   ```

## Known Issues

| Issue | Status | Solution |
|-------|--------|----------|
| `backdrop-filter:blur()` causes white blocks on Intel GPU | ✅ Fixed | CSS patch removes blur effects |
| `--disable-gpu` flag crashes the app | ⚠️ Won't fix | **Do NOT use this flag** — use CSS patch instead |
| `EPIPE` error when launching from Finder | ✅ Fixed | Launch wrapper sets `ELECTRON_NO_ATTACH_CONSOLE=1` |
| Completed conversation turns auto-collapse | ✅ Fixed | JS patch changes `collapsed:!0` → `collapsed:!1` |
| `better-sqlite3` fails to compile (C++20 `source_location`) | ✅ Fixed | Uses prebuild-install for precompiled x64 binaries |
| `node-pty` native module architecture mismatch | ✅ Fixed | Rebuilt for x64 Electron |

## How It Works

### Step 1: Architecture Conversion (via codex-rebuilder)

The core repackaging approach comes from [Miscend/codex-rebuilder](https://github.com/Miscend/codex-rebuilder):
1. Download the official ARM Codex Desktop `.dmg`
2. Download a matching Electron x64 runtime from [electron/electron](https://github.com/electron/electron/releases)
3. Replace the ARM Electron binary and frameworks with x64 equivalents
4. Preserve the original Codex app resources (`app.asar`, icons, etc.)

### Steps 2–6: Our Fixes (built on top of codex-rebuilder)

Everything below was independently diagnosed and implemented to make the repackaged app actually work well on Intel Mac:

### Native Module Fixes (Our Solution)

Apple Clang 14 on Intel Mac does not support C++20 `std::source_location`, which causes `better-sqlite3` source compilation to fail. We solved this by using `prebuild-install` to download precompiled x64 binaries targeting the correct Electron/Node ABI version, bypassing the need for source compilation entirely.

### CSS Patches (Our Solution)

Diagnosed via Chrome DevTools remote debugging (`--remote-debugging-port=9222`):

- **`backdrop-filter:blur()`** — Intel integrated GPUs (e.g., Intel UHD 630) fail to composite blur effects correctly, resulting in opaque white blocks. The patch replaces all `backdrop-filter:blur(...)` with `backdrop-filter:none`.
- **`color-mix(..., transparent)`** — Semi-transparent backgrounds using `color-mix(in srgb, var(...) 55%, transparent)` render incorrectly. The patch replaces these with opaque `var(...)` references.
- **`--tw-backdrop-blur`** — Tailwind CSS utility blur variables are also neutralized.

### JS Patches (Our Solution)

The `LocalConversationThread` component uses a `useEffect` that sets `collapsed: true` on all completed turns whenever a new turn appears. This makes it difficult to reference previous answers. The patch changes the default from `collapsed:!0` (true) to `collapsed:!1` (false).

### Launch Wrapper

The Electron launch wrapper sets:
- `ELECTRON_NO_ATTACH_CONSOLE=1` — Prevents EPIPE errors when stdout is not connected (e.g., Finder launch)
- `--no-sandbox` — Required for repackaged Electron apps
- `--disable-renderer-backgrounding` / `--disable-background-timer-throttling` — Prevents performance degradation when the window loses focus

> ⚠️ **Do NOT add `--disable-gpu`** — This causes immediate crashes on Intel Mac due to a fallback rendering path issue in Electron.

## Project Structure

```
codex-intel-mac/
├── scripts/
│   ├── rebuild.sh          # One-click rebuild script (full pipeline)
│   ├── fix-css.sh          # Intel GPU CSS fix (standalone)
│   ├── fix-collapse.sh     # Auto-collapse behavior fix (standalone)
│   ├── fix-epipe.js        # EPIPE error handler module
│   └── debug.py            # DevTools remote debugging utility
├── patches/
│   └── launch-wrapper.sh   # Electron launch wrapper template
├── .gitignore
├── LICENSE
└── README.md
```

## Debugging

To diagnose rendering issues, launch Codex with remote debugging enabled:

```bash
ELECTRON_NO_ATTACH_CONSOLE=1 /Applications/Codex.app/Contents/MacOS/Codex.orig \
  --remote-debugging-port=9222 --no-sandbox "$@"
```

Then use the included debug script:

```bash
pip install websockets
python scripts/debug.py
```

This connects to the DevTools protocol and inspects:
- Active `backdrop-filter` / `filter` elements
- Body background opacity
- GPU renderer info
- Page structure

## Credits & Acknowledgments

This project would not be possible without:

- [OpenAI Codex](https://github.com/openai/codex) — The official Codex CLI and Desktop project
- [Miscend/codex-rebuilder](https://github.com/Miscend/codex-rebuilder) — Core repackaging framework that this project builds upon

### What we added on top of codex-rebuilder

- Intel GPU rendering fixes (`backdrop-filter` CSS patches, diagnosed via remote debugging)
- `better-sqlite3` prebuild workaround for Apple Clang < 15 (C++20 `source_location`)
- EPIPE error handling for Finder/Spotlight launches
- Auto-collapse behavior fix (`LocalConversationThread` JS patch)
- Performance-optimized launch configuration (`--disable-renderer-backgrounding`, etc.)

## Author

- GitHub: [@FYuan-Chan](https://github.com/FYuan-Chan)

## License

[MIT](LICENSE)
