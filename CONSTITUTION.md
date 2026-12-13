# JCore Constitution

This constitution consolidates the shared principles from JCore's existing coding standards and taxonomy for JCore and the AIX components that use its contracts. Detailed rules, examples, and catalogs remain in the linked documents and form part of this constitution; they are retained at their existing paths so existing references continue to work. This document describes target contracts and conventions, not proof that every implementation already conforms.

## 1. Scope and responsibility

JCore defines shared data types, MetaX terminology, naming, and framework-level contracts. AIX implements physical database schemas, APIs, and applications using these shared definitions. Keep the boundary between a published contract and the behavior currently implemented explicit.

The [taxonomy reference](docs/architecture/taxonomy.md) defines the type-group system, model and field terminology, and reference patterns. The [coding standards](docs/guides/coding-standards.md) provide database, CRUD, JSON, and code-generation conventions. Their linked detailed references are part of this constitution. Resolve documented conflicts explicitly rather than assuming all examples represent current behavior.

## 2. Taxonomy and naming

- Use stable, consistent identifiers and distinguish a model ID from an ID of a type or another model. Follow the singular and plural ID patterns, such as `dxi` / `dxis` and `mxi` / `mxis`, where applicable.
- Use the designated group-specific type-reference patterns, such as `ttx`, `ctx`, `mtx`, and `ftx`, rather than treating unrelated type identifiers as interchangeable.
- Keep physical database field codes, programming-language variables, and interface names identifiable across boundaries. SQL variables follow the established `v_` naming convention.
- Apply type groups and catalog identifiers according to the published catalog. A name or similar-looking number does not prove that two identifiers refer to the same model.

Detailed rules: [taxonomy](docs/architecture/taxonomy.md), [ID patterns](docs/taxonomy/ID-PATTERNS.md), [type patterns](docs/taxonomy/TYPE-PATTERNS.md), and [type catalogs](docs/reference/type-catalogs.md).

## 3. Data and database conventions

- MetaX system columns use `i` (identity), `d` (last edit), `e` (editor), `a` (active state), `n` (name), and `c` (code) according to the model's contract. MetaX and generated-table active states are binary; other catalogs can define different status semantics.
- The standard generated runtime table uses `i`, `d`, `e`, `a`, `n`, `s`, and `v`. Optional fields such as `c`, `f`, `p`, and `o` require the relevant metadata. Distinguish workflow status, version, and any locking mechanism.
- The `s` (status) column uses bit encoding for dual purposes: lock state in the parity bit (odd values = locked, even values = unlocked) and business workflow status in higher bits. To check lock state: `locked = (s % 2 == 1)`. To get business status: `status = s >> 1` or `status = floor(s / 2)`. Lock operations: `lock(s) = s | 1`, `unlock(s) = s & ~1`. Custom dimensions may use additional higher bits as needed.
- Store last-edit timestamps as UTC epoch milliseconds. Date and time wire formats must follow the selected, defined codec.
- Use the documented `get<table>(jsonb)` and `set<table>(jsonb)` CRUD patterns where that table exposes those operations. Prefer soft deletion through the active state. Specific implementations and exceptions must be documented rather than assumed.
- Parent and provenance fields have distinct meanings; a parent reference cannot be inferred solely from an array's position or a similarly named field. Follow each model's published rules.

Detailed rules: [coding standards](docs/guides/coding-standards.md), [system columns](docs/taxonomy/SYSTEM-COLUMNS.md), [parent rules](docs/taxonomy/PARENT-RULES.md), and [DomainX provenance](docs/taxonomy/DOMAINX-SPECIAL.md).

## 4. Query response contract

All AIX HTTP APIs use the same target envelope for JSON responses, including errors. It groups result rows in `data`, carries one corresponding metadata object per group in `meta`, and places the operation outcome in `result`. Optional top-level `pagination` applies only to the main group `data[0]`. The response headers identify the actual codec with `X-AIX-CODEC` and the main ModelX, where declared, with `X-AIX-MXI`.

The [Query response contract](docs/architecture/query-response-contract.md) governs QueryX and every other AIX endpoint that returns JSON. It includes scalar, empty, and error examples. The codec identifier and QueryX-to-main-ModelX mapping remain open. Existing endpoint formats require a coordinated migration of producers and consumers.

## 5. Known source conflicts

The inherited detailed documents contain conflicts that need a separate design decision before standardizing or implementing the affected behavior:

- ~~The coding standards associate lock state with `s`, while the AIX operating contract treats lock handling separately from the generated table's business status `s`.~~ **RESOLVED:** The `s` column uses bit encoding - lock state in parity bit (odd=locked, even=unlocked), business status in higher bits. See Section 3 for encoding details.
- ~~The taxonomy reference describes a QueryX root with `p = 0`; a blanket rule that every parent root uses `p = i` would conflict with that model-specific rule.~~ **RESOLVED:** QueryX accepts both `p = 0` and `p = i` as valid root indicators. Other MetaX types use `p = i` exclusively.
- ~~The taxonomy reference and ID-pattern guide use different MapX ID spellings. Neither spelling is resolved by this constitution.~~ **RESOLVED:** MapX uses `mpxi/mpxis` to avoid conflict with ModelX (`mxi/mxis`) while maintaining the `-xi` suffix pattern. Consistent with MapX table's `mpx` field.
- ~~Older datatype ID tables disagree with the current JCore registry and AIX DataTypeX catalog; older `dtx` examples also differ from current ColumnX and FieldX `dt` fields.~~ **RESOLVED:** JCore and AIX now use aligned ID scheme (0-8 base + 10000-19999 TEXT + 20000-29999 NUMERIC). Field name standardized to `dt` (not `dtx`). Legacy documentation updated.
- ~~JSON serialization examples in the coding standards prescribe particular numeric and date encodings, while the earlier JX draft allows alternatives. The codec for the new grouped response is not selected.~~ **RESOLVED:** Multiple encodings are valid and context-dependent. The `X-AIX-CODEC` header identifies which encoding a response uses. Use appropriate encoding for each context.

Do not silently choose one side, treat an example as universally applicable, or modify a runtime contract to settle these conflicts without an explicit decision. Until reconciled, preserve the applicable confirmed runtime and project contract and surface the discrepancy.

## 6. Change discipline

Changes to shared contracts should name affected producers and consumers, preserve exact values where required, document compatibility and rollout, and update the relevant specifications and examples together. Verify behavior at the relevant boundaries before claiming implementation. Preserve historical documents as historical when they describe a superseded wire format.
