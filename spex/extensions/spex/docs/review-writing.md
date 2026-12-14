# Writing PRs, review comments, and commits

Read the target repository's contributor guidance, PR template, and commit conventions before drafting. Use the user's brief, linked issue or spec, and the changes being submitted as sources. If no source gives a motivation, describe the observable goal.

## PR descriptions

- **Feature.** Open with who needs the change, when, and what they can do now. One sentence is enough for one use case. List distinct use cases when several apply. Follow with short bullets for the main additions a reviewer can see or try.
- **Bug.** Open with what went wrong, what should happen, and what changed. Include the trigger when it helps reproduce the problem.
- **Maintenance.** State the goal and its effect on the project. Mention compatibility or migration details when they matter.

Use the first suitable section of any required repository template for the opening. Say what is ready to review in spec-only and phased PRs. Keep only the context that helps someone review, try, or assess the change. Link to accessible docs, specs, or a review guide for details. Report checks that actually ran when the result helps a reviewer. Skip empty headings, file inventories, and repeated diff details.

**Feature example**

> **Use cases**
>
> - When you switch among many workspaces, keep active work in reach as idle work moves down the sidebar.
> - When you work across machines, see all your active workspaces together.
>
> **Key additions**
>
> - Opt-in activity ordering keeps active workspaces in place and moves idle ones down.
> - Optional archiving clears long-idle workspaces.
> - A separate setting combines active workspaces across machines.

**Bug example**

> Returning to an idle workspace could leave it below the active group. Using it should bring it back. The sidebar now returns it to the active group on its next interaction.

### Screenshots and recordings

When a change is easier to review by seeing it, look for the repository's sandbox, fixture, walkthrough, or capture recipe. Capture the running change with the documented tooling when available. Choose a screenshot for a static change and a short recording for an interaction or animation. Check that the capture shows the intended behavior and contains only material suitable for the target PR.

Keep local captures in a scratch directory. Follow the repository's documented attachment or hosting process, using a supported tool as part of the authorized PR operation. If capture or attachment is unavailable, report the limitation to the author and keep the PR usable with a short try-it command or accessible evidence link when available. Omit local paths and failed or unverified links from the published body. If creation returned an error after an upload attempt, check whether the PR already exists before retrying. Keep the temporary body file until creation succeeds or retrying is finished.

## PR comments

Open with the finding, decision, or outcome. Include the impact, requested action, or verification when useful. Use one bullet per independent point for multi-item updates. A short reply can be one sentence. Link to the review guide or exact discussion when it adds context.

> Clarified that activity returns an idle workspace to the active group. The acceptance scenario now covers that transition.

## Commit messages

Follow the repository's subject format and use a subject that names the change or outcome. Use a short body only for context a reader cannot easily get from the diff, such as motivation, a constraint, or a compatibility consequence. Keep applicable trailers.

```text
fix(sidebar): restore idle workspaces to the active group
```
