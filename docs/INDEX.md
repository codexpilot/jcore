# JCore Documentation Index

**Version:** 1.0  
**Last Updated:** 2025-01-20

This index helps you navigate the JCore documentation structure.

---

## 📋 Documentation Structure

```
docs/
├── 📄 INDEX.md (this file)       # Navigation guide
├── 📄 README.md                   # Project overview
├── 📄 INTEGRATION.md              # Integration guide
│
├── 🏗️  architecture/              # System architecture & design
├── 📚 guides/                     # How-to guides
├── 📖 reference/                  # Detailed specifications
├── 🏷️  taxonomy/                  # Naming & taxonomy deep-dives
└── 💎 dart/                       # Dart-specific documentation
```

---

## 🎯 Quick Start

**New to JCore?**
1. Start with [README.md](README.md) for project overview
2. Read [CONSTITUTION.md](../CONSTITUTION.md) for core principles
3. Review [architecture/taxonomy.md](architecture/taxonomy.md) ⭐ MASTER REFERENCE

**Need implementation details?**
- Browse [reference/](#-reference-detailed-specifications) for type catalogs and specifications
- Check [taxonomy/](#-taxonomy-naming--pattern-deep-dives) for naming patterns and conventions

**Integrating JCore?**
- Start with [INTEGRATION.md](INTEGRATION.md)
- Review [guides/coding-standards.md](guides/coding-standards.md)

---

## 🏗️ Architecture (System Design)

High-level system architecture and master references.

| Document | Purpose | Key Content |
|----------|---------|-------------|
| [taxonomy.md](architecture/taxonomy.md) | ⭐ **MASTER REFERENCE** | Complete taxonomy, TypeX groups, MetaX tables, naming patterns |
| [query-system.md](architecture/query-system.md) | Query architecture | QueryX design and execution model |
| [queryx-redesign.md](architecture/queryx-redesign.md) | Query implementation | Detailed QueryX implementation |
| [Query response contract](architecture/query-response-contract.md) | Shared JSON response format | Grouped rows, metadata, outcome, and pagination across AIX endpoints |
| [query-response-update-cycle.md](architecture/query-response-update-cycle.md) | Versioning | Schema versioning and evolution |
| [query-request-and-jsonc-encoding.md](architecture/query-request-and-jsonc-encoding.md) | Request format | Request encoding specifications |
| [modelx-composition.md](architecture/modelx-composition.md) | Model composition | Composed models and sections |
| [domain-system.md](architecture/domain-system.md) | Domain design | DomainX system architecture |
| [appx-system.md](architecture/appx-system.md) | AppX design | Application platform system |
| [constx-system.md](architecture/constx-system.md) | ConstX design | Constants system |
| [uig-system.md](architecture/uig-system.md) | UIG design | UI generation system |

**Start here:** [taxonomy.md](architecture/taxonomy.md) is the authoritative source for JCore taxonomy.

---

## 📚 Guides (How-To)

Practical guides for developers.

| Document | Purpose |
|----------|---------|
| [coding-standards.md](guides/coding-standards.md) | Database, CRUD, JSON, and code-generation conventions |

---

## 📖 Reference (Detailed Specifications)

Detailed implementation specifications and type catalogs.

### Type Catalogs

| Document | Type Range | Group | Description |
|----------|------------|-------|-------------|
| [data-types.md](reference/data-types.md) | 10000-99999 | Group 3 | Complete data type catalog (816 lines) |
| [table-types.md](reference/table-types.md) | 100000-199999 | Group 4 | Table type specifications |
| [column-types.md](reference/column-types.md) | 200000-299999 | Group 5 | Column type catalog (772 lines) |
| [model-types.md](reference/model-types.md) | 300000-399999 | Group 6 | ModelX type specifications |
| [field-types.md](reference/field-types.md) | 400000-499999 | Group 7 | FieldX type specifications |
| [query-types.md](reference/query-types.md) | 500000-599999 | Group 8 | QueryX operation types |
| [parameter-types.md](reference/parameter-types.md) | 600000-699999 | Group 9 | ParamX purpose types |
| [type-catalogs.md](reference/type-catalogs.md) | All groups | - | Complete type catalog reference (593 lines) |

### System Specifications

| Document | Purpose | Lines |
|----------|---------|-------|
| [system-columns.md](reference/system-columns.md) | System column detailed guide | 426 |
| [mapx-design.md](reference/mapx-design.md) | MapX relationship specification | 270 |
| [composed-model-type.md](reference/composed-model-type.md) | Composed model implementation | 63 |

**Relationship to taxonomy.md:**
- taxonomy.md provides **summaries** of all type groups
- reference/ files provide **detailed implementations** with examples

---

## 🏷️ Taxonomy (Naming & Pattern Deep-Dives)

Detailed guides for JCore naming conventions and patterns.

| Document | Purpose | Relationship to taxonomy.md |
|----------|---------|---------------------------|
| [ID-PATTERNS.md](taxonomy/ID-PATTERNS.md) | Detailed ID reference patterns | Expands taxonomy.md's quick reference |
| [TYPE-PATTERNS.md](taxonomy/TYPE-PATTERNS.md) | Detailed type reference patterns | Expands taxonomy.md's quick reference |
| [SYSTEM-COLUMNS.md](taxonomy/SYSTEM-COLUMNS.md) | Conceptual system columns overview | Complements reference/system-columns.md |
| [DOMAINX-SPECIAL.md](taxonomy/DOMAINX-SPECIAL.md) | Domain-specific rules and provenance | Specialized DomainX documentation |
| [PARENT-RULES.md](taxonomy/PARENT-RULES.md) | Parent field conventions | Specialized parent relationship rules |

**Note:** taxonomy.md contains **quick references** for ID and type patterns. These files provide **detailed explanations** with examples.

---

## 💎 Dart (Dart-Specific)

Dart implementation documentation.

| Document | Purpose |
|----------|---------|
| [dart/README.md](dart/README.md) | Dart package overview and usage |

---

## 🔧 Go (Go-Specific)

Go implementation documentation.

| Package | Purpose |
|---------|---------|
| [go/models](../go/models/) | Go types for MetaX system (ModelX, TableX, FieldX, etc.) |
| [go/data](../go/data/) | Data type utilities and validation |

**Usage:**
```go
import "github.com/codexpilot/jcore/go/models"
```

See [INTEGRATION.md](INTEGRATION.md) for complete integration examples.

---

## 🔄 Document Relationships

### Master Reference Flow

```
CONSTITUTION.md (project root)
       ↓
architecture/taxonomy.md ⭐ MASTER
       ↓
   ┌───┴───┬───────────┐
   ↓       ↓           ↓
reference/ taxonomy/ guides/
(detailed) (patterns) (how-to)
```

### Type Documentation Flow

For any type (e.g., ModelX types):

1. **Quick lookup:** taxonomy.md → "Model Types (TypeX Group 6)" section
2. **Detailed spec:** reference/model-types.md → Full implementation guide
3. **Related patterns:** taxonomy/TYPE-PATTERNS.md → Type naming patterns

### System Column Documentation Flow

1. **Quick reference:** taxonomy.md → "System Columns" section
2. **Conceptual:** taxonomy/SYSTEM-COLUMNS.md → Overview of all columns
3. **Implementation:** reference/system-columns.md → Generated table details

---

## 🔍 Finding Information

### By Topic

| Topic | Start Here | Then See |
|-------|-----------|----------|
| **Naming conventions** | taxonomy.md | taxonomy/ID-PATTERNS.md, taxonomy/TYPE-PATTERNS.md |
| **Type catalogs** | taxonomy.md | reference/[type]-types.md |
| **System columns** | taxonomy.md | taxonomy/SYSTEM-COLUMNS.md, reference/system-columns.md |
| **Models** | taxonomy.md → "ModelX" | reference/model-types.md, architecture/modelx-composition.md |
| **Queries** | architecture/query-system.md | architecture/queryx-redesign.md, reference/query-types.md |
| **Relationships** | taxonomy.md → "MapX" | reference/mapx-design.md |
| **Integration** | INTEGRATION.md | guides/coding-standards.md |

### By Type Group

| Group | Range | Start Here | Detailed Reference |
|-------|-------|-----------|-------------------|
| 3 | Data Types | taxonomy.md | reference/data-types.md |
| 4 | Table Types | taxonomy.md | reference/table-types.md |
| 5 | Column Types | taxonomy.md | reference/column-types.md |
| 6 | Model Types | taxonomy.md | reference/model-types.md |
| 7 | Field Types | taxonomy.md | reference/field-types.md |
| 8 | Query Types | taxonomy.md | reference/query-types.md |
| 9 | Parameter Types | taxonomy.md | reference/parameter-types.md |
| 12 | MapX Operations | taxonomy.md | reference/mapx-design.md |

---

## 📌 Key Principles

**Documentation Philosophy:**

1. **taxonomy.md is the master reference** - Start here for overview and quick reference
2. **reference/ provides detailed specs** - Deep-dive implementation guides
3. **taxonomy/ provides pattern details** - Naming and convention deep-dives
4. **guides/ provides how-to information** - Practical integration guidance

**When to use each:**

- **Learning JCore:** Start with taxonomy.md
- **Implementing a feature:** Use reference/ for detailed specs
- **Naming things:** Check taxonomy/ for patterns
- **Integrating:** Follow guides/

---

## 📝 Contributing

When adding new documentation:

- **Architecture changes:** Update architecture/taxonomy.md first
- **New type catalog:** Add to reference/ and link from taxonomy.md
- **New pattern:** Add to taxonomy/ and link from taxonomy.md
- **Implementation guide:** Add to guides/

---

**Version History:**
- 1.0 (2025-01-20): Initial index after documentation consolidation
