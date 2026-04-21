#!/bin/bash
# ============================================================================
# fix-collapse.sh — Fix auto-collapse behavior in Codex Desktop
# ============================================================================
# Problem: LocalConversationThread component automatically collapses completed
#          conversation turns when a new turn appears, making it hard to
#          reference previous answers.
# Solution: Patch the JS bundle to change default collapsed state from
#          collapsed:!0 (true) to collapsed:!1 (false).
#
# Usage: ./fix-collapse.sh [/path/to/Codex.app]
# ============================================================================

set -euo pipefail

APP_PATH="${1:-/Applications/Codex.app}"
ASAR_PATH="$APP_PATH/Contents/Resources/app.asar"
EXTRACT_DIR="/tmp/codex_fix_collapse_$$"

if [ ! -f "$ASAR_PATH" ]; then
    echo "Error: app.asar not found at $ASAR_PATH"
    exit 1
fi

echo "==> Extracting app.asar..."
npx asar extract "$ASAR_PATH" "$EXTRACT_DIR"

echo "==> Scanning JS bundles for auto-collapse pattern..."
PATCHED=0

find "$EXTRACT_DIR" -name "*.js" -path "*build*" -o -name "*.js" -path "*assets*" | while read -r f; do
    if grep -q 'collapsed:!0' "$f" 2>/dev/null; then
        # Count occurrences for reporting
        COUNT=$(grep -c 'collapsed:!0' "$f" 2>/dev/null || echo 0)
        sed -i '' 's/collapsed:!0/collapsed:!1/g' "$f"
        echo "  Patched: $(basename "$f") ($COUNT occurrences)"
        PATCHED=$((PATCHED + 1))
    fi
done

echo "==> Repacking app.asar..."
npx asar pack "$EXTRACT_DIR" "$ASAR_PATH"

echo "==> Cleaning up..."
rm -rf "$EXTRACT_DIR"

echo ""
echo "Done! Restart Codex to apply changes."
echo "Completed turns will now stay expanded by default."
