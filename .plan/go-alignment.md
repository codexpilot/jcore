# Go Implementation Alignment Plan

## Context

Recent Dart refactoring introduced integer-based DataTypeX IDs and simplified Meta structures. The Go `metax` package needs corresponding implementations to align with the Dart data layer.

## Changes from Dart Commits

### dcc4fbe: Use integer DataTypeX IDs
- Switched from complex type system to integer-based catalog
- Base types: 0-8 (BOOLEAN, SMALLINT, INT32, INT64, DATETIME, TIME, UUID, JSONB, BINARY)
- TEXT range: 10000-19999 (formula: `10000 + length`)
- NUMERIC range: 20000-29999 (formula: `20000 + precision * 100 + scale`)
- DataTypeRegistry provides encode/decode functions

### 794e1ab: Split DbContext responsibilities
- Created Meta and MetaField structures
- Meta uses integer IDs throughout
- Schema is `[]map[int]MetaField` keyed by FieldX ID

## Current State

**Go already has:**
- ✅ `FieldX.DT int` - data type as integer
- ✅ `ModelX.MTX *int` - model type as integer

**Go is missing:**
- ❌ DataTypeRegistry implementation
- ❌ Meta and MetaField structures
- ❌ Data type mapping utilities

## Implementation Plan

### 1. Create `go/metax/data_type_registry.go`

Implement the integer-based data type catalog with:

**Constants:**
```go
const (
    // Base types (0-8)
    DataTypeBoolean  = 0
    DataTypeSmallint = 1
    DataTypeInt32    = 2
    DataTypeInt64    = 3
    DataTypeDatetime = 4
    DataTypeTime     = 5
    DataTypeUUID     = 6
    DataTypeJSONB    = 7
    DataTypeBinary   = 8
    
    // Range bases
    TextBase    = 10000
    NumericBase = 20000
)
```

**Core functions:**
- `IsValid(id int) bool` - validates any type ID
- `IsValidNumeric(id int) bool` - validates NUMERIC range
- `IsValidText(id int) bool` - validates TEXT range
- `EncodeNumeric(precision, scale *int) (int, error)` - encodes NUMERIC
- `DecodeNumeric(id int) (precision, scale *int, ok bool)` - decodes NUMERIC
- `EncodeText(length *int) (int, error)` - encodes TEXT
- `DecodeText(id int) (length *int, ok bool)` - decodes TEXT
- `PostgresType(id int) (string, bool)` - returns PostgreSQL DDL type
- `FromName(name string) (int, bool)` - lookup by canonical name
- `FromPostgresType(pgType string) (int, bool)` - lookup by PostgreSQL type

**Internal mappings:**
- Base type name map
- PostgreSQL type map
- Support aliases (INT16 → 1)

### 2. Create `go/metax/meta.go`

Define simplified metadata structures:

```go
// Meta represents a model's identity and field schemas
type Meta struct {
    I      int                      `json:"i"`      // ModelX ID
    D      int                      `json:"d"`      // Last edit timestamp (epoch ms)
    C      string                   `json:"c"`      // Model code
    N      string                   `json:"n"`      // Model display name
    MTX    int                      `json:"mtx"`    // ModelX type ID
    TXIS   []int                    `json:"txis"`   // Linked TableX IDs
    Schema []map[int]MetaField      `json:"schema"` // Field schemas by FieldX ID
}

// MetaField represents field metadata
type MetaField struct {
    C  string `json:"c"`  // Field code
    N  string `json:"n"`  // Field display name
    DT int    `json:"dt"` // Data type ID from DataTypeRegistry
    FK bool   `json:"fk"` // Whether field is a foreign key
}
```

### 3. Create `go/metax/data_type_mapping.go`

Utility functions for data type operations:

```go
// GetPostgresType returns PostgreSQL DDL type for a catalog ID
func GetPostgresType(typeID int) (string, bool)

// ParseDataTypeID parses PostgreSQL base type name to catalog ID
// Returns nil for parameterized types
func ParseDataTypeID(typeName string) *int

// ParseRegisteredDataTypeID parses canonical or PostgreSQL name
func ParseRegisteredDataTypeID(typeName string) *int

// GetRequiredDataType returns required type for system columns
// Returns nil if no constraint
func GetRequiredDataType(columnType int) *int

// IsValidColumnDataType validates column type and data type combination
func IsValidColumnDataType(columnType, dataType int) bool
```

System column constraints:
- Version column (200302) requires INT32 (2)
- Status column (200402) requires INT32 (2)

### 4. Create Comprehensive Tests

**`data_type_registry_test.go`:**
- Base type validation
- NUMERIC encoding/decoding (unlimited, with precision/scale)
- TEXT encoding/decoding (unlimited, with length)
- PostgreSQL type conversion
- Name and alias lookup
- Edge cases (invalid precision/scale, out of range)

**`meta_test.go`:**
- Meta structure creation
- JSON marshaling/unmarshaling
- Schema access patterns

**`data_type_mapping_test.go`:**
- PostgreSQL type conversion
- Type ID parsing
- Column type validation
- System column constraints

### 5. Update Documentation

Add Go examples to:
- `docs/INTEGRATION.md` - Go usage examples
- `docs/architecture/README.md` - Note Go implementation status

## Implementation Order

1. **Phase 1: Core Registry** (foundation)
   - `data_type_registry.go` with all functions
   - `data_type_registry_test.go` with comprehensive coverage

2. **Phase 2: Metadata Structures** (depends on registry)
   - `meta.go` with Meta and MetaField
   - `meta_test.go` with structure tests

3. **Phase 3: Mapping Utilities** (uses registry)
   - `data_type_mapping.go` with utility functions
   - `data_type_mapping_test.go` with validation tests

4. **Phase 4: Documentation** (shows usage)
   - Update integration docs with Go examples
   - Add Go status to architecture docs

## Testing Strategy

Each test file should verify:
- ✅ Exact integer values match Dart implementation
- ✅ Encoding/decoding formulas are identical
- ✅ PostgreSQL type mappings are consistent
- ✅ Edge cases handled correctly
- ✅ Error conditions return appropriate values

## Success Criteria

- [ ] All base type IDs (0-8) match Dart
- [ ] TEXT encoding: `10000 + length` verified
- [ ] NUMERIC encoding: `20000 + precision * 100 + scale` verified
- [ ] PostgreSQL type conversion matches Dart output
- [ ] Meta structures serialize/deserialize correctly
- [ ] All tests pass with `go test ./go/metax/...`
- [ ] No breaking changes to existing Go code
- [ ] Documentation updated with Go examples

## Notes

- The FieldX.DT and ModelX.MTX fields already use int - no changes needed there
- This aligns Go with the December 2026 Dart refactoring
- Maintains compatibility with AIX database catalog (cox.datatypex)
- Formulas and IDs are shared across all language ports
