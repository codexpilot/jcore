/// MetaX models for AIX metadata tables
///
/// This library provides Dart models for the AIX MetaX types:
/// - DomainX: Domain hierarchy (cox.domainx)
/// - TypeG: Type groups (cox.typeg)
/// - TypeX: Type catalog (cox.typex)
/// - TableX: Physical tables (mx.tablex)
/// - ColumnX: Physical columns (mx.columnx)
/// - ModelX: Logical models (mx.modelx)
/// - FieldX: Logical fields (mx.fieldx)
/// - QueryX: Query operations (mx.queryx)
/// - ParamX: Query parameters (mx.paramx)
/// - SqlX: SQL implementations (mx.sqlx)
/// - MapX: Unified registry for constraints, relationships, and value mappings (mx.mapx)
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
