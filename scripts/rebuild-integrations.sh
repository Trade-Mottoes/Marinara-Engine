#!/usr/bin/env bash
set -euo pipefail

# Rebuilt fresh on pd/staging (2026-07 sync — see claude/session-handover.md).
# Each supersedes an older fork branch of the same feature; the old branches
# still exist on origin for reference until archived.
BRANCHES=(
  fix/character-memories-recency               # was fix/character-memories-recency-cap
  fix/scene-conclude-summary-connection        # was fix/scene-summary-respects-agent-defaults
  feat/prompt-dump-diagnostics                 # was feat/prompt-debug-dumps
  feat/author-notes-entries                    # was feat/author-note-fragments
  feat/world-info-overrides                    # was feat/world-info-interactive (+ panel extras: order/rescan/quick-edit; + roleplay-surface controls)
  feat/scene-conclude-preview-dialog           # was feat/scene-conclude-preview (reshaped: intercepts EndSceneBar, /preview + /commit endpoints)

# Parked — not yet rebuilt on staging, deliberately out of the integration:
#   fix/google-provider-thinking-budget  — PARTIAL; clean apply only half-fixes (needs chatComplete dup + shouldSendParameter guard + 2.5-pro thinkingBudget:0 check)
#   fix/sidecar-honour-explicit-maxtokens — kept as an upstream design proposal, not a fork rebuild
#
# Superseded/obsolete — deleted from origin, archive/* tags hold the commits:
#   fix/google-provider-no-candidates-crash — upstream shipped a strict superset
#   fix/conversation-default-preset         — upstream fixed it server-side
#   fix/agents-enabled-toggle               — upstream retired the global toggle
#
# Merged upstream long ago (kept for history):
#   fix/lorebooks-ignored-without-preset — PR #225   |   fix/lorebook-scan-skips-empty-chats — PR #245
)

INTEGRATION=test/general
UPSTREAM_REMOTE=pd
# PINNED to a pre-i18n pd/staging commit on purpose. Upstream added client-wide
# i18n/localization after these branches were based (~a293f1bb); the six rebuilt
# branches predate it and are coherent on this base. Rebuilding on current
# pd/staging would drag in the i18n conflicts we deliberately deferred to a
# single planned re-sync pass. Bump this to ${UPSTREAM_REMOTE}/staging only
# once every branch has been re-synced onto the i18n base.
BASE="de19d54e4"

git fetch "$UPSTREAM_REMOTE"

# `git branch -D` can't delete the branch we're currently on. Switch to
# main first so the delete + recreate works cleanly.
git checkout main 2>/dev/null || true
git branch -D "$INTEGRATION" 2>/dev/null || true
git checkout -b "$INTEGRATION" "$BASE"

for branch in "${BRANCHES[@]}"; do
  echo "━━━ Merging $branch ━━━"
  if ! git merge --no-ff --no-edit "$branch"; then
    echo "CONFLICT on $branch — resolve, then: git commit && re-run from next branch"
    echo ""
    echo "If conflicts recur on rebuilds, consider rebasing the branch onto"
    echo "the conflicting base (pd/main, or another fix branch) and force-pushing."
    exit 1
  fi
done

pnpm install
pnpm build:shared
echo "✅ Integration rebuilt. Run: pnpm dev (or whatever your dev command is)"
