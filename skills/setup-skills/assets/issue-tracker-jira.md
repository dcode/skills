# Issue tracker: Jira (`productivity-agent-tools`)

Issues and specs for this repo live in Jira. Use the `jira_*` MCP tools from the `productivity-agent-tools` plugin for
all operations (clients may prefix them with the extension name, e.g. `productivity__jira_*`).

## Project settings

Fill these in when `setup-skills` creates this file (check issue types and fields with
`jira_get_create_fields(project="<PROJECT_KEY>")`, link types with `jira_list_link_types()`):

- **Project key**: `<PROJECT_KEY>`
- **Spec / map issue type**: `Epic` (requires `epic_name`; fall back to `Story` or `Task` if the project has no Epics)
- **Ticket issue type**: `Story` or `Task` (use a sub-task type with `parent` when parenting under a non-Epic issue)
- **Blocking link relation**: `blocks` / `is blocked by` (adjust to the project's wording from `jira_list_link_types`)

## Tooling rules

- **Auth and connection**: call `jira_status` if any `jira_*` tool fails. When the token is missing or rejected, stop
  and ask the user to run `productivity-agent-tools set-token jira` in a terminal; do not retry until they do.
- **Team-visible writes**: `jira_create_issue`, `jira_edit_issue`, `jira_add_comment`, `jira_assign_issue`,
  `jira_transition_issue`, `jira_link_issues`, and `jira_log_work` modify shared Jira data. Confirm what will change
  with the user before calling them, and make each write call once.
- **Dry-run mode**: if a write result says `DRY RUN`, nothing changed in Jira. Tell the user and do not claim the
  update succeeded.
- **Jira wiki markup**: descriptions and comments use Jira wiki markup, not Markdown. Convert skill templates before
  posting:
  - Headings: `h2. Heading`, `h3. Heading`
  - Emphasis and code: `*bold*`, `_italic_`, `{{monospace}}`, `{code:python}...{code}`
  - Lists: `*` for bullets (use `*` for acceptance criteria; Jira wiki has no `- [ ]` checkboxes), `#` for numbered
    items
  - Links and quotes: `[link text|https://url]` (issue keys like `ABC-123` auto-link), `bq. quoted line`
- **Labels**: single tokens with no whitespace (hyphens and colons are allowed, e.g. `ready-for-agent`,
  `wayfinder:map`).

## Conventions

- **Check fields before creating**: call `jira_get_create_fields(project="<PROJECT_KEY>", issue_type="<Type>")` to see
  required fields and allowed values. If the create screen requires a custom field the tool cannot set, report it to the
  user.

- **Create an issue**:
  `jira_create_issue(project="<PROJECT_KEY>", issue_type="<Type>", summary="...", description="...", labels=[...])`.
  When creating an `Epic`, pass `epic_name="..."` (usually the same short title as `summary`).

- **Read an issue**: `jira_get_issue(key="<KEY>", max_comments=10)` (raise `max_comments` when full comment history is
  needed).

- **List / search issues**: call `jira_search` with a JQL query such as:

  ```text
  project = <PROJECT_KEY> AND statusCategory != Done ORDER BY created ASC
  ```

  Common triage filters:
  - Unlabeled: `project = <PROJECT_KEY> AND statusCategory != Done AND labels is EMPTY`
  - By label: `project = <PROJECT_KEY> AND statusCategory != Done AND labels in ("needs-triage", "needs-info")`
  - Saved user views: `jira_list_presets()` and `jira_run_preset(name="...")`

- **Make an issue a child of a parent**:
  - Under an Epic: pass `epic="<EPIC-KEY>"` to `jira_create_issue`, or call
    `jira_edit_issue(key="<CHILD-KEY>", epic="<EPIC-KEY>")` afterwards.
  - Under a Story or Task: create with a sub-task issue type and `parent="<PARENT-KEY>"`.
  - Fallback when neither applies: call
    `jira_link_issues(key="<CHILD-KEY>", relation="relates to", other_key="<PARENT-KEY>")` and put
    `Part of <PARENT-KEY>` at the top of the child description.

- **Blocking**: Jira's native issue links are the canonical, UI-visible blocking relationship. Verify link wordings once
  with `jira_list_link_types()`, then wire edges with `jira_link_issues`:
  `jira_link_issues(key="<BLOCKER-KEY>", relation="blocks", other_key="<BLOCKED-KEY>")` (reads as a sentence: `key`
  `relation` `other_key`). A ticket is unblocked when every issue blocking it is in a Done status
  (`statusCategory = Done`).

- **Check open blockers**: run
  `jira_search(jql='issue in linkedIssues("<KEY>", "is blocked by") AND statusCategory != Done')` (0 rows means
  startable). If the link wording differs or `linkedIssues` is unavailable, read the issue with `jira_get_issue` and
  check its `"is blocked by"` links with `jira_search(jql='key in (<KEYS>) AND statusCategory != Done')`.

- **Comment on an issue**: `jira_add_comment(key="<KEY>", body="...")` in Jira wiki markup.

- **Apply / remove labels**: `jira_edit_issue(key="<KEY>", add_labels=["..."], remove_labels=["..."])`. Existing labels
  stay untouched.

- **Edit fields**: check editable fields and allowed values with `jira_get_edit_fields(key="<KEY>")`, then call
  `jira_edit_issue(key="<KEY>", ...)`. Passing `description` replaces the entire description, so read the issue with
  `jira_get_issue` first before modifying it.

- **Linked pull requests**: `jira_get_issue_pull_requests(key="<KEY>")` lists Bitbucket pull requests linked to the
  issue.

## Claiming

A session that starts work on a ticket claims it as its first write:

1. Assign the ticket to the user: `jira_assign_issue(key="<KEY>", assignee="me")`.
2. Move it to in-progress: call `jira_list_transitions(key="<KEY>")`, then
   `jira_transition_issue(key="<KEY>", transition="<In Progress transition>")` if not already in progress.
3. Record the claiming session: `jira_add_comment(key="<KEY>", body="Claimed by agent session {{<client>:<id>}}")`,
   where `<id>` is whatever the client's resume command accepts (e.g. `goose session --resume`, `claude --resume`).

An in-progress or assigned ticket with a claim comment belongs to that session: resume it rather than re-claiming,
unless the user says the session is dead.

## Closing

Status and resolution change only through workflow transitions. Always call `jira_list_transitions(key="<KEY>")` first
to see valid transition names and whether the transition requires a `resolution`.

- **Done**: post any closing summary with `jira_add_comment`, then call
  `jira_transition_issue(key="<KEY>", transition="<Done transition>", resolution="<Resolution if required>")`.
- **Won't do** (rejected, duplicate, out of scope): add the `wontfix` label via
  `jira_edit_issue(key="<KEY>", add_labels=["wontfix"])`, explain why via `jira_add_comment`, and transition to a
  closed/canceled status with an appropriate resolution (e.g. `Won't Do`, `Won't Fix`, or `Duplicate`, matching
  `jira_list_transitions`).

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/) (`<type>(<optional scope>): <description>`, such as
`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`).

Reference the associated Jira issue key (`<PROJECT_KEY>-<number>`) in a commit footer (trailer) so Jira and Bitbucket
link the commit to the ticket and workflow automations fire:

- Resolving a ticket: `Fixes: <PROJECT_KEY>-<number>` (or `Closes: <PROJECT_KEY>-<number>`,
  `Resolves: <PROJECT_KEY>-<number>`).
- Partial progress: `Refs: <PROJECT_KEY>-<number>`.
- If the team's Jira/Bitbucket workflow requires Smart Commit syntax (e.g. `<PROJECT_KEY>-<number> #close`) or the
  issue key in the subject line, adapt this section during setup.

```text
feat(auth): refresh expired session tokens

Fixes: ABC-123
```

## When a skill says "publish to the issue tracker"

Create a Jira issue in `<PROJECT_KEY>` with `jira_create_issue` (body converted to Jira wiki markup). For a spec from
`to-spec`, create the configured spec issue type (usually an `Epic` with `epic_name`) and apply the `ready-for-agent`
label from `docs/agents/triage-labels.md`.

## When a skill says "fetch the relevant ticket"

Call `jira_get_issue(key="<KEY>")`. Ticket references use Jira keys (`<PROJECT_KEY>-<number>`) from the prompt, branch
name, or commit messages.

## Wayfinding operations

Used by the `wayfinder` skill. The **map** is a single issue (usually an `Epic`) with **child** issues as tickets.

- **Map**: a single issue labeled `wayfinder:map`, holding the Destination / Notes / Decisions so far / Not yet
  specified / Out of scope sections in Jira wiki markup. Create it with `jira_create_issue` (`issue_type="Epic"`,
  `epic_name="..."`, `labels=["wayfinder:map"]`).

- **Child ticket**: an issue parented to the map via `epic="<MAP-KEY>"` (or `parent` / `relates to` per **Make an issue
  a child of a parent**). Label with `wayfinder:<type>` (`wayfinder:research`, `wayfinder:prototype`,
  `wayfinder:grilling`, `wayfinder:task`), never a triage label.

- **Blocking**: native Jira issue links (`blocks` / `is blocked by`); see **Blocking** under Conventions. Wire edges in
  a second pass after creating the tickets so every key exists.

- **Frontier query**: list the map's open, unclaimed children with `jira_search`, then drop any child with an open
  blocker (see **Check open blockers**); first in creation order wins.

  ```text
  # Epic map
  project = <PROJECT_KEY> AND "Epic Link" = <MAP-KEY> AND statusCategory != Done AND assignee is EMPTY ORDER BY created ASC

  # Sub-task map
  project = <PROJECT_KEY> AND parent = <MAP-KEY> AND statusCategory != Done AND assignee is EMPTY ORDER BY created ASC
  ```

- **Claim**: as in **Claiming** above (`jira_assign_issue`, transition to in-progress, and session comment), as the
  session's first write.

- **Resolve**:
  1. Post the answer via `jira_add_comment(key="<KEY>", body="...")`.
  2. Close the ticket as **Done** above (`jira_list_transitions` + `jira_transition_issue`).
  3. Read the map with `jira_get_issue(key="<MAP-KEY>")` and update its description via `jira_edit_issue` to append a
     context pointer (`* [<Ticket title>|<issue URL>]: <one-line gist>`) under `h2. Decisions so far`.

- **Out of scope**: close the ticket as **Won't do** above, then read the map and update its description via
  `jira_edit_issue` to append one line (`* [<Ticket title>|<issue URL>]: <gist and why out of scope>`) under
  `h2. Out of scope`.
