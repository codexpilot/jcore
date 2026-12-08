part of 'db_context.dart';

extension _DbContextRecords on DbContext {
  static final _rowOrigins = Expando<_RecordOrigin>();
  static final _draftScopes = Expando<Object>();

  RecordX _openForEdit(
    Map<String, dynamic> row,
    int modelId,
    dynamic recordId,
    Map<String, List<Map<String, dynamic>>> cachedSections,
  ) {
    final origin = _checkRow(row, modelId, recordId);
    final draft = RecordX(
      modelId: modelId,
      recordId: recordId ?? origin?.recordId,
      schemaVersion: 1,
      recordVersion: origin?.recordVersion ?? JxCodec.recordVersion(row['v']),
      cachedRow: row,
      cachedSections: cachedSections,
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

  Future<Map<String, dynamic>> _queryRecord(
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

    // Build map from positional row for edit API boundary
    final data = <String, dynamic>{};
    final row = result.data[0];
    for (var i = 1; i < result.meta.length; i++) {
      final field = result.meta[i];
      if (i - 1 < row.length) {
        data[field.c] = row[i - 1];
      }
    }

    return _trackRecord(
      data,
      modelId,
      draft != null && recordId == 0 ? null : recordId,
    );
  }

  void _checkDraft(RecordX draft) {
    final scope = _draftScopes[draft];
    if (scope != null) _requireScope(scope);

    final row = draft.cachedRow;
    if (row == null) return;
    final origin = _checkRow(row, draft.modelId, draft.recordId);
    if (origin == null) return;
    if ((origin.recordId != null && draft.recordId != origin.recordId) ||
        (origin.recordVersion != null &&
            draft.recordVersion != origin.recordVersion)) {
      throw ArgumentError(
        'The draft must use the loaded record ID and version.',
      );
    }
  }

  _RecordOrigin? _checkRow(
    Map<String, dynamic> row,
    int modelId,
    dynamic recordId,
  ) {
    final origin = _rowOrigins[row];
    if (origin != null) {
      _requireScope(origin.scope);
      if (origin.modelId != modelId ||
          (recordId != null &&
              origin.recordId != null &&
              recordId != origin.recordId)) {
        throw ArgumentError('The row belongs to a different model or record.');
      }
    }
    return origin;
  }

  Map<String, dynamic> _trackRecord(
    Map<String, dynamic> data,
    int modelId,
    dynamic recordId,
  ) {
    final resultId = data['i'];

    // Validate and update recordId from result
    if (resultId != null) {
      if (recordId != null && recordId != resultId) {
        throw FormatException('Expected record $recordId, got $resultId.');
      }
      recordId = resultId;
    }

    // Store origin metadata for this row
    _rowOrigins[data] = (
      scope: _scope,
      modelId: modelId,
      recordId: recordId,
      recordVersion: JxCodec.recordVersion(data['v']),
      sectionIdentityCodes: const {},
    );

    return data;
  }
}

typedef _RecordOrigin = ({
  Object scope,
  int modelId,
  dynamic recordId,
  int? recordVersion,
  Map<String, String> sectionIdentityCodes,
});
