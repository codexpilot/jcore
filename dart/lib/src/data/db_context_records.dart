part of 'db_context.dart';

extension _DbContextRecords on DbContext {
  static final _rowOrigins = Expando<_RecordOrigin>();
  static final _draftScopes = Expando<Object>();

  RecordX _openForEdit(
    DataModel model,
    int modelId,
    dynamic recordId,
    Map<String, DataModel> cachedSections,
    Map<String, List<Set<String>>> sectionFieldsPresent,
  ) {
    final origin = _checkModel(model, modelId, recordId);
    final versionValue = model.fieldByCode('v', 0);
    final draft = RecordX(
      modelId: modelId,
      recordId: recordId ?? origin?.recordId,
      schemaVersion: 1,
      recordVersion:
          origin?.recordVersion ?? JxCodec.recordVersion(versionValue),
      cachedModel: model,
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
    // The server has accepted the write even if its returned row is invalid.
    if (draft != null && result.isSuccess) markQueryWritten(queryId);

    if (result.data.length != 1) {
      throw const FormatException(
        'A record operation must return one main row.',
      );
    }

    final record = _trackRecord(
      result,
      modelId,
      draft != null && recordId == 0 ? null : recordId,
    );
    return record;
  }

  void _checkDraft(RecordX draft) {
    final scope = _draftScopes[draft];
    if (scope != null) _requireScope(scope);

    final model = draft.cachedModel;
    if (model == null) return;
    final origin = _checkModel(model, draft.modelId, draft.recordId);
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

  _RecordOrigin? _checkModel(DataModel model, int modelId, dynamic recordId) {
    final origin = _rowOrigins[model];
    if (origin != null) {
      _requireScope(origin.scope);
      if ((origin.modelId != null && origin.modelId != modelId) ||
          (recordId != null &&
              origin.recordId != null &&
              !_sameRecordId(recordId, origin.recordId))) {
        throw ArgumentError(
          'The model belongs to a different model or record.',
        );
      }
    }
    return origin;
  }

  bool _sameRecordId(Object? first, Object? second) {
    if (first is int && second is BigInt) return BigInt.from(first) == second;
    if (first is BigInt && second is int) return first == BigInt.from(second);
    return first == second;
  }

  DataModel _trackRecord(DataModel model, int modelId, dynamic recordId) {
    final resultId = model.fieldByCode('i', 0);

    // Validate and update recordId from result
    if (resultId != null) {
      if (recordId != null && !_sameRecordId(recordId, resultId)) {
        throw FormatException('Expected record $recordId, got $resultId.');
      }
      recordId = resultId;
    }

    // Keep origin metadata independent when a service reuses a result object.
    final versionValue = model.fieldByCode('v', 0);
    final scoped = DataModel(
      data: model.data,
      meta: model.meta,
      resultMessage: model.resultMessage,
      pagination: model.pagination,
    );
    _rowOrigins[scoped] = (
      scope: _scope,
      modelId: modelId,
      recordId: recordId,
      recordVersion: JxCodec.recordVersion(versionValue),
      sectionIdentityCodes: const {},
    );

    return scoped;
  }
}

typedef _RecordOrigin = ({
  Object scope,
  int? modelId,
  dynamic recordId,
  int? recordVersion,
  Map<String, String> sectionIdentityCodes,
});
