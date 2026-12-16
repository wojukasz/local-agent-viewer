#!/bin/sh
# Undo install.sh: stop the receiver, unregister the Pi package and the Claude
# Code plugin, and remove the links and the omp extension.
# Left alone: the agento11y binary, ~/.config/agento11y, and the viewer's store
# (~/.local/state/agento11y), which holds your imported sessions. Delete those
# yourself if you want them gone. OpenCode's integration is a line in its own
# config and Cursor's is ~/.cursor/hooks.json; this script edits neither: remove "@grafana/agento11y-opencode"
# from the plugins list in opencode.json.
set -eu

REPO=$(cd "$(dirname "$0")" && pwd -P)
BIN_DIR=${PREFIX:-$HOME/.local}/bin
DATA=${XDG_DATA_HOME:-$HOME/.local/share}/coding-agent-o11y

command -v agento11y >/dev/null 2>&1 && agento11y local stop 2>/dev/null || true

if command -v pi >/dev/null 2>&1 && pi list 2>/dev/null | grep -q 'npm:@grafana/agento11y-pi'; then
  pi remove npm:@grafana/agento11y-pi >/dev/null 2>&1 && echo "removed  pi package npm:@grafana/agento11y-pi"
fi

if command -v claude >/dev/null 2>&1 && claude plugin list 2>/dev/null | grep -q 'agento11y-claude-code@agento11y'; then
  claude plugin uninstall agento11y-claude-code@agento11y >/dev/null 2>&1 \
    && echo "removed  claude plugin agento11y-claude-code@agento11y" \
    || echo "warn     could not remove the Claude Code plugin; run: claude plugin uninstall agento11y-claude-code@agento11y" >&2
fi

if command -v agento11y >/dev/null 2>&1 && [ -f "$HOME/.cursor/hooks.json" ] && grep -q agento11y "$HOME/.cursor/hooks.json"; then
  agento11y cursor uninstall </dev/null >/dev/null 2>&1 && echo "removed  cursor hooks" || echo "warn     could not remove the Cursor hooks; run: agento11y cursor uninstall" >&2
fi

for b in agent-viewer agent-viewer-convert-omp; do
  if [ -L "$BIN_DIR/$b" ] && [ "$(readlink "$BIN_DIR/$b")" = "$REPO/bin/$b" ]; then
    rm "$BIN_DIR/$b"
    echo "removed  $BIN_DIR/$b"
  fi
done

if [ -d "$DATA" ]; then
  rm -rf "$DATA"
  echo "removed  $DATA"
fi

echo "Kept: $BIN_DIR/agento11y, ~/.config/agento11y, ~/.local/state/agento11y"
