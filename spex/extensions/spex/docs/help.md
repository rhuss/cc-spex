                          spex Quick Reference

WORKFLOW

     ┌──────────┐      ┌──────────┐      ┌──────────┐
     │   IDEA   │─────▶│   SPEC   │─────▶│   PLAN   │
     └──────────┘      └──────────┘      └──────────┘
           │                │                   │
           │  /speckit-spex-brainstorm  /speckit-specify    /speckit-plan
           │                │                   │
           │    ┌───────────┤                   │
           │    │  OR       │                   │
           │    ▼           ▼                   ▼
           │  ┌──────┐  ┌──────────┐      ┌──────────────┐
           │  │ SHIP │  │  REVIEW  │      │  REVIEW PLAN │
           │  └──┬───┘  └──────────┘      └──────────────┘
           │     │   (auto via spex-gates hooks)    (auto via spex-gates hooks)
           │     │                                 │
           │     │   /speckit-spex-ship                    │
           │     │   (chains all                   ▼
           │     │    stages)              ┌──────────┐
           │     │                         │IMPLEMENT │
           │     │                         └──────────┘
           │     │                                 │  /speckit-implement
           │     │                                 ▼
           │     │                         ┌──────────┐
           │     │                         │  SUBMIT  │
           │     │                         └──────────┘
           │     │                        /speckit-spex-submit
           │     │                                 │
           │     │                            (PR review)
           │     │                                 │
           │     │                                 ▼
           │     │                         ┌──────────┐
           │     │                         │  FINISH  │
           │     │                         └──────────┘
           │     │                        /speckit-spex-finish (verify + land)
           │     │                                 ▼
           │     │                         ╔══════════╗
           │     └────────────────────────▶║ COMPLETE ║
           │                               ╚══════════╝
           │                                   ▲
           │                            ┌──────┴─────┐
           │                            │   EVOLVE   │ /speckit-spex-evolve
           │                            └────────────┘
           │                                   ▲
           └───────────────────────────────────┘
                       (when drift detected)


SPEC-KIT COMMANDS (core workflow)

  /speckit-specify     Create or update feature specification
  /speckit-plan        Generate implementation plan from spec
  /speckit-tasks       Generate dependency-ordered tasks from plan
                       TIP: Run /clear after tasks before implementing
                       to free context for the implementation phase
  /speckit-implement   Execute tasks from the implementation plan
  /speckit-checklist   Generate a custom checklist for the feature
  /speckit-clarify     Identify underspecified areas in the spec
  /speckit-analyze     Cross-artifact consistency and quality analysis
                       NOTE: After an evolve, findings about SUPERSEDED/
                       RETIRED items or their completed tasks are expected
                       and not actionable.
  /speckit-github-taskstoissues  Convert tasks into GitHub issues
                       (spec-kit github extension: specify extension add github)
  /speckit-constitution   Create or update project constitution


BUILT ON
  Superpowers (Jesse Vincent): Process discipline, TDD, verification,
                                anti-rationalization patterns
  Spec-Kit (GitHub):            Specification templates, artifacts,
                                `specify` CLI
  spex adds:                    Spec-first enforcement, compliance
                                scoring, drift detection, evolution


spex EXTENSIONS (quality gates for spec-kit commands)

  Extensions inject automated quality gates into the spec-kit workflow
  via lifecycle hooks. Enable them with `specify extension enable <name>`.

  spex-gates extension:
    /speckit-specify  → auto-runs spec review + constitution check
    /speckit-plan     → auto-runs spec review before planning,
                        plan review + task generation after,
                        commits spec artifacts, offers spec PR
    /speckit-implement → verifies spec package before starting,
                         runs code review + verification after
    review-code gate  → includes spec-declared constants drift check
                        when spec has a ## Constants section.
                        Detects value mismatches, missing constants,
                        and multi-file consolidation issues.

  spex-teams extension (experimental):
    /speckit-implement → parallel task execution via Claude Code
                         Agent Teams with spec guardian review

  spex-deep-review extension:
    /speckit-spex-review-code → When cc-review is installed, delegates to
                        cc-review for enhanced review (6 agents + external
                        tools like CodeRabbit, Copilot, Codex). When
                        cc-review is absent, runs simplified built-in
                        review (6 agents, fix loop, no external tools).
                        Auto-fixes Critical/Important findings (up to 3
                        rounds), writes review-findings.md.
                        Fix loop runs project test suite after each round
                        (auto-detected or configured via test_command).
                        Correctness agent detects swallowed errors.
                        Test-quality agent cross-refs spec acceptance
                        scenarios against test verification methods.
                        Notable findings captured to brainstorm/idea-inbox.md.
                        Agent leaderboard with MVP after every run.
                        Layer comparison (checkpoint vs final) in ship mode.
                        Project hints via .specify/review-hints.md.
                        Combines with spex-teams for parallel execution.
                        Optionally includes CodeRabbit, Copilot, + Codex CLIs.
                        Flags: --no-external, --no-coderabbit, --no-copilot, --no-codex
                               --external, --coderabbit, --copilot, --codex

  spex-worktrees extension:
    /speckit-specify  → creates the worktree FIRST (provisional name
                        .claude/worktrees/.pending-<short-name>-<random>),
                        then the branch and spec inside it; finalize renames
                        it to .claude/worktrees/<branch>. The main
                        checkout never switches branches. The session stays
                        in the worktree (also done by ship and the brainstorm
                        handoff). Needs the git extension. After upgrading,
                        run /spex:init --refresh to register the new hook.
    /speckit-spex-worktrees-manage → list, finish, or cleanup worktrees
                        (prepare/finalize run as specify hooks, adopt moves
                        an old-flow feature branch into a worktree, also a
                        branch with an exact name that a worktree was
                        prepared for, repair
                        copies the spex setup into a manually created one
                        when the context hook warns it is missing)
                        Default location: .claude/worktrees/ (inside project)
                        Override: worktrees.base_path in worktree-config.yml

  spex-collab extension:
    /speckit-tasks    → auto-generates REVIEWERS.md, offers [Spec] PR
    /speckit-implement → smart phase split: estimates file count, skips
                         prompt for small features (< file_threshold),
                         merges adjacent small phases for large features
                         (before hook)
    /speckit-spex-collab-phase-manager → PR creation + REVIEWERS.md updates per phase
                                         After spec PR: suggests triage with /loop command
                                         After spec triage: gate check recommends same-PR or split
                                         After impl push: suggests triage (deep-review first if enabled)
    /speckit-spex-collab-revise   → revise spec from PR feedback, cascade plan/tasks
    /speckit-spex-collab-reconcile → scan code against revised tasks, produce delta
    Triage moved to cc-review plugin. Install cc-review for PR comment
                                    triage: github.com/rhuss/cc-review

  spex-detach extension (opt-in, disabled by default):
    Stealth mode: hides spec artifacts from git via .git/info/exclude.
    Spec files stay on disk for normal workflows but never appear in
    commits, PRs, or git status. Archives to sibling repo at finish time.
    /speckit-spex-detach-detach  → enable/disable stealth mode, archive specs,
                                   or check detach status
                                   Subcommands: enable, disable, archive, is-enabled,
                                   verify (check with git, changes nothing)
    Setup with spex-detach selected writes the exclude entries, verifies
    them with git and prints "Stealth mode: active (verified: ...)", or a
    "WARNING: stealth mode is NOT fully active" block naming every path git
    still sees (for example tracked files), or when the check cannot run.
    An unreadable detach config is reported ("Stealth mode: cannot read
    ...") and the default paths are used. A refresh keeps the detach
    config byte for byte (no merge with newer template defaults) and adds
    missing entries ("Repaired stealth mode: added ...").
    /speckit-spex-brainstorm     → when enabled + archive.path configured,
                                   writes brainstorm docs to project-specs repo.
                                   Scans sibling repo brainstorm/ for revisit
                                   detection. Suggests sibling *-specs dirs
                                   when archive.path is unconfigured.

  Triage lifecycle (spex-collab):
    After spec PR  → flow state: triage-spec, suggest /loop with delay notice
    After triage   → gate check: comment count vs split_threshold (default 100)
                     Below threshold: offer [Spec + Impl] title update
                     Above threshold: recommend separate impl PR(s)
    After impl PR  → flow state: triage-impl, suggest /loop with delay notice
    Status line    → T badge: ○ pending, ▶ active, ✓ complete
    Config         → phases.file_threshold (20): min estimated files to
                       propose multi-phase split. Below threshold, single
                       phase is used silently. Set to 0 to always propose.
                     → triage.split_threshold (100), triage.loop_interval ("5m")
                     in .specify/extensions/spex-collab/collab-config.yml


spex COMMANDS (helpers and configuration)

  /spex:init                  Initialize spec-kit + configure extensions and permissions
                                Writes the choice to .specify/spex.json
                                --refresh: update templates; re-applies .specify/spex.json
                                           when present (else keeps extension state);
                                           rewrites legacy Bash(*), Read(*), Edit(*),
                                           Write(*) allow rules to bare tool names
                                --update: upgrade specify CLI and refresh
                                          (includes the permission rule migration)
                                Every run copies edited core templates in
                                .specify/templates/ to .specify/templates/overrides/
                                before specify init --force resets them ("Preserved:")
                                Settings in .specify/extensions/*/*-config.yml are
                                kept too (for example copilot: false), also those
                                of git when setup has to install it again
                                Codex and Claude Code can share a project: every
                                harness already installed is kept and refreshed, and
                                the harness in .specify/spex.json stays the default
                                ("Harnesses: codex (default), claude")
                                --clear: reset status line state (and the marker of
                                         an interrupted evolve)
                                6.x: delegates to setup.yml workflow when specify >= 0.7.4
                                     Any harness: specify workflow run spex/setup.yml
                                     Inputs: -i "integration=auto" -i "extensions=all"
                                Selections are exact: selected extensions are enabled,
                                all other optional spex extensions are disabled.
                                "all" = every extension except spex-detach (name it to
                                enable it). Setup names every extension it changed
                                (after a direct workflow run:
                                sh spex/scripts/spex-setup-report.sh).
                                Without the git extension, a selection with
                                spex-worktrees is refused before anything changes.
                                Lost hooks of the git extension are restored
                                ("NOTE: restored the hooks ..."), and so are the
                                lost folders of extensions, with default settings.
  $cc-spex-init               Codex: install or refresh spex from the Spex source bundled
                                with the cc-spex Codex plugin (no clone, no download).
                                A ./spex directory in the project is used only with
                                SPEX_SOURCE=./spex
                                --extensions recommended|all|interactive|NAME,NAME
                                --security safe|autonomous|yolo|interactive
                                --integration codex|claude|opencode|auto (default codex)
                                --refresh|--update
                                Asks about extensions and security (like /spex:init);
                                --refresh or --update reuses .specify/spex.json
                                After setup, asks once per project whether to add
                                "task progress" to the Codex footer and terminal title
                                (edits ~/.codex/config.toml or $CODEX_HOME/config.toml;
                                a "no" is stored as codex_progress in .specify/spex.json
                                and applies to everyone who uses the project; remove
                                that key and run $cc-spex-init again to be asked again)
  /speckit-spex-worktrees-manage  List active worktrees, finish, cleanup, or repair
                                (repair copies the spex setup into a manually
                                created worktree the context hook warned about)
  /speckit-spex-brainstorm    Rough idea into formal spec (interactive dialogue)
                                Checks brainstorm/idea-inbox.md for review seeds
                                Flags: --sync (archive completed brainstorms to attic)
  /speckit-spex-ship          Autonomous full-cycle pipeline (brainstorm to completion)
                                Requires: spex-gates + spex-deep-review extensions
                                Flags: --ask always|smart|never,
                                       --resume [--ask <level>], --start-from <stage>
                                Worktree: created before specify if spex-worktrees
                                enabled; main checkout stays on its branch
                                8 stages, then completion prompt (submit PR / merge / stop)
  /speckit-spex-walkthrough   Try the feature with a tutorial-style RUNBOOK.md
                                Testability check first: one line, no files, when nothing
                                can be tried by hand (--force overrides)
                                Each step says why, the exact command, and what you should see
                                Co-pilot session: run it yourself (clipboard) or let the agent
                                run it with full expected-versus-actual output
                                Light mode (quick fixtures) and full mode (slow/remote, tiered consent)
                                Writes RUNBOOK.md; advisory (never hard-blocks)
                                Flags: --draft (draft only, used by ship), --force [what to try],
                                       <feature> (run a drafted runbook later)
  /speckit-spex-submit        Push and create PR for team review
                                Flags: --watch
                                --watch: monitor CI after PR, auto-fix failures,
                                         triage comments (if spex-collab enabled)
  /speckit-spex-finish        Verify + walkthrough gate + squash + merge/keep (land the code)
                                Flags: --no-verify, --no-walkthrough, --skip-archive
                                Runs verification first and stops on failure.
                                Then reads the runbook status; offers to run or resume it when
                                not passed, squashes commits, merges or keeps.
                                When spex-detach enabled: archives specs to sibling repo and
                                preserves the spec dir back to main before removing the worktree
  Ship drafts a runbook at the end of the pipeline (/speckit-spex-walkthrough --draft),
    so the feature can be tried later from the merged branch.
  /speckit-spex-review-spec   Check spec quality and completeness
  /speckit-spex-review-plan   Validate plan coverage, task quality, red flags
  /speckit-spex-gates-review-code  Check code compliance against spec
                                (includes spec-declared constants drift check)
  /speckit-spex-gates-verify  Verification only (finish runs it first)
                                Writes COMPLIANCE.md; a script compares it
                                with the spec and decides
  /speckit-spex-evolve        Reconcile spec/code drift. Once tasks are
                              complete, flow-back: mark old requirements
                              SUPERSEDED by <ID> / RETIRED, add dated revision
                              notes, then /speckit-converge appends remaining
                              work (tasks.md stays append-only; never
                              regenerated). A requirement-changing session
                              resets the C/S/P/R review gates and marks the
                              walkthrough stale (WT ⟳). Persistence model
                              (constitution): flow-back (default),
                              flow-forward, or living-spec.
  /speckit-spex-clear         Clear stuck state, dismiss status line, remove the marker
                                of an interrupted evolve (it would skip reviews for
                                up to 2 hours)
  /speckit-spex-help          This quick reference

CLOSING OUT A FEATURE (after review passes)

  Two paths to land your code:

  PR path (collaborative review):
    1. /speckit-spex-submit          Push and create PR for team review
       /speckit-spex-submit --watch  Same, plus monitor CI and triage comments
    2. (PR review and approval happen externally)
    3. /speckit-spex-finish          Verify + walkthrough gate + squash + merge/keep

  Direct merge path (solo or small fixes):
    1. /speckit-spex-finish          Verify + walkthrough gate + squash + merge/keep

  /speckit-spex-submit verifies code, commits outstanding changes,
  creates (or pushes to) a PR with spec-linked body and REVIEWERS.md.
  Watch mode polls CI, auto-fixes failures, and triages review comments.

  /speckit-spex-finish first runs /speckit-spex-gates-verify and stops
  before squash or merge if any gate fails (it skips the run when a pass is
  already recorded for the current code, and then prints when, at which
  commit and for which feature that pass was recorded). It then checks the walkthrough
  gate (runs it if needed, skips if already completed at current commit;
  a drafted runbook can also be skipped and marked done, recording every
  step as skipped, which does not count as passed),
  squashes all commits into one with a conventional commit message, and
  merges to main with worktree cleanup, or keeps the branch.
  Use --no-verify to skip verification and --no-walkthrough to skip the
  walkthrough gate.

  Compliance gate: verify writes one row per requirement (IMPLEMENTED or
  MISSING) to specs/<feature>/COMPLIANCE.md. A script compares the rows with
  spec.md, counts them and is the only one that records a verification.
  Without a result, or without numbered requirements in the spec, it warns.
  SPEX_COMPLIANCE_STRICT=1 turns these two warnings into a failure.

  Commit reminder: a git commit on a feature branch whose spec has a
  tasks.md, carrying code (not only specs/docs) and with no verification
  recorded for the current code, gets a one-time reminder per session to
  run /speckit-spex-gates-verify. Commits on main or other non-feature
  branches never trigger it. The reminder looks at the checkout that the
  commit goes to, also for "git -C <dir> commit" and "cd <dir> && git
  commit". A recorded verification counts only for exactly the same code,
  including executable bits. Records made by an older spex version, and
  walkthrough results from it, count as out of date. After an update of spex,
  refresh the project first (/spex:init --refresh, in Codex $cc-spex-init
  --refresh), then verify again: the project's own copy of the scripts
  writes the record.

  Extensions are managed via the specify CLI:
    specify extension enable <name>    Enable an extension
    specify extension disable <name>   Disable an extension
  Manual toggles do not update .specify/spex.json and are reset on the next
  refresh. To change the selection, re-run setup with -i "extensions=..."
  (or $cc-spex-init --extensions ... in Codex).


IDEA INBOX (brainstorm/idea-inbox.md)

  Captures out-of-scope ideas from code reviews for future brainstorming.

  How ideas enter:
    Triage (auto, user-gated)     Step 15 groups deferred/rejected findings by
                                  theme. Themes with 2+ findings are offered
                                  for capture via multi-select prompt.
    Deep review (auto)            Notable findings (design observations, not
                                  bugs) are appended automatically after review.
    Manual                        Edit brainstorm/idea-inbox.md directly. Use
                                  the entry format below.

  Entry format:
    ### theme-slug
    - **Source**: triage | deep-review | conversation
    - **Date**: 2026-06-29
    - **Reference**: #42 or branch-name
    - **Summary**: Brief description
    > Context excerpt from the review

  How the inbox is drained:
    /speckit-spex-brainstorm      Checks inbox on startup, presents items
                                  grouped by theme. Select items to explore
                                  or "Start fresh" to skip.
    On brainstorm completion      Consumed entries are removed from the inbox
                                  (only when session status is "active", not
                                  parked or abandoned).
    Manual removal                Delete the ### block from the file.

  Quick actions:
    cat brainstorm/idea-inbox.md  See what's queued
    /speckit-spex-brainstorm      Explore and drain inbox items
    Edit the file directly        Add or remove entries manually


PR TITLE CONVENTIONS

  Feature Name [Spec]              Spec-only PR for review
  Feature Name [Spec + Impl]       Spec + implementation (single phase)
  Feature Name [Spec + Impl (1/3)] Multi-phase implementation

  Labels (auto-applied, configurable in collab-config.yml):
    spex/spec           Spec under review
    spex/spec-approved  Spec approved, ready for implementation
    spex/implement      Implementation in progress
    Set labels.enabled: false to disable


MULTI-AGENT SUPPORT

  spex works across Claude Code, Codex CLI, and OpenCode.
  Unified setup: specify workflow run spex/setup.yml
  Codex plugin:  $cc-spex-init (runs setup from the bundled spex source)
  Enforcement adapts to each agent's hook API.

  Agent detection priority:
    1. Environment variables (CLAUDE_PROJECT_DIR, CODEX_SESSION_ID)
    2. Directory presence (.claude/, .codex/, .opencode/)
    3. --ai value from .specify/init-options.json

  Per-agent adapters (configured by setup workflow):
    Claude Code  Statusline, permissions in .claude/settings.json
    Codex CLI    Python hooks in .codex/hooks.json + AGENTS.md
    OpenCode     TypeScript plugin in .opencode/plugins/ + AGENTS.md

  Ship progress outside Claude Code (no spex status line):
    Codex        Banner line after every stage change, pause, failure,
                 resume and completion, e.g.
                 🧬 ship 🔨 implement ▓▓▓▓▓▓▓░░ 7/8 🧠
                 plus an eight-stage checklist (update_plan). With the
                 opt-in from $cc-spex-init, footer and title show Tasks n/8.
                 Manual: run /statusline and /title, add "task progress".
    OpenCode     Banner line only.
    Source:      spex-ship-state.sh progress (BANNER and PLAN lines)

  Command adaptation (spex-adapt-commands.sh):
    Extension commands use harness-neutral vocabulary by default.
    During setup, the adapt-commands step transforms them using
    per-harness mapping tables in spex/scripts/adapters/<harness>/.
    Unified {harness:key} token syntax:
      Inline:  {harness:key}           single-phrase replacement
      Block:   {harness:key}...{/harness:key}  multi-line section replacement
    Blocks are processed first, then inline tokens. Leftover markers
    trigger post-adaptation warnings.

    Text that several harnesses share is stored once in
    spex/scripts/adapters/shared-fragments.json. A token value refers to
    it as {shared:name}.

    Mapping tables (v2.0.0 schema, "tokens" object):
      spex/scripts/adapters/claude/command-map.json   (full)
      spex/scripts/adapters/codex/command-map.json    (proof-of-concept)
      spex/scripts/adapters/opencode/command-map.json  (full)

    Preview changes:
      ./spex/scripts/spex-adapt-commands.sh --dry-run claude .specify/extensions spex/scripts/adapters
    Debug per-marker trace:
      ./spex/scripts/spex-adapt-commands.sh --debug --dry-run claude .specify/extensions spex/scripts/adapters

  Shared enforcement logic lives in spex/scripts/hooks/shared/.
  All adapters call the same POSIX shell functions for gate decisions.

  Extensions degrade gracefully:
    spex-gates, spex-collab     Full functionality on all agents
    spex-teams                  Sequential fallback (no parallel)
    spex-worktrees              Manual git worktree commands
    spex-deep-review            Single-session sequential review


BACKPRESSURE CONFIGURATION (.specify/extensions/spex/spex-config.yml)

  implement:
    test_between_tasks: true     # Run tests after each task (default: true)
                                 # Set false to skip inter-task checkpoints
    review_checkpoints: true     # Mid-impl correctness reviews at 1/3 and 2/3
                                 # Requires spex-deep-review, min 3 tasks
                                 # Set false to skip mid-implementation reviews
  watch:
    timeout_minutes: 30          # Max watch duration (default: 30)
    poll_interval_seconds: 60    # CI polling interval (default: 60)

  Per-task test checkpoints run during ship Stage 6 (implement).
  Test command auto-detected: Makefile (test-fast, then test), package.json,
  go.mod, pytest, cargo. Verify always runs the complete suite.
  Mid-impl review checkpoints at 1/3 and 2/3 (requires spex-deep-review, 3+ tasks).
  Agent leaderboard with MVP shown after every deep review run.
  At the end of the pipeline, ship presents a choice: submit PR, merge directly, or stop.
  The walkthrough is now a gate inside /speckit-spex-finish (not a pipeline stage).
  Watch mode runs during /speckit-spex-submit (with --watch flag).
  Watch monitors CI, auto-fixes failures (max 2 attempts), and triages
  review comments when spex-collab is enabled.


COMMON MISTAKES (do NOT use these)

  /spex:specify   ✗  Does not exist → use /speckit-specify
  /spex:plan      ✗  Does not exist → use /speckit-plan
  /spex:tasks     ✗  Does not exist → use /speckit-tasks
  /spex:implement ✗  Does not exist → use /speckit-implement
  /spex:brainstorm ✗  Old name → use /speckit-spex-brainstorm
  /spex:ship       ✗  Old name → use /speckit-spex-ship
  /spex:evolve     ✗  Old name → use /speckit-spex-evolve
  /spex:traits    ✗  Removed → use `specify extension enable/disable`

  Rule: spex commands use /speckit-spex-* prefix (brainstorm, review, evolve).
        Spec-kit commands use /speckit-* prefix (specify, plan, implement).

OPTIONAL TOOLS

  yq  Reads extension config files (.specify/extensions/*/*.yml). Without it spex uses defaults
      and prints one warning, so settings such as copilot: false have no effect.
      Install: brew install yq | winget install MikeFarah.yq | https://github.com/mikefarah/yq
