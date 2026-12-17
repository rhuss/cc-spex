# Codex Init Asks Like Claude Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A plain `$cc-spex-init` in Codex asks about quality extensions, workflow extensions and security in one message, like `/spex:init` in Claude; `--refresh` / `--update` ask nothing.

**Architecture:** Only the Codex skill text changes. The skill asks inline (numbered lists) and passes the answer to the unchanged `bootstrap.sh` as explicit `--extensions` / `--security`. A shell test keeps the Codex extension list in step with the Claude init skill.

**Tech Stack:** Markdown skill files, POSIX sh / bash tests, `jq`, `awk`, the `specify` CLI (for `tests/test_workflow_setup.sh`).

**Spec:** `brainstorm/58-codex-init-asks-like-claude.md`

## Global Constraints

- Do not change `spex/skills/init/SKILL.md` (Claude init) or `spex/setup.yml`. `bootstrap.sh` changes only if Task 1 shows the spex-only selection fails.
- `spex/codex/skills/cc-spex-init/SKILL.md` must not contain a backticked slash command (existing test: `` grep -Eq '`/[^` ]+' ``).
- The existing section-order test stays green: `## Defaults and overrides`, then `## Codex progress display`, then `## Report`.
- No em-dash or en-dash characters in any written text (skill, README, help, changelog).
- Docs change in the same task as the behavior (project CLAUDE.md): README, `spex/docs/help.md`, `CHANGELOG.md` `[Unreleased]`.
- Commit messages carry no AI attribution trailers.

## Review Focus

1. The user chooses no extension at all: setup must leave only `spex` enabled (Task 1, both tests).
2. The user picks `spex-teams` or `spex-deep-review` without `spex-gates`: gates get enabled and the user is told (existing `explicit spex-teams` workflow test covers enabling; Task 2 asserts the note text).
3. `--refresh` on a project without `.specify/spex.json`: no questions, defaults `recommended` / `safe` (existing bootstrap test "inputs without a declaration"; Task 2 asserts the skill sentence).
4. Only one of `--extensions` / `--security` given: only the other question is asked (Task 2 asserts the skill sentence).
5. The drift check extracts nothing from both files and passes vacuously (Task 2 pins the Claude lists to literal values).

---

### Task 1: Spex-only selection works end to end

Characterization test for the "none" answer. Expected to pass without code changes; if the workflow test fails, fix it in `bootstrap.sh` (the only allowed bootstrap change) and keep `setup.yml` unchanged if at all possible.

**Files:**
- Test: `tests/test_cc_spex_codex_plugin.sh` (after the "a declaration with --security autonomous" block, around line 165)
- Test: `tests/test_workflow_setup.sh` (after the "explicit spex-teams" case, around line 234)

**Interfaces:**
- Produces: `--extensions spex` is the bootstrap value Task 2's skill passes for "no optional extension".

- [ ] **Step 1: Add the bootstrap input test** (reuses the declared project `$proj` of the surrounding block)

```bash
echo "Test: a declaration with --extensions spex (no optional extension)"
run_bootstrap "$proj" "$BOOTSTRAP" --extensions spex
assert_eq "exit code 0" "0" "$RC"
assert_eq "integration and extensions=spex only" "integration=codex
extensions=spex" "$(input_lines)"
```

- [ ] **Step 2: Add the real setup test**

```bash
# spex only (the Codex skill passes this when no optional extension is chosen)
none="$(new_project select-none)"
run_case "spex only" "$none" -i integration=claude -i extensions=spex -i security=safe
assert_enabled "spex only" "$none" ""
echo "PASS: extensions=spex enables no optional extension"
```

- [ ] **Step 3: Run both suites**

Run: `make test-codex-plugin && make test-workflow-setup`
Expected: both end with `0 failed` (or no `FAIL:` line). If `spex only` fails, fix the cause, rerun until green.

- [ ] **Step 4: Commit**

```bash
git add tests/test_cc_spex_codex_plugin.sh tests/test_workflow_setup.sh
git commit -m "test(codex): cover a spex-only extension selection"
```

### Task 2: The Codex init skill asks like Claude

**Files:**
- Modify: `spex/codex/skills/cc-spex-init/SKILL.md` (whole body below the front matter)
- Test: `tests/test_cc_spex_codex_plugin.sh` (new block after the "Codex progress display" block, before "FR-019 guidance")
- Modify: `README.md:222-236`, `spex/docs/help.md:204-214`, `CHANGELOG.md` (`[Unreleased]` / `### Changed`)

**Interfaces:**
- Consumes: Task 1's `--extensions spex` for "none".
- Consumes: the Claude skill's Step 2 layout: options as `   - "spex-…": "…"` under `header: "Quality"`, `header: "Workflow"`, `header: "Permissions"`.

- [ ] **Step 1: Write the failing skill tests**

```bash
echo "Test: the Codex skill asks like the Claude init skill"
claude_md="$(cat "$PLUGIN/skills/init/SKILL.md")"
codex_md="$(cat "$SKILL/SKILL.md")"
claude_group() {
  printf '%s\n' "$claude_md" | awk -v a="header: \"$1\"" -v b="header: \"$2\"" 'index($0, a) {f=1; next} index($0, b) {f=0} f' |
    grep -oE '^ +- "spex-[a-z-]+"' | grep -oE 'spex-[a-z-]+' | tr '\n' ' '
}
codex_group() {
  printf '%s\n' "$codex_md" | awk -v a="$1" -v b="$2" 'index($0, a) == 1 {f=1; next} index($0, b) == 1 {f=0} f' |
    grep -oE '^ +[0-9]+\. spex-[a-z-]+' | grep -oE 'spex-[a-z-]+' | tr '\n' ' '
}
assert_eq "Claude quality extensions" "spex-gates spex-deep-review spex-teams " "$(claude_group Quality Workflow)"
assert_eq "Claude workflow extensions" "spex-worktrees spex-collab spex-detach " "$(claude_group Workflow Permissions)"
assert_eq "Codex quality extensions match Claude" "$(claude_group Quality Workflow)" "$(codex_group 'Quality & review extensions' 'Workflow extensions')"
assert_eq "Codex workflow extensions match Claude" "$(claude_group Workflow Permissions)" "$(codex_group 'Workflow extensions' 'Security (one):')"
assert_contains "has the ask section" "## Ask about extensions and security" "$codex_md"
ask_order="$(grep -n -e '^## Ask about extensions and security' -e '^## Run the bootstrap' "$SKILL/SKILL.md" | cut -d: -f2 | tr '\n' '|')"
assert_eq "ask section comes before the bootstrap" "## Ask about extensions and security|## Run the bootstrap|" "$ask_order"
assert_contains "refresh and update ask nothing" "With \`--refresh\` or \`--update\`, ask nothing" "$codex_md"
assert_contains "flags answer their question" "Ask only the questions that the user's flags did not answer" "$codex_md"
assert_contains "security is recommended like Claude's Standard" "Autonomous (Recommended)" "$codex_md"
assert_contains "security mapping" "Safe to \`safe\`, Autonomous to \`autonomous\`, YOLO to \`yolo\`" "$codex_md"
assert_contains "none passes spex" "pass \`--extensions spex\`" "$codex_md"
assert_contains "stored selection is shown" "Stored now:" "$codex_md"
assert_contains "gates dependency note" "spex-gates was auto-enabled because" "$codex_md"
assert_not_contains "no survey ban" "Do not conduct a survey" "$codex_md"
assert_not_contains "refresh is no longer a dropped flag" "the flag is unnecessary in Codex" "$codex_md"
assert_not_contains "interactive no longer documented as a silent fallback" "currently apply \`recommended\` and \`safe\`" "$codex_md"
```

- [ ] **Step 2: Run to see it fail**

Run: `make test-codex-plugin`
Expected: the two `Claude … extensions` asserts PASS; the Codex group asserts and the new `assert_contains` / `assert_not_contains` lines FAIL.

- [ ] **Step 3: Rewrite `spex/codex/skills/cc-spex-init/SKILL.md`**

Section order: intro, `## Ask about extensions and security`, `## Run the bootstrap`, `## Defaults and overrides`, `## Codex progress display` (unchanged), `## Report` (unchanged).

`## Ask about extensions and security` says, in this order:
- Sentence, verbatim: "With `--refresh` or `--update`, ask nothing: run the bootstrap without `--extensions` and `--security` unless the user passed them, so the stored selection in `.specify/spex.json` is applied (or `recommended` and `safe` when there is none). Never pass `--refresh` or `--update` to `bootstrap.sh`."
- Otherwise ask on every run, with or without `.specify/spex.json`. Sentence, verbatim: "Ask only the questions that the user's flags did not answer." `--extensions` with a list, `recommended` or `all` answers both extension questions; `--security` with a level answers the security question; the value `interactive` answers nothing.
- Ask all remaining questions in one message with this block (drop answered parts), then wait:

```text
Quality & review extensions (any, or "none"):
  1. spex-gates: Quality gates on speckit commands (review-spec, review-code, verification)
  2. spex-deep-review: Multi-perspective code review with autonomous fix loop (5 agents)
  3. spex-teams: Parallel implementation with spec guardian review (experimental, requires spex-gates; runs sequentially in Codex)
Workflow extensions (any, or "none"):
  4. spex-worktrees: Git worktree isolation before the feature branch (requires the git extension)
  5. spex-collab: Phase-split collaboration with REVIEWERS.md for team PRs
  6. spex-detach: Strip spec artifacts at PR time for repos that don't use SDD
Security (one):
  a. Safe: leave Codex permissions as configured
  b. Autonomous (Recommended): spex-project permission profile (workspace and git dir writable, no network, auto-reviewed approvals)
  c. YOLO: full access, no approval prompts (needs a Git repository)
Stored now: <extensions>; security <level>
Reply like "1 2 4 b".
```

- The `Stored now:` line appears only when `.specify/spex.json` exists; read it with `jq -c '{extensions, security}' .specify/spex.json` and list the optional extensions without `spex`.
- Replies by number or name are accepted; "none" or nothing for a group means no extension from it. If a part is unclear, ask again for that part only.
- Mapping sentence, verbatim: "Safe to `safe`, Autonomous to `autonomous`, YOLO to `yolo`."
- Pass the chosen names as `--extensions NAME,NAME`. When no optional extension is chosen, pass `--extensions spex`.
- When `spex-deep-review`, `spex-teams` or `spex-collab` is chosen without `spex-gates`, tell the user: "**Note:** spex-gates was auto-enabled because <extension> depends on it."

`## Run the bootstrap`: drop the paragraph about dropping `--refresh` / `--update` (now in the ask section); keep the source order and the git-extension error text.

`## Defaults and overrides`: harness always `codex` unless `--integration`; `recommended` / `safe` apply only to a `--refresh` / `--update` run without a declaration; keep the stored-security `NOTE:` handling, the overrides block, and the exact-selection / `all` excludes `spex-detach` paragraph. Remove the `interactive` fallback paragraph and the "summarize … Do not conduct a survey" paragraph.

- [ ] **Step 4: Run the tests**

Run: `make test-codex-plugin`
Expected: no `FAIL:` line, including the existing slash-command, progress-section and section-order checks.

- [ ] **Step 5: Update the docs**

- `README.md` Codex section: in the example block, comment the plain line as asking and add `$cc-spex-init --refresh`; in the options table set the `--extensions` and `--security` defaults to "asks"; replace the paragraph after the table so it says: a plain `$cc-spex-init` asks which extensions and which security level to use, like `/spex:init` in Claude Code; `--refresh` or `--update` asks nothing and re-applies `.specify/spex.json` (or `recommended` and `safe` without one); an `--extensions` or `--security` option answers its question. Keep the sentences about `harness`, the source order and starting a new Codex session.
- `spex/docs/help.md` `$cc-spex-init` entry: add `--refresh|--update`, replace the two "Defaults …" lines with "Asks about extensions and security (like /spex:init); --refresh or --update reuses .specify/spex.json".
- `CHANGELOG.md` `[Unreleased]` / `### Changed`: one bold-lead bullet in the existing style: Codex `$cc-spex-init` now asks like Claude; `--refresh` / `--update` keep the silent re-apply.

Run: `rg -n '[—–]' README.md spex/docs/help.md CHANGELOG.md spex/codex/skills/cc-spex-init/SKILL.md`
Expected: no new matches in the lines you changed.

- [ ] **Step 6: Commit**

```bash
git add spex/codex/skills/cc-spex-init/SKILL.md tests/test_cc_spex_codex_plugin.sh README.md spex/docs/help.md CHANGELOG.md
git commit -m "feat(codex): ask about extensions and security in cc-spex-init like Claude"
```

### Final verification

Run: `make test-codex-plugin test-workflow-setup test-setup-profile`
Expected: all three pass. Then a manual check in Codex (cannot be automated): `$cc-spex-init` in a scratch project shows the question block; `$cc-spex-init --refresh` asks nothing.
