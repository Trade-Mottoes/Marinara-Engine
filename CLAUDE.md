# CLAUDE.md

This file is a thin maintainer note for contributors using Claude. Canonical workflow, validation, and release guidance lives in `CONTRIBUTING.md`.

## This is an independent fork

As of the 2026-07 cut, this repository no longer tracks `Pasta-Devs/Marinara-Engine`. It is
maintained on its own line and harvests upstream work selectively rather than rebasing onto it.
`claude/fork-cut-plan.md` is the operational reference — read it before doing anything that
touches upstream syncing, versioning, or the update path.

Practical consequences:

- **`pd` is a read-only reference remote.** Never merge or rebase `pd/*` into a working branch as
  routine maintenance. Lifting a specific upstream fix is a deliberate, reviewed cherry-pick.
- **In-app updates are disabled** (`UPDATES_DISABLED` in `packages/server/src/routes/updates.routes.ts`).
  Updating means `git pull` by the maintainer.
- **Version line restarts at 1.0.0** and is unrelated to upstream's 2.x/3.x. See "Version Truth".
- **`CONTRIBUTING.md` still describes upstream's contributor process** (issues, Kanban, draft PRs
  against `staging`). Most of it no longer applies here. Treat it as inherited documentation until
  it is rewritten; where it conflicts with this file, this file wins.

## Preferred Workflow

- Start with `pnpm install`.
- Run `pnpm check` as the baseline validation command.
- Run `pnpm version:check` when you touch release metadata, version-bearing files, or README release references.

## Repo-Specific Cautions

- Keep edits non-destructive. Do not revert unrelated work in the tree.
- Branch before committing; `test/general` is the trunk. Do not commit directly to `main`.
- Prefer focused patches that keep code, docs, and release metadata aligned in the same change.
- When preparing a PR, make the why explicit in the description so reviewers can see the user problem or rationale, not just the file changes.
- Check `README.md`, `android/README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `docs/CONFIGURATION.md`, `docs/TROUBLESHOOTING.md`, and `docs/FAQ.md` together when install, update, or release behavior changes.
- Documentation language packs are inert on this fork (`DOCS_I18N_BASE_URL` is unset by default), so `docs/` changes need no `docs-i18n` mirror.
- UI strings no longer have to go through `en.json`: `localization:ui-check` was removed from `pnpm check`. Existing `t()`/`localizeUi()` calls still work. If you do add a key for fork-owned UI, put it under the `fork.*` namespace — never reuse a key owned by `ui.noodle.*` or another subsystem, or the string breaks if that subsystem is ever pruned.

## AI-Generated Pull Request

- **Never auto-check validation or test-plan checkboxes in a PR.** Those boxes are a to-do list for the human contributor, not evidence that work is done. If you generate a test plan, leave every box unchecked.
- When preparing a PR description, list what needs manual verification clearly and explicitly. Write entries like "Manually verify X in browser" rather than "Works correctly."

## Version Truth

- Canonical version: root `package.json`
- **Fork line starts at `1.0.0` (2026-07 cut).** Unrelated to upstream's 2.x/3.x — do not "catch up"
  to their numbering, and do not read a lower number as being behind. `packages/client/public/manifest.json`
  is also version-bearing and is handled by `pnpm version:sync`.
- Release tag format: `vX.Y.Z`
- Release-notes source: `CHANGELOG.md`
- Derived version files that must stay in sync:
  - `packages/client/package.json`
  - `packages/server/package.json`
  - `packages/shared/package.json`
  - `packages/shared/src/constants/defaults.ts`
  - `win/installer/installer.nsi`
  - `win/installer/install.bat`
  - `android/app/build.gradle`

Android-specific rule:

- `versionName` matches the app version.
- `versionCode` increments for every shipped APK.

## Safe Multi-File Updates

- When changing version numbers, bump root `package.json` first, then run `pnpm version:sync -- --android-version-code <next-code>`.
- Run `pnpm version:check` before tagging or publishing.
- Keep `CONTRIBUTING.md` authoritative. Add Claude-specific notes here only when they are operationally useful and not already covered there.

## Logging

- **Never use `console.log/warn/error` in server code.** Always import the shared Pino logger:
  ```ts
  import { logger } from "../lib/logger.js"; // adjust relative path
  ```
- Use the correct level: `logger.error` for failures, `logger.warn` for non-fatal issues, `logger.info` for operational milestones, `logger.debug` for verbose traces (prompts, timing, state patches).
- Use Pino format specifiers for multi-arg calls: `logger.info("Resolved %d agents", count)` — not `logger.info("Resolved agents:", count)`.
- Log errors with the error object first: `logger.error(err, "Import failed")`.
- Client code (`packages/client/`) should keep using `console.*` — the browser has no Pino, and production builds strip `console.log` automatically.
- See `CONTRIBUTING.md § Logging` for full guidelines and `docs/CONFIGURATION.md § Logging Levels` for the user-facing reference.

## Frontend Changes

- **Read `packages/client/.instructions.md` before editing any client code.** It is the authoritative reference for architecture, patterns, conventions, and common-mistake avoidance.
- Validate with `pnpm check` (TypeScript + ESLint). The repository does not ship a conventional `.test.ts` suite; use the tracked regression and Playwright smoke lanes documented in `CONTRIBUTING.md`.
