#!/usr/bin/env bash
# RETIRED at the 2026-07 fork cut. Refuses to run. Do not re-enable.
#
# This rebuilt the six fork feature branches on top of a pinned pd/staging
# commit, weekly. That workflow no longer exists: the fork does not track
# upstream, and those branches were merged into the trunk (test/general) at the
# cut. There is no moving base left to rebuild onto.
#
# It is neutralised rather than deleted because the original still WORKED. It
# deletes and recreates test/general at a pinned upstream commit, then remerges
# the old branches. Run by accident against a post-cut trunk, it silently
# detaches every commit made since the cut. That is not hypothetical — it
# happened once during Phase 3, on 2026-07-26, and cost a recovery from reflog.
# An executable that can undo the cut is more dangerous than a missing one.
#
# Replacement:  ./scripts/upstream-triage.sh   (see claude/fork-cut-plan.md)
# Last working version: origin/fork/tooling.

set -euo pipefail

cat >&2 <<'EOF'

  ✖ rebuild-integrations.sh is RETIRED (2026-07 fork cut).

    The fork no longer rebases onto upstream, and its feature branches were
    merged into test/general at the cut rather than rebuilt each week.

    Running the original against the current trunk would reset test/general to
    a pre-cut upstream commit and detach everything since.

    To see what upstream has changed since the fork point:

        ./scripts/upstream-triage.sh

    To lift a specific fix:

        git cherry-pick -x <sha>

    Background: claude/fork-cut-plan.md

EOF
exit 1

# ─────────────────────────────────────────────────────────────────────────
# Provenance, kept verbatim from the last working version. This is the record
# of which fork branches existed, what each superseded, and why some were
# dropped — the only place several of those decisions are written down.
# ─────────────────────────────────────────────────────────────────────────
#
# Rebuilt fresh on pd/staging (2026-07 sync — see claude/session-handover.md).
# Each supersedes an older fork branch of the same feature; the old branches
# still exist on origin for reference until archived.
#
# BRANCHES=(
#   fix/character-memories-recency               # was fix/character-memories-recency-cap
#   fix/scene-conclude-summary-connection        # was fix/scene-summary-respects-agent-defaults
#   feat/prompt-dump-diagnostics                 # was feat/prompt-debug-dumps
#   feat/author-notes-entries                    # was feat/author-note-fragments
#   feat/world-info-overrides                    # was feat/world-info-interactive (+ panel extras: order/rescan/quick-edit; + roleplay-surface controls)
#   feat/scene-conclude-preview-dialog           # was feat/scene-conclude-preview (reshaped: intercepts EndSceneBar, /preview + /commit endpoints)
# )
#
# Parked — deliberately out of the integration:
#   fix/google-provider-thinking-budget  — PARTIAL; clean apply only half-fixes (needs chatComplete dup + shouldSendParameter guard + 2.5-pro thinkingBudget:0 check)
#     └─ RETIRED 2026-07-26. Landed in three parts, not one: upstream bd382c692
#        replaced the construction half with a shared resolveGeminiThinkingConfig()
#        (and supplied the shouldSendParameter guard + 2.5-pro check this branch
#        was waiting on); the streaming half landed as e4876ef59; the default-path
#        disable — the branch's actual point, and NOT covered by upstream — landed
#        as da9136932. Branch deleted from origin; archive/google-provider-thinking-budget
#        holds the commit (local tag only).
#   fix/sidecar-honour-explicit-maxtokens — kept as an upstream design proposal, not a fork rebuild
#     └─ post-cut there is no upstream to propose to: land it on the trunk or retire it.
#
# Superseded/obsolete — deleted from origin, archive/* tags hold the commits.
# All archive/* tags are now PUSHED to origin (2026-07-27); before that they were
# local-only, so a lost clone meant a lost archive.
#   fix/google-provider-no-candidates-crash — upstream shipped a strict superset
#   fix/conversation-default-preset         — upstream fixed it server-side
#   fix/agents-enabled-toggle               — upstream retired the global toggle
#
# Pre-rebuild branches, deleted from origin 2026-07-27. Each was replaced by the
# rebuilt equivalent listed in BRANCHES above, and every replacement is fully
# merged into test/general — verified before deletion, not assumed:
#   feat/author-note-fragments                -> feat/author-notes-entries
#   feat/prompt-debug-dumps                   -> feat/prompt-dump-diagnostics
#   feat/scene-conclude-preview               -> feat/scene-conclude-preview-dialog
#   feat/world-info-interactive               -> feat/world-info-overrides
#   fix/character-memories-recency-cap        -> fix/character-memories-recency
#   fix/scene-summary-respects-agent-defaults -> fix/scene-conclude-summary-connection
#
# Merged upstream long ago (kept for history):
#   fix/lorebooks-ignored-without-preset — PR #225   |   fix/lorebook-scan-skips-empty-chats — PR #245
