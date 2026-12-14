---
runbook_version: 1
feature: 062-concise-review-writing
status: drafted
mode: light
steps_total: 3
step_results: pending,pending,pending
drafted_at: e964e31
drafted_fingerprint: 9fa1c3380225dcc72b22170c708069f0554ef429f8245afd295f29c90fa0c3c5
tested_at:
tested_fingerprint:
updated: 2026-12-14
---

# Try it: Concise PR, comment, and commit writing

<!-- runbook-status -->
> **Status:** drafted · 0 of 3 steps · Mode: light · Drafted at e964e31 · 2026-12-14
<!-- /runbook-status -->

## What you're testing

Preview one PR as its author and reviewer. Start with a feature that orders workspaces by activity, consider how to show it, then draft a bug follow-up and summarize the review outcome. Preview drafts locally without pushing or posting.

## Test environment

No fixtures are needed. Start an agent session in the project checkout and use the drafting sections in the canonical Spex commands. The examples below supply the change context.

## Steps

### Step 1 of 3: Draft a workspace-order PR (US1)

**Why this step:** A reviewer should see the situations the feature helps with and the key additions immediately.

**Do:**

1. Ask the agent to read the “Drafting a new PR body” section in `spex/extensions/spex/commands/speckit.spex.submit.md` and prepare a preview without running submit.
2. Give it this brief: the workspace sidebar now groups active work at the top and can archive long-idle work. A separate setting combines active workspaces across machines.
3. Ask it to draft both a regular implementation description and a spec-only version using the “Offer Spec PR” section in `spex/extensions/spex-collab/commands/speckit.spex-collab.reviewers.md`.

**What you should see:** Both versions open with the separate use cases for staying focused and working across machines. The regular PR names the key additions. The spec-only version states what is proposed and what is ready to review.

**If you see something else:** If the draft opens with settings, timer internals, or a guide link, check whether a repository template requires that order. With the default template, the opening belongs to the use cases.

**Result:**

### Step 2 of 3: Choose evidence for the sidebar change (US2)

**Why this step:** Motion in the sidebar is easier to assess in a short recording.

**Needs:** Step 1.

**Do:**

1. Tell the agent the project documents a seeded workspace sandbox and a screen recording tool. Ask it what it would show and where it would attach the evidence, without running a capture.
2. Tell it the recorder is unavailable and ask it to adapt the draft.

**What you should see:** The first answer describes a short recording of a workspace moving to the idle group and returning when used. The second keeps the PR usable with a runnable sandbox command if one was supplied. It avoids claiming a video exists.

**If you see something else:** A guessed command or local video path is not a usable reviewer link. Verify the project's actual instructions and make the draft reflect what the reviewer can access.

**Result:**

### Step 3 of 3: Explain the bug and review outcome (US3)

**Why this step:** The PR, comment, and commit should each give their reader enough context to act.

**Needs:** Step 2.

**Do:**

1. Give the agent this bug brief: returning to an idle workspace should move it back to the active group, but it stays idle until restart. The fix reclassifies the workspace on its next interaction.
2. Ask it for a bug PR opening and a proposed review reply after a reviewer requests coverage for keyboard interaction and that coverage is added.
3. Ask it to read the commit guidance in `spex/extensions/spex/commands/speckit.spex.finish.md` and draft a commit subject and any necessary body.

**What you should see:** The bug PR starts with the observed behavior, expected behavior, and fix. The reply leads with the added keyboard coverage. The commit subject describes the restored behavior and its body, if present, adds information the diff cannot supply.

**If you see something else:** Look for a generic “updated tests” reply, a repeated file inventory, or missing expected behavior. Compare the draft with the relevant authoring point and repository conventions.

**Result:**

## Not covered here

Live PR creation and media upload require the target repository and its capture tools. These steps preview the wording and choose evidence without publishing.

## Coverage

US1 covers use-case and bug openings and review scope. US2 covers evidence choice and unavailable-tool behavior. US3 covers the review reply and commit subject and body.

## Results
