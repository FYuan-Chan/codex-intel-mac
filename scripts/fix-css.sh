#!/bin/bash
# ============================================================================
# fix-css.sh — Fix Intel GPU rendering issues in Codex Desktop
# ============================================================================
# Problem: Intel integrated GPUs cannot properly render CSS backdrop-filter:blur()
#          and color-mix() with transparency, causing white/blank blocks.
# Solution: Replace blur effects with 'none' and make backgrounds opaque.
#
# Usage: ./fix-css.sh [/path/to/Codex.app]
# ============================================================================

set -euo pipefail

APP_PATH="${1:-/Applications/Codex.app}"
ASAR_PATH="$APP_PATH/Contents/Resources/app.asar"
EXTRACT_DIR="/tmp/codex_fix_css_$$"

if [ ! -f "$ASAR_PATH" ]; then
    echo "Error: app.asar not found at $ASAR_PATH"
    exit 1
fi

echo "==> Extracting app.asar..."
npx asar extract "$ASAR_PATH" "$EXTRACT_DIR"

# Find all CSS files in the build directory
CSS_FILES=$(find "$EXTRACT_DIR" -name "*.css" \( -path "*build*" -o -path "*assets*" \) | head -20)

if [ -z "$CSS_FILES" ]; then
    echo "Error: No CSS files found in extracted app."
    rm -rf "$EXTRACT_DIR"
    exit 1
fi

FIXED=0
for CSS in $CSS_FILES; do
    CHANGED=false

    # Fix 1: Remove backdrop-filter blur
    if grep -q 'backdrop-filter:blur' "$CSS" 2>/dev/null; then
        sed -i '' 's/backdrop-filter:blur([^)]*)/backdrop-filter:none/g' "$CSS"
        CHANGED=true
    fi

    # Fix 2: Remove tw-backdrop-blur values
    if grep -q '\-\-tw-backdrop-blur:blur' "$CSS" 2>/dev/null; then
        sed -i '' 's/--tw-backdrop-blur:blur([^)]*)/--tw-backdrop-blur:none/g' "$CSS"
        CHANGED=true
    fi

    # Fix 3: Make transparent color-mix backgrounds opaque
    if grep -q 'color-mix.*transparent' "$CSS" 2>/dev/null; then
        python3 -c "
import re
with open('$CSS', 'r') as f:
    css = f.read()
css = re.sub(
    r'color-mix\(in\s+srgb,var\(--color-token-editor-background\)[^)]*,transparent\)',
    'var(--color-token-editor-background)',
    css
)
css = re.sub(
    r'color-mix\(in\s+oklab,var\(--vscode-foreground\)[^)]*,transparent\)',
    'var(--vscode-foreground)',
    css
)
with open('$CSS', 'w') as f:
    f.write(css)
"
        CHANGED=true
    fi

    if [ "$CHANGED" = true ]; then
        FIXED=$((FIXED + 1))
        echo "  Fixed: \$(basename "$CSS")"
    fi
done

echo "==> Repacking app.asar..."
npx asar pack "$EXTRACT_DIR" "$ASAR_PATH"

echo "==> Cleaning up..."
rm -rf "$EXTRACT_DIR"

echo ""
echo "Done! Fixed $FIXED CSS file(s)."
echo "Restart Codex to apply changes."
