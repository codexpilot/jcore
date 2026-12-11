/// Generic editable JSON representation of one ModelX record.
///
/// RecordX provides a clean editing interface for composed and non-composed
/// models. It carries the model ID, record identity when available, and
/// the schema revision and record version separately. Editing a RecordX
/// leaves the cached model untouched.
library;

import '../model/data_model.dart';
import 'edited_values.dart';

/// Editable record representation for MJUX.
///
/// Usage:
/// ```dart
/// // Load and open for editing (positional DataModel)
/// final model = await DbContext.instance.fetchRecord(modelId: 500, recordId: 1);
/// final editable = DbContext.instance.openForEdit(
///   model,
///   modelId: 500,
///   recordId: 1,
/// );
///
/// // Edit fields (by field code)
/// editable.setField('customer_name', 'New Customer');
/// editable.setField('total_amount', '2500.00');
///
/// // Edit sections (map-based interface over positional storage)
/// editable.setSectionRow('invoiceDetails', 0, {
///   'product_name': 'Updated Product',
///   'quantity': 20,
/// });
///
/// // Add new section row
/// editable.addSectionRow('invoiceDetails', {
///   'line_id': 3,
///   'product_name': 'New Product',
///   'quantity': 5,
/// });
///
/// // Remove section row
/// editable.removeSectionRow('invoiceDetails', 1);
///
/// // Save changes (returns positional DataModel)
/// final saved = await DbContext.instance.saveChanges(editable);
/// ```
class RecordX {
  /// Model ID this record belongs to
  final int modelId;

  /// Record ID (null for new records). Supports int, String, or other types
  /// for exact large IDs on Flutter Web and custom ID formats.
  final dynamic recordId;

  /// Version of the schema used by this draft.
  final int schemaVersion;

  /// Version of the persisted record for optimistic concurrency.
  final int? recordVersion;

  /// Original cached root model (immutable positional DataModel).
  final DataModel? _cachedModel;

  /// Original cached section models, keyed by section key (positional DataModels).
  final Map<String, DataModel> _cachedSections;

  /// Fields present in each section (for sparse updates).
  final Map<String, List<Set<String>>> _sectionFieldsPresent;

  /// Wire ID code for each section that declares one.
  final Map<String, String> _sectionIdentityCodes;

  /// Pending field edits, including explicit nulls, keyed by wire code.
  final Map<String, dynamic> _fieldEdits = {};

  /// Pending section edits
  final Map<String, _SectionEdit> _sectionEdits = {};

  RecordX({
    required this.modelId,
    this.recordId,
    required this.schemaVersion,
    this.recordVersion,
    this._cachedModel,
    Map<String, DataModel> cachedSections = const {},
    Map<String, List<Set<String>>> sectionFieldsPresent = const {},
    Map<String, String> sectionIdentityCodes = const {},
  }) : _cachedSections = Map.unmodifiable(cachedSections),
       _sectionFieldsPresent = Map.unmodifiable(sectionFieldsPresent),
       _sectionIdentityCodes = Map.unmodifiable(sectionIdentityCodes);

  /// Check if record has unsaved changes
  bool get isDirty => _fieldEdits.isNotEmpty || _sectionEdits.isNotEmpty;

  /// Get a field by its wire code.
  dynamic getField(String fieldCode) {
    if (_fieldEdits.containsKey(fieldCode)) {
      return _fieldEdits[fieldCode];
    }
    final model = _cachedModel;
    if (model == null) return null;

    // Positional access via metadata
    return model.fieldByCode(fieldCode, 0);
  }

  /// Set a field by its wire code.
  /// An explicit null clears a nullable field.
  void setField(String fieldCode, dynamic value) {
    _validateEditKey(fieldCode);
    final model = _cachedModel;
    final hasOriginal =
        model != null &&
        model.data.isNotEmpty &&
        model.columnIndexByCode(fieldCode) >= 0;
    if (hasOriginal &&
        editedValuesEqual(model.fieldByCode(fieldCode, 0), value)) {
      _fieldEdits.remove(fieldCode);
    } else {
      _fieldEdits[fieldCode] = copyEditedValue(value);
    }
  }

  /// Get section rows (returns edited rows if changed, otherwise cached rows)
  List<Map<String, dynamic>> getSectionRows(String sectionKey) {
    final edit = _sectionEdits[sectionKey];
    if (edit != null) {
      return edit.getRows();
    }

    return _cachedSectionRows(sectionKey);
  }

  List<Map<String, dynamic>> _cachedSectionRows(String sectionKey) {
    // Convert positional DataModel to List<Map<String, dynamic>> for editing
    final sectionModel = _cachedSections[sectionKey];
    if (sectionModel == null) return [];

    final fieldsPresent = _sectionFieldsPresent[sectionKey];

    final rows = <Map<String, dynamic>>[];
    for (var rowIndex = 0; rowIndex < sectionModel.data.length; rowIndex++) {
      final row = <String, dynamic>{};
      for (var colIndex = 1; colIndex < sectionModel.meta.length; colIndex++) {
        final field = sectionModel.meta[colIndex];

        // Include field if: no tracking (backward compatible) OR it was present in original
        final shouldInclude =
            fieldsPresent == null ||
            (rowIndex < fieldsPresent.length &&
                fieldsPresent[rowIndex].contains(field.c));

        if (shouldInclude) {
          row[field.c] = sectionModel.fieldAt(rowIndex, colIndex - 1);
        }
      }
      rows.add(row);
    }
    return rows;
  }

  /// Set entire section rows (replaces all rows)
  void setSectionRows(String sectionKey, List<Map<String, dynamic>> rows) {
    _validateEditKey(sectionKey);
    final edit = _SectionEdit(
      rows,
      identityCode: _sectionIdentityCodes[sectionKey],
    );
    _storeSectionEdit(sectionKey, edit);
  }

  /// Update a specific section row by stable ID
  void setSectionRowById(
    String sectionKey,
    dynamic id,
    Map<String, dynamic> row,
  ) {
    _editSection(sectionKey, (edit) => edit.updateRowById(id, row));
  }

  /// Update a specific section row by index.
  void setSectionRow(String sectionKey, int index, Map<String, dynamic> row) {
    _editSection(
      sectionKey,
      (edit) => edit.updateRowById(edit.idAt(index), row),
    );
  }

  /// Add a new row to a section (assigns an internal ID when needed).
  void addSectionRow(String sectionKey, Map<String, dynamic> row) {
    _editSection(sectionKey, (edit) => edit.addRow(row));
  }

  /// Remove a row from a section by index.
  void removeSectionRow(String sectionKey, int index) {
    _editSection(sectionKey, (edit) => edit.removeRowById(edit.idAt(index)));
  }

  /// Remove a row from a section by stable ID
  void removeSectionRowById(String sectionKey, dynamic id) {
    _editSection(sectionKey, (edit) => edit.removeRowById(id));
  }

  void _editSection(String key, bool Function(_SectionEdit) apply) {
    _validateEditKey(key);
    final model = _cachedSections[key];
    final edit =
        _sectionEdits[key] ??
        (model == null
            ? _SectionEdit([], identityCode: _sectionIdentityCodes[key])
            : _SectionEdit.fromModel(
                model,
                identityCode: _sectionIdentityCodes[key],
                fieldsPresent: _sectionFieldsPresent[key],
              ));
    if (apply(edit)) {
      _storeSectionEdit(key, edit);
    }
  }

  void _storeSectionEdit(String key, _SectionEdit edit) {
    if (_cachedSections.containsKey(key) &&
        edit.getRemovedIds().isEmpty &&
        editedValuesEqual(edit.getRows(), _cachedSectionRows(key))) {
      _sectionEdits.remove(key);
    } else {
      _sectionEdits[key] = edit;
    }
  }

  void _validateEditKey(String key) {
    if (key == 'i' || key == 'v' || key.startsWith('_removed_')) {
      throw ArgumentError.value(key, 'key', 'Reserved record control key');
    }
  }

  /// Export to JSON for save operation
  ///
  /// Returns a map with:
  /// - i: record ID (0 for new records)
  /// - v: record version, when available
  /// - edited field keys and values
  /// - section keys with their edited rows
  /// - _removed_{sectionKey}: array of removed row IDs
  ///
  /// Omitted fields mean no change, explicit null clears nullable field.
  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'i': recordId ?? 0,
      if (recordVersion != null) 'v': recordVersion,
    };

    // Add edited fields
    _fieldEdits.forEach((key, value) {
      json[key] = value;
    });

    // Add edited sections with removed IDs
    _sectionEdits.forEach((key, edit) {
      json[key] = edit.getRows();
      final removed = edit.getRemovedIds();
      if (removed.isNotEmpty) {
        json['_removed_$key'] = removed;
      }
    });

    return json;
  }

  /// Get the original cached root model (immutable positional DataModel)
  DataModel? get cachedModel => _cachedModel;

  /// Reset all edits (clear dirty state)
  void reset() {
    _fieldEdits.clear();
    _sectionEdits.clear();
  }
}

/// A positional section row with the field codes describing its columns.
class _SectionRow {
  _SectionRow(this.codes, this.values);

  factory _SectionRow.fromMap(Map<String, dynamic> row) =>
      _SectionRow(row.keys.toList(), row.values.map(copyEditedValue).toList());

  final List<String> codes;
  final List<dynamic> values;

  Map<String, dynamic> toMap() => {
    for (var index = 0; index < codes.length; index++)
      codes[index]: values[index],
  };
}

/// Track positional rows in insertion order and persisted IDs removed by the draft.
class _SectionEdit {
  static const _legacyIdentityCodes = ['line_id', 'payment_id', 'id', 'i'];

  final String? identityCode;
  final _rowsById = <Object, _SectionRow>{};
  final _persistedIds = <Object>{};
  final _removedIds = <Object>{};

  _SectionEdit(List<Map<String, dynamic>> rows, {required this.identityCode}) {
    for (final row in rows) {
      _addInitial(_SectionRow.fromMap(row));
    }
  }

  _SectionEdit.fromModel(
    DataModel model, {
    required this.identityCode,
    List<Set<String>>? fieldsPresent,
  }) {
    final codes = model.meta.skip(1).map((field) => field.c).toList();
    if (fieldsPresent != null && fieldsPresent.length != model.data.length) {
      throw const FormatException(
        'Section field-presence count does not match rows.',
      );
    }
    for (var rowIndex = 0; rowIndex < model.data.length; rowIndex++) {
      final row = model.data[rowIndex];
      if (row.length != codes.length) {
        throw const FormatException(
          'Section row does not match its projection.',
        );
      }
      final present = fieldsPresent?[rowIndex];
      if (present != null && !codes.toSet().containsAll(present)) {
        throw const FormatException(
          'Section presence references an unknown field.',
        );
      }
      _addInitial(
        _SectionRow(
          [
            for (final code in codes)
              if (present == null || present.contains(code)) code,
          ],
          [
            for (var index = 0; index < codes.length; index++)
              if (present == null || present.contains(codes[index])) row[index],
          ],
        ),
      );
    }
  }

  void _addInitial(_SectionRow row) {
    final id = _explicitId(row);
    _insertRow(id ?? Object(), row);
    if (id != null) _persistedIds.add(id);
  }

  String? _identityCodeIn(_SectionRow row) {
    if (identityCode != null) return identityCode;
    for (final code in _legacyIdentityCodes) {
      if (row.codes.contains(code)) return code;
    }
    return null;
  }

  Object? _explicitId(_SectionRow row) {
    final index = row.codes.indexOf(_identityCodeIn(row) ?? '');
    if (index < 0) return null;
    final id = row.values[index];
    return switch (id) {
      int value when value > 0 => value,
      BigInt value when value > BigInt.zero => value,
      String value when value.isNotEmpty && value != '0' => value,
      _ => null,
    };
  }

  void _insertRow(Object id, _SectionRow row) {
    if (_rowsById.containsKey(id)) {
      throw ArgumentError.value(id, 'id', 'Duplicate section row ID');
    }
    _rowsById[id] = row;
  }

  Object? idAt(int index) => index >= 0 && index < _rowsById.length
      ? _rowsById.keys.elementAt(index)
      : null;

  bool updateRowById(Object? id, Map<String, dynamic> row) {
    if (id == null) return false;
    final current = _rowsById[id];
    if (current == null) return false;

    final updated = Map<String, dynamic>.of(row);
    final code = _identityCodeIn(current);
    final index = code == null ? -1 : current.codes.indexOf(code);
    if (index >= 0) {
      final identity = current.values[index];
      if (updated.containsKey(code) && updated[code] != identity) {
        throw ArgumentError.value(
          updated[code],
          code,
          'Cannot change a section row ID',
        );
      }
      updated[code!] = identity;
    }
    _rowsById[id] = _SectionRow.fromMap(updated);
    return true;
  }

  bool addRow(Map<String, dynamic> row) {
    final positional = _SectionRow.fromMap(row);
    final id = _explicitId(positional) ?? Object();
    _insertRow(id, positional);
    _removedIds.remove(id);
    return true;
  }

  bool removeRowById(Object? id) {
    if (id == null || _rowsById.remove(id) == null) return false;
    if (_persistedIds.contains(id)) _removedIds.add(id);
    return true;
  }

  List<Map<String, dynamic>> getRows() => [
    for (final row in _rowsById.values) row.toMap(),
  ];

  List<Object> getRemovedIds() => _removedIds.toList();
}
