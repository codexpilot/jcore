/// data - Data types, exact numeric values, and grouped JX interchange format.
library;

// Data type constants and registry.
export 'src/model/datatypex.dart';
export 'src/registry/datatype_registry.dart';
export 'src/data/data_type_mapping.dart';
export 'src/data/numeric.dart';

// Numeric value validation.
export 'src/data/numeric_value_validation.dart';

// Data operations service interface.
export 'src/data/query_service.dart';

// Database context and row structures.
export 'src/data/db_context.dart';
export 'src/model/data_model.dart'
    hide decodeQueryBytes, decodeComposedBytes, decodePortableQuery;
export 'src/model/metadata.dart';
export 'src/data/record_x.dart';

// JX data encoding/decoding.
export 'src/codec/jx_codec.dart';
