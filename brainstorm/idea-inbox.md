# Idea Inbox

Ideas captured from code reviews for future brainstorming.

### github-issue-brainstorm-flow

- **Source**: conversation
- **Date**: 2026-07-08
- **Reference**: v6.0.0 planning
- **Summary**: Add a full GitHub-based flow where a GitHub issue triggers brainstorm document creation through interactive dialogues, connecting issue tracking to the SDD pipeline entry point.

> Instead of starting brainstorming locally, allow the workflow to begin from a GitHub issue. The issue would serve as the seed, and an interactive dialogue (possibly via issue comments or a dedicated command) would refine the idea into a structured brainstorm document. This bridges the gap between project management (issues) and the spec-driven development pipeline (brainstorm -> specify -> plan -> implement).

### deep-review-trigger-hardening

- **Source**: PR #42-#44 review cycle (Codex plugin restructuring)
- **Date**: 2026-07-26
- **Reference**: 047-codex-plugin-support
- **Summary**: Deep review did not trigger because the initial code review scored 94.3% (below the 95% threshold). After fixing the 4 findings, the review was not re-run, so deep review agents and CodeRabbit never fired.

> The deep review trigger depends on the initial code review score meeting a threshold (95%). When findings are fixed but the review is not re-run, the deep review pipeline never activates. This creates a gap: PRs that improve during review never get the deep review pass. Options: (1) automatically re-trigger review after findings are resolved, (2) lower the threshold, (3) allow manual deep review invocation regardless of score, (4) track "findings resolved" as a separate trigger condition. The fix-then-forget pattern is likely common and should be handled gracefully.

_Review-related ideas (goal-alignment-skip-behavior, spec-completeness, platform-abstraction) moved to [cc-review/brainstorm/idea-inbox.md](https://github.com/rhuss/cc-review/blob/main/brainstorm/idea-inbox.md) on 2026-08-03._

### preserve-path-containment-guard

- **Source**: deep-review
- **Date**: 2026-10-11
- **Reference**: 054-walkthrough-runbook
- **Summary**: `spex-finish-preserve-specs.sh` builds copy and mkdir targets from a caller-supplied feature dir without a containment guard. The `locate` command of the runbook script has its guard since spec 063.

> PR #75 covers this half. Remove the entry when it is merged.

### preserve-detach-error-handling

- **Source**: deep-review
- **Date**: 2026-10-11
- **Reference**: 054-walkthrough-runbook
- **Summary**: `spex-finish-preserve-specs.sh` collapses any failure of the detach `is-enabled` probe (bad path, `cd` failure) into `enabled=false`, indistinguishable from detach genuinely being off, and `rsync` has no fallback.

> Because the script prevents data loss before `finish` removes a worktree, misclassifying an environment/path error as "detach off" silently skips the copy. Consider validating `$WORKTREE` up front (exit non-zero on a bad path), distinguishing a clean "disabled" signal from an error, and optionally falling back to `cp -a` when `rsync` is absent.

### parallel-ship-stage0-state-collision

- **Source**: debugging (parallel ship pipelines in agentmeter)
- **Date**: 2026-10-14
- **Reference**: spex-ship-state.py, speckit.spex.ship.md (Stage 0), spex-worktrees manage
- **Summary**: Two ship pipelines started from the same main checkout at overlapping times both write `.specify/.spex-state` in main during Stage 0 (before their worktrees exist), so the second `create` overwrites the first pipeline's state.

> The worktree `create` action then copies whatever state is in main into its new worktree and deletes the main copy, so pipeline A can end up carrying pipeline B's state while B finds no state file at all (`advance` then reports `PIPELINE_COMPLETE`). Both sessions also share the main working tree while `specify` runs `git checkout -b`, so branch switches can collide as well. The statusline hijack fix (resolve state only from the session's own checkout) hides the display symptom but not this. Options: key the Stage 0 state file per session or per brainstorm (e.g. `.specify/.spex-state.<id>`) and rename it on worktree creation; refuse `create` when a running state already exists in main; or create the worktree before `specify` so Stage 0 never touches main.

### upstream-hook-priority-order

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 056-worktree-with-branch
- **Summary**: The hook-order window for worktree-first specify only closes for good when spec-kit dispatches hooks by priority.

> Follow up on specs/056-worktree-with-branch/upstream-proposal.md once upstream answers, then drop late mode if possible.

### codex-claude-shared-worktrees

- **Source**: conversation
- **Date**: 2026-10-18
- **Reference**: [#30](https://github.com/rhuss/cc-spex/issues/30), 056-worktree-with-branch, 057-codex-bundled-init
- **Summary**: Using Claude Code and Codex on the same project and switching between them does not work cleanly yet: spex worktrees miss the Codex project setup, and a project declares a single harness.

> `copy_config` in `spex/scripts/spex-worktree.sh` copies only `.specify/` and `.claude/` (plus in-repo symlink targets) into a new worktree. Codex keeps its project setup in `.agents/skills/` and `.codex/` (both gitignored), so a Codex session in `.claude/worktrees/<branch>` has no `$speckit-*` skills or Codex hooks unless `.claude/skills` happens to link to `.agents/skills`. `.specify/spex.json` records one `harness`, and `$cc-spex-init` now always sets it to `codex`, so switching harness means re-running setup; it is unverified whether `specify init --integration <other>` keeps the other harness's generated files or replaces them. Also unverified: whether Codex's `workspace-write` sandbox allows `git worktree add`, which writes to the main repo's `.git/worktrees/`. Directions: copy `.agents/` and `.codex/` in `copy_config`, a harness-neutral default location (`.worktrees/`, as proposed in #30), and a supported way to keep both integrations installed side by side.

### single-selection-orchestrator

- **Source**: deep-review
- **Date**: 2026-10-18
- **Reference**: 057-codex-bundled-init
- **Summary**: The snapshot, migrate, resolve, apply, persist sequence is written three times (setup.yml, spex-init.sh, init skill).

> One wrapper script would keep both init paths from drifting, as already happened with the git rule.

### aggregate-test-target-in-ci

- **Source**: deep-review
- **Date**: 2026-10-26
- **Reference**: 058-codex-ship-progress
- **Summary**: Run the suites in GitHub CI. `make test` runs them locally and before a release (spec 063), but CI runs only `make test-generated-trees` and `make test-config-booleans`.

> CI runs on Linux. The other suites have not been run there yet, so expect some fixes.

### permission-presets-in-script

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 061-permission-rule-modernize
- **Summary**: The Standard and YOLO rule lists live in both the init skill and setup.yml and already differ; `spex-permissions.sh apply --level standard|yolo` could define them once.

> Interactive init and workflow setup produce different YOLO allow lists for the same choice, and every future rule change has to be made in two files.

### settings-write-concurrency

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 061-permission-rule-modernize
- **Summary**: spex-permissions.sh rewrites settings files without a lock or change check while Claude Code may write settings.local.json concurrently.

> The window is milliseconds today, but it matters if migrations ever run from hooks or parallel pipelines.

### settings-check-then-act

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 061-permission-rule-modernize
- **Summary**: The user-settings guard resolves the path before reading and re-checks before writing, but a concurrent writer in .claude/ could still swap files between the steps.

> Exploiting it needs write access to the project at the same moment, which already allows worse; a descriptor-based write would close it fully.

### finish-worktree-awareness

- **Source**: conversation (aprofile, finishing 002-profile-isolation-levels)
- **Date**: 2026-11-05
- **Reference**: speckit.spex.finish.md, speckit.spex.gates.verify.md, spex-finish-context.sh
- **Summary**: Run from the main checkout on the default branch, `/speckit-spex-finish` never looks at worktrees, so it verified an old spec that was already on main while the feature the user meant (implemented, uncommitted) sat in `.claude/worktrees/<branch>`.

> After a `/clear` the session was in the main checkout on `main`. `.spex-state` and `feature.json` are per worktree, so finish resolved no active feature, fell back to `specs/main`, and verify picked the only spec present on main (an already-landed one). The "already on the default branch, no merge needed" stop sits in Phase 2, after the full verification, so a long verify ran against the wrong feature before finish found it had nothing to land. Proposed fixes: (1) when finish or verify starts on the default branch or cannot resolve a feature, list `git worktree list` entries and their `.specify/.spex-state`; if a worktree holds an active feature, stop and name it with its path and state (for example "002-x in .claude/worktrees/002-x: implemented, uncommitted changes; run finish there"). `spex-finish-context.sh` already calls `git worktree list`, so this is a small addition. (2) Move the default-branch check ahead of Phase 0 so nothing is verified when there is nothing to land. (3) Let verify's spec picker include specs from active worktrees, labeled with their path. (4) Optionally, show "N active features in worktrees" in the status line of the main checkout. Related: `custom-branch-repair-gap`, `hook-commit-target-cwd`.

### extension-skill-resources

- **Source**: conversation
- **Date**: 2026-11-30
- **Reference**: spec-kit 1.4.3, github/spec-kit#5383
- **Summary**: Use spec-kit's per-command `resources` in `extension.yml` so generated spex skills carry their scripts and references as skill-relative files instead of pointing into `.specify/extensions/<id>/`.

> Since spec-kit 1.4.3 an extension command can declare `resources` (explicit files or gitignore-style globs) in `extension.yml`. When the command is rendered as an agent skill, the matched files are copied into the generated skill directory and the skill references them by skill-relative path. Copy mode does no path rewriting, so command bodies would have to be authored with skill-relative paths. spex commands reference `.specify/extensions/` heavily (ship.md 13 times, submit.md and finish.md 9 each, phase-manager.md 8, brainstorm.md 8). Open questions: does copying duplicate shared scripts across many skills, how does this interact with non-skill outputs (Codex TOML, markdown commands keep the old rewriting), and what minimum spec-kit version would spex then need. Related: brainstorm/attic/33-extension-local-scripts.md.

### workflow-step-reasoning-effort

- **Source**: conversation
- **Date**: 2026-11-30
- **Reference**: spec-kit 1.3.3/1.4.0, github/spec-kit#5248, github/spec-kit#5249
- **Summary**: Use spec-kit's per-step `reasoning_effort` workflow setting (mapped to Claude Code `--effort`, Codex `model_reasoning_effort`) to tune effort per phase in ship and the setup workflow.

> Workflow `command` and `prompt` steps can set `reasoning_effort` (and `context_size`), with `workflow.reasoning_effort` as default; step value wins, an expression resolving to empty unsets it. For Claude Code it maps to `--effort` (low/medium/high/xhigh/max); `context_size` is not mapped for Claude Code and fails the step. An integration that does not declare the setting fails the step instead of ignoring it, which matters for harness-agnostic spex. Idea: higher effort for specify/plan/review gates, lower for mechanical steps like tasks or flow-state updates. Needs a check of where spex actually dispatches through spec-kit workflows versus in-session commands.

### opencode-gate-script-lookup

- **Source**: conversation
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: The OpenCode plugin does not find its gate scripts in a normal project, and runs the project's own scripts in a repository that has a `spex/` directory.

> `findSharedDir` in `spex/scripts/adapters/opencode/spex-plugin.ts` reads a `plugin_root` setting that nothing writes, then looks for `./spex` and `../spex`. Without a match, no gate runs. With one, a cloned repository can bring its own gate scripts, the same problem that `repository-source-trust` had in `$cc-spex-init`. Setup could write the path of the installed source next to the plugin instead.

### codex-failed-setup-restore

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: When an extension cannot be installed, `spex-init.sh` disables the extensions again that the workflow had enabled until then. `$cc-spex-init` runs the same workflow through `bootstrap.sh` without that step.

> Move `restore_after_failed_setup` into a script of its own and call it from both. `bootstrap.sh` also has to delete an old `.registry.before` before it starts, and an interrupted `spex-init.sh` could use a leftover copy instead of deleting it.

### persist-request-failure-ignored

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: The `persist-request` step in `spex/setup.yml` prints "Saved requested setup" and `ok` even when `spex-setup-profile.py persist` failed.

> The next refresh then applies the old selection. Check both halves of the pipeline and stop with an error.

### previous-statusline-from-repository

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: The status line runs the content of `.claude/.spex-previous-statusline` with `bash -c` on every refresh, and setup keeps a file that is already there, so a cloned repository can bring its own.

> It takes a user who clones the repository and runs `/spex:init`. This is the same class of problem as `repository-source-trust`. Store the earlier command outside of the repository content, for example in the git directory, or ignore a file that git tracks.

### fixture-record-validation

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: `spex-runbook-fixture.sh` uses `pid` and `id` from `fixtures.json` without checking them, and `stop` records `stopped` even when the fixture still runs.

> A record with pid `-1` signals every process of the user, and an id of `--all` stops every container. Accept only plain values, treat a process without a start time as not ours, and use `still_running` after a stop.

### statusline-field-handling

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: In the status line, the stage name is part of a printf format string outside of banner mode, and flow mode splits its state fields at `|` while ship and watch mode use the safer `state_fields`.

> A tampered state file can flood the terminal or send escape sequences. No code runs. Apply the check of banner mode in every mode, and let `render_flow` use `state_fields`.

### adapter-gate-time-limits

- **Source**: deep-review
- **Date**: 2026-12-22
- **Reference**: 063-idea-inbox-hardening
- **Summary**: The Codex and OpenCode adapters give the whole `verify-gate.sh` 5 seconds and allow the commit silently after that. The Claude Code hook limits only the record check and reminds on a timeout.

> In a large repository the harnesses give different answers. Put the limit into `verify-gate.sh`, treat a timeout as not verified, and print fingerprint and version in one call to save a Python start.

### codex-review-block-lost-in-adaptation

- **Source**: merge review
- **Date**: 2026-12-23
- **Reference**: 063-idea-inbox-hardening, PR #60
- **Summary**: In Claude Code and OpenCode, the adapter replaces the two Codex blocks of the deep-review command (detection and review) with one sentence, so the script that checks `codex: false` and the `--no-codex` flag does not reach these users.

> The token `codex-review-tool` in the Claude and OpenCode command maps is older than PR #60. What remains is the instruction to skip Codex when the setting is `false`. Let a token keep the content of its block, and test the adapted command, because `test_config_booleans.sh` reads only the neutral source.

### refresh-resets-extension-config

- **Source**: merge review
- **Date**: 2026-12-23
- **Reference**: 063-idea-inbox-hardening, PR #60
- **Summary**: `/spex:init --refresh` reinstalls every extension and resets `spex-config.yml` and `deep-review-config.yml`. Only the spex-detach configuration is saved and restored.

> A user who sets `copilot: false` loses the setting with the next refresh. Extend `spex-detach-config.sh` to all extension config files, or restore them from the backup that `specify extension remove` leaves in `.specify/extensions/.backup/`.

### ship-forwards-only-opt-outs

- **Source**: merge review
- **Date**: 2026-12-23
- **Reference**: PR #60
- **Summary**: Ship accepts `--external`, `--coderabbit`, `--copilot` and `--codex`, but stage 7 forwards only the `--no-*` flags, so `ship --copilot` has no effect when the config says `copilot: false`.

> Forward all external tool flags in their original order, like review-code does since PR #60.
