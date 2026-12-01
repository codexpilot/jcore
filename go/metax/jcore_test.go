package metax

import (
	"encoding/json"
	"reflect"
	"testing"
)

// TestDataTypeRegistry tests the integer-based data type catalog
func TestDataTypeRegistry(t *testing.T) {
	t.Run("base_type_validation", func(t *testing.T) {
		tests := []struct {
			id    int
			valid bool
			name  string
		}{
			{DataTypeBoolean, true, "BOOLEAN"},
			{DataTypeSmallint, true, "SMALLINT"},
			{DataTypeInt32, true, "INT32"},
			{DataTypeInt64, true, "INT64"},
			{DataTypeDatetime, true, "DATETIME"},
			{DataTypeTime, true, "TIME"},
			{DataTypeUUID, true, "UUID"},
			{DataTypeJSONB, true, "JSONB"},
			{DataTypeBinary, true, "BINARY"},
			{9, false, ""},
			{-1, false, ""},
		}

		for _, tt := range tests {
			if got := IsValid(tt.id); got != tt.valid {
				t.Errorf("IsValid(%d) = %v, want %v", tt.id, got, tt.valid)
			}
			if tt.valid {
				if got := NameOf(tt.id); got != tt.name {
					t.Errorf("NameOf(%d) = %q, want %q", tt.id, got, tt.name)
				}
			}
		}
	})

	t.Run("numeric_encoding", func(t *testing.T) {
		tests := []struct {
			name      string
			precision *int
			scale     *int
			want      int
			wantErr   bool
		}{
			{"unlimited", nil, nil, 20000, false},
			{"precision_only", ptr(10), nil, 21000, false},
			{"precision_scale", ptr(10), ptr(2), 21002, false},
			{"min_precision", ptr(1), ptr(0), 20100, false},
			{"max_precision", ptr(99), ptr(0), 29900, false},
			{"max_scale", ptr(10), ptr(10), 21010, false},
			{"precision_zero", ptr(0), nil, 0, true},
			{"precision_100", ptr(100), nil, 0, true},
			{"scale_negative", ptr(10), ptr(-1), 0, true},
			{"scale_exceeds", ptr(10), ptr(11), 0, true},
			{"scale_without_precision", nil, ptr(2), 0, true},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got, err := EncodeNumeric(tt.precision, tt.scale)
				if (err != nil) != tt.wantErr {
					t.Errorf("EncodeNumeric(%v, %v) error = %v, wantErr %v", tt.precision, tt.scale, err, tt.wantErr)
					return
				}
				if !tt.wantErr && got != tt.want {
					t.Errorf("EncodeNumeric(%v, %v) = %d, want %d", tt.precision, tt.scale, got, tt.want)
				}
			})
		}
	})

	t.Run("numeric_decoding", func(t *testing.T) {
		tests := []struct {
			name      string
			id        int
			precision *int
			scale     *int
			ok        bool
		}{
			{"unlimited", 20000, nil, nil, true},
			{"precision_scale", 21002, ptr(10), ptr(2), true},
			{"min_valid", 20100, ptr(1), ptr(0), true},
			{"max_valid", 29999, ptr(99), ptr(99), true},
			{"below_range", 19999, nil, nil, false},
			{"above_range", 30000, nil, nil, false},
			{"invalid_in_range", 20001, nil, nil, false},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				p, s, ok := DecodeNumeric(tt.id)
				if ok != tt.ok {
					t.Errorf("DecodeNumeric(%d) ok = %v, want %v", tt.id, ok, tt.ok)
					return
				}
				if !ok {
					return
				}
				if !intPtrEqual(p, tt.precision) {
					t.Errorf("DecodeNumeric(%d) precision = %v, want %v", tt.id, p, tt.precision)
				}
				if !intPtrEqual(s, tt.scale) {
					t.Errorf("DecodeNumeric(%d) scale = %v, want %v", tt.id, s, tt.scale)
				}
			})
		}
	})

	t.Run("numeric_validation", func(t *testing.T) {
		tests := []struct {
			id    int
			valid bool
		}{
			{20000, true},
			{20100, true},
			{21002, true},
			{29999, true},
			{19999, false},
			{20001, false},
			{20099, false},
			{30000, false},
		}

		for _, tt := range tests {
			if got := IsValidNumeric(tt.id); got != tt.valid {
				t.Errorf("IsValidNumeric(%d) = %v, want %v", tt.id, got, tt.valid)
			}
		}
	})

	t.Run("text_encoding", func(t *testing.T) {
		tests := []struct {
			name    string
			length  *int
			want    int
			wantErr bool
		}{
			{"unlimited", nil, 10000, false},
			{"length_1", ptr(1), 10001, false},
			{"length_100", ptr(100), 10100, false},
			{"length_9999", ptr(9999), 19999, false},
			{"length_zero", ptr(0), 0, true},
			{"length_negative", ptr(-1), 0, true},
			{"length_10000", ptr(10000), 0, true},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got, err := EncodeText(tt.length)
				if (err != nil) != tt.wantErr {
					t.Errorf("EncodeText(%v) error = %v, wantErr %v", tt.length, err, tt.wantErr)
					return
				}
				if !tt.wantErr && got != tt.want {
					t.Errorf("EncodeText(%v) = %d, want %d", tt.length, got, tt.want)
				}
			})
		}
	})

	t.Run("text_decoding", func(t *testing.T) {
		tests := []struct {
			name   string
			id     int
			length *int
			ok     bool
		}{
			{"unlimited", 10000, nil, true},
			{"length_1", 10001, ptr(1), true},
			{"length_100", 10100, ptr(100), true},
			{"length_9999", 19999, ptr(9999), true},
			{"below_range", 9999, nil, false},
			{"above_range", 20000, nil, false},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				length, ok := DecodeText(tt.id)
				if ok != tt.ok {
					t.Errorf("DecodeText(%d) ok = %v, want %v", tt.id, ok, tt.ok)
					return
				}
				if !ok {
					return
				}
				if !intPtrEqual(length, tt.length) {
					t.Errorf("DecodeText(%d) length = %v, want %v", tt.id, length, tt.length)
				}
			})
		}
	})

	t.Run("text_validation", func(t *testing.T) {
		tests := []struct {
			id    int
			valid bool
		}{
			{10000, true},
			{10001, true},
			{10100, true},
			{19999, true},
			{9999, false},
			{20000, false},
		}

		for _, tt := range tests {
			if got := IsValidText(tt.id); got != tt.valid {
				t.Errorf("IsValidText(%d) = %v, want %v", tt.id, got, tt.valid)
			}
		}
	})

	t.Run("postgres_type_conversion", func(t *testing.T) {
		tests := []struct {
			id   int
			want string
			ok   bool
		}{
			{DataTypeBoolean, "boolean", true},
			{DataTypeSmallint, "smallint", true},
			{DataTypeInt32, "integer", true},
			{DataTypeInt64, "bigint", true},
			{DataTypeDatetime, "bigint", true},
			{DataTypeTime, "bigint", true},
			{DataTypeUUID, "uuid", true},
			{DataTypeJSONB, "jsonb", true},
			{DataTypeBinary, "bytea", true},
			{20000, "numeric", true},
			{21002, "numeric(10,2)", true},
			{20100, "numeric(1,0)", true},
			{29999, "numeric(99,99)", true},
			{10000, "text", true},
			{10001, "varchar(1)", true},
			{10100, "varchar(100)", true},
			{19999, "varchar(9999)", true},
			{999, "", false},
			{9999, "", false},
			{30000, "", false},
		}

		for _, tt := range tests {
			got, ok := PostgresType(tt.id)
			if ok != tt.ok {
				t.Errorf("PostgresType(%d) ok = %v, want %v", tt.id, ok, tt.ok)
				continue
			}
			if got != tt.want {
				t.Errorf("PostgresType(%d) = %q, want %q", tt.id, got, tt.want)
			}
		}
	})

	t.Run("name_lookup", func(t *testing.T) {
		tests := []struct {
			name string
			id   int
			ok   bool
		}{
			{"BOOLEAN", DataTypeBoolean, true},
			{"SMALLINT", DataTypeSmallint, true},
			{"INT16", DataTypeSmallint, true},
			{"INT32", DataTypeInt32, true},
			{"INT64", DataTypeInt64, true},
			{"DATETIME", DataTypeDatetime, true},
			{"TIME", DataTypeTime, true},
			{"UUID", DataTypeUUID, true},
			{"JSONB", DataTypeJSONB, true},
			{"BINARY", DataTypeBinary, true},
			{"TEXT", TextBase, true},
			{"NUMERIC", NumericBase, true},
			{"boolean", DataTypeBoolean, true},
			{"Boolean", DataTypeBoolean, true},
			{"int16", DataTypeSmallint, true},
			{" BOOLEAN ", DataTypeBoolean, true},
			{" INT16 ", DataTypeSmallint, true},
			{"UNKNOWN", 0, false},
			{"", 0, false},
		}

		for _, tt := range tests {
			got, ok := FromName(tt.name)
			if ok != tt.ok {
				t.Errorf("FromName(%q) ok = %v, want %v", tt.name, ok, tt.ok)
				continue
			}
			if ok && got != tt.id {
				t.Errorf("FromName(%q) = %d, want %d", tt.name, got, tt.id)
			}
		}
	})

	t.Run("postgres_type_lookup", func(t *testing.T) {
		tests := []struct {
			pgType string
			id     int
			ok     bool
		}{
			{"boolean", DataTypeBoolean, true},
			{"smallint", DataTypeSmallint, true},
			{"int2", DataTypeSmallint, true},
			{"integer", DataTypeInt32, true},
			{"int", DataTypeInt32, true},
			{"int4", DataTypeInt32, true},
			{"bigint", DataTypeInt64, true},
			{"int8", DataTypeInt64, true},
			{"uuid", DataTypeUUID, true},
			{"jsonb", DataTypeJSONB, true},
			{"bytea", DataTypeBinary, true},
			{"text", TextBase, true},
			{"numeric", NumericBase, true},
			{"BOOLEAN", DataTypeBoolean, true},
			{"Boolean", DataTypeBoolean, true},
			{"INT2", DataTypeSmallint, true},
			{" boolean ", DataTypeBoolean, true},
			{" int2 ", DataTypeSmallint, true},
			{"varchar", 0, false},
			{"", 0, false},
		}

		for _, tt := range tests {
			got, ok := FromPostgresType(tt.pgType)
			if ok != tt.ok {
				t.Errorf("FromPostgresType(%q) ok = %v, want %v", tt.pgType, ok, tt.ok)
				continue
			}
			if ok && got != tt.id {
				t.Errorf("FromPostgresType(%q) = %d, want %d", tt.pgType, got, tt.id)
			}
		}
	})

	t.Run("numeric_round_trip", func(t *testing.T) {
		tests := []struct {
			precision *int
			scale     *int
		}{
			{nil, nil},
			{ptr(1), ptr(0)},
			{ptr(10), ptr(2)},
			{ptr(99), ptr(99)},
			{ptr(50), ptr(25)},
		}

		for _, tt := range tests {
			encoded, err := EncodeNumeric(tt.precision, tt.scale)
			if err != nil {
				t.Fatalf("EncodeNumeric(%v, %v) error = %v", tt.precision, tt.scale, err)
			}
			p, s, ok := DecodeNumeric(encoded)
			if !ok {
				t.Fatalf("DecodeNumeric(%d) failed", encoded)
			}
			if !intPtrEqual(p, tt.precision) {
				t.Errorf("precision = %v, want %v", p, tt.precision)
			}
			if !intPtrEqual(s, tt.scale) {
				t.Errorf("scale = %v, want %v", s, tt.scale)
			}
		}
	})

	t.Run("text_round_trip", func(t *testing.T) {
		tests := []*int{
			nil,
			ptr(1),
			ptr(100),
			ptr(9999),
			ptr(5000),
		}

		for _, length := range tests {
			encoded, err := EncodeText(length)
			if err != nil {
				t.Fatalf("EncodeText(%v) error = %v", length, err)
			}
			decoded, ok := DecodeText(encoded)
			if !ok {
				t.Fatalf("DecodeText(%d) failed", encoded)
			}
			if !intPtrEqual(decoded, length) {
				t.Errorf("decoded = %v, want %v", decoded, length)
			}
		}
	})
}

// TestMeta tests the Meta and MetaField structures
func TestMeta(t *testing.T) {
	t.Run("creation", func(t *testing.T) {
		schema := []map[int]MetaField{
			{
				1: {C: "id", N: "ID", DT: DataTypeInt64, FK: false},
				2: {C: "name", N: "Name", DT: 10100, FK: false},
			},
		}

		meta := NewMeta(100, 1234567890, "invoice", "Invoice", 370000, []int{50}, schema)

		if meta.I != 100 {
			t.Errorf("I = %d, want 100", meta.I)
		}
		if meta.D != 1234567890 {
			t.Errorf("D = %d, want 1234567890", meta.D)
		}
		if meta.C != "invoice" {
			t.Errorf("C = %q, want %q", meta.C, "invoice")
		}
		if meta.N != "Invoice" {
			t.Errorf("N = %q, want %q", meta.N, "Invoice")
		}
		if meta.MTX != 370000 {
			t.Errorf("MTX = %d, want 370000", meta.MTX)
		}
		if len(meta.TXIS) != 1 || meta.TXIS[0] != 50 {
			t.Errorf("TXIS = %v, want [50]", meta.TXIS)
		}
		if len(meta.Schema) != 1 {
			t.Errorf("Schema length = %d, want 1", len(meta.Schema))
		}
	})

	t.Run("field_creation", func(t *testing.T) {
		field := NewMetaField("user_id", "User ID", DataTypeInt64, true)

		if field.C != "user_id" {
			t.Errorf("C = %q, want %q", field.C, "user_id")
		}
		if field.N != "User ID" {
			t.Errorf("N = %q, want %q", field.N, "User ID")
		}
		if field.DT != DataTypeInt64 {
			t.Errorf("DT = %d, want %d", field.DT, DataTypeInt64)
		}
		if !field.FK {
			t.Errorf("FK = false, want true")
		}
	})

	t.Run("field_by_id", func(t *testing.T) {
		schema := []map[int]MetaField{
			{
				1: {C: "id", N: "ID", DT: DataTypeInt64, FK: false},
				2: {C: "name", N: "Name", DT: 10100, FK: false},
			},
			{
				10: {C: "line_id", N: "Line ID", DT: DataTypeInt64, FK: false},
			},
		}

		meta := NewMeta(100, 0, "invoice", "Invoice", 370000, nil, schema)

		tests := []struct {
			name       string
			groupIndex int
			fieldID    int
			wantCode   string
			wantNil    bool
		}{
			{"group_0_field_1", 0, 1, "id", false},
			{"group_0_field_2", 0, 2, "name", false},
			{"group_1_field_10", 1, 10, "line_id", false},
			{"group_0_field_999", 0, 999, "", true},
			{"group_999_field_1", 999, 1, "", true},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				field := meta.FieldByID(tt.groupIndex, tt.fieldID)
				if tt.wantNil {
					if field != nil {
						t.Errorf("FieldByID(%d, %d) = %v, want nil", tt.groupIndex, tt.fieldID, field)
					}
				} else {
					if field == nil {
						t.Fatalf("FieldByID(%d, %d) = nil, want non-nil", tt.groupIndex, tt.fieldID)
					}
					if field.C != tt.wantCode {
						t.Errorf("FieldByID(%d, %d).C = %q, want %q", tt.groupIndex, tt.fieldID, field.C, tt.wantCode)
					}
				}
			})
		}
	})

	t.Run("field_by_code", func(t *testing.T) {
		schema := []map[int]MetaField{
			{
				1: {C: "id", N: "ID", DT: DataTypeInt64, FK: false},
				2: {C: "name", N: "Name", DT: 10100, FK: false},
			},
		}

		meta := NewMeta(100, 0, "invoice", "Invoice", 370000, nil, schema)

		tests := []struct {
			name       string
			groupIndex int
			code       string
			wantID     int
			wantNil    bool
		}{
			{"found_id", 0, "id", DataTypeInt64, false},
			{"found_name", 0, "name", 10100, false},
			{"not_found", 0, "unknown", 0, true},
			{"invalid_group", 999, "id", 0, true},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				field := meta.FieldByCode(tt.groupIndex, tt.code)
				if tt.wantNil {
					if field != nil {
						t.Errorf("FieldByCode(%d, %q) = %v, want nil", tt.groupIndex, tt.code, field)
					}
				} else {
					if field == nil {
						t.Fatalf("FieldByCode(%d, %q) = nil, want non-nil", tt.groupIndex, tt.code)
					}
					if field.DT != tt.wantID {
						t.Errorf("FieldByCode(%d, %q).DT = %d, want %d", tt.groupIndex, tt.code, field.DT, tt.wantID)
					}
				}
			})
		}
	})

	t.Run("json_marshaling", func(t *testing.T) {
		schema := []map[int]MetaField{
			{
				1: {C: "id", N: "ID", DT: DataTypeInt64, FK: false},
				2: {C: "amount", N: "Amount", DT: 21002, FK: false},
			},
		}

		original := NewMeta(100, 1234567890, "invoice", "Invoice", 370000, []int{50, 51}, schema)

		data, err := json.Marshal(original)
		if err != nil {
			t.Fatalf("json.Marshal() error = %v", err)
		}

		var decoded Meta
		if err := json.Unmarshal(data, &decoded); err != nil {
			t.Fatalf("json.Unmarshal() error = %v", err)
		}

		if !reflect.DeepEqual(original, &decoded) {
			t.Errorf("JSON round-trip failed\nOriginal: %+v\nDecoded:  %+v", original, &decoded)
		}
	})

	t.Run("with_various_data_types", func(t *testing.T) {
		schema := []map[int]MetaField{
			{
				1:  {C: "id", N: "ID", DT: DataTypeInt64, FK: false},
				2:  {C: "active", N: "Active", DT: DataTypeBoolean, FK: false},
				3:  {C: "count", N: "Count", DT: DataTypeInt32, FK: false},
				4:  {C: "created", N: "Created", DT: DataTypeDatetime, FK: false},
				5:  {C: "code", N: "Code", DT: DataTypeUUID, FK: false},
				6:  {C: "data", N: "Data", DT: DataTypeJSONB, FK: false},
				7:  {C: "name", N: "Name", DT: 10100, FK: false},
				8:  {C: "amount", N: "Amount", DT: 21002, FK: false},
				9:  {C: "price", N: "Price", DT: 20000, FK: false},
				10: {C: "notes", N: "Notes", DT: 10000, FK: false},
			},
		}

		meta := NewMeta(100, 0, "entity", "Entity", 370000, nil, schema)

		for id := 1; id <= 10; id++ {
			field := meta.FieldByID(0, id)
			if field == nil {
				t.Errorf("FieldByID(0, %d) = nil, want non-nil", id)
				continue
			}
			if !IsValid(field.DT) {
				t.Errorf("Field %d has invalid data type: %d", id, field.DT)
			}
		}
	})
}

// TestDataTypeMapping tests the data type mapping utilities
func TestDataTypeMapping(t *testing.T) {
	t.Run("get_postgres_type", func(t *testing.T) {
		tests := []struct {
			typeID int
			want   string
			ok     bool
		}{
			{DataTypeInt32, "integer", true},
			{DataTypeInt64, "bigint", true},
			{DataTypeBoolean, "boolean", true},
			{20000, "numeric", true},
			{21002, "numeric(10,2)", true},
			{10000, "text", true},
			{10100, "varchar(100)", true},
			{999, "", false},
		}

		for _, tt := range tests {
			got, ok := GetPostgresType(tt.typeID)
			if ok != tt.ok {
				t.Errorf("GetPostgresType(%d) ok = %v, want %v", tt.typeID, ok, tt.ok)
				continue
			}
			if got != tt.want {
				t.Errorf("GetPostgresType(%d) = %q, want %q", tt.typeID, got, tt.want)
			}
		}
	})

	t.Run("parse_data_type_id", func(t *testing.T) {
		tests := []struct {
			name     string
			typeName string
			want     *int
		}{
			{"integer", "integer", ptr(DataTypeInt32)},
			{"bigint", "bigint", ptr(DataTypeInt64)},
			{"boolean", "boolean", ptr(DataTypeBoolean)},
			{"numeric", "numeric", ptr(NumericBase)},
			{"text", "text", ptr(TextBase)},
			{"int2", "int2", ptr(DataTypeSmallint)},
			{"INTEGER", "INTEGER", ptr(DataTypeInt32)},
			{"parameterized", "numeric(10,2)", nil},
			{"unknown", "unknown", nil},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got := ParseDataTypeID(tt.typeName)
				if !intPtrEqual(got, tt.want) {
					t.Errorf("ParseDataTypeID(%q) = %v, want %v", tt.typeName, got, tt.want)
				}
			})
		}
	})

	t.Run("parse_registered_data_type_id", func(t *testing.T) {
		tests := []struct {
			name     string
			typeName string
			want     *int
		}{
			{"SMALLINT", "SMALLINT", ptr(DataTypeSmallint)},
			{"INT16", "INT16", ptr(DataTypeSmallint)},
			{"INT32", "INT32", ptr(DataTypeInt32)},
			{"integer", "integer", ptr(DataTypeInt32)},
			{"TEXT", "TEXT", ptr(TextBase)},
			{"int32", "int32", ptr(DataTypeInt32)},
			{"unknown", "unknown", nil},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got := ParseRegisteredDataTypeID(tt.typeName)
				if !intPtrEqual(got, tt.want) {
					t.Errorf("ParseRegisteredDataTypeID(%q) = %v, want %v", tt.typeName, got, tt.want)
				}
			})
		}
	})

	t.Run("required_data_type", func(t *testing.T) {
		tests := []struct {
			name       string
			columnType int
			want       *int
		}{
			{"version_column", 200302, ptr(DataTypeInt32)},
			{"status_column", 200402, ptr(DataTypeInt32)},
			{"no_constraint", 100000, nil},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got := GetRequiredDataType(tt.columnType)
				if !intPtrEqual(got, tt.want) {
					t.Errorf("GetRequiredDataType(%d) = %v, want %v", tt.columnType, got, tt.want)
				}
			})
		}
	})

	t.Run("column_data_type_validation", func(t *testing.T) {
		tests := []struct {
			name       string
			columnType int
			dataType   int
			want       bool
		}{
			{"no_constraint_valid", 100000, DataTypeInt32, true},
			{"no_constraint_invalid", 100000, 999, false},
			{"version_correct", 200302, DataTypeInt32, true},
			{"version_wrong", 200302, DataTypeInt64, false},
			{"status_correct", 200402, DataTypeInt32, true},
			{"status_wrong", 200402, DataTypeBoolean, false},
		}

		for _, tt := range tests {
			t.Run(tt.name, func(t *testing.T) {
				got := IsValidColumnDataType(tt.columnType, tt.dataType)
				if got != tt.want {
					t.Errorf("IsValidColumnDataType(%d, %d) = %v, want %v", tt.columnType, tt.dataType, got, tt.want)
				}
			})
		}
	})

	t.Run("integration", func(t *testing.T) {
		// Parse type name, convert to PostgreSQL, validate
		typeName := "INT32"
		id := ParseRegisteredDataTypeID(typeName)
		if id == nil {
			t.Fatalf("ParseRegisteredDataTypeID(%q) = nil", typeName)
		}

		pgType, ok := GetPostgresType(*id)
		if !ok || pgType != "integer" {
			t.Errorf("GetPostgresType(%d) = %q, %v; want %q, true", *id, pgType, ok, "integer")
		}

		if !IsValidColumnDataType(100000, *id) {
			t.Errorf("IsValidColumnDataType(100000, %d) = false, want true", *id)
		}

		if !IsValidColumnDataType(200302, *id) {
			t.Errorf("IsValidColumnDataType(200302, %d) = false, want true", *id)
		}
	})
}

// Helper functions

func ptr(i int) *int {
	return &i
}

func intPtrEqual(a, b *int) bool {
	if a == nil && b == nil {
		return true
	}
	if a == nil || b == nil {
		return false
	}
	return *a == *b
}
