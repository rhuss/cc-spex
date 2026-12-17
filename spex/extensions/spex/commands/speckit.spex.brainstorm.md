---
description: "Refine rough ideas into executable specifications through collaborative questioning, alternative exploration, and incremental validation. Use --sync to archive completed brainstorm documents."
---

# Brainstorming Ideas Into Specifications

Help turn rough ideas into clear, agreed-upon feature descriptions through natural collaborative dialogue. The output is a brainstorm document capturing the problem, approaches considered, and the decision, ready for formal specification.

**Maintenance:** Use `--sync` to scan the brainstorm directory, detect completed/implemented brainstorms, and archive them to `brainstorm/attic/`. See [Sync Process](#sync-process).

**Key Principle:** Brainstorming explores WHAT to build and WHY. The formal spec (via `/speckit-specify`) and implementation planning come after.

**Idea Inbox:** On startup, check `brainstorm/idea-inbox.md` for accumulated review ideas and offer them as brainstorm seeds (see step 3). After creating a brainstorm document from inbox items, remove consumed entries (see step 8). When invoked after a review discussion that contained deferred-idea signals ("out of scope", "worth considering later", "design tension", "follow-up", "for a future PR"), also mention that ideas can be added to the inbox manually.

<HARD-GATE>
Do NOT invoke any implementation skill, write any code, scaffold any project, create spec files, or take any implementation action during brainstorming. Brainstorming ends with a decision and a brainstorm document, not a spec. Reading and exploring the project are fine and expected.
</HARD-GATE>

<HARD-GATE>
## Command Namespace: Use the correct prefixes

spex extension commands use the `speckit-spex-*` prefix (e.g., `/speckit-spex-brainstorm`).
speckit core commands use the `speckit-` prefix (e.g., `/speckit-specify`, `/speckit-plan`).

Commands like `/spex:specify`, `/spex:plan`, `/spex:implement`, `/spex:tasks` DO NOT EXIST.
</HARD-GATE>

## Argument Handling

**`--sync` flag**: If the arguments contain `--sync`, execute only step 1 (Initialize spec-kit) from the checklist below, then skip steps 2-10 and jump directly to the [Sync Process](#sync-process) section. The sync process is a separate workflow for archiving completed brainstorm documents.

## Checklist

You MUST create a task for each of these items and complete them in order:

1. **Initialize spec-kit** - ensure specify CLI and project are set up
2. **Explore project context** - check files, specs, constitution, recent commits
3. **Check idea inbox** - check `brainstorm/idea-inbox.md` for accumulated ideas from reviews, offer as brainstorm seeds
4. **Check for related brainstorms** - scan `brainstorm/` for existing docs on similar topics, offer to update or create new
5. **Ask clarifying questions** - only when the answer would change what gets built and nothing already answers it; one at a time, why first, grounded in what the project and earlier answers already tell you; play back your understanding as it forms
6. **Lay out the approaches** - in a message of their own: the 2-3 that survive, grounded in the project, with trade-offs and your recommendation
7. **Reach agreement** - confirm the chosen approach and scope with the user
8. **Write brainstorm document** - persist session summary to `brainstorm/NN-topic-slug.md`, optionally create GitHub/GitLab issue. If seeded from inbox items, remove consumed entries from `brainstorm/idea-inbox.md`
9. **Update overview** - create or refresh `brainstorm/00-overview.md` with index, open threads, parked ideas
10. **Transition** - offer next steps

## Process Flow

```dot
digraph brainstorming {
    "Initialize spec-kit" [shape=box];
    "Explore project context" [shape=box];
    "Check idea inbox" [shape=box];
    "Related brainstorm exists?" [shape=diamond];
    "Ask clarifying questions\n(play back as you go)" [shape=box];
    "Lay out 2-3 approaches" [shape=box];
    "User chooses approach?" [shape=diamond];
    "Write brainstorm document\n(+ optional issue)" [shape=box];
    "Update overview" [shape=box];
    "Offer next steps" [shape=box];
    "Done" [shape=doublecircle];

    "Initialize spec-kit" -> "Explore project context";
    "Explore project context" -> "Check idea inbox";
    "Check idea inbox" -> "Related brainstorm exists?";
    "Related brainstorm exists?" -> "Ask clarifying questions\n(play back as you go)" [label="no, or user chooses new"];
    "Related brainstorm exists?" -> "Ask clarifying questions\n(play back as you go)" [label="yes, user chooses update"];
    "Ask clarifying questions\n(play back as you go)" -> "Lay out 2-3 approaches";
    "Lay out 2-3 approaches" -> "User chooses approach?";
    "User chooses approach?" -> "Ask clarifying questions\n(play back as you go)" [label="needs more exploration"];
    "User chooses approach?" -> "Write brainstorm document\n(+ optional issue)" [label="agreed"];
    "Write brainstorm document\n(+ optional issue)" -> "Update overview";
    "Update overview" -> "Offer next steps";
    "Offer next steps" -> "Done";
}
```

## Prerequisites

Spec-kit must be initialized before brainstorming. If `.specify/` directory does not exist, tell the user to run `/spex:init` first and stop.

## The Process

### Understanding the idea

**Check context first:**
- Review existing specs (if any) in `specs/` directory
- Check for constitution (`.specify/memory/constitution.md`)
- Review recent commits to understand project state
- Look for related features or patterns
- Scan `brainstorm/` directory for existing brainstorm documents (triggers revisit detection, see step 4 in checklist)
- Check if `brainstorm/idea-inbox.md` exists and has entries (triggers inbox seed offering, see step 3 in checklist)
- When the user pointed at something (an issue, an inbox entry, a spec, a handoff, files, an earlier conversation), read it and the code or material it connects to. Keep reading until you can explain how the relevant parts work today and what this change would touch.
- Never ask what the project or the user's context already answers, or reopen what they have already decided.

**Check idea inbox (step 3):**

After exploring project context, check if `brainstorm/idea-inbox.md` exists and contains entries:

1. If the file does not exist or is empty (only the `# Idea Inbox` header), skip — proceed with normal flow.
2. If entries exist, parse them by `### ` headings. Each entry has metadata fields (Source, Date, Reference, Summary) and a blockquote context snippet.
3. Group entries by theme slug (the `### ` heading text).
4. Present the inbox items to the user grouped by theme:

   - header: "Ideas from code reviews"
   - multiSelect: true
   - Each theme becomes an option with the theme slug as label and the entry's Summary as description. If multiple entries share the same theme slug, combine their summaries.
   - Include a "Start fresh" option to skip all inbox items

5. If the user selects one or more themes:
   - Use the selected entries' Summary and Context fields to pre-fill the problem framing for the brainstorm session
   - Track which theme slugs were selected (needed for consumption in step 8)
   - Skip the normal "what do you want to brainstorm?" question — the inbox provides the seed

6. If the user selects "Start fresh" or no items:
   - Proceed with the normal brainstorm flow unchanged
   - Inbox items remain untouched

**Assess scope before deep-diving:**
- Before asking detailed questions, assess scope: if the request describes multiple independent subsystems (e.g., "build a platform with chat, file storage, billing, and analytics"), flag this immediately. Don't spend questions refining details of a project that needs to be decomposed first.
- If the project is too large for a single spec, help the user decompose into sub-projects: what are the independent pieces, how do they relate, what order should they be built? Then brainstorm the first sub-project through the normal design flow. Each sub-project gets its own spec, plan, and implementation cycle.

**Your first message:**

Move the work forward with one of these:

- **They have already said what they want** (a detailed request, an issue, an inbox entry, a spec): aim for about 200 words for the whole message. Echo the request back in your own words so they can see whether you have its shape: what they want, who it is for, and why, as far as they have said. Add what you found that bears on it: how the relevant parts work today and what the change would touch. If you found something they may not have considered that would change what they are asking for or how it has to be built (a constraint, a conflict, a cheaper path), say so plainly. End with one line inviting corrections. Then:
  - If they have not told you why they want it, even if you can guess, ask about that: one open question in their own terms, with nothing to pick from.
  - If they have told you why, and their request and the project leave open something whose answer would change what gets built, ask about the one that would change it most. When its choices can be named, sketch each concretely, with what it trades off and which you would pick.
  - If nothing like that is open, there is one sensible way: end with a short design (the approach, a line on why the others do not fit, and the brainstorm summary in a few lines) and ask them to approve it. Their approval covers the approach and the summary: write the brainstorm document as approved.
- **They have not:** one open question, in their own terms, about the biggest thing the request leaves unsettled. Say why you are asking: what the answer would change about what gets built.

Brainstorming is always invoked explicitly here, so do not offer to skip the questions. End there; the process shows itself.

**Ask questions to refine:**
- Ask a question only when the answer would change what gets built and neither the request nor the project answers it. Otherwise, state your call and your reason as a proposal they can correct, and move the work forward. Process steps are your calls (looking further, how to show something): do them and say so. The spex choices this command defines (inbox seeds, related brainstorms, issue creation, next steps) stay with the user.
- Only one question per message. If a topic needs more exploration, break it into multiple questions.
- **Get them describing.** Until you know why they want it, ask open questions with no example answers attached. Their own words carry intent that your options cannot. Once you know why, when a decision has choices you can name, sketch each concretely, with what it trades off and which you would pick. When they say "just guess" or "what do you think?", propose something concrete.
- **Make every question specific** to their project and what they have told you. Build each question on their last answer or on something you found, so it helps them think through a consequence or a case they may have missed. When the reason is not already plain, say what the answer would change. A proposal they can correct, plus your reason for it, often beats a question.
- Use plain language, pitched just a little above where the user is. Match their vocabulary and never use process jargon or quote this command at them.
- **Ground to cover** (territory, not a script; never read these out as questions): what kind of thing this is and what makes it special; why now, and what success looks like to them; goals, non-goals, and anti-goals (what would make this a failure even if it technically works); prior art they have seen elsewhere, loved or hated; current state (what exists now, what they have tried); dependencies and integrations; the details they care about.
- Knowing the kind of thing being built does not tell you why the user wants it. When purpose or intended use is missing, ask about that before proposing approaches.
- **How it gets made.** Read from how they talk which choices about platform, language, libraries, or tooling they want to make. Someone who raises the how or asks about trade-offs wants the options with your pick. Someone who talks about outcomes is handing you the how: make those calls and state each in a line. Choices they own become constraints in Key Requirements. When there is existing work, build on what it already uses. Anything you fill in goes into the document as your proposal with your reason, never as something they agreed to. Everything else about the how stays with the plan phase.
- **Do recon.** Once you have a bit of grounding and looking further would help, go look: deeper into the codebase, their own files and data, or the web. Say what you looked for and what you found.
- **Show, don't tell.** When seeing would help more than reading (a screen, a layout, a CLI output, a document they will look at), sketch it in text: a few lines of what they would see.

**Play it back as you go:**
As soon as you understand one part well enough to describe it (what it is for and who it serves, say, or how one piece should behave), describe that part back in about 200-300 words, then return to questions about the next part. Playback and questions alternate through the conversation; the last chunk covers whatever is left. Only what they said goes in as theirs. Anything you filled in goes in as your proposal, with your reason. If a chunk describes something they will look at, put a text sketch next to the description. End each chunk by asking what is wrong or missing, and incorporate their answer before treating that part as settled. When the request already supplies purpose and constraints, reflect that understanding instead of asking the same questions again. Laying out the approaches comes after this, not before.

**Remember:** You're exploring WHAT needs to happen, not HOW it will be implemented.

### Laying out the approaches

Once you understand what they want, and before you write anything up, put the ways of building it in a message of its own:
- Come up with several real alternatives and drop the weak ones, including any that work against why they want it and any the existing project rules out.
- Sketch the two or three that remain concretely enough to picture. Ground each in what the project actually does and say what it trades off (complexity, maintainability, user impact).
- Lead with your recommendation and say why, then ask which way they want to go. If they have handed you the how, say you will go with your pick instead.
- When there is genuinely one sensible way, say so in that message and explain why the others do not fit; the summary for approval comes in the next one. Still record the alternatives you dropped in the brainstorm document.

This is about how it gets built at the level of approach, not implementation detail. "Cache the result" versus "recompute on every request" belongs here; "use Redis for caching" does not.

**Questions to explore:**
- What are the core requirements vs. nice-to-have?
- What are the error cases and edge conditions?
- How does this integrate with existing features?
- What are the success criteria?

### Reaching agreement

Once the user picks an approach, confirm the scope:
- Summarize what's in scope and out of scope
- Confirm key requirements and constraints
- Note any open questions that the spec phase should resolve

This is the decision point. The brainstorm document captures this agreement. Approval covers what you showed them: "sounds good" to the idea is not a choice of an approach they have not seen laid out.

### Transition: next steps

After the brainstorm document is written and overview updated, {harness:interactive-choice}:

- header: "Next steps"
- multiSelect: false
- Options:
  - "Specify step-by-step (/speckit-specify)": "Create a formal spec interactively, then plan and implement in separate steps"
  - "Ship autonomously (/speckit-spex-ship)": "Run the full pipeline (specify, plan, implement, review) with configurable oversight. Best for small to mid-sized features."
  - "Done for now": "Stop here. The brainstorm document is saved for later."

{harness:interactive-choice-must} Do NOT output the options as text and wait for a free-form reply.

If the user chooses "Specify step-by-step": invoke `/speckit-specify` with the brainstorm document as context. When the `spex-worktrees` extension is enabled, prepare the feature worktree first, so the main checkout never switches branches:

```bash
WORKTREES_ENABLED=$(jq -r '.extensions["spex-worktrees"].enabled // false' .specify/extensions/.registry 2>/dev/null)
```

If `WORKTREES_ENABLED` is `true`:

1. Derive the short name from the brainstorm file name: drop the number prefix and the extension, lowercase it, and turn anything other than letters and digits into hyphens (`brainstorm/07-comment-threads.md` becomes `comment-threads`).
2. From the main checkout, run the command below. Pass the short name in single quotes, and never splice the brainstorm title or other free text into it (backticks or `$(...)` would run):
   ```bash
   .specify/extensions/spex-worktrees/scripts/spex-worktree.sh prepare --short-name '<short-name>'
   ```
3. On exit code 1 or 2, show the `ERROR:` lines and **stop**. Do not fall back to running `/speckit-specify` in the main checkout.
4. Otherwise run `cd '<path>'` with the path from the last output line (`cd <abs-path>`), and show any `NOTICE:` line. The directory name is provisional (`.pending-<short-name>-<random>`): the branch does not exist yet, and the `after_specify` finalize hook renames the directory after it.
5. Invoke `/speckit-specify` from inside the worktree, passing the brainstorm content (read it before the `cd`; an uncommitted brainstorm file does not exist in the worktree) and telling it to pass the same short name to `speckit.git.feature`, so the branch gets a matching name. Do not set `GIT_BRANCH_NAME`. Its `before_specify` worktree hook finds the prepared worktree and continues without a warning. When its finalize hook prints a new `cd` line, the session follows it into the renamed directory. If `/speckit-specify` then fails before the feature branch exists, roll back as described in `speckit.spex-worktrees.manage`, Action: Prepare, Step 4 (hand the flow state back to the main checkout, then remove the prepared worktree).

The brainstorm file itself stays in the main checkout. It is not copied or committed into the worktree.

If the user chooses "Ship autonomously": before invoking ship, {harness:interactive-choice} to pick the oversight level, which controls how and when the pipeline stops for questions:

- header: "Oversight"
- multiSelect: false
- Options:
  - "Smart (Recommended)": "Auto-fix clear-cut review findings, pause on ambiguous ones (design, API, requirement interpretation) and blockers"
  - "Always ask": "Pause on every review finding and ask clarification questions interactively. Most control, slowest."
  - "Never ask": "Auto-fix everything that can be fixed, pause only on blockers (failing tests, security issues, contradictions)"

{harness:interactive-choice-must} Do NOT output the options as text and wait for a free-form reply.

Then invoke `/speckit-spex-ship` with the brainstorm document path and the matching flag: `--ask smart`, `--ask always`, or `--ask never`.

If the user chooses "Done for now": end the session.

## Brainstorm Document Structure

Each brainstorm session produces a structured summary document. The document uses this format:

```markdown
# Brainstorm: [Topic]

**Date:** YYYY-MM-DD
**Status:** active | parked | abandoned | spec-created
**Issue:** <URL> *(optional, present when a GitHub/GitLab issue was created)*

## Problem Framing
[What problem is being explored and why it matters. What success looks like, and what would make this a failure even if it technically works (non-goals, anti-goals)]

## Approaches Considered

### A: [Approach Name]
- Pros: ...
- Cons: ...

### B: [Approach Name]
- Pros: ...
- Cons: ...

## Decision
[What was chosen and why, or "Parked: [reason]" if no decision was reached]

## Key Requirements
[Core requirements agreed during brainstorming, to feed into the spec. Constraints the user chose to own (platform, language, libraries) go here. Mark anything you proposed rather than they stated as your call, with the reason]

## Open Questions
- [Unresolved question that the spec phase should address]
```

**Status values:**

Terminal states (sync will propose for attic):
- `spec-created` - a spec was created from this brainstorm (include spec path)
- `abandoned` - session stopped, idea is not being pursued
- `completed` - idea was fully realized outside the spec workflow
- `resolved` - the problem this brainstorm addressed has been resolved
- `decided` - a decision was reached and documented elsewhere

Non-terminal states (sync will keep in main directory):
- `active` - session completed, idea is being pursued
- `parked` - session stopped intentionally, idea may be revisited
- `draft` - session is still being written
- `idea` - raw idea captured, not yet explored

## Overview Document Structure

The `brainstorm/00-overview.md` file provides a navigable index of all brainstorm sessions:

```markdown
# Brainstorm Overview

Last updated: YYYY-MM-DD

## Sessions

| # | Date | Topic | Status | Spec | Issue |
|---|------|-------|--------|------|-------|
| 01 | YYYY-MM-DD | topic-slug | spec-created | 0003 | - |
| 02 | YYYY-MM-DD | topic-slug | active | - | [#42](url) |
| 03 | YYYY-MM-DD | topic-slug | parked | - | - |

## Open Threads
- [Thread description] (from #NN)
- [Thread description] (from #NN)

## Parked Ideas
- [Idea description] (#NN)
  Reason: [why parked]
```

## Revisit Detection

**When:** During step 4 of the checklist (after checking idea inbox).

**How:**
1. Check if `brainstorm/` directory exists. If not, skip local scan (no prior local brainstorms).
2. List all `NN-*.md` files in `brainstorm/` (excluding `00-overview.md`).
3. Extract topic slugs from filenames (the part after the number prefix).
4. **Sibling specs repo scan** (when spex-detach is enabled with `archive.path` configured):
   ```bash
   DETACH_CONFIG=".specify/extensions/spex-detach/spex-detach-config.yml"
   if [ -d ".specify/extensions/spex-detach" ]; then
     ARCHIVE_PATH=$(yq -r '.archive.path | select(. != null)' "$DETACH_CONFIG" 2>/dev/null)
     if [ -n "$ARCHIVE_PATH" ] && [ -d "$ARCHIVE_PATH/brainstorm" ]; then
       # Scan sibling repo's brainstorm/ for NN-*.md files
       # Include matches alongside local brainstorm matches
     fi
   fi
   ```
   Include sibling repo documents in the match results. When presenting matches, indicate the source (local vs. sibling repo) so the user knows which location the document is in.
5. Compare the current brainstorm topic against all collected slugs (local + sibling) using keyword overlap.
6. If a related brainstorm document is found, present options to the user:
   - **Option A: "Create new document"** - session produces a new numbered file
   - **Option B: "Update existing"** - session appends a new dated section to the existing document (if the document is in the sibling repo, write the revisit section there)

**If "Update existing" is chosen:**
At session end, instead of creating a new file, append a new section to the existing document:

```markdown

---

## Revisit: YYYY-MM-DD

### Updated Problem Framing
[How understanding has evolved]

### New Approaches Considered
...

### Updated Decision
...

### Open Threads
- [New or updated threads]
```

Then update the overview to reflect any status or thread changes.

## Writing the Brainstorm Document

**When:** Step 7 of the checklist (after reaching agreement).

You MUST write the brainstorm document at session end. This step is NOT optional.

**Procedure:**

1. **Determine output directory** (spex-detach aware):
   ```bash
   BRAINSTORM_DIR="brainstorm"

   # Check if spex-detach is enabled and has an archive path
   DETACH_SCRIPT=".specify/extensions/spex-detach/scripts/spex-detach.sh"
   if [ -n "$DETACH_SCRIPT" ] && [ -x "$DETACH_SCRIPT" ] && "$DETACH_SCRIPT" is-enabled 2>/dev/null; then
     DETACH_CONFIG=".specify/extensions/spex-detach/spex-detach-config.yml"
     ARCHIVE_PATH=$(yq -r '.archive.path | select(. != null)' "$DETACH_CONFIG" 2>/dev/null)
     if [ -n "$ARCHIVE_PATH" ] && [ -d "$ARCHIVE_PATH" ]; then
       BRAINSTORM_DIR="$ARCHIVE_PATH/brainstorm"
       echo "spex-detach: writing brainstorm to project-specs repo at $BRAINSTORM_DIR"
     else
       # Auto-detect sibling *-specs directory and suggest as archive.path
       for candidate in ../*-specs; do
         if [ -d "$candidate" ]; then
           echo "NOTE: Detected sibling specs repo at $candidate. Set archive.path in .specify/extensions/spex-detach/spex-detach-config.yml to use it for brainstorm archiving."
           break
         fi
       done
     fi
   fi

   mkdir -p "$BRAINSTORM_DIR"
   ```

   Use `$BRAINSTORM_DIR` instead of `brainstorm/` for all subsequent file operations in this section.

2. **Detect next number** by scanning existing files:
   ```bash
   ls brainstorm/[0-9][0-9]-*.md 2>/dev/null
   ```
   Use `max_existing_number + 1`. If no files exist, start at 01. Do NOT gap-fill (if 01 and 03 exist, next is 04).

3. **Generate topic slug**: Derive from the brainstorm topic. Lowercase, hyphens, 2-4 words.
   Example: "user authentication system" becomes `auth-system`

4. **Determine status**:
   - If the user chose to park the idea: `parked`
   - If the user abandoned early: `abandoned`
   - Otherwise: `active`

5. **Write the document** using the Brainstorm Document Structure defined above.

6. **Offer issue creation** (only for `active` status, skip for parked/abandoned):

   Detect platform from git remote:
   ```bash
   REMOTE_URL=$(git remote get-url origin 2>/dev/null || true)
   ```

   Determine platform:
   - If URL contains `github.com`: PLATFORM=github, CLI=`gh`
   - If URL contains `gitlab.com` or `gitlab.`: PLATFORM=gitlab, CLI=`glab`
   - Otherwise: skip issue creation (no prompt shown)

   If a platform was detected, verify the CLI is available:
   ```bash
   command -v $CLI >/dev/null 2>&1
   ```

   Read the brainstorm label from the collab extension config (if it exists):
   ```bash
   COLLAB_CONFIG=".specify/extensions/spex-collab/collab-config.yml"
   BRAINSTORM_LABEL=$(yq -r '.labels.brainstorm // "brainstorm"' "$COLLAB_CONFIG" 2>/dev/null)
   BRAINSTORM_LABEL=${BRAINSTORM_LABEL:-brainstorm}
   ```

   If the CLI is available, present options to the user:
   - header: "Create issue?"
   - multiSelect: false
   - Options:
     - **"Yes, create $PLATFORM issue"**: "Create an issue with the brainstorm content on $PLATFORM"
     - **"No, local document only"**: "Keep only the local brainstorm file"

   If the user chooses yes:

   Handle fork detection (prefer `upstream` remote for issue creation):
   ```bash
   REPO_FLAG=""
   if git remote | grep -qx upstream 2>/dev/null; then
     UPSTREAM_REPO=$(git remote get-url upstream 2>/dev/null | sed 's|.*github\.com[:/]||; s|\.git$||')
     [ -n "$UPSTREAM_REPO" ] && REPO_FLAG="--repo $UPSTREAM_REPO"
   fi
   ```

   Create the issue (the body is the brainstorm document content):

   **Title format**: Use conventional commit format. Derive the type from the brainstorm content:
   - New functionality: `feat: <short description>`
   - Bug fix: `fix: <short description>`
   - Refactoring: `refactor: <short description>`
   - Documentation: `docs: <short description>`

   For GitHub:
   ```bash
   ISSUE_URL=$(gh issue create $REPO_FLAG \
     --title "<type>: <short description>" \
     --label "$BRAINSTORM_LABEL" \
     --body "$ISSUE_BODY" 2>&1)
   ```

   For GitLab:
   ```bash
   ISSUE_URL=$(glab issue create \
     --title "<type>: <short description>" \
     --label "$BRAINSTORM_LABEL" \
     --description "$ISSUE_BODY" 2>&1)
   ```

   If label creation fails (label does not exist), retry without `--label` and warn.

   On success, append `**Issue:** <ISSUE_URL>` to the brainstorm document header (after the Status line) using the Edit tool.

7. **Remove consumed inbox entries** (only if the session was seeded from inbox items AND the brainstorm document status is `active`):

   If the brainstorm session was seeded from one or more inbox items (selected in step 3 of the checklist) AND the brainstorm document was written with status `active` (a decision was reached), remove the consumed entries from `brainstorm/idea-inbox.md`. If the session was `parked` or `abandoned`, leave inbox items untouched — the idea was not fully explored and should remain available for future brainstorming.

   - For each consumed theme slug, use the Edit tool to remove the `### <theme-slug>` heading and its entire content block (all lines from the heading through to the next `### ` heading or end of file).
   - If all entries are consumed, leave the file with just the `# Idea Inbox` header and description line.
   - If only some entries are consumed, leave the remaining entries intact.
   - Commit the inbox update together with the brainstorm document.

   If the session was NOT seeded from inbox items (user chose "Start fresh" or inbox was empty), skip this step.

8. **Commit the brainstorm document**:
   ```bash
   git add brainstorm/NN-topic-slug.md
   # Also stage inbox changes if entries were consumed
   [ -f brainstorm/idea-inbox.md ] && git add brainstorm/idea-inbox.md
   git commit -m "Add brainstorm: [topic]

   Assisted-By: 🤖 Claude Code"
   ```

## Updating the Overview

**When:** Step 9 of the checklist (immediately after writing the brainstorm document).

You MUST update the overview after every brainstorm document write or update. This step is NOT optional.

**Procedure:**

1. **If `brainstorm/00-overview.md` does not exist**, create it.
   If `brainstorm/` exists but `00-overview.md` is missing, regenerate it from all existing documents.

2. **Always regenerate by scanning all documents** (idempotent full rebuild):
   - List all `NN-*.md` files in `brainstorm/` (excluding `00-overview.md`)
   - For each file, extract: number, date, status, spec reference, issue URL (from header metadata)
   - For each file, extract all items under `## Open Questions`
   - For each file with status `parked`, collect the idea and reason

3. **Build the overview** using the Overview Document Structure defined above:
   - Sessions table: one row per document, sorted by number (include Issue column, use `-` when no issue exists)
   - Open Threads: aggregated from all documents, tagged with source `(from #NN)`
   - Parked Ideas: collected from all `parked` documents

4. **Write `brainstorm/00-overview.md`** with the rebuilt content.

5. **Commit the overview update**:
   ```bash
   git add brainstorm/00-overview.md
   git commit -m "Update brainstorm overview

   Assisted-By: 🤖 Claude Code"
   ```

## Incomplete Session Handling

**When:** The user stops the brainstorm before reaching agreement.

**Zero-interaction guard:** If the session had no meaningful interaction (no approaches explored, no clarifying questions answered beyond the initial topic), do NOT prompt to save. Simply end the session without creating any artifacts.

**For sessions with meaningful interaction** (approaches were discussed, questions were answered):

Present to the user: **"Save this brainstorm session?"**

- **Option A: "Save as parked"** - Write the document with status `parked`, update overview
- **Option B: "Save as abandoned"** - Write the document with status `abandoned`, update overview
- **Option C: "Discard"** - Do not create any brainstorm document, do not update overview

If the user chooses to save, follow the "Writing the Brainstorm Document" and "Updating the Overview" procedures above.

## Sync Process

The sync process archives completed brainstorm documents to `brainstorm/attic/`, keeping the main directory focused on active and parked ideas. It is triggered by the `--sync` flag and replaces the normal brainstorm flow entirely.

### Step 1: Scan Documents

1. **Check directory exists**: If `brainstorm/` does not exist or contains no `.md` files, report "No brainstorm documents found" and exit cleanly.

2. **List all documents**: List all `.md` files in `brainstorm/`, excluding:
   - `00-overview.md` (the index file)
   - `idea-inbox.md` (the idea inbox)
   - Any files inside `brainstorm/attic/` (already archived)

3. **Parse each document**: For each file, extract:
   - **Filename**: The full filename (e.g., `09-traits-to-extensions.md`)
   - **Number**: The numeric prefix for numbered files (`NN-*.md` pattern). For unnumbered files (no `NN-` prefix), set number to `null`
   - **Slug**: For numbered files, the portion after the number prefix (e.g., `traits-to-extensions`). For unnumbered files, the full filename minus `.md` (e.g., `sdd-showcase-projects`)
   - **Status**: Parse the `**Status:**` field from the document header. Use regex pattern `^\*\*Status\*\*:\s*(.+)$` on the first 20 lines. Extract only the first word as the canonical status (e.g., from `**Status:** abandoned (superseded by #24)`, extract `abandoned`). Normalize to lowercase. If no Status field is found, default to `active`

### Step 2: Build Spec Index

1. **Check specs directory**: If `specs/` does not exist, skip spec cross-referencing entirely (skip Steps 2, 3, and 4) and proceed to Step 5 (Classification) using only document status fields.

2. **Index spec directories**: List all directories in `specs/`. For each directory:
   - Extract the number prefix (e.g., `016` from `016-traits-to-extensions`)
   - Extract the slug (e.g., `traits-to-extensions`)
   - Store as a spec entry with `number` and `slug`

### Step 3: Slug Token Matching

For each brainstorm document, attempt to find a matching spec using token overlap:

1. **Split slugs**: Split both the brainstorm slug and each spec slug on hyphens to produce token lists
2. **Count shared tokens**: Find the intersection of tokens between the brainstorm and spec
3. **Match criteria**: A match is found if:
   - At least 2 shared tokens exist, OR
   - The brainstorm slug is a complete substring of the spec slug, OR
   - The spec slug is a complete substring of the brainstorm slug
4. **Record match**: When a match is found, record the spec number and set `match_source` to `slug`. If multiple specs match the same brainstorm document, prefer the spec with the most shared tokens. If still tied, prefer the spec with the highest number (most recent). Record only the best match.

**Examples of matches**:
- `rename-to-cc-spex` matches `rename-to-cc-spex` (4 shared tokens)
- `traits-to-extensions` matches `traits-to-extensions` (3 shared tokens)
- `smoke-test-v2` matches `smoke-test-rethink` (2 shared tokens: smoke, test)

**Examples of non-matches**:
- `spec-evolution` does not match `smoke-test-rethink` (0 shared tokens)

### Step 4: Overview Table Spec Column Parsing

1. **Read overview**: If `brainstorm/00-overview.md` exists, read it and locate the Sessions table (the table under `## Sessions`)
2. **Parse rows**: For each row in the Sessions table, extract:
   - Brainstorm number (first column, the `#` field)
   - Spec number from the Spec column (e.g., `024` or `-` for no spec)
3. **Supplement matches**: For any brainstorm document that was not matched by slug in Step 3, check if the overview table provides a spec number mapping. If so, record the match with `match_source` set to `overview`

### Step 5: Classification

For each brainstorm document, determine the action:

1. **Terminal states** (propose for attic): `spec-created`, `abandoned`, `completed`, `resolved`, `decided`
   - Set `action` to `attic`

2. **Keep states**: `active`, `parked`, `draft`, `idea`
   - If a spec match was found (from Step 3 or Step 4) AND the status is `active`, `draft`, or `idea` (not `parked`):
     - Set `inferred_status` to `spec-created`
     - Set `action` to `attic`
     - This document will be annotated with "(inferred)" in the confirmation table
   - Otherwise: set `action` to `keep`

3. **No status**: Documents with no parseable Status field default to `active` with action `keep`

4. **Unknown status**: Any status value not listed in the terminal or keep sets above defaults to `keep`. Warn the user: "Unknown status '[value]' for [filename], keeping in main directory."

### Step 6: Interactive Confirmation

Present the sync summary to the user using {harness:interactive-choice}:

1. **Build summary text**: Include a count of documents scanned and how many are proposed for archival. List the documents that will be kept (action = `keep`) with their status in the question text, so the user can see the full picture.

2. **Build options**: Each attic candidate becomes a pre-selected option:
   - **Label**: The document filename (e.g., `09-traits-to-extensions.md`)
   - **Description**: Status information, e.g., `spec-created -> attic` or `active -> attic (inferred: spec-created, matched spec 016)`
   - Pre-select all attic candidates by default

3. **Present choice**:
   - header: "Brainstorm Sync: Archive to attic?"
   - multiSelect: true
   - All attic candidates as pre-selected options
   - Include a "Cancel" option (not pre-selected) to abort the entire sync

4. **Handle response**:
   - If the user selects "Cancel" or deselects all items: exit cleanly with no changes
   - Otherwise: proceed with the selected items only

{harness:interactive-choice-must} Do NOT output the options as text and wait for a free-form reply.

### Step 7: Execute File Moves

1. **Create attic directory**: If `brainstorm/attic/` does not exist, create it:
   ```bash
   mkdir -p brainstorm/attic
   ```

2. **Move confirmed files**: For each confirmed attic candidate:
   - Check if the file already exists in `brainstorm/attic/`. If so, skip this file and warn the user: "Skipping [filename]: already exists in attic"
   - Otherwise, move using git: `git mv "brainstorm/<filename>" "brainstorm/attic/<filename>"`
   - If `git mv` fails for any file, stop processing immediately. Report which files were successfully moved and which failed. Do NOT proceed to Step 8 (overview update) or Step 9 (commit). Inform the user they can run `git checkout -- brainstorm/` to undo all staged moves, or manually resolve the failed move and re-run `--sync`.

3. **Handle empty result**: If all files were skipped due to conflicts, report "No files moved" and exit cleanly (no overview update, no commit)

### Step 8: Update Overview

After moving files, rebuild `brainstorm/00-overview.md` using the same idempotent full-rebuild procedure defined in the "Updating the Overview" section above. Since the attic'd files are no longer in `brainstorm/`, the rebuild naturally excludes them from the Sessions table, Open Threads, and Parked Ideas sections.

If `brainstorm/00-overview.md` does not exist, create it from scratch using the rebuild procedure. If the `brainstorm/` directory contains no remaining documents after the sync (all were moved to attic), write a minimal overview with empty sections.

### Step 9: Commit Changes

Stage and commit all sync changes in a single commit:

```bash
# Stage only sync-related changes (git mv already stages moved files)
git add brainstorm/attic/
git add brainstorm/00-overview.md
git commit -m "chore(brainstorm): sync - archive N documents to attic

Assisted-By: 🤖 Claude Code"
```

Where `N` is the number of files actually moved (not counting skipped files).

After the commit, the sync process is complete. Exit without offering the normal brainstorm transition options.

## Key Principles

- **Look before you ask** - Never ask what the project or the user's context already answers
- **One question at a time** - Don't overwhelm with multiple questions
- **Ask only what changes the build** - Otherwise state your call as a proposal they can correct
- **Why first, then named choices** - Ask openly until you know why they want it; after that, sketch nameable choices with trade-offs and your pick
- **Say your defaults out loud** - A default they never heard is one they could not reject; mark it as your call in the document
- **YAGNI ruthlessly** - Remove unnecessary features from all specs
- **Explore alternatives** - Always lay out 2-3 approaches, in a message of their own, before settling
- **Be flexible** - Go back and clarify when something doesn't make sense
- **Separate WHAT from HOW** - Focus on requirements and outcomes, not implementation
- **Brainstorm, don't specify** - The formal spec comes later via `/speckit-specify` or `/speckit-spex-ship`

## Common Pitfalls

**Don't:**
- Write spec files during brainstorming
- Include implementation details ("use Redis for caching")
- Run review gates (that's for the specify phase)
- Skip exploring alternatives
- Rush past clarifying questions
- Invoke implementation skills

**Do:**
- Focus on requirements and behavior
- Specify WHAT, defer HOW
- Explore multiple approaches
- Capture the decision and reasoning
- Note open questions for the spec phase
- Write the brainstorm document

## Red Flags

| Thought | Reality |
|---------|---------|
| "I'll offer a menu of what they might want" | Options steer. Until you know why, ask them to describe it. |
| "Which one?" (with a choice I could name) | Sketch the options with trade-offs and recommend one. |
| "I'll ask where to put this / whether to look further" | Process steps are your calls. Do them and say so. |
| "The project probably answers this, but I'll ask to be safe" | Read it. Never ask what the context already answers. |
| "I'll fill in sensible defaults" | Good. Say them out loud and mark them as yours in the document. A default they never heard is one they could not reject. |
| "I've answered their questions, so I'll write the document" | Lay out the approaches first, in a message of their own, and let them pick (or, when nothing was open from the start, in your first message's short design). |
| "I should explain the process first" | Ask your question. The process shows itself. |
| "They said 'sounds good' to the idea" | Approval covers what you showed them. An approach they have not seen laid out is not chosen. |
| "This is small, I'll skip the document" | The brainstorm document is the handoff to specify. Write it. |

## Example Flow

```
User: I want to add a comment system to the blog

You: I'm using speckit-spex-brainstorm to refine this idea.

[Reads the post model, the templates, and existing specs; finds a static build and no user accounts]

Posts are rendered at build time and there are no user accounts, so comments need somewhere to live and a way to show up without a rebuild. If this is mainly so readers can react to a post, a small form and a small store are enough; if you want ongoing discussion, threading and notifications pull in a lot more. What do you want a reader to be able to do after they finish a post?

User: Reply to the post and to each other, but keep it simple.

You: Replies to replies can nest forever, which gets hard to read on a blog. One level (replies to a top-level comment) keeps threads flat and is what most blogs do. Would one level be enough, or do you have a case in mind that needs deeper nesting?

User: One level is fine.

You: Here is what I have so far.

[200-300 words: readers comment with name, email, and text; replies nest one level under a parent; newest first. Marked as my proposals with reasons: markdown in comment text, no moderation in the first version.]

What is wrong or missing?

User: That's right. Markdown yes, moderation can wait.

You: Two ways to build this that fit the static build:

A) A small comments service the page fetches on load. Comments appear immediately; adds a runtime dependency.
B) Pull comments from a hosted store at build time. No runtime dependency; comments appear only after the next build.

I recommend A, because you want readers to see their comment right away. Which way do you want to go?

User: A

You: [Writes brainstorm/NN-comments.md, updates the overview]

I've saved this as a brainstorm document. How would you like to proceed?

A) Specify step-by-step (/speckit-specify)
B) Ship autonomously (/speckit-spex-ship)
C) Done for now

User: B

You: Which oversight level should ship use?

A) Smart (Recommended): auto-fix clear findings, pause on ambiguous ones
B) Always ask: pause on every finding
C) Never ask: pause only on blockers

User: A

[Invokes /speckit-spex-ship brainstorm/NN-comments.md --ask smart]
```

Had the user picked A (Specify step-by-step) with `spex-worktrees` enabled, the handoff would first run `spex-worktree.sh prepare --short-name 'comments'` from the main checkout, `cd` into the printed (provisional) worktree path, and only then invoke `/speckit-specify` there with the brainstorm content and the same short name. Its finalize hook would then rename the directory to the branch name, for example `.claude/worktrees/058-comments`.
