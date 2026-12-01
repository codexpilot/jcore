package metax

// GetPostgresType returns the PostgreSQL DDL type string for a catalog ID.
//
// This is a convenience wrapper around DataTypeRegistry.PostgresType.
//
// Returns:
//   - Base types: direct mapping (2 → "integer")
//   - NUMERIC with precision: "numeric(p,s)"
//   - TEXT with length: "varchar(len)"
//   - Invalid types: empty string and false
//
// Examples:
//   - GetPostgresType(2) → ("integer", true)
//   - GetPostgresType(20000) → ("numeric", true)
//   - GetPostgresType(21002) → ("numeric(10,2)", true)
//   - GetPostgresType(10100) → ("varchar(100)", true)
//   - GetPostgresType(999999) → ("", false)
func GetPostgresType(typeID int) (string, bool) {
	return PostgresType(typeID)
}

// ParseDataTypeID parses a PostgreSQL base type name to a catalog ID.
//
// Supports base type names only (no parameterized types):
//   - "integer" → 2
//   - "bigint" → 3
//   - "boolean" → 0
//   - "numeric" → 20000 (unlimited)
//   - "text" → 10000 (unlimited)
//   - "jsonb" → 7
//
// Returns nil for:
//   - Parameterized types ("numeric(10,2)", "varchar(100)")
//   - Unknown type names
//
// Note: Use EncodeNumeric or EncodeText for parameterized types.
func ParseDataTypeID(typeName string) *int {
	if id, ok := FromPostgresType(typeName); ok {
		return &id
	}
	return nil
}

// ParseRegisteredDataTypeID parses a catalog base type name into its catalog ID.
//
// Accepts both canonical names (SMALLINT, INT32) and PostgreSQL type names
// (smallint, integer). Case-insensitive, whitespace-trimmed.
//
// Returns nil for unknown names or parameterized types.
func ParseRegisteredDataTypeID(typeName string) *int {
	// Try canonical name first
	if id, ok := FromName(typeName); ok {
		return &id
	}
	// Fall back to PostgreSQL type name
	if id, ok := FromPostgresType(typeName); ok {
		return &id
	}
	return nil
}

// GetRequiredDataType returns the required data type for system columns.
//
// System column constraints from AIX db/aix/seed/seed.sql:
//   - Version column (200302) requires INT32 (2)
//   - Status column (200402) requires INT32 (2)
//
// Returns nil if no constraint exists for the given column type.
func GetRequiredDataType(columnType int) *int {
	switch columnType {
	case 200302, 200402: // Version and Status columns
		id := DataTypeInt32
		return &id
	default:
		return nil
	}
}

// IsValidColumnDataType validates a column type and data type combination.
//
// Checks:
//   - Data type is valid in the catalog
//   - Column type constraints are satisfied (version/status → INT32)
//
// Returns true if the combination is valid, false otherwise.
func IsValidColumnDataType(columnType, dataType int) bool {
	// Validate data type
	if !IsValid(dataType) {
		return false
	}

	// Check column type constraints
	required := GetRequiredDataType(columnType)
	if required != nil && dataType != *required {
		return false
	}

	return true
}
