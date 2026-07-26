#!/usr/bin/env bash
# Upstream triage — the post-fork-cut replacement for rebuild-integrations.sh.
#
# We no longer rebase onto upstream (see claude/fork-cut-plan.md). Instead we
# watch it and lift specific fixes deliberately. This script answers one
# question: "since the fork point, what has upstream changed that I might
# actually care about?"
#
# Usage:
#   ./scripts/upstream-triage.sh                     # show actionable commits
#   ./scripts/upstream-triage.sh --all               # include already-declined
#   ./scripts/upstream-triage.sh --decline <sha> "reason"
#
# Run this MONTHLY, not weekly. The whole point of the cut is that upstream's
# cadence stops setting ours.
#
# Three things are filtered out automatically:
#   1. Commits already cherry-picked (detected via the `-x` trailer, so ALWAYS
#      cherry-pick with `git cherry-pick -x`).
#   2. Commits explicitly declined, recorded in the ledger below. Without this
#      the same rejects resurface every single run and the report becomes noise
#      you stop reading.
#   3. Commits touching nothing on the watchlist and carrying no security
#      wording — counted, not listed.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

UPSTREAM_REMOTE="pd"
UPSTREAM_REF="pd/staging"
FORK_POINT="fork-point/2026-07"
LEDGER="claude/upstream-declined.tsv"

# Paths whose changes are worth a look. Deliberately server-heavy: the fork's
# harvest rule is "take the service, write our own surface", because upstream's
# client is where i18n and Noodle churn live.
WATCHLIST=(
  "packages/server/src/services/generation/"
  "packages/server/src/services/llm/"
  "packages/server/src/services/lorebook/"
  "packages/server/src/services/image/"
  "packages/server/src/services/video/"
  "packages/server/src/services/media/"
  "packages/server/src/services/sidecar/"
  "packages/server/src/routes/generate"
  "packages/server/src/routes/scene"
  "packages/server/src/routes/lorebooks"
  "packages/server/src/routes/chats"
  "packages/shared/src/"
)

SECURITY_RE='secur|harden|CVE|vulnerab|rebind|travers|sanitiz|injection|escalat|spoof|leak'

# ── --decline: record a decision and exit ─────────────────────────────────
if [[ "${1:-}" == "--decline" ]]; then
  sha="${2:-}"; reason="${3:-}"
  if [[ -z "$sha" || -z "$reason" ]]; then
    echo "usage: $0 --decline <sha> \"reason\"" >&2; exit 1
  fi
  full="$(git rev-parse "$sha" 2>/dev/null)" || { echo "unknown commit: $sha" >&2; exit 1; }
  mkdir -p "$(dirname "$LEDGER")"
  [[ -f "$LEDGER" ]] || printf '# sha\tdate\treason\n' > "$LEDGER"
  if grep -q "^$full" "$LEDGER" 2>/dev/null; then
    echo "already declined: ${full:0:9}"; exit 0
  fi
  printf '%s\t%s\t%s\n' "$full" "$(date -u +%Y-%m-%d)" "$reason" >> "$LEDGER"
  echo "declined ${full:0:9} — $reason"
  echo "(remember to publish the ledger: ./scripts/publish-tooling.sh)"
  exit 0
fi

SHOW_ALL=false
[[ "${1:-}" == "--all" ]] && SHOW_ALL=true

# ── Sanity ────────────────────────────────────────────────────────────────
if ! git rev-parse -q --verify "refs/tags/$FORK_POINT" >/dev/null; then
  echo "Fork point tag '$FORK_POINT' not found." >&2
  echo "It marks the last upstream sync and is the baseline for this report." >&2
  exit 1
fi

echo "Fetching $UPSTREAM_REMOTE ..."
git fetch "$UPSTREAM_REMOTE" --prune --quiet

total="$(git rev-list --count --no-merges "$FORK_POINT..$UPSTREAM_REF")"
if [[ "$total" -eq 0 ]]; then
  echo "Upstream has no new commits since $FORK_POINT. Nothing to triage."
  exit 0
fi

# Commits we already lifted. `git cherry-pick -x` writes the source sha into
# the message, which is the only durable link back to upstream after the patch
# has been reworded or conflict-resolved.
taken="$(git log "$FORK_POINT..HEAD" --format='%B' 2>/dev/null \
         | grep -oiE 'cherry picked from commit [0-9a-f]{7,40}' \
         | awk '{print $NF}' | cut -c1-9 | sort -u || true)"

declined=""
if [[ -f "$LEDGER" ]] && ! $SHOW_ALL; then
  declined="$(grep -v '^#' "$LEDGER" 2>/dev/null | cut -f1 | cut -c1-9 | sort -u || true)"
fi

is_known() {  # already taken or already declined?
  local short="${1:0:9}"
  [[ -n "$taken"    ]] && grep -qx "$short" <<<"$taken"    && return 0
  [[ -n "$declined" ]] && grep -qx "$short" <<<"$declined" && return 0
  return 1
}

sec_out=""; surf_out=""
n_sec=0; n_surf=0; n_other=0; n_known=0

for sha in $(git rev-list --reverse --no-merges "$FORK_POINT..$UPSTREAM_REF"); do
  short="${sha:0:9}"
  if is_known "$sha"; then n_known=$((n_known+1)); continue; fi

  subject="$(git show -s --format='%s' "$sha")"
  files="$(git show --format='' --name-only "$sha" | grep -vE '^$|locales/|CHANGELOG\.md' || true)"

  hits=""
  for p in "${WATCHLIST[@]}"; do
    while IFS= read -r f; do
      [[ -n "$f" ]] && hits+="        $f"$'\n'
    done < <(grep -F "$p" <<<"$files" | head -3 || true)
  done
  hits="$(sort -u <<<"$hits" | grep -v '^$' || true)"

  if grep -qiE "$SECURITY_RE" <<<"$subject"; then
    sec_out+="  $short  $(cut -c1-64 <<<"$subject")"$'\n'
    [[ -n "$hits" ]] && sec_out+="$hits"$'\n'
    n_sec=$((n_sec+1))
  elif [[ -n "$hits" ]]; then
    surf_out+="  $short  $(cut -c1-64 <<<"$subject")"$'\n'"$hits"$'\n'
    n_surf=$((n_surf+1))
  else
    n_other=$((n_other+1))
  fi
done

# ── Report ────────────────────────────────────────────────────────────────
echo
echo "Upstream triage — $FORK_POINT..$UPSTREAM_REF"
echo "  $total new commits; $n_known already taken or declined"
echo

if [[ $n_sec -gt 0 ]]; then
  echo "SECURITY-WORDED ($n_sec) — read every one of these"
  echo "$sec_out"
fi
if [[ $n_surf -gt 0 ]]; then
  echo "ON OUR SURFACE ($n_surf)"
  echo "$surf_out"
fi
if [[ $n_sec -eq 0 && $n_surf -eq 0 ]]; then
  echo "Nothing security-worded or on our surface."
  echo
fi
echo "$n_other other commit(s) not shown (no watchlist path, no security wording)."
echo
cat <<'EOF'
Next steps
  inspect   git show <sha>
  lift      git cherry-pick -x <sha>        # -x is required, it is how this
                                            # script knows not to re-list it
  reject    ./scripts/upstream-triage.sh --decline <sha> "reason"

If a wanted fix refuses to apply, check whether it sits on top of upstream work
we deliberately skipped before trying to force it. Declining a blocked fix and
noting why beats unpicking a dependency chain — that is how a selective fork
stays selective.
EOF
