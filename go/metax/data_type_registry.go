package metax

import (
	"fmt"
	"strings"
)

// DataTypeX integer catalog constants.
//
// Base types use direct IDs (0-8), while parameterized types use range-based encoding:
//   - TEXT: 10000 + length (10000 = unlimited)
//   - NUMERIC: 20000 + precision * 100 + scale (20000 = unlimited)
//
// These IDs align with the AIX database catalog (cox.datatypex) and are shared
// across all language ports (Dart, Go, etc.).
const (
	// Base types (0-8)
	DataTypeBoolean  = 0
	DataTypeSmallint = 1 // INT16, range: -32768 to 32767
	DataTypeInt32    = 2
	DataTypeInt64    = 3
	DataTypeDatetime = 4
	DataTypeTime     = 5
	DataTypeUUID     = 6
	DataTypeJSONB    = 7
	DataTypeBinary   = 8

	// Range bases for parameterized types
	TextBase    = 10000
	NumericBase = 20000

	// Range limits
	firstID = 0
	lastID  = 8
)

// baseTypeInfo holds the canonical name and PostgreSQL type for a base type.
type baseTypeInfo struct {
	name         string
	postgresType string
}

// baseTypes maps base type IDs to their metadata.
var baseTypes = map[int]baseTypeInfo{
	DataTypeBoolean:  {"BOOLEAN", "boolean"},
	DataTypeSmallint: {"SMALLINT", "smallint"},
	DataTypeInt32:    {"INT32", "integer"},
	DataTypeInt64:    {"INT64", "bigint"}, // First match for PostgreSQL bigint
	DataTypeDatetime: {"DATETIME", "bigint"},
	DataTypeTime:     {"TIME", "bigint"},
	DataTypeUUID:     {"UUID", "uuid"},
	DataTypeJSONB:    {"JSONB", "jsonb"},
	DataTypeBinary:   {"BINARY", "bytea"},
	NumericBase:      {"NUMERIC", "numeric"},
	TextBase:         {"TEXT", "text"},
}

// IsValid checks whether an ID identifies a base or parameterized type.
func IsValid(id int) bool {
	if _, ok := baseTypes[id]; ok {
		return true
	}
	return IsValidNumeric(id) || IsValidText(id)
}

// IsValidNumeric checks whether an ID identifies unlimited or parameterized NUMERIC.
func IsValidNumeric(id int) bool {
	if id == NumericBase {
		return true
	}
	if id < 20100 || id > 29999 {
		return false
	}

	offset := id - NumericBase
	precision := offset / 100
	scale := offset % 100
	return precision >= 1 && precision <= 99 && scale <= precision
}

// EncodeNumeric encodes NUMERIC as 20000 + precision * 100 + scale.
//
// If both precision and scale are nil, returns unlimited NUMERIC (20000).
// Scale defaults to 0 if only precision is provided.
// Returns error if constraints are violated.
func EncodeNumeric(precision, scale *int) (int, error) {
	if precision == nil && scale == nil {
		return NumericBase, nil
	}
	if precision == nil {
		return 0, fmt.Errorf("precision is required when scale is specified")
	}
	if *precision < 1 || *precision > 99 {
		return 0, fmt.Errorf("NUMERIC precision must be 1-99, got: %d", *precision)
	}

	actualScale := 0
	if scale != nil {
		actualScale = *scale
	}
	if actualScale < 0 || actualScale > *precision {
		return 0, fmt.Errorf("NUMERIC scale must be 0-%d, got: %d", *precision, actualScale)
	}

	return NumericBase + *precision*100 + actualScale, nil
}

// DecodeNumeric decodes precision and scale from a NUMERIC ID.
//
// Returns (nil, nil, true) for unlimited NUMERIC (20000).
// Returns (precision, scale, true) for parameterized NUMERIC.
// Returns (nil, nil, false) for invalid IDs.
func DecodeNumeric(id int) (precision, scale *int, ok bool) {
	if !IsValidNumeric(id) {
		return nil, nil, false
	}
	if id == NumericBase {
		return nil, nil, true
	}

	offset := id - NumericBase
	p := offset / 100
	s := offset % 100
	return &p, &s, true
}

// IsValidText checks whether an ID identifies unlimited or length-parameterized TEXT.
func IsValidText(id int) bool {
	return id >= TextBase && id <= 19999
}

// EncodeText encodes TEXT as 10000 + length.
//
// If length is nil, returns unlimited TEXT (10000).
// Returns error if length is out of valid range (1-9999).
func EncodeText(length *int) (int, error) {
	if length == nil {
		return TextBase, nil
	}
	if *length < 1 || *length > 9999 {
		return 0, fmt.Errorf("TEXT length must be 1-9999, got: %d", *length)
	}
	return TextBase + *length, nil
}

// DecodeText decodes a TEXT length.
//
// Returns (nil, true) for unlimited TEXT (10000).
// Returns (length, true) for parameterized TEXT.
// Returns (nil, false) for invalid IDs.
func DecodeText(id int) (length *int, ok bool) {
	if !IsValidText(id) {
		return nil, false
	}
	if id == TextBase {
		return nil, true
	}
	l := id - TextBase
	return &l, true
}

// PostgresType returns a PostgreSQL type declaration for a catalog ID.
//
// Returns the DDL type string and true if the ID is valid, or empty string and false otherwise.
//
// Examples:
//   - 2 → ("integer", true)
//   - 20000 → ("numeric", true)
//   - 21002 → ("numeric(10,2)", true)
//   - 10100 → ("varchar(100)", true)
//   - 999999 → ("", false)
func PostgresType(id int) (string, bool) {
	if info, ok := baseTypes[id]; ok {
		return info.postgresType, true
	}

	if p, s, ok := DecodeNumeric(id); ok {
		if p == nil {
			return "numeric", true
		}
		return fmt.Sprintf("numeric(%d,%d)", *p, *s), true
	}

	if length, ok := DecodeText(id); ok {
		if length == nil {
			return "text", true
		}
		return fmt.Sprintf("varchar(%d)", *length), true
	}

	return "", false
}

// NameOf returns the canonical name of a base type ID.
//
// Returns empty string if the ID is not a base type or is invalid.
func NameOf(id int) string {
	if info, ok := baseTypes[id]; ok {
		return info.name
	}
	return ""
}

// FromName looks up a base ID by canonical name or alias.
//
// Supported names: BOOLEAN, SMALLINT, INT16, INT32, INT64, DATETIME, TIME, UUID, JSONB, BINARY, TEXT, NUMERIC
// Case-insensitive, whitespace-trimmed.
//
// Returns the type ID and true if found, or 0 and false otherwise.
// Does not support parameterized type parsing.
func FromName(name string) (int, bool) {
	normalized := strings.ToUpper(strings.TrimSpace(name))

	// Handle alias
	if normalized == "INT16" {
		return DataTypeSmallint, true
	}

	// Search base types
	for id, info := range baseTypes {
		if info.name == normalized {
			return id, true
		}
	}

	return 0, false
}

// FromPostgresType looks up a base ID by PostgreSQL type name.
//
// Supported types: boolean, smallint, int2, integer, int, int4, bigint, int8,
// uuid, jsonb, bytea, text, numeric
// Case-insensitive, whitespace-trimmed.
//
// Returns the type ID and true if found, or 0 and false otherwise.
// Does not support parameterized type parsing (e.g., "numeric(10,2)", "varchar(100)").
func FromPostgresType(pgType string) (int, bool) {
	normalized := strings.ToLower(strings.TrimSpace(pgType))

	// Handle PostgreSQL type aliases and ambiguous mappings
	// Note: DATETIME and TIME also use "bigint" storage, but INT64 is the canonical type
	switch normalized {
	case "int2":
		return DataTypeSmallint, true
	case "int4", "int":
		return DataTypeInt32, true
	case "int8", "bigint":
		return DataTypeInt64, true
	}

	// Search base types
	for id, info := range baseTypes {
		if info.postgresType == normalized {
			return id, true
		}
	}

	return 0, false
}

// Contains checks whether an ID belongs to this catalog.
// Alias for IsValid.
func Contains(id int) bool {
	return IsValid(id)
}
