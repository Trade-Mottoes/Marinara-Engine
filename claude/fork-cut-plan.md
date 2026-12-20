# Fork Cut Plan — stop tracking upstream, go independent

**Decision taken:** 2026-07-26. Marinara-Engine (Trade-Mottoes fork) stops rebasing onto
`pd/staging` and becomes an independent line. Upstream is watched and selectively harvested,
not followed.

**Status (2026-12-20):** Phases 0–3 done (2026-07-26). Phase 4 (pruning) deferred, opportunistic.
Trunk `test/general` pushed to origin 2026-12-20.

> **Under re-evaluation since 2026-12-20.** The fork went unused for five months, the first real
> triage found 11,915 new upstream commits, and only 1 of 16 security fixes tested still applies
> cleanly. The assumption below that server-side harvesting "stays cheap" did not hold. John is
> trialling upstream v2.5.3 with his real data before deciding. See "Direction" in
> `claude/session-handover.md`.

This is the operational plan. The reasoning behind the decision is in the "Why" section at the
bottom — read that first if you're picking this up cold and wondering whether it's still the
right call.

---

## The one-paragraph version

Our fork is small (6 feature branches, 16 files, 8 logical commits). Upstream is not — 497
commits in the 10 days to 2026-07-26, and pivoting from roleplay-engine work to adjacent
products (a social-media simulator, an extensions platform, 12 UI locales). The cost of
following is now mostly the cost of features we don't use. We cut once, at a named commit,
then harvest upstream's **server-side** work indefinitely (which stays cheap) and re-implement
anything we want on the **client** (which is where upstream's divergence is concentrated).

---

## Cut point

**Cut at current `pd/staging`, not at the pinned pre-i18n base.**

`scripts/rebuild-integrations.sh` currently pins `BASE="de19d54e4"` (2026-07-17, "Fix NovelAI
resolved-size reporting (#3761)") to dodge upstream's i18n migration. That pin was correct as a
holding move. It is the wrong place to cut, because it forfeits ~441 commits including every
security fix and core bugfix listed below, and because future client fixes arrive in `t()` form
that wouldn't apply to a pre-i18n base anyway.

Measured cost of syncing first (trial merge of `test/general` onto `pd/staging`, 2026-07-26):

| File | Hunks | Conflicted lines |
|---|---|---|
| `packages/client/src/components/chat/ChatRoleplayPanels.tsx` | 7 | 271 |
| `packages/client/src/components/chat/ChatRoleplaySurface.tsx` | 3 | 133 |
| `packages/server/src/routes/generate.routes.ts` | 2 | 17 |
| `packages/shared/src/index.ts` | 2 | 10 |
| `packages/server/src/routes/lorebooks.routes.ts` | 1 | 5 |

**5 files, 436 conflicted lines — 404 of which are i18n codemod churn in two client files.**
Server and shared are trivial. This is as cheap as it will ever be; upstream's coupling is
growing weekly.

After Phase 0 completes, tag the merge commit `fork-point/2026-07` and treat it as the
permanent boundary.

### Deferred decision: keep or strip i18n

Absorbing the cut means inheriting `en.json` (now 7,420 keys) and 11 other locales.

**Correction to the original assumption: i18n is *not* inert.** `pnpm check` runs
`localization:check`, which is `check-locales.mjs` **plus**
`migrate-static-jsx-localization.mjs --check` — an audit that fails the build on any static
JSX string in `packages/client/src`. So every UI string we write must be migrated into
`en.json` or the baseline validation command goes red. That is a standing tax on all client
work, not a dormant one.

Two ways out, both Phase 1 candidates:

1. **Drop `localization:ui-check` from the `check` script** — keeps `en.json` working for the
   strings that already use it, stops the audit dictating how we write new UI. Cheapest.
2. **Full strip** — reverse-codemod `en.json` back into components, delete non-`en` locales.
   Bigger, still available later.

Do not couple either to the cut itself.

### Known contamination: borrowed locale keys

The codemod deduplicates by English string, so it binds a new string to *any* existing key with
matching text — including keys owned by subsystems we intend to prune. Phase 0 introduced five
such bindings in our own feature code:

| File | Line | Borrowed key |
|---|---|---|
| `ChatRoleplayPanels.tsx` | 171 | `ui.noodle.noodleprofilesurface.location` |
| `ChatRoleplayPanels.tsx` | 326 | `ui.agents.agenteditor.tokens` |
| `ChatRoleplayPanels.tsx` | 580 | `ui.noodle.stageprofileform.saving`, `ui.noodle.noodlehome.save` |
| `EndSceneDialog.tsx` | 216 | `ui.agents.agenteditor.localModelSidecar` |
| `EndSceneDialog.tsx` | 328 | `ui.agents.secretplotpanel.regenerate`, `ui.characters.characterclipcard.generate` |

Our lorebook and scene-conclude UI now depends on **Noodle's** locale keys. If Phase 4 ever
deletes Noodle and prunes its keys, those strings break. Re-point them to fork-owned keys in
Phase 1 — it is a small, contained fix and it is exactly the coupling this cut exists to remove.

---

## Phases

### Phase 0 — Final sync ✅ DONE (2026-07-26)

Merged `pd/staging` into `test/general`. The 5 predicted conflicts appeared exactly as measured.
Outcome notes:

- **`shared/src/index.ts`** — took both sides. Also dropped `types/vn.js`: upstream deleted that
  file in `daa9904f2`, our base predated the deletion.
- **`lorebooks.routes.ts`** — kept our `Querystring: { live?: string }`, took upstream's drop of
  the unused `reply` param.
- **`generate.routes.ts`** — dropped `resolveGameSetupArtStylePrompt` (upstream removed its only
  use). For Author's Notes, **composed both sides**: our `resolveAuthorNotesText(chatMeta)` now
  feeds upstream's new `resolveMacros(...)` call, so notes authored as entries gain the macro
  support upstream just added. Strictly better than either side alone.
- **`ChatRoleplaySurface.tsx` / `ChatRoleplayPanels.tsx`** — upstream had extracted the detailed
  active-context list out of the toolbar dropdown into a lazy `ActiveLorebookEntriesContent`.
  Resolved *with* that restructure rather than against it: our pin/disable/quick-edit wiring moved
  into `ActiveLorebookEntriesContent`, `ActiveLorebookEntriesPanel` collapsed to header +
  delegation, and the dropdown reverted to upstream's navigation-only button. Net effect — one
  implementation instead of two, and our controls now appear on the roleplay surface as well as
  the popover.
- Ran `migrate-static-jsx-localization.mjs --write` to clear the localization audit (87 strings,
  49 new keys). See "Known contamination" above for the fallout.

`pnpm check` exits 0. All fork features verified present.

**Runtime-verified in the app**, not just typechecked — against the `[Test] Summary Test — scene
with steward` fixture:

- Active Context panel renders the entry with the full control set (Pinned badge, pin / disable /
  quick-edit), *on the roleplay surface* — which is new; before the merge those controls only
  appeared in the popover.
- Disable toggle round-trips: click → `entryStateOverrides` in chat metadata → live scan returns
  `disabled: true` → row dims and strikes through.
- Re-enable drops the `enabled` key rather than persisting a tombstone, so the tombstone-dropping
  logic in `setOverride` survived the move into `ActiveLorebookEntriesContent`.
- `GET /api/lorebooks/scan/:chatId?live=1` works — our querystring survived.
- Zero browser-console and zero server errors.

Tags: `fork-point/2026-07` (the boundary — use this as the alignment reference for any future
upstream comparison) and `pre-cut-backup/test-general-20260726` (pre-merge safety).

**Observed during verification:** upstream's `WhatsNewModal` fires on launch and announces
*their* release notes. Confirms it as a Phase 1 neutralisation target.

<details>
<summary>Original Phase 0 instructions (kept for reference)</summary>

Merge `pd/staging` into `test/general` and resolve the 5 conflicts above.

- The two client conflicts are tedious, not hard: upstream replaced string literals with `t()`
  calls in code we also edited. Re-apply our logic on top of their string form; take upstream's
  `t()` calls, keep our structure.
- `shared/src/index.ts` is the recurring adjacent-export collision (we already have
  `chore(shared): relocate author-notes export to avoid recurring conflict` for this). Take both
  sides.
- After resolving: `pnpm install && pnpm build:shared && pnpm check`.
- Tag `fork-point/2026-07`.

**Watch for the known false-positive pattern** documented in `session-handover.md`: when
`generate.routes.ts` has been reshuffled upstream, a 10–50 line surgical change of ours can
produce a 300–550 line conflict region where the real disagreements are sparse. Read the whole
region before resolving; don't assume every line in the block is a genuine conflict.

</details>

### Phase 1 — Sever ✅ DONE (2026-07-26)

Branch `fork/phase1-sever`. Decisions taken (John): updates **off**, agent catalog **kept**,
version **reset to 1.0.0**, `localization:ui-check` **dropped**.

**Severed (live network calls to upstream infrastructure):**

| What | Where | Now |
|---|---|---|
| In-app updater | `routes/updates.routes.ts` | `UPDATES_DISABLED = true`. `/check` returns "up to date" without any GitHub call; `/apply` refuses with a `git pull` instruction. Routes kept so the Settings UI contract is stable. |
| OpenRouter attribution | `utils/openrouter-attribution.ts` | Referer/title now this fork — our API traffic no longer credits upstream on OpenRouter's leaderboards. |
| Docs language packs | `services/docs/docs-pack.service.ts` | `DEFAULT_BASE_URL = ""`; inert unless `DOCS_I18N_BASE_URL` is set, with an explicit readable error instead of a malformed URL. |
| Launcher release nag | `scripts/check-launcher-update.mjs` | Points at this fork's releases (URL + tag-parse regex). |
| Remote-access help links | `middleware/basic-auth.ts` | 6 doc links → this fork. |
| Windows app identity | `services/setup/taskbar-shortcut-migration.ts` | AUMID `TradeMottoes.MarinaraEngine` — no collision with an upstream install. |
| README release line | `scripts/versioning.mjs`, `README.md` | → this fork. |
| Android notice | `scripts/render-release-notes.mjs` | → this fork. |

**Deliberately left pointing upstream:**

- `services/capability-packages/package-manager.service.ts` + `db/seed-mari.ts` +
  `professor-mari/official-agent-knowledge.ts` — the official agent catalog
  (`Pasta-Devs/Marinara-Agents`). Kept by decision: read-only fetch of optional add-ons, and
  losing it costs a real feature. This is a standing soft dependency on an upstream repo.
- `scripts/sync-credits.mjs` — pulls contributors from upstream's repo. **Correct**: those are the
  people who wrote the engine this fork is built on. Repointing it would erase their attribution.
  Comment added to stop a future pass "fixing" it.

**Version:** root `1.0.0`, `pnpm version:sync -- --android-version-code 41`, `version:check` clean.
`WhatsNewModal` gained a `1.0.0` "Independent line." entry; upstream's historical entries are kept
as provenance and can no longer fire.

**i18n:** `localization:ui-check` removed from `pnpm check` (still runnable standalone).
`check-locales.mjs` retained. All eight borrowed keys re-pointed onto a fork-owned `fork.*`
namespace — the Noodle/agents contamination recorded above is now cleared.

**Docs:** `CLAUDE.md` gained a "This is an independent fork" section and lost the
`staging`-first / issue-Kanban / docs-i18n rules; `claude/marinara-pr-workflow.md` marked
HISTORICAL. `CONTRIBUTING.md` still describes upstream's process — flagged in `CLAUDE.md` as
inherited, not rewritten.

**Verified:** `pnpm check` exits 0. Regression lanes pass: `issues` (incl. capability-package
lifecycle + launcher update/env), `docs`, `request-security`. Runtime: `/api/updates/check`
returns `1.0.0` / `updateAvailable: false` with no outbound call, `/api/updates/apply` refuses,
the 1.0.0 announcement renders, and its release link resolves to this fork. No console or server
errors.

**Follow-ups left open:**

- `serializeUpdateChannels()` still advertises stable/staging channels pointing at `origin/main`
  and `origin/staging`. Harmless (apply is disabled) but cosmetically misleading in Settings.
- `CONTRIBUTING.md` full rewrite.
- `scripts/rebuild-integrations.sh` is now obsolete — Phase 3.

<details>
<summary>Original Phase 1 instructions (kept for reference)</summary>

Neutralise everything that points at, or phones home to, upstream. ~20 files reference upstream
identity. The ones that matter:

- `packages/server/src/routes/updates.routes.ts` — the update checker
- `scripts/check-launcher-update.mjs` + `scripts/regressions/launcher-update.regression.mjs`
- `packages/client/src/components/modals/WhatsNewModal.tsx`
- `packages/server/src/services/docs/docs-pack.service.ts` — fetches doc packs from upstream's
  `docs-i18n` branch (`DOCS_I18N_BASE_URL` is the override hook)
- `packages/server/src/services/professor-mari/official-agent-knowledge.ts`, `db/seed-mari.ts`
- `packages/server/src/utils/openrouter-attribution.ts` — **attributes our API traffic to
  upstream**; change or remove
- `packages/server/src/services/capability-packages/package-manager.service.ts` — agent catalog
  artifact URLs
- `scripts/sync-credits.mjs`, `scripts/render-release-notes.mjs`

Also in this phase:

- **Version identity.** Upstream is at `2.3.5` and reuses numbers (they shipped a `3.2.2` digit
  transposition on 2026-07-16, corrected next day by #3719 — our `ops-neutralize-v3.2.2-*` tags
  are that cleanup). Start our own line at `1.0.0` so collisions are impossible. Follow
  `CLAUDE.md § Version Truth` for the derived files, then `pnpm version:check`.
- **`CLAUDE.md`** — the "make changes against `staging` first" rule stops being meaningful.
  Rewrite for an independent repo.
- **`claude/marinara-pr-workflow.md`** — this is upstream-PR SOP. It becomes historical.
  Either archive it or rewrite as an internal-PR SOP.
- Decide whether `origin/main` follows the new line or is retired.

</details>

### Phase 2 — Bank the fixes ✅ DONE (2026-07-26)

Branch `fork/phase2-harvest`.

**All 15 listed fixes verified present** — not just as ancestors, but by diffing every file each
fix touched against `pd/staging`. Only `generate.routes.ts` differed, and only by our three
deliberate changes (author-notes entries, `AUTHOR_NOTES_DEFAULT_DEPTH`, `MARINARA_DUMP_PROMPTS`).
`8bac2fb8c`'s Individual-Conversation fix confirmed intact symbol-by-symbol. Nothing needed
cherry-picking from the original list.

**Two bugs found and fixed while verifying:**

1. **Our prompt dump was lying.** `MARINARA_DUMP_PROMPTS` read the legacy `chatMeta.authorNotes`
   string, so any note authored as *entries* — the normal case since our own feature — dumped as
   `null` while a note was actually being injected. Now resolves entries the same way the
   injector does.
2. **Upstream regression on our surface.** `bd382c692` extracted `resolveGeminiThinkingConfig()`,
   which returns a *truthy* config for the explicit-disable case
   (`{ thinkingBudget: 0, includeThoughts: false }`). The streaming guard in `google.provider.ts`
   still tested `!thinkingConfig`, so `reasoningEffort: "none"` silently fell back from
   `streamGenerateContent` to `generateContent` — asking for no thinking also cost you streaming,
   in the commit titled "honor explicit thinking disable requests". Guard now keys off
   `includeThoughts`.

**First live triage of post-cut upstream.** 16 new commits appeared on `pd/staging` the same day.
Taken (cherry-picked with `-x`):

| Commit | Why |
|---|---|
| `0ede56268` | lorebook approval markdown headings — our surface |
| `bd382c692` | explicit thinking-disable — our surface, supersedes a parked branch |
| `8b4c9018d` | gate external Agent imports — security |
| `16cfa611d` | follow-up review fixes to the above |

Declined, with reasons:

- `2ca3d7ce2` + `4864de372` (lorebook approval delimiter hardening) — **blocked by a dependency
  chain.** They build on card version rename/reset routes introduced by `b8435fb7a`, a broad
  client-polish commit we deliberately skipped. Forcing them would drag in the client churn the
  cut exists to avoid. Revisit only if the approval-delimiter parsing actually bites.
- `3e26f728f`, `f41a75b64`, `1b0f2c9ef`, `b8435fb7a`, `1df7377a2`, `35b432e40` — client polish
  (settings copy, ElevenLabs, kaomoji/mobile composer, Chat Settings UX). Per the harvest rule:
  take the service, write our own surface.

**This is the lesson to carry into Phase 3:** selective harvest hits dependency chains. When a
wanted fix sits on top of unwanted work, note it and move on — do not unpick the chain.

**`fix/google-provider-thinking-budget` — retired 2026-07-26, but only after landing it.**

It was first called "fully superseded" by upstream's `bd382c692`. That was wrong, and worth
recording because it is the failure mode selective harvesting invites: upstream's commit changed
the *shape* (one shared `resolveGeminiThinkingConfig()` helper) without covering the *behaviour*.
`bd382c692` disables Gemini thinking only when a preset explicitly selects `reasoningEffort:
"none"`. Trace the default path — nothing configured — and
`resolveProviderReasoningEffort(undefined)` returns `null`, `generation-parameters.ts:78` maps it
to `undefined`, and `resolveGeminiThinkingConfig` returns `undefined`. No config is sent, Gemini
thinks by default, and those tokens bill against `maxOutputTokens`: the reply truncates for no
visible reason. That was the branch's entire point and it was untouched.

Landed in three parts rather than one:

| Part | Where |
|---|---|
| Construction (shared helper, `shouldSendParameter` guard, 2.5-pro check) | upstream `bd382c692` — genuinely better than ours |
| Streaming guard keyed off `includeThoughts` | `e4876ef59` |
| Default-path disable — the actual fix | `da9136932` |

Scoped via upstream's own `supportsGeminiThinkingDisable()`: 2.5 Pro rejects `thinkingBudget: 0`
and Gemini 3 is reasoning-mandatory, so both keep the provider default. The parked branch also
capped Gemini 3 to its `"low"` floor; **deliberately not carried over** — that is a quality
decision the caller never asked for.

The three parts are load-bearing on each other: `da9136932` makes `thinkingConfig` truthy on
every default 2.5-flash request, which the pre-`e4876ef59` `!thinkingConfig` streaming guard would
have read as "thinking is on" and silently dropped streaming for all of them.

Branch deleted from `origin`; `archive/google-provider-thinking-budget` holds `910aeb41f`.
**That tag is local-only**, matching the three existing `archive/*` tags — none are pushed. Worth
knowing that the archive convention has no off-machine copy.

**Verified:** `pnpm check` exits 0; `regression:providers` and `regression:issues` exit 0.

### Phase 3 — Replace the tooling ✅ DONE (2026-07-26)

**`scripts/upstream-triage.sh`** replaces `rebuild-integrations.sh`. Fetches `pd`, reports
commits since `fork-point/2026-07`, split into *security-worded* and *touches our watchlist*.
Three filters keep it readable: already cherry-picked (detected via the `-x` trailer — so
**always** `git cherry-pick -x`), explicitly declined (ledger), and everything else (counted, not
listed). Run **monthly**.

**`claude/upstream-declined.tsv`** — the decline ledger, written by `--decline <sha> "reason"`.
Without it the same rejects resurface every run until the report becomes noise you stop reading.
Seeded with the seven Phase 2/3 decisions.

**`scripts/rebuild-integrations.sh` retired** — refuses to run, with its branch provenance kept
as comments (the only written record of which branches superseded which, and why several were
dropped). Neutralised rather than deleted for the reason below.

**Identity guard fixed.** `scripts/hooks/pre-commit` checked *author* strictly, but
`git cherry-pick` preserves the upstream author — correctly, since they wrote the patch. The
guard was silently inconsistent: a clean cherry-pick skips `pre-commit` entirely and passed,
while one that hit a conflict went through `git commit` and was blocked. Same operation, opposite
outcome. Now: **committer** enforced strictly (that is the identity that leaks on a public push),
**author** allowed to differ while a cherry-pick is in progress. Re-run `./scripts/install-hooks.sh`
after pulling — the live hook is a copy, not a symlink.

**`publish-tooling.sh`** now also backs up `upstream-triage.sh`, `fork-cut-plan.md`, and the
ledger.

**Also landed** (both surfaced *by* the new script, which is the point of it):

- `caaf4d115` — our lorebook approval parser was stuck on an abandoned middle revision. Upstream
  revised that function three times within half an hour; Phase 2 took the first and declined the
  other two as dependency-blocked. The one we kept has a bare `/^###\s+(.+)$/gm` fallback, so a
  markdown H3 inside lore text splits the entry — the exact failure the commit claimed to fix.
  The blocking dependency was in `characters.routes.ts`, not this file, so upstream's final
  version was taken directly and is now byte-identical.
- `9df8e843d` — `f41a75b64` (continuation control: continue a cut-off message with no forced blank
  line, defaulting to existing behaviour). Conflicted only in upstream's Playwright suite, which
  runs under `smoke:ui` rather than `pnpm check` and already diverges by 440 lines of upstream
  tests we did not take; resolved by keeping ours.

> **Incident, 2026-07-26 — read before touching a retired script.** While retiring
> `rebuild-integrations.sh`, the rewrite script errored and left the original in place. `bash -n`
> then reported "syntax ok" on the *original*, and a follow-up "behaviour check" executed it. It
> deleted `test/general`, recreated it at the pinned pre-i18n base, and remerged the old branches
> until it hit a conflict — detaching every commit from Phases 0–3. Recovered in full from reflog
> (`git reset --hard 9df8e843d`), nothing lost.
>
> Two lessons, both now baked in: **verify a rewrite actually applied before acting on it** (the
> script exited non-zero and that was ignored), and **never "test" a destructive script by running
> it** — verify by inspection. This is also precisely why the retired script refuses to run rather
> than being left working-but-unused.

**Verified:** `pnpm check` exits 0; `regression:prompt`, `regression:tts`, `regression:providers`,
`regression:issues` all exit 0. Triage now reports 12 of 16 resolved, nothing outstanding.

<details>
<summary>Original Phase 3 instructions (kept for reference)</summary>

`scripts/rebuild-integrations.sh` becomes obsolete at the cut — there is no moving base to
rebuild onto. The 6 branches collapse into the trunk.

Its replacement is an **upstream triage script**: fetch `pd`, list commits since
`fork-point/2026-07` touching a watchlist, print for review. Watchlist:

```
packages/server/src/services/generation/
packages/server/src/services/llm/
packages/server/src/services/lorebook/
packages/server/src/services/image/
packages/server/src/services/video/
packages/server/src/services/media/
packages/server/src/routes/generate*
packages/server/src/routes/scene*
packages/server/src/routes/lorebooks*
```

Plus a subject-line grep for `secur|harden|CVE|vulnerab|rebind|travers|sanitiz|injection`.

**Run monthly, not weekly.** The whole point of the cut is that upstream's cadence stops
setting ours.

Keep unchanged: `scripts/hooks/pre-commit` (identity guard), `scripts/snapshot-data.sh`,
`scripts/publish-tooling.sh`, `scripts/install-hooks.sh`.

</details>

### Phase 4 — Pruning (deferred, open-ended)

Deleting unused subsystems is the eventual payoff but is **not** a quick win:

| Subsystem | Own files | Non-subsystem files referencing it |
|---|---|---|
| Noodle | 79 | **117** |
| Extensions | 24 | (not measured) |

Noodle leaked into core client files we patch (`ChatArea.tsx`, `ChatRoleplayPanels.tsx`,
`CharacterEditor.tsx`) within 16 days of landing. Extraction is a real project.

**Do not couple this to the cut.** Prune opportunistically when already in a file. The security
benefit (below) accrues from *not shipping* these features, which needs no deletion at all.

---

## Harvest

### The rule

**Take the service, write our own surface.**

The boundary is clean and it falls in a useful place:

| | Client | Server | Shared |
|---|---|---|---|
| Files referencing i18n | **272** | 2 | 3 |

Server-side image/video/media services: **25 files, 1 Noodle reference between them.**

So server-side lifting stays cheap more or less indefinitely. Client-side lifting is what we're
actually giving up — and re-implementing our own panel for a lifted service is a couple of
hours versus a running battle against the codemod.

### Media — the worked example

Cheap to lift (self-contained, no i18n, no Noodle):

- `packages/server/src/services/media/atlas-cloud.ts` — Atlas Cloud image+video provider, one file
- `packages/server/src/services/image/illustrator-image-variants.ts` — images-per-generation
- `packages/server/src/services/image/venice-image.ts` — `safe_mode` blur disable
- `packages/server/src/services/video/*` — 4 files, storyboard/video prompt handling
- Krea-via-OpenRouter routing — provider-layer change

Do **not** port: the Settings / Chat-Settings panels that expose these. Write our own.

### Security — take these

| Commit | What | Priority |
|---|---|---|
| `5844af0e8` | Reject untrusted HTTP Host names before CORS / loopback-auth. DNS rebinding could otherwise expose chats, galleries, backups. `TRUSTED_HOSTS` is the allowlist hook. | **High** — applies regardless of features |
| `64ad4eabf` | Harden agent lorebook trigger overrides (`services/generation/agent-lorebook-triggers.ts`) | **High** — directly on our lorebook surface |
| `a4cdc786d` | Harden custom agent file imports | Medium — take if we import agents |
| `6cbfe56c9` | Path-contain cropped avatar upload targets | Medium |
| `04beefa8c` | Harden host-folder open + Giphy failure paths (`lib/open-folder-in-file-manager.ts`, `routes/fonts.routes.ts`) | Medium |

### Security — what stops being our problem

Upstream's largest security investment is the Personal Extensions sandbox (Worker in
opaque-origin iframe; Seatbelt/Bubblewrap server jail; SHA-256 approval fingerprints) —
`61036915d`, `2a153ed4e`, `cde2f56f9`. It exists to make arbitrary third-party code execution
safe. **If we never enable extensions, that entire risk class and its ongoing patch stream is
not ours.** Same for the Noodle hardening run (4 commits on 23–24 Jul).

Over half of upstream's security output is maintenance of attack surface we don't ship. This is
a stronger argument for cutting than the feature analysis was.

### Core bugfixes on our surface

Touching `services/{generation,llm,lorebook,sidecar}` or `routes/{generate,scene,lorebooks,chats}`
since the pinned base. Confirm each landed in the Phase 0 merge:

- `fc8b6c81a` — pass prompt leaf content to the model verbatim (stop escaping angle brackets)
- `b7ec6d07d` — batch same-connection agents reliably
- `204834cdc` — preserve Persona names in prefixed history
- `ca6d0c15b` — enforce character and chat data boundaries
- `44022ddc5` — scoped lore, Professor Mari commands, dialogue defaults
- `009f82eef` / `8bac2fb8c` / `f548ff963` — Conversation group generation and candidate selection
- `2f1acc22c` — agent cadence
- `e2aaec9bf` — character and persona prompt field order

---

## What we own

6 branches, collapsing into the trunk at the cut:

| Branch | Feature |
|---|---|
| `feat/author-notes-entries` | Ordered, independently toggleable Author's Note entries |
| `feat/world-info-overrides` | Per-chat pin/disable on a live scan, + panel order/rescan/quick-edit, + roleplay-surface controls |
| `feat/scene-conclude-preview-dialog` | Preview/accept the scene summary before it's saved |
| `feat/prompt-dump-diagnostics` | `MARINARA_DUMP_PROMPTS` — dump assembled prompts to disk |
| `fix/scene-conclude-summary-connection` | scene/conclude resolves its summary connection like other summary tasks |
| `fix/character-memories-recency` | Keep character memories past midnight (cap by recency, not date) |

Parked, not in the integration:

- `fix/google-provider-thinking-budget` — **PARTIAL.** Clean apply only half-fixes it; needs the
  `chatComplete` duplicate + `shouldSendParameter` guard + 2.5-pro `thinkingBudget: 0` check.
- `fix/sidecar-honour-explicit-maxtokens` — was held as an upstream design proposal. With the
  cut, there's no upstream to propose to. Either land it on the trunk or retire it.

**Our surface is 16 files** — that asymmetry (16 ours vs 925 changed upstream in 10 days) is the
whole argument for the cut.

---

## Why (the evidence, 2026-07-26)

Kept so a future session can re-check whether the call still holds.

**Upstream velocity is accelerating.** ~100 commits/week through Apr–May; 424, 347, 413 in the
last three weeks. 497 commits / 925 files / +104,307−35,717 in the 10 days after our last sync.

**Upstream pivoted in July.** Share of non-merge commits touching subsystems that didn't exist
in the engine we forked:

| Month | Commits | New-surface | Share |
|---|---|---|---|
| 2026-03 | 215 | 0 | 0% |
| 2026-04 | 285 | 0 | 0% |
| 2026-05 | 603 | 5 | 0% |
| 2026-06 | 481 | 8 | 1% |
| **2026-07** | **961** | **322** | **33%** |

Verified as a genuine pivot, not a path-renaming artefact: Extensions first landed 2026-07-02,
Noodle 2026-07-10, i18n foundation 2026-07-23 (`en.json` 0 → 7,377 lines, 12 locales; the Korean
catalog alone is 6,879 keys).

**Most upstream fixing is now for surfaces we don't use.** Of 86 `fix:` commits in the window:
core engine 38, Noodle 22, media 22, game 13, i18n 8, extensions 3, other 15. **~56% is
maintenance of features we don't ship**, and we were paying full rebase cost for it.

**Noodle is a fake social-media simulator** — accounts, posts, reposts, subscribers, PPV
pricing, an age-verification gate. It is the single largest theme in the window (60 of 344
commit subjects), larger than i18n.

**The engine we forked for is now a subsystem of something much larger,** and its share of
upstream's attention is falling.

---

## Branch and archive hygiene (2026-07-27)

**All `archive/*` tags are now pushed to `origin`.** Previously they were local-only — a
convention with no off-machine copy, which meant deleting a branch left its commits in exactly
one place. Given the June 2026 migration lost the git hooks for precisely that reason, the tags
now go up with the deletions. Push new ones with:

```
git push origin 'refs/tags/archive/*'
```

**Six pre-rebuild branches deleted from `origin`**, each archived first. The safety condition was
checked rather than assumed: every replacement had to show zero commits outside `test/general`
before its predecessor was touched.

| Deleted | Archived as | Replaced by |
|---|---|---|
| `feat/author-note-fragments` | `archive/author-note-fragments` | `feat/author-notes-entries` |
| `feat/prompt-debug-dumps` | `archive/prompt-debug-dumps` | `feat/prompt-dump-diagnostics` |
| `feat/scene-conclude-preview` | `archive/scene-conclude-preview` | `feat/scene-conclude-preview-dialog` |
| `feat/world-info-interactive` | `archive/world-info-interactive` | `feat/world-info-overrides` |
| `fix/character-memories-recency-cap` | `archive/character-memories-recency-cap` | `fix/character-memories-recency` |
| `fix/scene-summary-respects-agent-defaults` | `archive/scene-summary-respects-agent-defaults` | `fix/scene-conclude-summary-connection` |

**`feat/author-notes-entries` is not on `origin` at all** — it only ever existed locally, so the
Author's Notes entries feature has no remote branch backing it. It is safely in the trunk, but
worth knowing the fork's own feature branches are not uniformly backed up.

> **Correction, 2026-12-20:** the original text here said "the trunk is pushed". It was not.
> `origin/test/general` was still the pre-cut 2026-05-21 tip, and no remote branch contained
> `fork-point/2026-07` — the entire post-cut line (2,247 commits) existed only on this Mac for
> five months. Fixed: the old remote tip was archived as `archive/test-general-2026-05` (pushed),
> then the trunk was force-pushed (`--force-with-lease`) to `origin/test/general` at `6390ff51b`.
> `fork-point/2026-07` is now on origin too. **Verify a push with `git ls-remote` rather than
> recording it from memory.**

### Still on origin — decide later, not deleted

| Branch | Unique commits | Assessment |
|---|---|---|
| `fix/sidecar-honour-explicit-maxtokens` | 1 | Deliberately parked. Post-cut there is no upstream to propose it to: land it or retire it. |
| `refactor/logging` | 7 | **Content appears to be in the trunk already** — `server/src/lib/logger.ts` exists, `LOG_LEVEL` is documented, and `CLAUDE.md` codifies the Pino convention. Likely landed via other commits, so probably archivable — but verify before deleting, since 7 commits is more than the others. |
| `refactor/summary-dialog` | 4 | Marked RETIRED 2026-05-17 in the handover (upstream PR #938 reshaped the same surface). Ready to archive + delete whenever. |
| `chore/scene-conclude-logging` | 1 | Single logging commit, unexamined. |
| The five remaining rebuilt feature branches | 0 each | All fully merged into `test/general`, so redundant as refs. Zero-risk to delete; kept for now as the only per-feature branch pointers. |

## Reversibility

The cut is not a one-way door in the strict sense — `pd` stays as a remote, and
`fork-point/2026-07` gives a permanent alignment reference for any future re-sync. But the cost
of re-syncing rises every week, so treat it as one-way in practice.
