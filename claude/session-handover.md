# Marinara-Engine — Session Handover

Last updated: **2026-12-20**. What things look like now, for the next Claude.

This file was rewritten after the 2026-07 fork cut. The pre-cut version (branch lists,
`rebuild-integrations.sh` workflow, upstream PR queue) is in `fork/tooling` git history if you
need it. Its durable lessons are kept below under "Learnings that still apply".

## Read first

1. **This file** — orientation and how to resume.
2. **`claude/fork-cut-plan.md`** — the cut itself: why, what each phase did, the harvest rule,
   branch/archive hygiene. Operational reference for anything touching upstream or versioning.
3. **`CLAUDE.md`** (repo root) — the "independent fork" section and Version Truth.
4. `claude/feature-ideas.md` — design backlog (End Scene Dialog v2, semantic depth picker).
5. `claude/test-fixtures/lorebook-test.md` — clean-room test plan.

`claude/marinara-pr-workflow.md` is **HISTORICAL** (upstream-PR SOP). Don't follow it.

Brain outer index: `~/me/brain/Projects/Marinara-Engine/README.md` (reflective, decision log).
This file is the operational one. Write both when wrapping up a substantive session.

## Where things stand

**The fork is independent.** On 2026-07-26 the Trade-Mottoes fork stopped tracking
`Pasta-Devs/Marinara-Engine`. Phases 0–3 of the cut plan are done; Phase 4 (pruning Noodle /
Extensions) is deferred and opportunistic.

- **Trunk:** `test/general`. It is the real line now and **is pushed** to `origin/test/general`
  (first pushed 2026-12-20 — until then the whole post-cut line existed only on this Mac).
  The old "don't push test/general" rule is dead; it predates the cut.
- **Version:** `1.0.0`, own line, unrelated to upstream's 2.x. The `v1.1.0`–`v1.6.1` tags in the
  repo are **upstream's old tags**, not ours.
- **Boundary tag:** `fork-point/2026-07` (on origin). All upstream comparisons start here.
- **Upstream:** `pd` remote, read-only reference. At v2.5.2 as of 2026-12; ~13,400 commits since
  the fork point. Triage has **not been run since July** — expect a large first report.
- **`origin/main`:** still at v1.6.0 (`c247b2eb`, 2026-05-17). Open decision from Phase 1:
  make `main` follow the new line, or retire it.
- **In-app updates disabled.** Updating = `git pull`.

### What's ours (all collapsed into the trunk)

| Feature | Notes |
|---|---|
| Author's Notes entries | Ordered, toggleable entries; feeds upstream's `resolveMacros`. **No remote branch** — only ever local, safe in the trunk. |
| World Info overrides | Per-chat pin/disable on a live scan, quick-edit modal, controls on roleplay surface too |
| Scene-conclude preview dialog | Preview/edit/accept before saving the summary |
| `MARINARA_DUMP_PROMPTS` | Dump assembled prompts to `~/marinara-debug/` |
| Scene-conclude summary connection fix | Resolves its connection like other summary tasks |
| Character memories recency | Cap by recency, not calendar date |
| Gemini default-thinking fix | `da9136932` + streaming guard `e4876ef59` |

### Loose ends

- **Remote branches to decide on** (see fork-cut-plan "Still on origin"): `fix/sidecar-honour-explicit-maxtokens`
  (land or retire), `refactor/logging` (probably already in trunk — verify, then archive),
  `refactor/summary-dialog` (retired, archive + delete), `chore/scene-conclude-logging`
  (unexamined), and five zero-unique-commit feature branches.
- **`pre-cut-backup/test-general-20260726`** tag is local-only.
- **`archive/test-general-2026-05`** — origin's old pre-cut `test/general` tip, archived 2026-12-20
  before the trunk was force-pushed over it.
- `serializeUpdateChannels()` still advertises stable/staging channels (cosmetic).
- `CONTRIBUTING.md` still describes upstream's process; full rewrite pending.
- **No data snapshots taken yet** — `~/marinara-snapshots/` absent as of 2026-12-20; the script works now.

## Running it

Runs from source. No app install, no LaunchAgent.

```bash
cd ~/me/dev/Marinara-Engine
pnpm install          # if deps changed
pnpm dev              # server :7860 + Vite client :5173
```

- `.claude/launch.json` has `marinara-dev` (this repo) and `upstream-testdrive`
  (`~/me/dev/Marinara-upstream`, a detached upstream checkout on :7861 for comparing behaviour).
- **Port 5173 is often taken by the `gallery` project's Vite** — stop it or expect the client to
  move.
- `pnpm start` runs `packages/server/dist` — the build there dates from 2026-07-17 (pre-cut).
  Run `pnpm build` first or just use `pnpm dev`.
- Prompt dumps: `MARINARA_DUMP_PROMPTS=1 LOG_LEVEL=debug pnpm dev:server`.
- **Data:** `packages/server/data/storage/` (JSON tables + `manifest.json`; not SQLite any more).
- **Snapshot before risky work:** `./scripts/snapshot-data.sh snap [label]` → `~/marinara-snapshots/`
  (`list`, `restore <name>`, `restore-latest`, `prune [keep-N]`). Stop the server before `restore` —
  it holds tables in memory and will overwrite them; the script checks port 7860 and asks.
  Fixed 2026-12-20: until then it backed up the long-gone `marinara-engine.db` and silently
  captured **no chat data**. Its include list now mirrors the app's own `BACKUP_DIRS`
  (`routes/backup.routes.ts`) — keep them in step. `snap` refuses if `storage/tables` is missing,
  copy errors are no longer swallowed, and `restore` refuses old-format snapshots. Verified
  against scratch copies, never the live data dir (it honours `DATA_DIR`, like the server).

## Resuming — first commands

```bash
git config --local --get user.email        # MUST be trade-mottoes-1g@icloud.com
git remote -v                              # origin = git@github-tm:Trade-Mottoes/..., pd = Pasta-Devs
git status -sb                             # expect test/general, in sync with origin
git worktree list                          # Marinara-tooling (fork/tooling), Marinara-upstream
ls .git/hooks/pre-commit                   # identity guard; if missing: ./scripts/install-hooks.sh
pnpm check                                 # baseline validation
```

Monthly upstream triage:

```bash
./scripts/upstream-triage.sh                       # actionable commits since fork-point
./scripts/upstream-triage.sh --decline <sha> "why" # record a reject in claude/upstream-declined.tsv
```

Always `git cherry-pick -x` when lifting — the triage script detects taken commits by the trailer.
Harvest rule: **take the service, write our own surface** (server lifts cheap; client is i18n-coupled).

## Working rules

- **Branch for work, merge into `test/general`.** Don't commit straight to the trunk for
  non-trivial changes; never to `main`.
- **Force-pushes need explicit per-push authorisation** from John. Archive the overwritten tip as
  an `archive/*` tag and push it first (`git push origin 'refs/tags/archive/*'`).
- **After editing `claude/*.md` or the fork scripts:** `./scripts/publish-tooling.sh` backs them up
  to `origin/fork/tooling` (sibling worktree `~/me/dev/Marinara-tooling`). They are untracked in the
  main worktree by design so they survive branch checkouts.
- **`scripts/rebuild-integrations.sh` is retired and refuses to run.** Never "test" a destructive
  script by running it — see the 2026-07-26 incident in fork-cut-plan.
- Identity guard enforces the **committer** strictly; author may differ during a cherry-pick.
  The live hook is a copy — re-run `./scripts/install-hooks.sh` after changing it.

## Learnings that still apply

### Additive-file architecture

New opinionated UI goes in **new files** (e.g. under `chat/ChatRoleplay/`), mounted with a one-line
lazy import. `feat/scene-conclude-preview` merged with zero conflicts through big upstream churn
because of this. Less critical now we don't rebase, but it still keeps harvests cheap.

### Selective harvest hits dependency chains

When a wanted upstream fix sits on unwanted work, note it (decline ledger) and move on — don't
unpick the chain. And check *behaviour*, not shape: upstream's `bd382c692` looked like it superseded
our Gemini fix but missed the default path entirely.

### Rebase ours/theirs is inverted vs merge

During `git rebase`, `--ours` = the branch being rebased onto, `--theirs` = the commit being
replayed. Sanity-check with `git show <ref>:<file>` after resolving.

### Conflict markers in commits

Grep for `<<<<<<<` before `git add` after a resolution. It has slipped through once.

### `pnpm db:push` doesn't exist

Schema/storage is applied at server startup. Verify with `pnpm check`.

### Latent Modal bug (shared component)

`components/ui/Modal.tsx` backdrop-click-to-close checks `e.target === overlayRef.current`, but an
absolutely-positioned backdrop sits on top, so the check never matches. Every consumer inherits it.
`LorebookEntryQuickEditModal` works around it locally. Ours to fix now if wanted.

### Prompt-level constraints beat maxTokens

A "max 200 words" instruction in a prompt caps output regardless of token ceiling. Length is driven
by the prompt; maxTokens is a safety net.

### LM Studio MLX Jinja gotcha

MLX Jinja in LM Studio doesn't faithfully run `messages[::-1]` or namespace mutation inside nested
ifs; Qwen3-style templates can raise "No user query found" when a chat opens with an assistant turn.
Fix on the LM Studio side (delete the raise). Brain: `Knowledge/LM Studio MLX Jinja runtime gotchas.md`.

## Open design threads

- **End Scene Dialog v2** — stats/guidance instead of transcript textarea, second-pass refinement,
  diff view. Plans in `claude/feature-ideas.md`.
- **Semantic depth picker** for Author's Notes and lorebook entries (intent bands over numeric depth).
- **Refactor candidates:** shared utility-task connection resolver; consolidate lorebook injection
  sites in `generate.routes.ts`.
- **Phase 4 pruning** — Noodle (79 own files, 117 referencing) and Extensions; prune opportunistically.
