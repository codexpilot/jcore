/// data - Data types, exact numeric values, and grouped JX interchange format.
library;

// Data type registry and exact decimal values.
export 'src/data/data_type_registry.dart';
export 'src/data/data_type_mapping.dart';
export 'src/data/numeric.dart';

// Numeric value validation.
export 'src/data/numeric_value_validation.dart';

// Data operations service interface.
export 'src/data/query_service.dart';

// Database context and row structures.
export 'src/data/db_context.dart';
export 'src/model/jx_table.dart';
export 'src/model/meta.dart';
export 'src/data/record_x.dart';

// JX data encoding/decoding.
export 'src/codec/jx_codec.dart';
