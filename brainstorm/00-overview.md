# Brainstorm Overview

Last updated: 2026-12-14

## Sessions

| # | Date | Topic | Status | Spec | Issue |
|---|------|-------|--------|------|-------|
| 10 | 2026-05-05 | superpowers-wrapping-integration | active | - | - |
| 11 | 2026-05-19 | cc-deck-badge-auto-config | active | - | - |
| 12 | 2026-05-22 | hardening-review-process | active | - | - |
| 15 | 2026-06-08 | opencode-adaptation | idea | - | - |
| 19 | 2026-06-11 | cross-feature-amendments | active | - | - |
| 23 | 2026-06-23 | dual-repo-spec-workflow | active (revisited 2026-06-24, 2026-07-21) | - | - |
| 28 | 2026-07-02 | harness-agnostic-spex | active (revisited 2026-07-08) | - | - |
| 31 | 2026-07-04 | plugin-discovery-fix | parked | - | [#7](https://github.com/rhuss/cc-spex/issues/7) |
| 40 | 2026-07-15 | brainstorm-sync | active | 044 | - |
| 41 | 2026-07-23 | smart-phase-splitting | active | - | - |
| 42 | 2026-07-24 | first-class-codex-plugin | active | - | - |
| 43 | 2026-07-31 | guided-demo (smoke test v4) | ready for spec | - | - |
| 44 | 2026-08-02 | extract-cc-review | active | - | [#50](https://github.com/rhuss/cc-spex/issues/50) |
| 45 | 2026-08-02 | data-pipeline-hygiene | active | - | [#49](https://github.com/rhuss/cc-spex/issues/49) |
| 46 | 2026-10-04 | mechanical-compliance-gate | idea | - | - |
| 47 | 2026-10-09 | guided-walkthrough-pair-testing (supersedes #43) | ready for spec | - | - |
| 48 | 2026-10-11 | walkthrough-runbook | ready for spec | 054 | - |
| 49 | 2026-10-13 | merge-stamp-finish | active | - | - |
| 50 | 2026-10-18 | codex-bundled-init | active | - | [#58](https://github.com/rhuss/cc-spex/issues/58) |
| 51 | 2026-10-26 | codex-ship-progress | ready for spec | - | - |
| 52 | 2026-10-29 | init-permissions-local-settings | active | - | [#62](https://github.com/rhuss/cc-spex/issues/62) |
| 53 | 2026-11-01 | evolve-converge-cascade | active | - | - |
| 54 | 2026-11-02 | detach-mode-at-init | active (revisited 2026-11-04) | 060 (bug fix part) | - |
| 55 | 2026-11-03 | permission-rule-modernize | active | - | - |
| 56 | 2026-11-11 | implement-model-override | active | - | - |
| 57 | 2026-12-12 | small-change-fast-path | active | - | - |
| 58 | 2026-12-14 | codex-init-asks-like-claude | active | - | - |
| 59 | 2026-12-14 | concise-review-writing | active | - | - |
| 60 | 2026-12-17 | worktree-setup-repair | active | - | [#74](https://github.com/rhuss/cc-spex/issues/74) |

## Open Threads

- Superpowers availability detection mechanism (from #10)
- Inline essentials freshness strategy: frozen vs manually refreshed (from #10)
- Category 3 pass-through spec context injection (from #10)
- Badge version comment for future icon set updates (from #11)
- cc-deck CLI binary check (`which cc-deck`) alongside config file detection (from #11)
- `--no-cc-deck` flag on `spex-init.sh` to skip badge configuration (from #11)
- Fix loop test failure interaction with round counter (from #12)
- Spec-anchored validation for specs with implicit verification methods (from #12)
- review-hints.md structure: flat file vs per-language sections (from #12)
- OpenCode variant: separate npm package or `--ai opencode` flag? (from #15)
- Enforcement degradation tolerance: is spex without hooks still spex? (from #15)
- Feature request to OpenCode for `prompt.before` plugin event? (from #15)
- OpenCode `question` tool: does it support multi-select with grouped options? (from #15)
- OpenCode custom tools via plugins as hook workaround? (from #15)
- How to store confirmed amendments between review-spec and finish? (from #19)
- Reliability of entity/API overlap detection via text scanning (from #19)
- Should amendment blocks be machine-parseable or free-form markdown? (from #19)
- Handling concurrent amendments to the same older spec from parallel branches (from #19)
- Should global gitignore also get exclude entries as belt-and-suspenders? (from #23)
- How should brainstorm skill handle archive path when detach is enabled? (from #23)
- Should `spex-detach enable` warn if spec files are already tracked? (from #23)
- Best upstream engagement format for SPECIFY_ROOT proposal: Discussion, Issue, or PR? (from #23)
- Commands neutral-first then specialize for ALL harnesses, or Claude-first then de-specialize? (from #28)
- Delimiter marker approach noise in command files (from #28)
- Testing neutral commands on each harness for acceptable behavior (from #28)
- Is the `source: "./subdir"` field in a cloned repo's marketplace.json supposed to be followed by Claude Code's installer? (from #31)
- Does Claude Code have documentation on how nested plugin sources are resolved? (from #31)
- Would symlinks in option A survive GitHub clone on all platforms (macOS, Linux, Windows)? (from #31)
- Should `--sync` also validate that "active" brainstorms without recent git activity are flagged as potentially stale? (from #40)
- Should the attic directory preserve any index file of its own for historical reference? (from #40)
- Should `--sync` be its own standalone command rather than a flag on the brainstorm skill? (from #40)
- What is the right minimum files-per-phase threshold for merging? (from #41)
- Should file estimation also consider test files, or only production code? (from #41)
- How to handle files shared across phases in the count? (from #41)
- What canonical shared-source layout lets both marketplace manifests package one core without duplicating generated artifacts? (from #42)
- Which Codex project configuration should implement Safe, Autonomous, and bounded-YOLO modes across supported versions? (from #42)
- What finite recovery budget should ship use before declaring a genuine terminal failure? (from #42)
- Should recovery spikes remain in the feature worktree or use disposable experimental worktrees? (from #42)
- Which harness adaptations should be generation-time transforms versus adapter-owned files? (from #42)
- What evidence should be required before Codex Teams graduates from experimental to recommended? (from #42)
- Exact adapter structure for each target harness (from #44)
- Detection mechanism: how cc-spex discovers cc-review presence (from #44)
- Concrete differences between "simplified" fallback and "full" cc-review agents (from #44)
- Whether deep-review trigger hardening (95% threshold gap) belongs in cc-review or cc-spex (from #44)
- Config file location and format for standalone cc-review without `.specify/` directory (from #44)
- CI integration story: how would a bot trigger cc-review on every PR? (from #44)
- Relationship to existing `/review` skill in superpowers (naming collision?) (from #44)
- What format should the spec use to declare constants? (from #45)
- Should the extension command live in spex-gates or a new spex-data extension? (from #45)
- Migration path when upstream presets land (deprecation notice, automatic fallback) (from #45)
- Matrix format for the compliance gate: markdown `Status:` lines or fenced JSON/YAML? (from #46)
- How to stop the agent from touching the verification marker directly? (from #46)
- Compliance gate fail-open or strict by default? (from #46)
- Fallback for specs without numbered FR IDs (from #46)
- Workspace location: `specs/<feature>/.walkthrough/<timestamp>/` vs a top-level ignored dir (from #47)
- Per-step verdicts vs per-scenario only (from #47)
- How to decide a step is "can't run" vs "should delegate for judgment" deterministically (from #47)
- Retention policy for run workspaces (from #47)
- Should ship skip the walkthrough with a "manual walkthrough required" note when no human is present? (from #47)
- "Already verified" in finish: per session or per commit? (from #49)
- Should finish work on the default branch with no feature branch? (from #49)
- Reconcile the 054 walkthrough spec drift before or as part of this change? (from #49)
- Can a Codex plugin manifest point `skills` at a subdirectory, and how does the bootstrap resolve its plugin root? (from #50)
- Should manual `specify extension enable/disable` update `.specify/spex.json`? (from #50)
- One rule for exact selection vs keeping manually disabled extensions across `spex-init.sh` and `setup.yml`? (from #50)
- Do Claude-only files in the Codex plugin cache cause Codex warnings? (from #50)
- Does Codex honor `[tui]` keys from a trusted project's `.codex/config.toml`? (from #51)
- Should Standard permissions also move to `settings.local.json`? (from #52)
- Should a stored `"security": "yolo"` require confirmation before applying for another user? (from #52)
- Should Codex YOLO move out of the project `.codex/config.toml`? (from #52)
- Which anchored rule form matches the absolute-path script invocation? (from #52)
- Should `unrequested` converge findings pause an autonomous ship run at every oversight level? (from #53)
- Should spex-collab `revise` adopt the `SUPERSEDED`/`RETIRED` markers? (from #53)
- Should evolve detect an installed reconcile extension and defer to it, or stay independent? (from #53)
- Contribute spex's flow-back experience to [github/spec-kit#4944](https://github.com/github/spec-kit/issues/4944)? (from #53)
- Layout and sync timing of `spex.json`/constitution in the specs repo (from #54)
- Which hooks trigger the continuous specs-repo mirror: every phase, gate passes only, or file changes? (from #54)
- Should a mirror run delete files added to the specs repo by hand? (from #54)
- Specs-repo commit granularity: one commit per phase, or one running commit per feature? (from #54)
- Migrating existing `<project>/<branch>/` archives to a per-feature layout (from #54)
- Should `brainstorm/` be mirrored on every save, independent of a feature? (from #54)
- How a fresh fork checkout restores the constitution and `spex.json` from the specs repo (from #54)
- How the fork hint checks upstream for `.specify/` when the upstream ref is not fetched (from #54)
- Where should the permission migration live: spex-init.sh refresh path or a reusable helper for #62? (from #55)
- Should the permission migration touch user-level ~/.claude/settings.json? (from #55)
- Should Read stay in the YOLO allow list at all? (from #55)
- Does Claude Code pass a non-Claude model ID in agent frontmatter through to the router unchanged? (from #56)
- Can a Codex agent role select a model or provider outside the default available-models list? (from #56)
- Should standalone `/speckit-implement` also use the implementer model, or only ship? (from #56)
- Implementer config schema: per-harness models, or shared default plus overrides? (from #56)
- Should the generated implementer agent carry extra guardrails for weaker models? (from #56)
- Small-change command name: `small` or `quick`, fitting the neutral vocabulary (from #57)
- Which extension owns the small-change command (from #57)
- Small-change reviewer: review-code without deep review, or a new single-agent prompt? (from #57)
- Small-change run when the project has no detectable test command (from #57)
- Do verify, review-code, finish, walkthrough, detach work on a spec.md-only folder; what do analyze/converge/evolve do? (from #57)
- Small-change batch landing: one branch with N commits, or N branches? (from #57)
- Borrow the sizing gate's XS to XL scale for the size check? (from #57)
- Which PR, comment, and commit authoring points are owned by Spex, and which pass through text from other tools or the repository? (from #59)
- Add finalize-time repair later as belt-and-braces for cases where hooks do fire? (from #60)

## Parked Ideas

- Plugin discovery fix (#31): Plugin marketplace install resolves plugin source incorrectly for nested plugin structures.
  Reason: Needs upstream Claude Code documentation or bug confirmation before proceeding.
