# Validate the writing default

1. Run `make test-generated-trees test-codex-plugin test-workflow-setup` from the plugin root.
2. Review a proposed feature PR about an activity-ordered workspace list. Expect two distinct use cases for active work and multi-machine grouping, then key additions. A repository with a recording recipe can demonstrate the sidebar movement.
3. Review a proposed bug PR for a stale workspace that fails to return to the active list upon use. Expect a short observed / expected / fixed opening and only relevant verification.
4. Compare the same change through the detached, spec-only, and phased paths. Expect descriptions scoped to the visible changes and repository-required template structure. Check the no-media and no-label paths preserve useful PR text.
5. Review a revision comment and squash message. Expect the comment to start with the resolution and the commit to explain the reason where the diff cannot. Exercise the drafting stages without posting to a live PR.
