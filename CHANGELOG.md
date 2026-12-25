# Changelog

All notable changes to the **spex** plugin (repository: [cc-spex](https://github.com/rhuss/cc-spex)) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [6.5.2] - 2026-12-25

### Fixed

- **Setup restores the hooks of the `git` extension.** When `.specify/extensions.yml` was lost, setup reported success but registered only the hooks of the spex extensions, so a new feature no longer got its own branch. Setup now registers the `git` hooks again and says so, or stops with an error. This also repairs a project where an earlier setup left them out. Hooks that you switched off or deleted stay that way. An `extensions.yml` that is not valid YAML is kept as `extensions.yml.broken`.

- **Setup keeps your `git-config.yml`.** When `.specify/extensions/.registry` was lost, setup installed the `git` extension again and reset its settings, for example the branch numbering, without a message. The settings now come back exactly as they were, and hooks of `git` that you switched off stay off.

- **Setup repairs an extension whose folder is missing.** When the folder of a spex extension under `.specify/extensions/` was lost, setup failed with "already installed" on every run, and `--refresh` could switch the extension off although `.specify/spex.json` selects it. When the folder of `git` was lost, setup reported success and `git` stayed broken. Setup now installs both again and names each one in a `NOTE:` line, because its settings are back to the defaults.

## [6.5.1] - 2026-12-24

### Fixed

- **Setup keeps your `AGENTS.md`.** Setup for OpenCode replaced the whole file with the spex guidance, and so did `/spex:init --refresh` and `--update` when they ran in Codex or OpenCode. The guidance is now a marked block, as `$cc-spex-init` already wrote it for Codex, and everything around the block stays as it is. A file that an earlier version wrote is converted when its spex text was not edited. Content that was already overwritten has to come back from git. Setup for OpenCode now needs Python 3.

- **OpenCode commands have no raw placeholders.** 18 files in `.opencode/commands` kept markers such as `{harness:spawn-worker}`, because setup looked for OpenCode skills, which do not exist, and most markers had no text for OpenCode. The commands now name the `question` tool and subagents, and ship reports its progress there. Run the setup again to replace the files.

- **A new worktree works in Codex.** spex copied only `.specify/` and `.claude/` into it, so a Codex session started there had no `$speckit-*` skills and no project permissions. Worktrees created by specify, ship or adopt, and those fixed with `repair`, now also get `.agents/` and `.codex/`. For an existing worktree, run `$cc-spex-init --refresh` in it.

- **The printed repair command runs.** The warning about a worktree without the spex setup told you to run `sh .../spex-worktree.sh repair`. The script needs bash, so this stopped with a syntax error on macOS. The warning and the documentation now say `bash`.

- **A walkthrough with only skipped steps does not count as passed.** When every step of a runbook was skipped, its status was `passed`, the status line showed `WT ✓`, and finish reported a passed walkthrough. Its status is now `drafted` (`WT ◌ 0/N`), so verify reminds you and the walkthrough offers to run it. Finish says that no step was tried and goes on; it asks again only when the code has changed. A runbook that an earlier version recorded as passed is read the same way. One passed step is still enough when others were skipped.

## [6.5.0] - 2026-12-24

### Added

- **Repair the spex setup in a manually created worktree.** A worktree created outside spex (for example with plain `git worktree add`) silently lacks the gitignored setup: no spex hooks fire, the status line is missing, and specs resolve from the bundled templates instead of the project's. The context hook now warns on every prompt when the tracked `.specify/spex.json` declares extensions but `.specify/extensions.yml` is missing, and names the fix: `speckit-spex-worktrees manage repair` inside a linked worktree (or the direct script invocation `bash <plugin>/scripts/spex-worktree.sh repair` when the extension command is missing), `/spex:init` in a plain clone. The new `repair` action copies the setup from the main checkout; it never overwrites an existing local setup, never moves state files, never writes the prepared marker, and preserves the worktree's own `.specify/feature.json` ([#74](https://github.com/rhuss/cc-spex/issues/74)).

- **`make test` runs every safe suite.** It finds the suites by name, runs them one at a time (`JOBS=N` runs several at once), lists the failed ones at the end, and is part of `make release`. The suite that uninstalls the real plugin is left out. `tests/test_workflow_setup.sh` can run in parts (`--list-parts`).

- **A fast test target for ship and deep review.** When a `Makefile` has a `test-fast` target, ship runs it after every task and deep review after every fix round instead of `make test`. Deep review stops tests after 300 seconds and counts that as a failure, so a slow suite could fail the gate on healthy code. Verification still runs the complete suite before the code lands. This repository has such a target: it leaves out eight slow suites and names them at the end.

- **Finish says which verification it relies on.** When `/speckit-spex-finish` skips the verification because a pass is recorded for the current code, it prints when, at which commit and for which feature that pass was recorded.

- **A script decides whether a feature complies with its spec.** The agent that ran `/speckit-spex-gates-verify` filled in the compliance result and drew the conclusion itself. It now writes the status of each requirement to `specs/<feature>/COMPLIANCE.md`, and `spex-compliance-gate.sh` compares that with the spec. An invented status, a forgotten requirement or a row without a requirement fails, and totals in the result are ignored. Only this script records a verification, and a run that does not pass removes the record of an earlier one. Without a result, or for a spec without numbered requirements, it warns; `SPEX_COMPLIANCE_STRICT=1` turns that into a failure. Run `/spex:init --refresh` to get the script into a project.

### Changed

- **Recorded verifications and walkthroughs count as out of date once.** The code fingerprint now includes the executable bit of each file, and a verification record stores the version of the fingerprint algorithm. Records and walkthrough results from an earlier version are reported as stale. Run `/spex:init --refresh` (Codex: `$cc-spex-init --refresh`) in the project first, because its own copy of the scripts writes the record, then `/speckit-spex-gates-verify` again. The commit reminder says so when it finds such a record.

- **`$cc-spex-init` uses `./spex` only on request.** A `./spex` directory in the project came before the bundled source, so a cloned repository could bring its own setup code. Init now prints a note instead. To set up from the cc-spex repository itself, set `SPEX_SOURCE=./spex`.

- **Submit explains the state file it leaves behind.** When submit stops after the verification, `.specify/.spex-state` stays for the next run. The message says so and names `/speckit-spex-clear`.

### Fixed

- **`/spex:init` keeps Codex working in a shared project.** `spex-init.sh` always set up Claude, so a `--refresh` or `--update` in a project declared for Codex removed all `speckit-spex-*` skills from `.agents/skills` and made `claude` the default integration. Init and refresh now honor `harness` in `.specify/spex.json`, keep and refresh every installed harness (Claude Code, Codex, OpenCode), and report them (`Harnesses: codex (default), claude`). `$cc-spex-init` had the same problem the other way round and now keeps the Claude Code skills. Running a refresh again repairs an affected project.

- **`/spex:init --refresh` and `--update` fill in the harness placeholders.** Both skipped the adaptation step, so Claude skills such as `speckit-spex-ship` kept raw markers like `{harness:spawn-worker}`. The new `spex-harnesses.sh` renders and adapts the skills of each harness and is shared by the setup workflow, `spex-init.sh` and the init skill.

- **The status line never runs text from a state file.** Numbers from `.specify/.spex-state` and from a runbook were evaluated by the shell, so a crafted value could run a command on every refresh. Only plain numbers in a sensible range are used now; anything else hides its segment. The status line also no longer starts Python on each refresh.

- **The commit reminder looks at the right checkout.** It follows `git -C <dir> commit` and `cd <dir> && ... git commit` to the checkout that the commit goes to. The hooks no longer run a verification script that the project provides, and ignore a file system monitor or an embedded bare repository in the git configuration of the target.

- **A refused or failed setup changes nothing silently.** The check for the `git` extension runs before anything is reinstalled, so a refusal keeps the enabled extensions and the stored selection. When a single extension cannot be installed or rendered, `/spex:init` shows the error and fails on every path, and no extension outside the selection stays enabled. Setup also works when its Python scripts lost their executable bit.

- **Walkthrough fixtures do not leak.** A fixture that starts but cannot be recorded is stopped again, or the message has the command that stops it. The runbook location has to be inside the project, and all readers of a runbook agree on what a valid header is.

- **A misplaced branch with an exact name can be repaired.** Finalize and adopt move a branch such as `my-topic` out of the main checkout when a worktree was prepared for that name.

- **Evolve no longer starts a review inside a review.** When a code review leads to an evolve step, the review hooks of the follow-up implementation are skipped with a message. The mark expires after 2 hours, `/speckit-spex-clear` removes it, and ship never finishes with a skipped review. Evolve reads the persistence model with a script, so a mention in prose or in a code block does not count.

- **A failed gate update no longer hides a finished implementation.** Review-code and deep review mark the feature as implemented in any case.

- **A refresh keeps your extension settings.** `/spex:init --refresh`, `--update`, `$cc-spex-init` and the setup workflow reinstall every extension, which deleted `spex-config.yml` and reset `deep-review-config.yml`, `collab-config.yml`, `teams-config.yml` and `worktree-config.yml` to their defaults, so a setting such as `codex: false` was lost. Only the spex-detach configuration was kept. All of them now come back exactly as they were. A configuration that was never changed still follows the template of the new version.

- **Boolean settings set to `false` are honoured** ([#56](https://github.com/rhuss/cc-spex/issues/56)). Config reads used `yq -r '.key // true'`, and `//` treats `false` like a missing key, so `copilot: false`, `coderabbit: false` and `codex: false` in `deep-review-config.yml` were ignored, as were `labels.enabled: false` (spex-collab) and `implement.test_between_tasks` / `implement.review_checkpoints` (ship). A per-stage `auto_commit.<stage>.enabled: false` also fell through to `auto_commit.default`. Each key is now read plainly and accepts true/yes/on and false/no/off in any letter case; any other value silently uses the default. The external-tool opt-outs guard both the detection and the review blocks of every tool (in Claude Code and OpenCode, the Codex part is an instruction to the agent instead of a script), and the external-tool CLI flags accepted by `review-code` (`--external`, `--coderabbit`, `--copilot`, `--codex` and their `--no-` counterparts) are forwarded to `deep-review`, which reads its own config and ignores tool settings passed as prompt text. When a config file exists but `yq` is missing (or the deep-review config is not valid YAML), one line says so and tells you how to install `yq`, and the extensions that read a config list `yq` as an optional tool. Covered by `tests/test_config_booleans.sh` (`make test-config-booleans`).

## [6.4.0] - 2026-12-16

### Changed

- **Codex `$cc-spex-init` asks like `/spex:init`.** A plain run now asks which quality and workflow extensions to enable and which security level to use (Safe, Autonomous, YOLO), in one message, and shows the stored selection when `.specify/spex.json` exists. An `--extensions` or `--security` option answers its question. When the stored selection is shown, `keep` reuses the extensions or security level of that group, and a reply that says nothing for an asked question never counts as "none" (only an explicit `none` empties a group). `$cc-spex-init --refresh` (or `--update`) asks nothing and re-applies the stored selection, which is what every run did before.

- **Extensions declare spec-kit >= 1.0.0.** All seven spex extensions required `>=0.5.2` in `extension.yml`, below the 1.0.0 floor that `/spex:init` already enforces. The manifests now match it.

- **taskstoissues points at the spec-kit github extension.** spec-kit 1.3.0 removed taskstoissues from core; the docs now reference `/speckit-github-taskstoissues` from the github extension.

- Synced with Superpowers 7.0.2 (@22f0b46): adapted the brainstorming tuning into `brainstorm`. It asks a question only when the answer would change what gets built and nothing already answers it, and otherwise states its call as a proposal you can correct. It asks why you want something first (openly, with nothing to pick from), and once it knows, it sketches nameable choices with their trade-offs and a recommendation instead of asking a bare "which one?". It goes looking in the codebase on its own and says what it found, sketches things you will look at in text, never reopens what you already decided, and, when nothing is open, ends its first message with a short design for you to approve. Inbox seeds, related brainstorms, issue creation and next steps are still your choices (see `docs/sync-reports/sync-2026-11-30.md`).

### Fixed

- **detach and finish read archive config with the Homebrew yq** ([#70](https://github.com/rhuss/cc-spex/issues/70)). `yq_read` built `<key> // empty`, a jq-only expression that the Go yq (mikefarah, the Homebrew yq) rejects, and treated the failure as an unset value, so archive reported "No archive path configured" and finish and brainstorm used the same expression and silently skipped archiving. `yq_read` now reads the plain key and treats `null` as unset, prints a warning with yq's error when yq fails, compares `archive.auto_commit` case-insensitively (true/yes/on), and the command docs use `.archive.path | select(. != null)`, which works with both yq flavors.

## [6.3.0] - 2026-11-23

### Added

- **Evolve keeps task history when specs change.** After implementation, `/speckit-spex-evolve` records accepted spec and plan changes with SUPERSEDED/RETIRED markers and dated revision notes, then hands off to the append-only `/speckit-converge` instead of regenerating `plan.md` and `tasks.md`, so completed tasks survive spec evolution. Evolve never edits `tasks.md` itself and never reruns plan/tasks for a feature with completed tasks. Spec amendments reset clarify, review and runbook results that no longer apply, and review-code and verify assess live spec items only. Finish can skip a drafted runbook and mark it done, recording every step as skipped.

### Fixed

- **Project edits to core spec-kit templates survive a refresh.** `specify init --force` (run by init, `--refresh`, `--update` and the setup workflow) rewrote `.specify/templates/*.md` with the stock versions, dropping project customizations. Before every init, edited core templates are now copied to `.specify/templates/overrides/`, which spec-kit resolves first and never writes. When an edited template conflicts with an existing override, init stops before changing anything.
- **The verify reminder only shows for a feature in progress.** The pre-commit reminder fired on every `git commit` in a spex project, including ad-hoc work on `main`, and missed doc-only commits made with `git add ... && git commit` because nothing was staged yet when the hook ran. It now fires only on a branch whose feature has a `tasks.md` (and, in flow mode, has reached implement), only when the commit carries code (looking at all working tree changes for `git add` in the same command and `git commit -a`), and once per session per feature. The message names the feature.

## [6.2.2] - 2026-11-06

### Changed

- **Setup names a sandbox-blocked initialization.** When a setup step fails with `Operation not permitted` (EPERM), the report adds an actionable hint. Under Codex this is usually the workspace sandbox guarding the project's `.agents/` directory, where spec-kit installs its Codex skills, so `specify init` stops there; the hint says to approve the filesystem escalation when prompted, or grant the project write access to the blocked directory. It appears together with the underlying error that 6.2.1 began surfacing.

## [6.2.1] - 2026-11-06

### Fixed

- **Detach stealth mode now hides spec artifacts and survives a refresh.** Selecting `spex-detach` during setup (and the Codex equivalent) enabled the extension but never wrote its git exclude entries: the step that writes them ran before the selection was applied, while spex-detach was still disabled, so spec files, the project declaration and the constitution could still reach an upstream `git add -A`. Setup now writes the exclude entries when the extension is enabled and verifies each configured path is ignored (a file under directory entries, the path itself for file entries, a synthetic match for glob entries, plus the re-included project declaration and constitution), reporting any path still visible. A refresh used to uninstall and reinstall spex-detach, resetting the archive path, custom excludes and auto-commit to the template; it now saves the configuration before anything is uninstalled (stopping the whole run, unchanged, if the save fails), restores it byte-for-byte, and repairs projects set up before the fix.
- **Generated permission rules no longer trigger Claude Code warnings.** New projects wrote `Read(*)`, `Edit(*)` and `Write(*)` allow rules for the YOLO level, which current Claude Code releases flag. Every init path (interactive, workflow setup, `--refresh`, `--update`) now writes the bare tool names `Bash`, `Read`, `Edit` and `Write`, migrates existing legacy rules to the bare form (meaning preserved, a no-op when there are none), and reports each change as a `Migrated: <file> permissions: <old> -> <new>` line.
- **Setup failures now show the underlying error.** `specify workflow run` keeps a shell step's output in the run state instead of printing it, and `spex-setup-report.sh` surfaced only a failed step's stderr. Tools that print errors to stdout (notably `specify init`) left the report empty, so a failed setup showed only the generic `Shell command exited with code 1.` The report now surfaces the failed step's stdout alongside its stderr, so the real `Error:` line is visible.

## [6.2.0] - 2026-10-29

### Added

- **Ship progress in Codex.** Codex has no spex status line, so a `$speckit-spex-ship` run now shows where it stands in the conversation: after the start, every stage change, pause, failure, resume and completion it prints a one-line banner (for example `🧬 ship 🔨 implement ▓▓▓▓▓▓▓░░ 7/8 🧠`, with `⏸ paused` or `✗ failed` when it stops) and refreshes an eight-stage checklist through `update_plan`. Both come from the new `spex-ship-state.sh progress` command, which renders the banner through a color-free `--banner` mode of the status line script, so icons and the progress bar have one source. OpenCode shows the banner only. `$cc-spex-init` asks once per project whether to add Codex's built-in "task progress" item to the footer and terminal title; on yes it appends `task-progress` to `[tui].status_line` and `[tui].terminal_title` in the Codex config (comments and formatting kept, result verified with `tomllib`), on no it records `"codex_progress": "declined"` in `.specify/spex.json` and prints how to add it by hand with `/statusline` and `/title`. Claude Code is unchanged: the adapted Claude commands and the status line output are byte-identical.

- **Bundled Codex plugin.** The `spex/` directory is now also the Codex plugin `cc-spex` (`spex/.codex-plugin/plugin.json`, marketplace `.agents/plugins/marketplace.json`). It bundles the complete spex source, so `$cc-spex-init` runs the setup workflow from the installed plugin: no clone, no download, no temporary checkout, and the installed extensions always match the plugin version. The source is `SPEX_SOURCE` when set, `./spex` inside the cc-spex repository, and the bundled tree otherwise. The plugin keeps the `cc-spex` identity, so updating the marketplace replaces the earlier thin plugin; the README lists manual steps for installs from a local path or the `050-cc-spex-plugin` branch.

- **Ship oversight control.** When a brainstorm hands off to ship, it asks which oversight level (`smart`, `always`, `never`) to use and passes it as `--ask`. `/speckit-spex-ship --resume --ask <level>` (or replying "continue with never" to a pause) changes the level of a paused pipeline through the new `spex-ship-state.sh resume [--ask <level>]` command.
- **Walkthrough step counts.** Every walkthrough step is named "Step n of M", and the status line walkthrough indicator shows done/total in every state.

### Changed

- Synced with Superpowers 7.0.1 (@2ce8aa1): adapted the rebuilt brainstorming skill into `brainstorm`. It now reads what you pointed at before asking anything and never asks what the project already answers, opens with an echo of a detailed request (or one open question with its reason), asks open questions first and offers a menu only when you are stuck, builds each question on your last answer or on something it found, plays back its understanding in 200-300 word chunks as it forms, finds out which platform/language/library choices you want to own and says its own defaults out loud, lays out the 2-3 surviving approaches in a message of their own before writing anything, and carries a Red Flags table. Problem Framing records success criteria and non-goals; Key Requirements marks proposals as the agent's call. Sizing, the builder check, spikes and the visual companion were not adopted (see `docs/sync-reports/sync-2026-10-23.md`).
- **Extension selections are exact in every mode.** After setup the enabled optional extensions equal the resolved selection for `recommended`, `all`, an explicit list and the interactive choice; everything else is disabled, and extensions spex does not ship (such as `git`) are never touched. `all` (and the interactive reply "all") no longer includes `spex-detach`, which is enabled only when named. Selecting `spex-worktrees` enables the `git` extension. Setup names every extension whose state it changed, and a declaration from an earlier `all` run that lists a disabled `spex-detach` is migrated once (spex-detach is dropped from it and the change is reported).
- **`.specify/spex.json` is the single source of truth.** A refresh without inputs re-applies the stored selection through both init paths (`/spex:init --refresh` and `--update` included), resetting manual `specify extension` toggles. Interactive `/spex:init` now writes the declaration. Projects without a declaration keep the earlier registry-preserving refresh.
- **New git extension guidance.** When `spex-worktrees` is selected without the `git` extension, setup and `/spex:init` now suggest adding the git extension or re-running setup with a selection that leaves out `spex-worktrees`, instead of disabling it by hand.
- **Finish runs verify first; `stamp` removed.** `finish` is the single close-out command: it runs verification before any hook, walkthrough, squash or merge, and stops when a gate fails (fix and rerun, `/speckit-spex-evolve`, or `--no-verify` to skip on purpose). A passing verify is recorded against a content fingerprint (excluding `specs/` and `brainstorm/`) by the new `spex-verify-record.sh`, so finish skips re-verification on unchanged code. The redundant `stamp` command is removed.

### Fixed

- **An existing status line given as a command line is kept** ([#54](https://github.com/rhuss/cc-spex/issues/54)). Init and the setup workflow chained a previous `statusLine.command` only when it was a bare file path (`[ -f ]`), so `bash ~/.claude/statusline.sh` or a command with arguments was not saved, yet `.statusLine` was still overwritten, and the user's status line disappeared. The whole command line is now saved to `.claude/.spex-previous-statusline`; if it cannot be saved, the user's status line is left unchanged. `spex-ship-statusline.sh` runs a bare path directly, as before, and anything else through `bash -c`, the way Claude Code runs `statusLine.command`. Re-running init now repairs a status line that points at a spex script that no longer exists (for example after a plugin upgrade) instead of leaving it blank, and a chained command that itself calls the spex status line no longer loops. If the old line cannot be saved, init warns and leaves it alone.
- **Setup from a temporary source works again** ([#58](https://github.com/rhuss/cc-spex/issues/58)). The setup workflow installed extensions without `--dev` when its source lived under `/tmp` or `$TMPDIR` (for example the macOS `/var/folders/.../T/`), which the current `specify` CLI treats as a catalog name, so setup stopped at its first extension. Extensions are now always installed with `--dev`, which copies them into the project, so the source can be deleted afterwards.
- **`recommended` and `all` left unselected extensions enabled** ([#58](https://github.com/rhuss/cc-spex/issues/58)). Only the interactive mode and explicit lists disabled anything, so `recommended` kept `spex-teams` and `spex-collab` on while the declaration listed only the recommended set. One script (`spex-apply-extensions.sh`) now enforces the selection for every mode and init path.
- **The ship status line no longer stays on "paused".** A paused pipeline was only marked running again by the next stage change or an explicit `resume`, so after you answered a pause the status line kept showing `⏸ paused` for the rest of the stage (and for good if the project's installed state script predated `resume`). The spex prompt hook (Claude Code and Codex) now sets a paused ship pipeline back to `running` whenever you reply, using the plugin's own state script. A reply like "stop here" also flips it to running; `/speckit-spex-ship --resume` or `/speckit-spex-clear` set it right again.

- **Specify no longer switches the main checkout to the feature branch** ([#57](https://github.com/rhuss/cc-spex/issues/57)). With `spex-worktrees` enabled, `/speckit-specify` now creates the worktree first (a new `before_specify` hook at priority 1 runs `spex-worktree.sh prepare`), and the unchanged `git` extension hook creates the branch inside it. The spec, `feature.json` and the flow or ship state are written only in the worktree, and the session stays there. Other agent sessions in the main checkout keep committing to the default branch. Ship and the brainstorm handoff prepare the worktree themselves before invoking specify, so they do not depend on hook order. The spex methodology skill tells agents to dispatch hooks by `priority`. If an agent still runs them in file order, `prepare` detects the switched main checkout (late mode), restores it before any spec content is written and prints a `NOTICE`. The `after_specify` hook now runs `finalize`, which only confirms branch, directory, `feature.json` and state. Existing projects must run `/spex:init --refresh` once to register the new hook.
- **Worktree preparation no longer runs the `git` extension's internal branch script.** `prepare` used to call `create-new-feature.sh --dry-run` only to name the worktree directory, and broke when spec-kit renamed that script to `create-new-feature-branch.sh`. Now the worktree starts under a provisional name, `.claude/worktrees/.pending-<short-name>-<random>`, and the `after_specify` finalize step renames it after the branch that the `git` extension created inside it. The `WORKTREE_PREPARED` status line has no `branch=` field then (it keeps it when `--branch` or `GIT_BRANCH_NAME` names the branch, and the directory is named after it right away). Finalize in a prepared worktree that never got its branch now reports `WORKTREE_SKIPPED reason=branch-not-created` and changes nothing. `/speckit-spex-worktrees-manage list` shows pending worktrees, and `cleanup` offers to remove those an interrupted run left behind.
- **The legacy worktree move no longer sweeps unrelated changes.** Moving an already checked-out feature branch into a worktree (`adopt`, formerly `create`, also used by `ensure`) commits only the feature's spec directory. It no longer runs `git add -u` or stages `brainstorm/`, so another session's uncommitted work stays where it is.
- **`/spex:init` refuses `spex-worktrees` without the `git` extension.** Init (and the setup workflow) now exits with an error naming both fixes instead of printing an easy-to-miss warning. Ship checks the same prerequisite and never creates a branch by hand.
- **Parallel ship pipelines no longer show each other's status.** The status line now reads the full context JSON from stdin and resolves the state file only from the root of the session's own checkout, so the context percentage renders again and a finished session no longer shows another pipeline's progress.
- **Status line icons no longer run into their labels.** The map, gear and eye glyphs are rendered with emoji presentation.
- **`$cc-spex-init` in Codex no longer accepts `--refresh`/`--update`.** Every run already refreshes from the bundled source, and the Codex bootstrap does not support these Claude Code flags.

## [6.1.0] - 2026-10-12

### Changed

- **Reworked the walkthrough as a runbook.** `speckit-spex-smoke-test` was renamed to `speckit-spex-walkthrough` (flag `--no-smoke-test` became `--no-walkthrough`) and rebuilt around trying the feature. It first judges testability (one line and no files when nothing can be tried by hand, `--force` to override), then writes a tutorial-style `RUNBOOK.md` where every step states why it matters, the exact command, and what you should see before you run it. It then runs a co-pilot session: for each step you either run the command yourself (it lands on the clipboard) or let the agent run it with the exact command, the real output, and an expected-versus-actual comparison. Light mode sets up quick fixtures (background processes, podman containers, podman compose) with one approval; full mode adds a review pause and tiered consent for slow and remote fixtures. `ship` drafts a runbook at the end of the pipeline so the feature can be tried later from the merged branch, and `finish`, `verify`, and the status line now read the runbook status. The report artifact is `RUNBOOK.md` (replacing the short-lived `WALKTHROUGH.md` and the earlier `SMOKE-TEST.md`). Deterministic work moved into `spex-runbook-status`, `spex-runbook-check`, `spex-runbook-fixture`, `spex-runbook-clip`, and `spex-finish-preserve-specs`; the `spex-walkthrough-workspace`, `spex-walkthrough-coverage`, and `spex-walkthrough-lint` helpers were removed. Cross-references in `finish`, `ship`, `verify`, `review-code`, `deep-review`, the help docs, and the README were updated.

### Fixed

- **Walkthrough completion was never recorded**, so `finish` and `verify` kept prompting to run it again. Status is now derived from the runbook by a script and recorded on every step, with a squash-proof code fingerprint for freshness.
- **Detach (stealth) mode lost spec artifacts when the worktree was removed.** The spec dir is git-excluded and exists only in the worktree; `finish` now copies it back to the main checkout (`spex-finish-preserve-specs.sh`) before removing the worktree.

## [6.0.0] - 2026-10-09

Version 6 makes spex agent-harness-agnostic. Setup moves from Claude Code plugin initialization to spec-kit's workflow system, so the same spec-driven workflow runs on Claude Code, Codex, and OpenCode. See [Migrating from v5.x to v6.x](README.md#migrating-from-v5x-to-v6x) for upgrade guidance.

### Breaking

- **Workflow-based setup replaces plugin-based initialization.** `/spex:init` now drives spec-kit's workflow engine instead of Claude Code plugin init. Extension command files are authored in harness-neutral vocabulary and adapted per harness at setup time. Projects initialized under v5.x should re-run `/spex:init`; a leftover `.specify/spex-traits.json` is detected and reported (the old config is no longer used).
- **Extensions now carry their own scripts.** Scripts live inside each extension bundle rather than in a shared location, so extensions are self-contained.

### Added

- **Multi-harness support.** Neutral command vocabulary with per-harness adaptation (`spex-adapt-commands.sh` + `command-map.json` per harness), a Codex hook contract, and native Codex project configuration. spex now works on Claude Code, Codex, and OpenCode.
- **spex-detach extension.** Stealth mode that hides spec artifacts (`.specify/`, `specs/`, `brainstorm/`) from git via `.git/info/exclude` for contributing to repos that don't use SDD, with a `disable` subcommand, registry-aware `is-enabled`, and sibling-repo archiving at finish time.
- **Guided-demo smoke test.** The smoke test is rewritten to synthesize user-observable flows from spec FRs, triage infrastructure, and present evidence for human review.
- **Smart phase splitting** in spex-collab, driven by file-count thresholds.
- **`context_boundary` hook property** for post-implement review gates.
- Goal-alignment agent, early Codecov detection, and `finish --auto`.
- Spec-declared constants drift check in `review-code`.
- Status line shown from specify start in step-by-step mode.
- Review and PR-comment triage can be delegated to the standalone [cc-review](https://github.com/rhuss/cc-review) plugin.

### Changed

- Rewrote `spex-ship-state` and `spex-detach` scripts in Python for reliability.
- Init writes ignore rules to `.git/info/exclude` (local to the clone, shared across worktrees) instead of the tracked `.gitignore`. An existing spex block in `.gitignore` is reported with removal instructions; init never edits a tracked file itself.
- Synced with Superpowers 6.4.2 (@8ca22db): adapted the "leaner plans" philosophy into the `review-plan` gate (flags over-specification alongside placeholders; adds **Review Focus** and **Proportion** checks), and absorbed "Establish Shared Understanding" into `brainstorm` (write back understanding, separating stated facts from assumptions, before exploring approaches).
- Synced with Superpowers 6.3.0 (@b36e082): `Spec:` field validation in the `review-plan` gate; removed persuasion sections from `verification-before-completion`.

### Fixed

- Resolved multiple open bugs (#14, #19, #21, #22, #23, #24).
- Worktrees: read the spec directory from `feature.json` instead of the branch name; auto-enable the git extension when worktrees is selected; copy symlinked config targets so linked skills survive worktree creation; route bare `after_specify` / `before_implement` hook calls to `create` / `ensure`; remove stale `.spex-state` from the main repo after worktree creation.
- Robust agent detection when multiple agent directories coexist.
- Generate missing extension command skills during init.
- `spex-detach is-enabled` and the `finish` archive step read the `enabled` flag in `.specify/extensions/.registry` rather than mere directory presence.
- Root `hooks.json` uses `python-resolve.sh` with correct interpreter ordering (#17).

## [5.8.0] - 2026-06-25

### Added
- Guided smoke test skill (`speckit-spex-smoke-test`) for interactive spec-driven acceptance walkthrough
- Before/after finish hook support for extensible feature completion pipeline
- Mid-implementation review checkpoints in ship pipeline
- Backpressure loops for autonomous pipeline control
- No-simulated-tests hard gate in smoke test skill

### Changed
- Synced with superpowers@896224c (Superpowers 6.0.3, 2026-06-18)
  - `writing-plans`: 3 new patterns adapted into `review-plan` quality gate (task right-sizing, Global Constraints validation, per-task Interfaces)
  - `brainstorming`: no-op (visual companion just-in-time change, skipped by spex)
  - Companion skills updated upstream: trivial fixes in `test-driven-development`, `systematic-debugging`
  - All spex spec-compliance enhancements preserved

### Fixed
- Exclude brainstorm files from PR branches
- Clean up state file in main repo after worktree merge
- Prevent silent file loss on worktree removal in finish
- Run smoke test in fresh-context subagent for ship mode
- `specify extension enable` takes one arg at a time
- Extract finish context detection into script

## [5.0.0] - 2026-04-25

### Changed (BREAKING)
- **Traits replaced by spec-kit native extensions.** The overlay system (sentinel markers, `spex-traits.sh`, `spex-traits.json`) is removed entirely. All capabilities now use spec-kit's extension mechanism with `extension.yml` manifests, lifecycle hooks, and `specify extension enable/disable`.
- **Command names changed.** `/spex:*` commands are now registered by spec-kit as `/speckit-spex-*` (e.g., `/speckit-spex-brainstorm`, `/speckit-spex-ship`). Only `/spex:init` remains as a plugin-level bootstrap skill.
- **Quality gates fire automatically via hooks.** Review commands no longer need manual invocation. `spex-gates` registers `after_specify`, `after_tasks`, and `after_implement` hooks that run reviews automatically.
- **Config location changed.** Extension state is tracked in `.specify/extensions/.registry` (JSON), replacing `.specify/spex-traits.json`.

### Added
- **Five bundled extensions:** spex (core), spex-gates (quality gates), spex-worktrees (git worktrees), spex-teams (parallel agents), spex-deep-review (multi-agent review)
- **Flow state tracking.** The `after_specify` hook from the spex core extension creates `.specify/.spex-state` with `"mode": "flow"` to power the status line during step-by-step workflow.
- **CodeRabbit enabled by default** in deep-review extension config (when CLI is available).
- **Worktree config copy.** Worktree creation now copies `.claude/` and `.specify/` directories, so no `/spex:init` is needed in the worktree.
- **Teams routing in ship.** Ship pipeline checks for spex-teams extension and routes to parallel implementation when 2+ independent tasks exist.

### Removed
- `spex/overlays/` directory (all overlay files)
- `spex/skills/` directory (all skills except `init/`)
- `spex/commands/` directory (all command files)
- `spex/scripts/bash/spex-traits.sh`
- `/spex:traits` command (replaced by `specify extension enable/disable`)

### Migration from 4.x

1. Run `make install` to update the plugin
2. In each project, run `/spex:init` to install extensions (old `spex-traits.json` is detected and a warning is printed)
3. Update command references: `/spex:brainstorm` -> `/speckit-spex-brainstorm`, `/spex:ship` -> `/speckit-spex-ship`, etc.
4. Extension management: `specify extension enable/disable <name>` replaces `/spex:traits enable/disable`

## [3.0.2] - 2026-04-05

**Last release supporting `speckit.*.md` command format.** Future versions will migrate to Agent Skills format (`speckit-*/SKILL.md`). A `release/3.x` maintenance branch is available for bugfixes on this format.

### Changed
- Synced with superpowers@eafe962 (2026-03-25)
  - `writing-plans`: Evaluated, 3 patterns adapted into `spex:review-plan` (expanded red flag patterns, type/name consistency check, no-placeholder enforcement)
  - `brainstorming`: Adapted inline self-review as pre-check before `spex:review-spec` dispatch
  - `verification-before-completion`: No upstream changes
  - `review-code`: No upstream equivalent (spex-only)
  - All spex spec-compliance enhancements preserved

## [3.0.0] - 2026-03-28

### Changed (BREAKING)
- **Plugin renamed from `sdd` to `spex`** with all commands, skills, and configuration updated
  - Command prefix: `/sdd:*` changed to `/spex:*`
  - Config file: `.specify/sdd-traits.json` changed to `.specify/spex-traits.json`
  - Phase file: `.specify/.sdd-phase` changed to `.specify/.spex-phase`
  - Script names: `sdd-init.sh`, `sdd-traits.sh` changed to `spex-init.sh`, `spex-traits.sh`
  - Marketplace: `sdd-plugin-development` changed to `spex-plugin-development`
- **Repository renamed from `cc-sdd` to `cc-spex`** (GitHub auto-redirects old URLs)
- All documentation updated to use spex terminology

### Added
- **Automatic migration from sdd** in `make install` (removes old marketplace and plugin)
- **Backward-compatible config migration** in `spex-init.sh` (renames old config files on init)

### Migration from 2.x

1. Run `make install` in the cc-spex repository (automatically removes old sdd plugin)
2. In each project using spex, run `/spex:init` to migrate config files
3. Update any scripts or aliases referencing `/sdd:*` commands to `/spex:*`

Old `.specify/sdd-traits.json` files are automatically renamed to `spex-traits.json` on first `/spex:init`.

## [2.0.0] - 2026-03-16

### Added
- **Automatic spec-kit initialization** - Plugin automatically initializes projects on first SDD command
  - Checks if spec-kit CLI is installed
  - Automatically runs `specify init` if project not initialized
  - Reminds user to restart if new `.claude/commands/` were installed
  - No manual setup required for users
- **Restart detection** - Plugin detects when spec-kit installs local commands and prompts restart
- **Clear error messages** - If spec-kit not installed, provides installation instructions
- **Canonical two-skill architecture** - Clear separation of concerns:
  - `spec-kit` - Technical integration layer (auto-init, layout validation, CLI wrappers)
  - `using-superpowers` - Methodology layer (workflow routing, process discipline)
  - All workflow skills call `spec-kit` for automatic setup
- **Traits infrastructure** - Hook-based plugin root injection, `superpowers` and `teams` traits with sentinel-guarded overlays
- **Brainstorm document persistence** - Sessions produce numbered brainstorm documents with overview index, revisit detection, and status tracking
- **REVIEWERS.md** - Anti-self-review guardrails with structural validation (5+ required headings)
- **Constitution path standardized** - Canonical location at `.specify/memory/constitution.md`

### Changed (BREAKING)
- **spec-kit is now a required dependency** - Plugin no longer bundles templates, scripts, or spec-kit commands
- Templates, scripts, and commands now live in local project (`.specify/` and `.claude/commands/`) via `specify init`
- Single source of truth: spec-kit repository maintains all templates, scripts, and commands
- Cleaner separation of concerns: plugin focuses on Claude Code integration, spec-kit provides tooling
- **Consolidated teams traits** - `teams-vanilla` and `teams-spec` merged into single `teams` trait (migration on init)
- **Task tracking simplified** - Direct `tasks.md` checkbox tracking replaces external state management

### Removed
- **`constitution` skill** - Redundant wrapper; use `/speckit-constitution` directly
- **`beads` trait** - Removed entirely; task state tracked in `tasks.md` checkboxes
- **`teams-vanilla` and `teams-spec` traits** - Consolidated into `teams` trait
- **Bundled templates** - Removed `templates/` directory (use `specify init` instead)
- **Bundled scripts** - Removed `scripts/` directory (use `specify init` instead)
- **Bundled spec-kit commands** - Removed `commands/speckit-*` files (installed to `.claude/commands/` via `specify init`)

### Migration Guide
1. Ensure spec-kit CLI is installed and in your PATH
2. ~~Run `specify init` in each project~~ - Now happens automatically on first SDD command!
3. Restart Claude Code when prompted (if new commands were installed to `.claude/commands/`)
4. Update any custom references from plugin templates to `.specify/templates/`
5. Update any custom references from plugin scripts to `.specify/scripts/`
6. `/speckit-*` commands now come from `specify init`, not the plugin

## [1.0.0] - 2025-11-11

### Added

#### Core Skills
- **using-superpowers**: Entry skill establishing mandatory SDD workflows
- **brainstorm**: Refine rough ideas into executable specifications through collaborative dialogue
- **spec**: Create formal specifications directly from clear requirements
- **implement**: Implement features from validated specifications using TDD with spec compliance checking
- **evolve**: Reconcile spec/code mismatches with AI-guided evolution and user control

#### Modified Superpowers Skills
- **writing-plans**: Generate implementation plans FROM specifications with full requirement coverage
- **review-code**: Review code against spec compliance with scoring and deviation detection
- **verification-before-completion**: Extended verification including tests AND spec compliance validation

#### SDD-Specific Skills
- **review-spec**: Review specifications for soundness, completeness, and implementability
- **spec-refactoring**: Consolidate and improve evolved specs while maintaining feature coverage
- **spec-kit**: Wrapper for spec-kit CLI operations with workflow discipline
- **constitution**: Create and manage project constitution defining project-wide principles

#### Slash Commands
- `/sdd:brainstorm`: Interactive specification refinement
- `/sdd:spec`: Direct specification creation
- `/sdd:implement`: Feature implementation from specs
- `/sdd:evolve`: Spec/code reconciliation
- `/sdd:review-spec`: Specification review
- `/sdd:constitution`: Project constitution management

#### Bundled Resources
- **Templates**: 5 spec-kit templates (spec, plan, tasks, checklist, agent-file)
- **Scripts**: 5 bash scripts for feature management and automation
- **Reference Commands**: 8 spec-kit command implementations for reference

#### Configuration Schema
- Auto-update spec settings with configurable thresholds
- Spec-kit CLI integration settings
- Constitution path and requirement settings
- Specs directory configuration

#### Documentation
- Comprehensive README with workflow examples
- TESTING.md with integration testing guide
- Example todo-app project with walkthrough
- Plugin schema documentation

### Infrastructure
- Plugin structure following Claude Code standards
- Proper .claude-plugin/plugin.json manifest
- .gitignore for clean repository
- Local development marketplace setup
- MIT license
- GitHub repository and issue tracking

### Acknowledgements
- Built on [superpowers](https://github.com/obra/superpowers) by Jesse Vincent for process discipline foundation
- Integrates [spec-kit](https://github.com/github/spec-kit) by GitHub for specification workflows

---

For detailed commit history, see [GitHub Commits](https://github.com/rhuss/cc-spex/commits/main)
