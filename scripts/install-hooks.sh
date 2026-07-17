#!/usr/bin/env bash
# Install this fork's git hooks into .git/hooks.
#
# Run once per clone:
#   ./scripts/install-hooks.sh
#
# `git clone` does not copy .git/hooks, so hooks live in scripts/hooks/ (backed
# up on the fork/tooling branch) and get copied into place from here. Without
# this, a fresh clone silently has no identity guard — which is how the guard
# went missing in the June 2026 migration.
#
# Idempotent. Safe to re-run; refuses to clobber a hook it did not write.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK_SRC_DIR="$REPO_ROOT/scripts/hooks"
HOOK_DEST_DIR="$(git -C "$REPO_ROOT" rev-parse --git-common-dir)/hooks"

# rev-parse may hand back a relative path (plain ".git" in the main worktree).
case "$HOOK_DEST_DIR" in
  /*) ;;
  *) HOOK_DEST_DIR="$REPO_ROOT/$HOOK_DEST_DIR" ;;
esac

if [[ ! -d "$HOOK_SRC_DIR" ]]; then
  echo "No hooks to install: $HOOK_SRC_DIR does not exist." >&2
  exit 1
fi

mkdir -p "$HOOK_DEST_DIR"
installed=0

for src in "$HOOK_SRC_DIR"/*; do
  [[ -f "$src" ]] || continue
  name="$(basename "$src")"
  dest="$HOOK_DEST_DIR/$name"

  # Don't silently overwrite a hook from somewhere else (husky, lefthook, a
  # hand-written one). Ours is identifiable by its header.
  if [[ -f "$dest" ]] && ! grep -q "Identity guard for the Marinara-Engine fork" "$dest" 2>/dev/null; then
    echo "⚠ $name already exists and was not installed by this script — skipping." >&2
    echo "  Inspect $dest and merge by hand if needed." >&2
    continue
  fi

  cp "$src" "$dest"
  chmod +x "$dest"
  echo "✅ installed $name"
  installed=$((installed + 1))
done

if [[ "$installed" -eq 0 ]]; then
  echo "Nothing installed."
  exit 0
fi

echo ""
echo "Identity guard active. Verify with:"
echo "  git config --local --get user.email   # expect trade-mottoes-1g@icloud.com"
