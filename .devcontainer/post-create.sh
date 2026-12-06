#!/usr/bin/env bash
set -euo pipefail

# Headless Chromium (Playwright) and its system libraries, to check the rendering in a browser
pnpm dlx playwright install --with-deps chromium

# Claude Code (native installer)
curl -fsSL https://claude.ai/install.sh | bash

# ~/.claude is bind-mounted from the host, but ~/.claude.json lives outside it
# and is recreated on every rebuild. Restore it from the newest backup.
latest=$(ls -1t "$HOME"/.claude/backups/.claude.json.backup.* 2>/dev/null | head -n 1 || true)
if [ -n "$latest" ]; then
  cp "$latest" "$HOME/.claude.json"
  chmod 600 "$HOME/.claude.json"
  echo "Restored ~/.claude.json from $latest"
else
  echo "No ~/.claude.json backup found; skipped restore"
fi
