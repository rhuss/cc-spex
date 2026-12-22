---
name: cc-spex-init
description: Install or refresh Spex specification-driven workflows in the current project from the Spex source bundled with the cc-spex plugin. Use when a Codex user asks to initialize Spex, configure Spex extensions or security, or update an existing Spex project through the cc-spex plugin.
---

# Initialize Spex

This plugin bundles the complete Spex source (setup workflow, extensions and
scripts). Initialization runs from that installed copy. Nothing is cloned or
downloaded, and no temporary checkout is created.

A plain `$cc-spex-init` asks which extensions to enable and which security
level to use, the same way the Claude Code init does. `$cc-spex-init --refresh`
re-applies the stored choice without asking.

## Ask about extensions and security

With `--refresh` or `--update`, ask nothing: run the bootstrap without
`--extensions` and `--security` unless the user passed them, so the stored
selection in `.specify/spex.json` is applied (or `recommended` and `safe` when
there is none). Never pass `--refresh` or `--update` to `bootstrap.sh`. In
Codex, `--update` does not upgrade the `specify` CLI; say so in the report
when the user passed it.

Otherwise ask before running the bootstrap, on every run, whether or not
`.specify/spex.json` exists.
Ask only the questions that the user's flags did not answer: `--extensions`
with a list, `recommended` or `all` answers both extension questions, and
`--security` with a level answers the security question. The value
`interactive` answers nothing, so its question is asked.

Ask all remaining questions in one message, using this block (leave out the
parts the flags already answered), and wait for the reply:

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
Stored now: <extensions>; security <level> (answer "keep" to reuse)
Reply like "1 2 4 b".
```

Show the `Stored now:` line only when `.specify/spex.json` exists. Read it with
`jq -c '{extensions, security}' .specify/spex.json` and list the optional
extensions without `spex` (write "none" when there are none).

Accept the reply by number or by name.
Only an explicit "none" empties a group. When the `Stored now:` line is shown,
"keep" keeps the stored extensions of that group (or the stored security
level). If the reply says nothing for a question that was asked, or a part of
it is unclear, ask again for that part only. Never treat a missing answer as
"none": the selection is exact, so it would disable the stored extensions.

Apply the answer:

- Pass the chosen extensions as `--extensions NAME,NAME`. When no optional
  extension is chosen, pass `--extensions spex`.
- Pass the security answer as `--security LEVEL`, mapped as
  Safe to `safe`, Autonomous to `autonomous`, YOLO to `yolo`.
- When `spex-deep-review`, `spex-teams` or `spex-collab` is chosen without
  `spex-gates`, setup enables `spex-gates` as well. Tell the user:
  "**Note:** spex-gates was auto-enabled because <extension> depends on it."

## Run the bootstrap

Resolve the absolute path of `scripts/bootstrap.sh` from this skill
directory. Run it as `sh <absolute path>/scripts/bootstrap.sh [arguments]`
while keeping the working directory at the project root where the user
invoked `$cc-spex-init`. Never
`cd` into the skill or plugin directory, and never clone the cc-spex
repository or download Spex yourself. Pass through the arguments supplied
after `$cc-spex-init`, except `--refresh` and `--update`, and add the
`--extensions` and `--security` values from the answers.

The bootstrap picks the Spex source in this order:

1. `SPEX_SOURCE`, when it is set (an explicit local Spex source).
2. The Spex source bundled with this plugin.

A `./spex` directory in the project is not used on its own, because setup would
run code from a cloned repository. When the bootstrap prints
`NOTE: ./spex looks like a Spex source but is not used`, show that line to the
user. Only when the user asks to set up from it (usually a spex maintainer in
the cc-spex repository), run the bootstrap and `codex-progress.sh` again with
`SPEX_SOURCE=./spex` in front of the command.

If the bootstrap reports that the bundled source is missing or incomplete,
show the error and stop. Do not fall back to cloning or downloading.

If setup stops with `spex-worktrees requires the spec-kit git extension`, show
the message and its fixes: add the git extension (`specify extension add git`)
and run `$cc-spex-init` again, or run `$cc-spex-init` again and choose a
selection that leaves out `spex-worktrees`. Do not disable
`spex-worktrees` by hand.

## Defaults and overrides

The harness is always `codex` unless the user passes `--integration`. Other
harnesses already installed in the project (for example Claude Code) are kept
and refreshed next to it; show the `Harnesses: ...` line in your report.

These defaults apply only to a `--refresh` or `--update` run on a project
without `.specify/spex.json`:

- extensions: `recommended` (`spex-gates,spex-worktrees,spex-deep-review`)
- security: `safe`

With a declaration, such a run applies the project's stored extension
selection and security unchanged. Only values the user passes explicitly
override them. The bootstrap names the stored security level on stderr; when
it prints a `NOTE:` about a security level other than `safe`, show that line
to the user in your report.

Supported overrides:

```text
--integration codex|claude|opencode|auto
--extensions recommended|all|interactive|NAME,NAME
--security safe|autonomous|yolo|interactive
--refresh, --update
```

`interactive` means "ask": the skill asks the question and never passes
`interactive` to `bootstrap.sh`.

The selection is exact: the selected extensions are enabled and every other
optional Spex extension is disabled. `all` enables every optional extension
except `spex-detach`, which is enabled only when named explicitly.

## Codex progress display

Run this step only after the bootstrap succeeded, and only when the effective
integration is `codex` (the default, `--integration codex`, or
`--integration auto` when it resolved to Codex). Skip it when the bootstrap failed or the user passed another
integration. There is no flag for it; the question is asked at most once per
project.

1. Resolve `scripts/codex-progress.sh` from this skill directory as for the
   bootstrap, keep the working directory at the project root, and run
   `sh <absolute path>/scripts/codex-progress.sh check --root "<project root>"`.
2. On `CONFIGURED` or `DECLINED`, say nothing about it and continue with the
   report.
3. On `UNSUPPORTED` (no TOML parser: Python 3.11 or newer is needed), on a
   non-zero exit, or on any other output, do not ask. Mention the error line in
   the report together with a hint that "task progress" can be added by hand
   through the Codex status line and title settings. Then continue with the
   report.
4. On `ASK`, ask the user one yes/no question: "Add spex ship progress (task
   progress) to your Codex status line and terminal title? This edits
   <config path>." The config path is `$CODEX_HOME/config.toml` when
   `CODEX_HOME` is set, otherwise `~/.codex/config.toml`.
5. On yes, run `sh <absolute path>/scripts/codex-progress.sh apply` and request
   escalation for it, because the file is outside the workspace. On exit 0,
   tell the user the change takes effect in a new Codex session. On exit 3 or
   4, show the user the standard output of `apply` (it already contains the
   lines to add and how to add task progress by hand) and continue. When the
   escalation is denied, or the wrapper exits 1 without that output, show the
   output of `sh <absolute path>/scripts/codex-progress.sh snippet` instead and
   continue.
6. On no, run `sh <absolute path>/scripts/codex-progress.sh decline --root "<project root>"`
   and show the hint it prints, even when it exits non-zero. Tell the user that
   the "no" is stored in the project, as `codex_progress` in
   `.specify/spex.json`, so it applies to everyone who uses the project and
   nobody is asked again. To undo it, remove that key from `.specify/spex.json`
   and run `$cc-spex-init` again.

Never edit the Codex configuration yourself; always go through the script.

## Report

After success, report the effective command prefix as `$`, remind the user to
start a new Codex session so generated skills are discovered, and suggest
`$speckit-spex-help`. Do not suggest slash-prefixed Spex commands or claim
that `$speckit-spex-ship` is necessarily the next workflow step.

Stealth mode (spex-detach): when the setup output contains `Stealth mode: ...`,
`Repaired stealth mode: ...` or `WARNING: stealth mode is NOT fully active`
lines, show them to the user verbatim, including the indented path lines below
a warning. Never claim stealth mode is active unless a `Stealth mode: active`
line was printed. A stealth-mode warning never fails setup: report it and
continue.
