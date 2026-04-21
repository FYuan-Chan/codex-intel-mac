#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
export ELECTRON_NO_ATTACH_CONSOLE=1
exec "$DIR/Codex.orig" --no-sandbox --disable-renderer-backgrounding --disable-background-timer-throttling "$@"
