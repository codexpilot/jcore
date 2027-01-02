# JCore discussions and decisions

Add a dated entry for each topic or update its existing entry. Keep earlier decisions visible when they change. Dates below indicate when the discussion was recorded.

## Agent instructions and project history

**Recorded 2027-01-02 · Agreed for AIX, JCore and MJUX**

We need to resume a discussion on another device and reach the same conclusions from a fresh checkout. Rules hidden in a single tool's local state cannot provide that history. Keep these rules in both [AGENTS.md](../AGENTS.md) and [.claude/CLAUDE.md](../.claude/CLAUDE.md).

- **Use [main only](../.claude/NO_BRANCHES.md).** Do not create or publish branches. Preserve local work. Commit and push only with user authorization.
- **Follow the [current contract](../.claude/NO_LEGACY.md).** Retire old behavior and change affected callers together. Parallel legacy paths would leave consumers on different contracts. Move existing data forward once when necessary.
- **Document every discussion and decision in the repository.** Keep the question, options, reasoning, outcome and open issues even when no code changes. Store supporting material here so a handoff requires no chat transcript or agent cache. Record cross-repository effects in each affected log.

**How agents find the rules.** Codex discovers instructions along the path from the repository root to its working directory. Starting in the root does not automatically load a nested `.agents/AGENTS.md` or `.claude/CLAUDE.md`. That is why each root file states the policies directly. See [Codex instruction discovery](https://developers.openai.com/codex/guides/agents-md/).

**Policy review · 2027-01-02.** Confirmed [JCore instructions](../AGENTS.md) at `c9c9594`. Reject retired metadata inputs when contracts change and record the validation impact here. See AIX `doc/discussions.md` under **Agent instructions and project history** for the full review.

## Collection actions

**Recorded 2027-01-02 · Agreed across AIX, JCore and MJUX**

The full discussion is in AIX, `doc/discussions.md` under **Collection actions**. Users select records in the body and change pages in the footer. First, Previous, Next and Last record commands and a Navigate menu would duplicate those interactions.

**JCore responsibility.** Keep PanelX as the owner of action definitions, menu membership and order. A DivisionX binding and authorization may only narrow the available set. Reserve A1 for Refresh and A2 for Change view, Search and Filter. More than three dynamic actions require a menu at A3 or menus at both A3 and A4. Exclude record navigation from collection bindings.

See the [action contract](../dart/lib/src/jux/action_contract.dart), [collection queries](../dart/lib/src/jux/collection_query.dart) and [record panels](../dart/lib/src/metax/record_panels.dart). MJUX renders these controls. Application changes are separate from this policy update.


### Collection actions implementation verification

**Recorded 2027-01-02 · Verification**

`dart test` passed all 433 tests for the collection action contract and the
rest of the Dart suite. The shared decision is recorded in AIX
`doc/discussions.md` under **Collection actions**. Generated files under
`dart/build` are excluded from this source change.

### ContextStudio progress after the pull

**Recorded 2027-01-02 · Verified at `fbd951c`**

The progress review confirmed that [Collection menu validation](../dart/lib/src/jux/action_contract.dart) is on `main`. AIX's 131 focused Flutter tests passed, including invalid menu rejection and placement filtering. The [record controller](../dart/lib/src/metax/record_panels.dart) still binds selection to fixed placement roles. Independent selections for two ColumnX placements remain a design question. See AIX `doc/discussions.md` under **ContextStudio progress after the pull** for the full record.
