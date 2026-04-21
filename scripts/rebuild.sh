#!/bin/bash
# ============================================================================
# rebuild.sh — One-click Codex Desktop rebuild for Intel Mac
# ============================================================================
# Converts the official ARM-only Codex Desktop to run on Intel (x86_64) Mac.
# Based on https://github.com/Miscend/codex-rebuilder
#
# What this script does:
#   1. Downloads official ARM Codex Desktop .dmg
#   2. Downloads Electron x64 runtime (matching version)
#   3. Replaces ARM Electron with x64 Electron
#   4. Installs x64 native modules (better-sqlite3, node-pty)
#   5. Applies CSS fixes for Intel GPU rendering
#   6. Applies JS fix to disable auto-collapse
#   7. Sets up launch wrapper with EPIPE prevention
#   8. Code-signs and installs to /Applications
#
# Usage: ./rebuild.sh [--codex-version VERSION] [--electron-version VERSION]
# ============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
CODEX_VERSION="${CODEX_VERSION:-latest}"
ELECTRON_VERSION="${ELECTRON_VERSION:-}"
INSTALL_DIR="/Applications"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
WORK_DIR="/tmp/codex-rebuild-$$"
ARCH="x64"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case $1 in
        --codex-version)  CODEX_VERSION="$2"; shift 2 ;;
        --electron-version) ELECTRON_VERSION="$2"; shift 2 ;;
        --help|-h)
            echo "Usage: $0 [--codex-version VERSION] [--electron-version VERSION]"
            echo ""
            echo "Options:"
            echo "  --codex-version     Codex release version (default: latest)"
            echo "  --electron-version  Electron version override"
            echo "  --help              Show this help"
            exit 0
            ;;
        *) error "Unknown option: $1" ;;
    esac
done

# ---------------------------------------------------------------------------
# Preflight checks
# ---------------------------------------------------------------------------
info "Running preflight checks..."

command -v node  >/dev/null 2>&1 || error "Node.js is required. Install via: brew install node"
command -v npm   >/dev/null 2>&1 || error "npm is required. Install via: brew install node"
command -v npx   >/dev/null 2>&1 || error "npx is required. Install via: brew install node"
command -v curl  >/dev/null 2>&1 || error "curl is required."
command -v unzip >/dev/null 2>&1 || error "unzip is required."

# Check architecture
MACHINE_ARCH=$(uname -m)
if [ "$MACHINE_ARCH" != "x86_64" ]; then
    warn "This script is designed for Intel (x86_64) Mac. Detected: $MACHINE_ARCH"
    read -p "Continue anyway? [y/N] " -n 1 -r
    echo
    [[ $REPLY =~ ^[Yy]$ ]] || exit 1
fi

ok "Preflight checks passed"

# ---------------------------------------------------------------------------
# Step 1: Resolve Codex version and download
# ---------------------------------------------------------------------------
info "Step 1/8: Downloading Codex Desktop (ARM version)..."

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

CODEX_REPO="openai/codex"
if [ "$CODEX_VERSION" = "latest" ]; then
    RELEASE_URL="https://api.github.com/repos/$CODEX_REPO/releases/latest"
    info "  Fetching latest release info..."
    RELEASE_JSON=$(curl -sL "$RELEASE_URL")
    CODEX_VERSION=$(echo "$RELEASE_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['tag_name'])" 2>/dev/null || true)
    if [ -z "$CODEX_VERSION" ]; then
        error "Failed to fetch latest Codex version. Check network or set --codex-version manually."
    fi
fi

info "  Codex version: $CODEX_VERSION"

# Download the macOS ARM DMG
DMG_NAME="Codex-darwin-arm64-${CODEX_VERSION#v}.dmg"
DMG_URL="https://github.com/$CODEX_REPO/releases/download/$CODEX_VERSION/$DMG_NAME"

if [ ! -f "$DMG_NAME" ]; then
    info "  Downloading $DMG_NAME..."
    curl -L -o "$DMG_NAME" "$DMG_URL" || error "Failed to download Codex DMG from $DMG_URL"
fi
ok "  Codex DMG downloaded"

# Mount and extract
info "  Extracting Codex.app from DMG..."
MOUNT_POINT="/tmp/codex-dmg-mount-$$"
mkdir -p "$MOUNT_POINT"
hdiutil attach "$DMG_NAME" -mountpoint "$MOUNT_POINT" -nobrowse -quiet
cp -R "$MOUNT_POINT/Codex.app" "$WORK_DIR/Codex.app"
hdiutil detach "$MOUNT_POINT" -quiet
ok "  Codex.app extracted"

# ---------------------------------------------------------------------------
# Step 2: Detect and download Electron x64 runtime
# ---------------------------------------------------------------------------
info "Step 2/8: Downloading Electron x64 runtime..."

if [ -z "$ELECTRON_VERSION" ]; then
    # Detect Electron version from the app
    ELECTRON_VERSION=$(
        "$WORK_DIR/Codex.app/Contents/MacOS/Codex" --version 2>/dev/null | head -1 ||
        cat "$WORK_DIR/Codex.app/Contents/Frameworks/Electron Framework.framework/Versions/A/Resources/version.plist" 2>/dev/null |
        python3 -c "import sys,plistlib; print(plistlib.load(sys.stdin.buffer)['ElectronVersion'])" 2>/dev/null ||
        echo ""
    )
    if [ -z "$ELECTRON_VERSION" ]; then
        # Fallback: check package.json in asar
        npx asar extract "$WORK_DIR/Codex.app/Contents/Resources/app.asar" "$WORK_DIR/app_temp" 2>/dev/null
        ELECTRON_VERSION=$(python3 -c "
import json, os, glob
for f in glob.glob('$WORK_DIR/app_temp/**/package.json', recursive=True):
    try:
        d = json.load(open(f))
        v = d.get('devDependencies',{}).get('electron','') or d.get('dependencies',{}).get('electron','')
        if v:
            print(v.lstrip('^~>='))
            break
    except: pass
" 2>/dev/null || echo "")
        rm -rf "$WORK_DIR/app_temp"
    fi
fi

if [ -z "$ELECTRON_VERSION" ]; then
    error "Could not detect Electron version. Please specify with --electron-version"
fi

info "  Electron version: $ELECTRON_VERSION"

ELECTRON_ZIP="electron-v${ELECTRON_VERSION}-darwin-x64.zip"
ELECTRON_URL="https://github.com/electron/electron/releases/download/v${ELECTRON_VERSION}/${ELECTRON_ZIP}"

if [ ! -f "$ELECTRON_ZIP" ]; then
    info "  Downloading $ELECTRON_ZIP..."
    curl -L -o "$ELECTRON_ZIP" "$ELECTRON_URL" || error "Failed to download Electron"
fi
ok "  Electron x64 downloaded"

# ---------------------------------------------------------------------------
# Step 3: Replace Electron runtime (ARM → x64)
# ---------------------------------------------------------------------------
info "Step 3/8: Replacing Electron runtime..."

# Preserve app resources
cp -R "$WORK_DIR/Codex.app/Contents/Resources" "$WORK_DIR/resources_backup"

# Extract x64 Electron
mkdir -p "$WORK_DIR/electron_x64"
unzip -q -o "$ELECTRON_ZIP" -d "$WORK_DIR/electron_x64"

# Replace Frameworks and MacOS binary
rm -rf "$WORK_DIR/Codex.app/Contents/Frameworks"
cp -R "$WORK_DIR/electron_x64/Electron.app/Contents/Frameworks" "$WORK_DIR/Codex.app/Contents/Frameworks"
cp "$WORK_DIR/electron_x64/Electron.app/Contents/MacOS/Electron" "$WORK_DIR/Codex.app/Contents/MacOS/Codex.orig"

# Restore app resources
cp -R "$WORK_DIR/resources_backup/"* "$WORK_DIR/Codex.app/Contents/Resources/"

ok "  Electron runtime replaced (ARM → x64)"

# ---------------------------------------------------------------------------
# Step 4: Install x64 native modules
# ---------------------------------------------------------------------------
info "Step 4/8: Installing x64 native modules..."

ASAR_PATH="$WORK_DIR/Codex.app/Contents/Resources/app.asar"
APP_EXTRACTED="$WORK_DIR/app_extracted"
npx asar extract "$ASAR_PATH" "$APP_EXTRACTED"

# Get Node ABI version from the x64 Electron
NODE_ABI=$(
    "$WORK_DIR/Codex.app/Contents/MacOS/Codex.orig" -e "console.log(process.versions.modules)" 2>/dev/null ||
    echo "121"  # Electron 30.x default
)
info "  Node ABI: $NODE_ABI"

# Install better-sqlite3 x64 prebuilt binary
info "  Fetching better-sqlite3 prebuilt for x64..."
SQLITE3_DIR=$(find "$APP_EXTRACTED" -path "*/better-sqlite3" -type d | head -1)
if [ -n "$SQLITE3_DIR" ]; then
    SQLITE3_VERSION=$(python3 -c "import json; print(json.load(open('$SQLITE3_DIR/package.json'))['version'])" 2>/dev/null || echo "11.7.0")
    info "    better-sqlite3 version: $SQLITE3_VERSION"

    cd "$SQLITE3_DIR"
    npx prebuild-install --runtime electron --target "$ELECTRON_VERSION" --arch x64 --platform darwin \
        2>/dev/null || {
        warn "  prebuild-install failed, trying npm rebuild..."
        npm rebuild better-sqlite3 --target="$ELECTRON_VERSION" --arch=x64 --dist-url=https://electronjs.org/headers
    }
    ok "  better-sqlite3 x64 binary installed"
else
    warn "  better-sqlite3 not found in app bundle, skipping"
fi

# Install node-pty x64 prebuilt binary
NODE_PTY_DIR=$(find "$APP_EXTRACTED" -path "*/node-pty" -type d | head -1)
if [ -n "$NODE_PTY_DIR" ]; then
    info "  Fetching node-pty prebuilt for x64..."
    cd "$NODE_PTY_DIR"
    npx prebuild-install --runtime electron --target "$ELECTRON_VERSION" --arch x64 --platform darwin \
        2>/dev/null || {
        warn "  prebuild-install failed for node-pty, trying npm rebuild..."
        npm rebuild node-pty --target="$ELECTRON_VERSION" --arch=x64 --dist-url=https://electronjs.org/headers
    }
    ok "  node-pty x64 binary installed"
else
    warn "  node-pty not found in app bundle, skipping"
fi

cd "$WORK_DIR"

# ---------------------------------------------------------------------------
# Step 5: Apply CSS fixes (Intel GPU rendering)
# ---------------------------------------------------------------------------
info "Step 5/8: Applying CSS fixes for Intel GPU..."

CSS_FIXED=0
for CSS in $(find "$APP_EXTRACTED" -name "*.css" \( -path "*build*" -o -path "*assets*" \) 2>/dev/null); do
    CHANGED=false

    if grep -q 'backdrop-filter:blur' "$CSS" 2>/dev/null; then
        sed -i '' 's/backdrop-filter:blur([^)]*)/backdrop-filter:none/g' "$CSS"
        CHANGED=true
    fi

    if grep -q '\-\-tw-backdrop-blur:blur' "$CSS" 2>/dev/null; then
        sed -i '' 's/--tw-backdrop-blur:blur([^)]*)/--tw-backdrop-blur:none/g' "$CSS"
        CHANGED=true
    fi

    if grep -q 'color-mix.*transparent' "$CSS" 2>/dev/null; then
        python3 -c "
import re
with open('$CSS','r') as f: css=f.read()
css=re.sub(r'color-mix\(in\s+srgb,var\(--color-token-editor-background\)[^)]*,transparent\)','var(--color-token-editor-background)',css)
css=re.sub(r'color-mix\(in\s+oklab,var\(--vscode-foreground\)[^)]*,transparent\)','var(--vscode-foreground)',css)
with open('$CSS','w') as f: f.write(css)
"
        CHANGED=true
    fi

    [ "$CHANGED" = true ] && CSS_FIXED=$((CSS_FIXED + 1))
done
ok "  CSS fixes applied ($CSS_FIXED files patched)"

# ---------------------------------------------------------------------------
# Step 6: Apply JS fix (auto-collapse)
# ---------------------------------------------------------------------------
info "Step 6/8: Applying auto-collapse fix..."

JS_FIXED=0
for JS in $(find "$APP_EXTRACTED" -name "*.js" \( -path "*build*" -o -path "*assets*" \) 2>/dev/null); do
    if grep -q 'collapsed:!0' "$JS" 2>/dev/null; then
        sed -i '' 's/collapsed:!0/collapsed:!1/g' "$JS"
        JS_FIXED=$((JS_FIXED + 1))
    fi
done
ok "  Auto-collapse fix applied ($JS_FIXED files patched)"

# ---------------------------------------------------------------------------
# Repack asar
# ---------------------------------------------------------------------------
info "  Repacking app.asar..."
npx asar pack "$APP_EXTRACTED" "$ASAR_PATH"
rm -rf "$APP_EXTRACTED"
ok "  app.asar repacked"

# ---------------------------------------------------------------------------
# Step 7: Setup launch wrapper
# ---------------------------------------------------------------------------
info "Step 7/8: Setting up launch wrapper..."

LAUNCH_WRAPPER="$WORK_DIR/Codex.app/Contents/MacOS/Codex"
cat > "$LAUNCH_WRAPPER" << 'WRAPPER'
#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
export ELECTRON_NO_ATTACH_CONSOLE=1
exec "$DIR/Codex.orig" --no-sandbox --disable-renderer-backgrounding --disable-background-timer-throttling "$@"
WRAPPER
chmod +x "$LAUNCH_WRAPPER"

# Copy fix-epipe.js into Resources
cp "$PROJECT_DIR/scripts/fix-epipe.js" "$WORK_DIR/Codex.app/Contents/Resources/fix-epipe.js" 2>/dev/null || true

ok "  Launch wrapper configured"

# ---------------------------------------------------------------------------
# Step 8: Sign and install
# ---------------------------------------------------------------------------
info "Step 8/8: Signing and installing..."

# Ad-hoc code sign (required for macOS Gatekeeper)
codesign --force --deep --sign - "$WORK_DIR/Codex.app" 2>/dev/null || {
    warn "Code signing failed (non-fatal, app may still work)"
}

# Remove quarantine attribute
xattr -cr "$WORK_DIR/Codex.app" 2>/dev/null || true

# Install to /Applications
if [ -d "$INSTALL_DIR/Codex.app" ]; then
    warn "Existing Codex.app found in $INSTALL_DIR"
    read -p "Replace it? [y/N] " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "$INSTALL_DIR/Codex.app"
    else
        INSTALL_DIR="$HOME/Applications"
        mkdir -p "$INSTALL_DIR"
        info "  Installing to $INSTALL_DIR instead"
    fi
fi

cp -R "$WORK_DIR/Codex.app" "$INSTALL_DIR/"
ok "  Codex.app installed to $INSTALL_DIR"

# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------
info "Cleaning up..."
rm -rf "$WORK_DIR"

echo ""
echo "============================================"
echo -e "${GREEN}  Codex Desktop for Intel Mac is ready!${NC}"
echo "============================================"
echo ""
echo "  Launch from: $INSTALL_DIR/Codex.app"
echo "  Or via CLI:  open $INSTALL_DIR/Codex.app"
echo ""
echo "  Note: Make sure Codex CLI is also installed:"
echo "    brew install --cask codex"
echo ""
