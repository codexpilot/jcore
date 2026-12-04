/// Model definitions for JCore MetaX types
///
/// This library provides Dart models for the JCore MetaX system:
/// - DomainX: Domain hierarchy and organization
/// - TypeG: Type groups (catalog groups)
/// - TypeX: Type catalog entries
/// - TableX: Physical table definitions (database schema)
/// - ColumnX: Physical column definitions
/// - ModelX: Logical model definitions (business entities)
/// - FieldX: Logical field definitions
/// - QueryX: Query operation definitions
/// - ParamX: Query parameter definitions
/// - SqlX: SQL implementation definitions
/// - MapX: Relationship and mapping registry
///
/// These models represent the metadata layer that drives JCore's
/// metadata-driven architecture, separating logical models (ModelX/FieldX)
/// from physical storage (TableX/ColumnX).
library;

export 'src/model/domainx.dart';
export 'src/model/typeg.dart';
export 'src/model/typex.dart';
export 'src/model/tablex.dart';
export 'src/model/columnx.dart';
export 'src/model/modelx.dart';
export 'src/model/fieldx.dart';
export 'src/model/queryx.dart';
export 'src/model/paramx.dart';
export 'src/model/sqlx.dart';
export 'src/model/mapx.dart';
