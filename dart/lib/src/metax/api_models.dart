import 'package:jcore/data.dart'
    show ProjectionMismatch, QueryFailure, parseRegisteredDataTypeId;

import '../model/typex.dart' show TypeXMetadata;

class ApiModel {
  const ApiModel({
    required this.id,
    required this.code,
    required this.name,
    required this.readQueryId,
    required int? writeQueryId,
    this.composedQueryIds = const {},
    this.modelType = 300000,
  }) : registeredWrite = writeQueryId;

  final int id;
  final String code;
  final String name;
  final int readQueryId;
  final int? registeredWrite;
  int get writeQueryId =>
      registeredWrite ?? (throw StateError('No registered write for $code.'));
  final Set<int> composedQueryIds;
  final int modelType;
}

class ApiField {
  const ApiField({
    required this.id,
    required this.code,
    required this.name,
    required this.position,
    required this.typeId,
    required this.typeName,
    this.isArray = false,
    this.encoding,
    this.catalogTypeId,
    this.fieldTypeId,
  });

  factory ApiField.fromProjection(Map<String, dynamic> json) {
    final typeName = (json['dataTypeName'] as String).toUpperCase();
    return ApiField(
      id: json['id'] as int,
      code: json['code'] as String,
      name: json['name'] as String,
      position: json['position'] as int,
      // Convert AIXHub type IDs to JCore type IDs
      typeId:
          parseRegisteredDataTypeId(typeName) ??
          (throw FormatException('Unknown AIXHub type name: $typeName')),
      typeName: typeName,
      isArray: json['isArray'] == true,
      encoding: json['encoding'] as String?,
    );
  }

  final int id;
  final String code;
  final String name;
  final int position;
  final int typeId;
  final String typeName;
  final bool isArray;
  final String? encoding;
  final int? catalogTypeId;
  final int? fieldTypeId;

  ApiField asCatalogField(Map<String, dynamic> definition) => ApiField(
    id: definition['i'] as int,
    code: code,
    name: definition['n'] as String,
    position: position,
    typeId: typeId,
    typeName: typeName,
    isArray: isArray,
    encoding: encoding,
    catalogTypeId: definition['dt'] as int?,
    fieldTypeId: definition['ftx'] as int?,
  );
}

class DomainXEntry {
  const DomainXEntry({
    required this.id,
    required this.name,
    required this.active,
    required this.parent,
  });

  factory DomainXEntry.fromQueryRow(Map<String, dynamic> row) {
    int domainId(Object? id) {
      if (id is! BigInt || id.toSigned(32) != id || id == BigInt.zero) {
        throw const FormatException('Invalid domain ID');
      }
      return id.toInt();
    }

    return DomainXEntry(
      id: domainId(row['i']),
      name: row['n'] as String,
      active: row['a'] as int,
      parent: domainId(row['p']),
    );
  }

  final int id;
  final String name;
  final int active;
  final int parent;
}

class TypeXEntry implements TypeXMetadata {
  const TypeXEntry({
    required this.id,
    required this.key,
    required this.name,
    required this.group,
    required this.code,
    required this.active,
    this.dateLastEdit,
    this.lastEditor,
    this.dataType,
  });

  factory TypeXEntry.fromJson(Map<String, dynamic> json) => TypeXEntry(
    id: json['i'] as int,
    key: json['k'] as int,
    name: json['n'] as String,
    group: json['tgi'] as int,
    code: json['c'] as String,
    active: json['a'] as int,
    dateLastEdit: json['d'] as int?,
    lastEditor: json['e'] as int?,
    dataType: json['dt'] as int?,
  );

  @override
  final int id;
  final int key;
  @override
  final String name;
  @override
  final int group;
  final String code;
  @override
  final int active;
  final int? dateLastEdit;
  final int? lastEditor;
  final int? dataType;

  String get displayName => '$id - $name';
  bool get isActive => active == 1;
}

final class ApiProjectionMismatch extends ApiException
    implements ProjectionMismatch {
  const ApiProjectionMismatch(super.message);
}

class ApiException implements QueryFailure {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  bool get accessDenied => statusCode == 403;

  @override
  String toString() => message;
}
