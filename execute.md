# execute.md — Launchdot build workflow

This file is the runbook for a Claude Code session that implements the whole of Launchdot (thirteen plans), plan by plan, without stopping to ask the owner anything. Start a session in this repository and say: **"Execute execute.md."** That request is the explicit opt-in to run this as a multi-agent workflow.

The owner has pre-authorized everything this runbook does: creating branches, pushing, opening pull requests, merging them after the gates pass, deleting merged branches. Do not ask for confirmation at any point. When something cannot be done, record it and continue (see §7).

## 1. Sources of truth

| File | Role |
|---|---|
| `docs/specs/2026-12-01-launchdot-design.md` | What the product is. Wins over everything else. |
| `docs/superpowers/plans/2026-12-01-interfaces.md` | Public names and signatures shared across plans. |
| `docs/superpowers/plans/2026-12-01-roadmap.md` | Plan list, dependencies, status. |
| `docs/superpowers/plans/2026-12-01-NN-*.md` | Step-by-step tasks with code, tests and commit messages. |

If a plan and the spec disagree, follow the spec and record the deviation in the PR body. If a plan's code does not compile as written, fix it minimally, keep the plan's intent, and record the fix in the PR body.

## 2. Ground rules

- No comments in code. Magic strings become typed enums. Typed models, never `[String: Any]`.
- Commit messages: Conventional Commits in English, exactly as each plan step gives them. **Never add `Co-Authored-By` or any AI attribution** to commits, PR titles, PR bodies or tags.
- Git identity is the one configured in this repository; do not change it.
- Never `--no-verify`, never force-push to `main`, never rewrite merged history.
- Every plan runs on its own branch and lands through a pull request.

## 3. Prerequisites (check once, install what is missing)

```bash
xcodebuild -version
swift --version
gh auth status
command -v xcodegen || brew install xcodegen
command -v rsvg-convert || brew install librsvg
command -v shellcheck || brew install shellcheck
```

Expected: Xcode 16+, Swift 5.10+, `gh` logged in with push access to `Samuelbrandani/launchdot`. If `gh` is not authenticated, stop the run and write the reason to the final report — it is the only hard blocker.

## 4. Execution order

Plans run **one at a time**, in this order. Plans that are independent in the roadmap still touch shared files (`Package.swift`, `AppModel`, `PanelView`, `project.yml`), so running them in parallel would create merge conflicts.

| Step | Plan | Depends on |
|---|---|---|
| 1 | 01 Core run engine | — |
| 2 | 02 Environment and configuration | 01 |
| 3 | 03 Flutter daemon and devices | 01, 02 |
| 4 | 04 App shell and the dot | 01, 02 |
| 5 | 09 Command provider | 01, 02 |
| 6 | 05 Sessions UI, logs, notifications | 01, 04 |
| 7 | 07 Processes | 01, 02, 04 |
| 8 | 06 Device actions | 03, 04, 05, 07 |
| 9 | 10 Shortcuts, menu bar, settings | 02, 04, 05, 07 |
| 10 | 08 Control surface (CLI + MCP) | 01–06 |
| 11 | 13 App wiring: command projects, daemon shutdown, quit behaviour | 04, 05, 06, 08, 09 |
| 12 | 11 Performance instrumentation | 01–08, 13 |
| 13 | 12 Distribution | 04, 10 |

Plan 13 adds its own row to the roadmap in its first task; until then the roadmap lists twelve plans.

If the roadmap's dependency table changed since this file was written, recompute a topological order from the roadmap and use that.

## 5. State and resuming

Progress lives in `.execution/state.json` (git-ignored; add `.execution/` to `.gitignore` in the first PR):

```json
{
  "currentPlan": "04",
  "plans": {
    "01": { "status": "merged", "pr": 1, "notes": [] },
    "04": { "status": "in_progress", "branch": "plan/04-app-shell-dot", "lastCompletedTask": 7, "attempts": {} }
  },
  "blocked": [],
  "ownerActions": []
}
```

Statuses: `pending`, `in_progress`, `pr_open`, `merged`, `blocked`. Update the file after every task.

On start, read the state file:

- If missing, create it with every plan `pending`.
- If a plan is `in_progress`, check out its branch, run the full test suite, and continue from `lastCompletedTask + 1`. Ticked checkboxes in the plan are not used for state.
- If a plan is `pr_open`, resume at the CI gate (§6.4).
- Also reconcile with GitHub: a plan whose PR is already merged is `merged`, whatever the file says.

## 6. Per-plan loop

### 6.1 Start

```bash
git checkout main
git pull --ff-only origin main
git checkout -b plan/NN-<plan-file-slug>
```

Read the plan header and its "assumptions about other plans". Verify each assumption against the code now on `main` (grep for the named types and signatures). If one is wrong, adapt the plan's code to what exists, keeping the contract in `interfaces.md`, and note it for the PR body.

### 6.2 Per-task loop

For each task in the plan, in order:

1. **Implement** — dispatch a fresh implementer subagent (model: opus) with: the task's full text, the paths of the spec and `interfaces.md`, the ground rules in §2, and the instruction to follow the TDD steps exactly (write the failing test, see it fail, implement, see it pass, commit with the given message). The implementer must run the exact commands in the task and report the real output.
2. **Spec review** — dispatch a reviewer subagent (model: sonnet) with the task text and `git diff` of the task's commit. Question: does the commit do exactly what the task and the spec section say, nothing missing and nothing extra? Output: `approved`, or a list of concrete fixes.
3. **Quality review** — dispatch a second reviewer subagent (model: sonnet) with the same diff. It checks correctness bugs, concurrency/Sendable issues, resource leaks, the ground rules (no comments, typed models, enums), and spec §11 performance rules where relevant. Output: `approved`, or concrete fixes.
4. **Fix** — if either reviewer asked for fixes, dispatch the implementer again with the findings. Commit the fixes as `fix(<scope>): <what>` on the same branch. Repeat the reviews for that task. Maximum 3 review rounds per task. If a finding is a disagreement rather than a defect, the orchestrator decides using the spec and records the decision.
5. **Verify** — the orchestrator itself runs:
   ```bash
   swift build
   swift test
   ```
   and, from Plan 04 on:
   ```bash
   xcodegen generate
   xcodebuild -scheme Launchdot -destination 'platform=macOS' build
   ```
   Everything must pass before moving to the next task. Do not trust a subagent's report of green tests; run them.
6. **Record** — update `.execution/state.json` (`lastCompletedTask`).

Manual checklist steps in a plan (visual checks, real devices, real Expo/RN/Vite CLIs) are **not** blocking. Do whatever can be automated (build, launch the app and check it stays running for 30 s with `pgrep`, take a screenshot with `screencapture -x` when a display is available), and copy the rest as unchecked items into the PR body under "Owner checks".

### 6.3 Plan review and pull request

When all tasks are done:

1. **Whole-plan review** — dispatch a reviewer subagent (model: opus) with the full diff `git diff main...HEAD`, the plan, the spec sections the plan covers, and `interfaces.md`. It checks: every task present, contract names and signatures exact, no regressions in earlier plans' behaviour, tests meaningful (not tautological). Fix findings as in §6.2 step 4 (max 3 rounds).
2. Mark the plan `done` in `docs/superpowers/plans/2026-12-01-roadmap.md` and commit `docs: mark plan NN as done`.
3. Push and open the PR:
   ```bash
   git push -u origin plan/NN-<slug>
   gh pr create --base main --title "Plan NN — <plan title>" --body-file .execution/pr-NN.md
   ```
   The PR body (written to `.execution/pr-NN.md`) contains: summary of what the plan delivers, task list, deviations from the plan/spec and why, owner checks (unchecked boxes), test counts. No AI attribution.

### 6.4 CI gate

```bash
gh pr checks <pr-number> --watch --fail-fast
```

- Green: continue to §6.5.
- Red: read the failing job log (`gh run view <run-id> --log-failed`), reproduce locally, fix on the branch with a `fix(ci): …` or `fix(<scope>): …` commit, push, watch again. Maximum 3 attempts. Typical causes: runner Xcode version, missing tool on the runner, timing-sensitive tests (make them deterministic; never just raise a timeout without a reason).

### 6.5 Merge

```bash
gh pr merge <pr-number> --squash --delete-branch
git checkout main
git pull --ff-only origin main
swift test
```

The squash commit title is the PR title. Set the plan to `merged` in the state file. Run `swift test` on `main` after the merge; if it fails, that is a new defect: fix it on a branch `fix/after-plan-NN` through the same PR + CI + merge loop before starting the next plan.

## 7. When something cannot be done

Never stop to ask. Classify and continue:

| Situation | Action |
|---|---|
| A gate still fails after 3 attempts | Mark the plan `blocked` with the failing command and the last error. Leave the branch and PR open (draft: `gh pr ready --undo`). Skip every plan that depends on it; continue with the next plan whose dependencies are all `merged`. |
| A step needs something only the owner has (Apple Developer ID certificate, notarization credentials, Sparkle private key secret, tap PAT, App Store Connect key) | Do everything around it (dry-run modes, unsigned builds, templates), add the missing item to `ownerActions` with exact instructions, and treat the plan as complete when its automatable parts pass. Plan 12 is expected to hit this. |
| A tool is unavailable on this machine (Ghostty, a real device, Expo CLI) | Use the plan's fakes/fixtures, add a line to the PR's owner checks. |
| The spec is ambiguous | Pick the option most consistent with spec §11 (performance) and §3.7 (identity), record the decision in the PR body. |
| Creating an external resource the plan requires (tap repository, gh-pages branch, Pages) | Do it with `gh`; it is pre-authorized. |

## 8. Finishing

When every plan is `merged` or `blocked`:

1. On `main`: `swift test`, `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`.
2. Write `docs/superpowers/execution-report.md`: per plan (PR link, status, deviations, owner checks), blocked plans with reasons, the `ownerActions` list with exact steps, and the final test count. Land it through a last PR (`docs: add execution report`) with the same gates.
3. End the session with a short summary pointing to that report.

## 9. Model and cost guidance

- Orchestrator: this session. It reads plans, runs every command, keeps state, never delegates verification.
- Implementer: opus. Reviewers: sonnet for per-task reviews, opus for the whole-plan review. Quick lookups (where is X defined): haiku.
- One implementer per task, fresh context each time; pass the task text, not the whole plan.
- Do not run plans in parallel (§4).
