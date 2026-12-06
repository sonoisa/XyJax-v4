---
name: dependabot-triage
description: Fetch this repository's open Dependabot alerts (read-only), check whether each vulnerable package is actually used and how it is pulled in, rank them by priority, then fix the approved ones with pnpm and verify with build/test. Dismissing alerts is left to the user.
disable-model-invocation: true
argument-hint: "[state] [severity]  e.g. open critical,high"
allowed-tools: Read, Grep, Glob, Bash(.claude/skills/dependabot-triage/fetch-alerts.sh *), Bash(.claude/skills/dependabot-triage/fetch-alerts.sh), Bash(pnpm why *), Bash(pnpm audit *), Bash(pnpm audit), Bash(jq *)
---

# Dependabot alert triage and fix

Arguments: `$ARGUMENTS` (state, then severity; both optional, passed to the fetch script).

Ground rules:
- **Never call `gh api` yourself**, and never change an alert's state (no `-X PATCH`). Only `fetch-alerts.sh` talks to GitHub, and only with GET. The token is read-only anyway.
- Phases 1–2 are read-only. Do not edit any file before the user approves the fix list in phase 2.
- Do not loosen `minimumReleaseAge` in `pnpm-workspace.yaml`.

## Phase 1: Fetch

Run `.claude/skills/dependabot-triage/fetch-alerts.sh $ARGUMENTS`.

- 0 alerts: say so and stop. (Optionally suggest `open,fixed,dismissed` to confirm access works.)
- `gh` missing: the devcontainer needs a rebuild (github-cli feature).
- 401/403/404: ask the user to run `! gh auth status`, then check that `GH_TOKEN` is a fine-grained PAT that selects `sonoisa/XyJax-v4` and has **Dependabot alerts: Read-only**.

## Phase 2: Triage (read-only)

For each alert (results also in `tmp/dependabot/alerts.json`):

1. **How is it pulled in?** `pnpm why <package>` — direct dependency, or the chain through other packages. Note whether it is already in `overrides` of `pnpm-workspace.yaml`, and which version is installed now (it may already be patched; then the alert is likely stale until Dependabot rescans the lockfile).
2. **Is it shipped?** All dependencies of this project are devDependencies. What users receive is `build/xypic.js`, built by webpack from `src/` and `components/xypic/`. A package matters at runtime only if code from it is bundled there:
   - Grep `src/` and `components/` for imports of the package.
   - Packages only used by the build toolchain (webpack, terser, glob, …) or by `test/` are `dev_only`.
   - `@mathjax/src` is bundled in part; check the import paths used in `src/` and `components/xypic/` before calling it `dev_only`.
3. Classify `usage`: `imported` (bundled into build/xypic.js), `dev_only`, `not_found`, `unclear`. Every judgement needs `evidence` (file:line, or the `pnpm why` chain). If you cannot give a line, use `unclear`.
4. `priority`:
   - **1**: imported, and a patched version exists
   - **2**: imported without a patched version, or dev_only with severity high/critical
   - **3**: dev_only / not_found with a patched version
   - **4**: everything else
5. `next_step`: concrete action (e.g. "add `foo: ^1.2.3` to overrides", "bump webpack to ^5.x", "wait: 1.2.3 is younger than 7 days, eligible on YYYY-MM-DD", "no patch; candidate for dismiss as tolerable_risk").

Output shape follows `.claude/skills/dependabot-triage/triage-schema.json`. Present a table sorted by priority:

| P | # | package | severity | usage | via | patched | evidence | next step |

Call out separately: priority 1–2, and `not_found` with severity critical/high (look for other load paths: dynamic require, config files, CLI binaries). Remember `not_found` means "Grep found nothing", not "safe"; treat `relationship: transitive` with care.

**Stop here and ask the user which alerts to fix.**

## Phase 3: Fix (approved alerts only)

1. Check the patched version's publish date (`pnpm view <pkg> time --json`). If it is younger than 7 days, `minimumReleaseAge` will refuse it: report the date it becomes installable and skip it.
2. Apply the smallest change:
   - Direct dependency: bump its range in `package.json`.
   - Transitive: first see whether bumping the parent within its range fixes it (`pnpm update <parent>`); otherwise add an entry to `overrides` in `pnpm-workspace.yaml`, keeping the existing comment style and updating the date in the comment (e.g. `(pnpm audit, YYYY-MM-DD)`). Respect major-version compatibility with the parent where possible.
3. Verify:
   - `pnpm install`
   - `pnpm why <pkg>` shows only patched versions
   - `pnpm audit` (report remaining findings honestly)
   - `pnpm build` then `pnpm test`
   - `git diff --stat build/` — say whether `build/xypic.js` changed. A change means shipped code is affected; show the diff summary to the user.
4. Propose a commit message in the style of commit 9788851 (subject line; body listing the packages raised and how, what remains and why, whether build/xypic.js changed). Commit only if the user asks.

## Phase 4: Dismiss candidates (the user acts)

For alerts that will not be fixed (e.g. no patch, build-time only, not used), list candidates with a reason (`fix_started`, `inaccurate`, `no_bandwidth`, `not_used`, `tolerable_risk`) and a draft `dismissed_comment` (max 280 chars, including the evidence). Show, **but do not run**, the command for the user to run with a write-capable token:

```bash
gh api -X PATCH repos/sonoisa/XyJax-v4/dependabot/alerts/<number> \
  -f state=dismissed -f dismissed_reason=<reason> -f dismissed_comment='<comment>'
```

Alerts fixed in phase 3 close automatically once the lockfile change is pushed to the default branch.
