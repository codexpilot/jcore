part of 'db_context.dart';

extension _DbContextRecords on DbContext {
  static final _rowOrigins = Expando<_RecordOrigin>();
  static final _draftScopes = Expando<Object>();

  RecordX _openForEdit(
    DataModel model,
    int modelId,
    int rowIndex,
    dynamic recordId,
    Map<String, DataModel> cachedSections,
    Map<String, List<Set<String>>> sectionFieldsPresent,
  ) {
    if (rowIndex < 0 || rowIndex >= model.data.length) {
      throw RangeError.index(rowIndex, model.data);
    }
    if (model.modelId != null && model.modelId != modelId) {
      throw ArgumentError('The model belongs to a different model ID.');
    }
    final origin = _checkRow(model, modelId, recordId);
    for (final section in cachedSections.values) {
      final sectionOrigin = _rowOrigins[section];
      if (sectionOrigin != null) _requireScope(sectionOrigin.scope);
    }
    final rowId = model.fieldByCode('i', rowIndex);
    if (recordId != null && rowId != null && !_sameRecordId(recordId, rowId)) {
      throw ArgumentError('The row belongs to a different record.');
    }
    final draft = RecordX(
      modelId: modelId,
      recordId: recordId ?? origin?.recordId ?? rowId,
      schemaVersion: 1,
      recordVersion:
          origin?.recordVersion ??
          _recordVersion(model.fieldByCode('v', rowIndex)),
      cachedModel: model,
      cachedRowIndex: rowIndex,
      cachedSections: cachedSections,
      sectionFieldsPresent: sectionFieldsPresent,
      sectionIdentityCodes: origin?.sectionIdentityCodes ?? const {},
    );
    _draftScopes[draft] = _scope;
    return draft;
  }

  RecordX _openForCreate(int modelId) {
    final draft = RecordX(
      modelId: modelId,
      schemaVersion: 1,
      sectionIdentityCodes: const {},
    );
    _draftScopes[draft] = _scope;
    return draft;
  }

  Future<DataModel> _queryRecord(
    int queryId,
    int modelId,
    dynamic recordId, {
    RecordX? draft,
  }) async {
    final scope = _scope;
    if (draft != null) _checkDraft(draft);
    if (draft != null) _draftScopes[draft] = scope;

    final result = await _executeModel(
      queryId,
      draft?.toJson() ?? {'i': recordId},
    );
    _requireScope(scope);

    if (result.data.length != 1) {
      throw const FormatException(
        'A record operation must return one main row.',
      );
    }

    return _trackRecord(
      result,
      modelId,
      draft != null && recordId == 0 ? null : recordId,
    );
  }

  void _checkDraft(RecordX draft) {
    final scope = _draftScopes[draft];
    if (scope != null) _requireScope(scope);

    final model = draft.cachedModel;
    if (model == null) return;
    final origin = _checkRow(model, draft.modelId, draft.recordId);
    if (origin == null) return;
    if ((origin.recordId != null &&
            !_sameRecordId(draft.recordId, origin.recordId)) ||
        (origin.recordVersion != null &&
            draft.recordVersion != origin.recordVersion)) {
      throw ArgumentError(
        'The draft must use the loaded record ID and version.',
      );
    }
  }

  _RecordOrigin? _checkRow(DataModel model, int modelId, dynamic recordId) {
    final origin = _rowOrigins[model];
    if (origin != null) {
      _requireScope(origin.scope);
      if ((origin.modelId != null && origin.modelId != modelId) ||
          (recordId != null &&
              origin.recordId != null &&
              !_sameRecordId(recordId, origin.recordId))) {
        throw ArgumentError('The row belongs to a different model or record.');
      }
    }
    return origin;
  }

  bool _sameRecordId(Object? first, Object? second) {
    if (first is int && second is BigInt) return BigInt.from(first) == second;
    if (first is BigInt && second is int) return first == BigInt.from(second);
    return first == second;
  }

  int? _recordVersion(Object? value) {
    if (value is BigInt) {
      if (value < BigInt.zero || value > BigInt.from(9007199254740991)) {
        throw FormatException('Invalid record version: $value.');
      }
      return value.toInt();
    }
    return JxCodec.recordVersion(value);
  }

  /// Create a context-owned result so another context cannot overwrite its origin.
  DataModel _scopeModel(
    DataModel model, {
    int? modelId,
    dynamic recordId,
    int? recordVersion,
  }) {
    final scoped = DataModel(
      data: model.data,
      meta: model.meta,
      resultMessage: model.resultMessage,
      pagination: model.pagination,
    );
    _rowOrigins[scoped] = (
      scope: _scope,
      modelId: model.modelId ?? modelId,
      recordId: recordId,
      recordVersion: recordVersion,
      sectionIdentityCodes: const {},
    );
    return scoped;
  }

  DataModel _trackRecord(DataModel data, int modelId, dynamic recordId) {
    if (data.modelId != null && data.modelId != modelId) {
      throw FormatException('Expected model $modelId, got ${data.modelId}.');
    }
    final resultId = data.fieldByCode('i', 0);

    // Validate and update recordId from result
    if (resultId != null) {
      if (recordId != null && !_sameRecordId(recordId, resultId)) {
        throw FormatException('Expected record $recordId, got $resultId.');
      }
      recordId = resultId;
    }

    return _scopeModel(
      data,
      modelId: modelId,
      recordId: recordId,
      recordVersion: _recordVersion(data.fieldByCode('v', 0)),
    );
  }
}

typedef _RecordOrigin = ({
  Object scope,
  int? modelId,
  dynamic recordId,
  int? recordVersion,
  Map<String, String> sectionIdentityCodes,
});
