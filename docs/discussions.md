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

## Where DivisionX controls appear

**2027-01-02 · Proposal.** The [placement reader](../dart/lib/src/jux/panel_placement.dart) validates local event bindings against PanelX declarations, built-in events and authorized operations. A placement title menu could preserve those checks. See the [decision](#divisionx-title-popup).

### DivisionX title popup

**2027-01-02 · Agreed design.** DivisionX owns placement actions in the panel title popup. Its existing bindings still only select declared PanelX actions for the bar. The metadata representation for DivisionX actions remains open. No reader change. See AIX `doc/discussions.md` under **DivisionX title popup** for the full record.

## L5 layout

**2027-01-02 · Agreed geometry.** L5 has five visible slots, one spanning the top and four equally sized slots in a 2 × 2 grid below. The [layout reader](../dart/lib/src/jux/panel_arrangement.dart) has no L5 entry yet. See AIX `doc/discussions.md` under **Agreed L5 geometry** for the decision replacing the three-column proposal.

**2027-01-02 · Agreed height allocation.** The top slot has an independently configurable height. Derive both lower row heights by dividing the remaining panel space equally. See AIX `doc/discussions.md` under **L5 height allocation**.

**2027-01-02 · Agreed height units.** The L5 top slot supports dp and percentage settings. Preserve the chosen unit so the renderer can distinguish fixed and proportional sizing. See AIX `doc/discussions.md` under **L5 height units**.

**2027-01-02 · Superseded default and minimum.** The original rule used one Action Bar height to keep the default and minimum proportional to the bar. See the [revised sizing decision](#revised-l5-default-and-minimum-height).

**2027-01-02 · Superseded presentation.** The original minimum left room only for title and inline actions. See the [visible body decision](#l5-body-at-minimum-height).

**2027-01-02 · Agreed overflow.** At A’s minimum height, the renderer keeps the title fixed and scrolls overflowing actions horizontally. This preserves the PanelX action order, menu groups and DivisionX bindings. See AIX `doc/discussions.md` under **L5 horizontal overflow**. No reader change.

### Revised L5 default and minimum height

**2027-01-02 · Agreed design.** An omitted top height resolves to twice the Action Bar height, normally 100 dp. Apply the same minimum after resolving an explicit dp or percentage value. See AIX `doc/discussions.md` under **Revised L5 default and minimum height**. No reader change.

### L5 body at minimum height

**2027-01-02 · Agreed design.** At the standard 100 dp minimum, A’s inline header and visible body each occupy 50 dp. Both belong to the same placement. The five-slot layout and bindings stay unchanged. See AIX `doc/discussions.md` under **L5 body at minimum height**. No reader change.

### L5 body above minimum height

**2027-01-02 · Agreed design.** The configured dp or percentage resolves to A’s total height, including the 50 dp inline header. The body receives the remainder. Split the height below A equally between the two grid rows. See AIX `doc/discussions.md` under **L5 body above minimum height**. No reader change.

### L5 divider resizing

**2027-01-02 · Agreed design.** The Surface definition supplies A’s initial height in dp or percent and the developer’s permission to drag the divider below A. A user drag adjusts the split without changing the configured height or units. See AIX `doc/discussions.md` under **L5 divider resizing**. No reader change.

### L5 height clarification

**2027-01-02 · Clarification.** A’s standard 100 dp minimum and developer-controlled drag rule are settled. The question about room for the lower grid introduced no new maximum-height property. See AIX `doc/discussions.md` under **L5 height clarification**. No reader change.

### L5 developer sizing options

**2027-01-02 · Design discussion.** The proposed L5 choices are fixed height, automatic growth and growth up to a developer-defined limit. Only the third choice needs an explicit cap. Drag permission remains a separate consideration for the two growth options. See AIX `doc/discussions.md` under **L5 developer sizing options**. No metadata format or reader change.

### L5 automatic growth trigger

**2027-01-02 · Open proposal.** AIX `doc/discussions.md` compares growing A to fit its content with giving it spare height. Under the first option the configured height is the starting point and the cap is a limit. Neither option has been approved. The [layout reader](../dart/lib/src/jux/panel_arrangement.dart) still has no L5 entry.

### L5 parent Action Bar

**2027-01-02 · Role clarified.** Panel A serves as the parent Action Bar for B–E. Whether each command targets all four children or a declared subset remains open. See AIX `doc/discussions.md` under **L5 parent Action Bar**. No binding format or reader change was agreed.

### L5 for MapX Designer

**2027-01-02 · Proposal.** AIX `doc/discussions.md` under **L5 for MapX Designer** compares keeping two entity lists visible with keeping the rule list and active pairs visible. The latter lets two ColumnX placements share one definition. Each needs its own parent, selected member and browsing state. The Surface coordinates both sides and a single rule draft. [RecordPanels](../dart/lib/src/metax/record_panels.dart) fixes the placement roles. The [placement reader](../dart/lib/src/jux/panel_arrangement.dart) checks each dependent parent binding and has no L5 entry. A MapX controller contract remains open. No implementation change.

### MapX with one pinned entity

**2027-01-02 · Proposal.** AIX `doc/discussions.md` compares an equal L5 grid with a wider center stack called L5A for discussion. For a pinned model, list its table mappings and select each by MapX ID. SurfaceX would retain the active rule, independent member selections and one guarded draft as layouts change. The [layout catalog](../dart/lib/src/jux/surface_layout.dart) has a center stack and spanning top slots in separate layouts. Neither five-panel variant has been added. No controller or metadata changes.

### How database tools present MapX workflows

**2027-01-02 · Research proposal.** AIX owns the comparison in `doc/analysis/2027-01-02-mapx-editor-research.md`. Reviewing all fields of a pinned model would require linking each field to its visible rule IDs, members and directions, while keeping one editable rule. The [owner matcher](../dart/lib/src/jux/mapx_owner_matcher.dart) can identify typed references within a row. A negative match alone cannot prove that all relevant rules were loaded. No controller or metadata decision.

### Splitting MapX by authoring task

**2027-01-02 · Inventory and proposal.** AIX owns the feature split discussion in `doc/discussions.md`. The [initial operation list](reference/mapx-design.md#operation-catalog) has 16 entries. AIX registers and validates 18 across nine scopes, including model composition (`951400`) and table–model association (`971600`). Both link entities without member pairs. The proposed three TableX and ModelX workflows could share typed [owner matching](../dart/lib/src/jux/mapx_owner_matcher.dart) and select an editor by operation. No controller or catalog change was approved.

### Luna Modeler and MapX navigation

**2027-01-02 · Proposal.** AIX owns the review in `doc/analysis/2027-01-02-mapx-editor-research.md`. A focused diagram and the pair editor could share a pinned typed entity, rule ID and member selection. [Owner matching](../dart/lib/src/jux/mapx_owner_matcher.dart) includes bridge tables. Keep distinct rules between the same endpoints. Result completeness and draft protection remain open. No controller change.

## Explorer and Diagram PanelX

See the [subsequent implementation](#browser-panelx-implementation).

**2027-01-02 · Proposal.** AIX owns the discussion in `doc/discussions.md` under **Explorer and Diagram PanelX**. An Explorer item and a Diagram connection could select the same rule by MapX ID when SurfaceX links their selections. Endpoint IDs alone cannot distinguish Billing from Shipping. Whether Explorer includes relationship references remains open. No [UIX catalog](../dart/lib/src/jux/catalog.dart) or controller changes.

## Expandable List View PanelX

See the [subsequent implementation](#browser-panelx-implementation).

**2027-01-02 · Proposal.** AIX owns the discussion in `doc/discussions.md` under **Expandable List View PanelX**. A SurfaceX could track expanded record IDs per DivisionX independently of its active selection. The developer’s choice of inline details or related records remains open. No [UIX catalog](../dart/lib/src/jux/catalog.dart) or binding change.

## Browser PanelX implementation

**2027-01-02 · Implemented.** AIX owns the full discussion under **Browser PanelX implementation** in `doc/discussions.md` and the examples in `doc/architecture/browser-panels.md`. The request to implement all three first supersedes the proposal-only status. The [catalog](../dart/lib/src/jux/catalog.dart) registers Explorer 40000, Diagram 50000 and Expandable List View 60000. [PanelX v8 bodies](../dart/lib/src/jux/browser_body.dart) only reference projected display fields. The [record controller](../dart/lib/src/metax/record_panels.dart) keeps the existing selection and relationship grants. Typed row IDs distinguish parallel connections. The live presentation scope separates independent visits. Relationship editing and independent child reads remain open.

Verified [binding tests](../dart/test/jux/panel_binding_test.dart) and the full suite with `dart analyze` and `dart test -r expanded` in `dart/` using `RUSTUP_TOOLCHAIN=1.101.0`. No issues found. All 435 tests passed.

**2027-01-02 · Publication approved.** Publish the three PanelX types together on `main` in JCore, MJUX and AIX so the definitions, renderers and authoring tools stay in sync.

## Browser PanelX review for MapX

**2027-01-02 · Review only.** AIX owns the reproductions in `doc/discussions.md` under **Browser PanelX review for MapX**. The [model contract](../dart/lib/src/jux/panel_binding.dart) requires a projected row ID even when the browser hides it. The SQL save probe accepted all three browsers without that field. Align the save check with JCore. For diagrams spanning several kinds of entity, preserve typed endpoints in the host just as [MapX owner matching](../dart/lib/src/jux/mapx_owner_matcher.dart) distinguishes kinds. Keep the rule ID as the selection. JCore analysis found no issues and all eight [binding tests](../dart/test/jux/panel_binding_test.dart) passed. No runtime change.

## Browser PanelX fixes for MapX

**2027-01-02 · Implemented locally.** AIX owns the full decision and cross-repository checks in `doc/discussions.md` under **Browser PanelX fixes for MapX**, following the [review](#browser-panelx-review-for-mapx). The [browser binding](../dart/lib/src/jux/browser_body.dart) recognizes raw MapX endpoints in either direction and requires projected `mpx`. The [owner matcher](../dart/lib/src/jux/mapx_owner_matcher.dart) shares scope interpretation with the diagram. A kind plus ID separates overlapping TableX, ModelX and QueryX values. Single-owner rules produce no edge. The original rule ID remains the selection and generic diagrams retain their own IDs. AIX migration 017 enforces the read projection requirements, including `i`, at save time. Carousel stays deferred.

Verified the [scope tests](../dart/test/jux/mapx_owner_matcher_test.dart) and [binding tests](../dart/test/jux/panel_binding_test.dart) with 16 passes. In `dart/`, `dart analyze` found no issues and `dart test -r expanded` passed all 437 tests with `RUSTUP_TOOLCHAIN=1.101.0`.

**2027-01-02 · Publication approved.** Publish the browser fixes together on `main` in JCore, MJUX and AIX. Applying migration 017 to a working database remains a separate step.
