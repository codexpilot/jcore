package metax

// Meta represents a model's identity and field schemas.
//
// This is a simplified metadata structure used for query results and table schemas.
// It contains the essential information needed to decode and work with data rows.
type Meta struct {
	I      int                  `json:"i"`      // ModelX ID
	D      int                  `json:"d"`      // Last edit timestamp (epoch milliseconds)
	C      string               `json:"c"`      // Model code
	N      string               `json:"n"`      // Model display name
	MTX    int                  `json:"mtx"`    // ModelX type ID
	TXIS   []int                `json:"txis"`   // Linked TableX IDs
	Schema []map[int]MetaField  `json:"schema"` // Field schemas by FieldX ID per group
}

// MetaField represents the data properties of a field in a model schema.
//
// Each field is identified by its FieldX ID in the containing schema map.
type MetaField struct {
	C  string `json:"c"`  // Field code
	N  string `json:"n"`  // Field display name
	DT int    `json:"dt"` // Data type ID from DataTypeRegistry
	FK bool   `json:"fk"` // Whether the field represents a foreign key
}

// NewMeta creates a Meta instance with the given parameters.
func NewMeta(i, d int, c, n string, mtx int, txis []int, schema []map[int]MetaField) *Meta {
	return &Meta{
		I:      i,
		D:      d,
		C:      c,
		N:      n,
		MTX:    mtx,
		TXIS:   txis,
		Schema: schema,
	}
}

// NewMetaField creates a MetaField instance with the given parameters.
func NewMetaField(c, n string, dt int, fk bool) MetaField {
	return MetaField{
		C:  c,
		N:  n,
		DT: dt,
		FK: fk,
	}
}

// FieldByID returns the MetaField for the given FieldX ID in the specified group.
//
// Returns nil if the group index is out of bounds or the field ID is not found.
func (m *Meta) FieldByID(groupIndex, fieldID int) *MetaField {
	if groupIndex < 0 || groupIndex >= len(m.Schema) {
		return nil
	}
	if field, ok := m.Schema[groupIndex][fieldID]; ok {
		return &field
	}
	return nil
}

// FieldByCode returns the first MetaField with the given code in the specified group.
//
// Returns nil if the group index is out of bounds or no field with that code exists.
func (m *Meta) FieldByCode(groupIndex int, code string) *MetaField {
	if groupIndex < 0 || groupIndex >= len(m.Schema) {
		return nil
	}
	for _, field := range m.Schema[groupIndex] {
		if field.C == code {
			return &field
		}
	}
	return nil
}

// GroupCount returns the number of groups in the schema.
func (m *Meta) GroupCount() int {
	return len(m.Schema)
}

// FieldCount returns the number of fields in the specified group.
//
// Returns 0 if the group index is out of bounds.
func (m *Meta) FieldCount(groupIndex int) int {
	if groupIndex < 0 || groupIndex >= len(m.Schema) {
		return 0
	}
	return len(m.Schema[groupIndex])
}
