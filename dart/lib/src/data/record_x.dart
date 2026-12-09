/// Generic editable JSON representation of one ModelX record.
///
/// RecordX provides a clean editing interface for composed and non-composed
/// models. It carries the model ID, record identity when available, and
/// the schema revision and record version separately. Editing a RecordX
/// leaves the cached row untouched.
library;

import '../model/data_model.dart';

/// Editable record representation for MJUX.
///
/// Usage:
/// ```dart
/// // Load and open for editing
/// final record = await DbContext.instance.fetchRecord(modelId: 500, recordId: 1);
/// final editable = DbContext.instance.openForEdit(
///   record,
///   modelId: 500,
///   recordId: 1,
/// );
///
/// // Edit fields
/// editable.setField('customer_name', 'New Customer');
/// editable.setField('total_amount', '2500.00');
///
/// // Edit sections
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
/// // Save changes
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

  /// Original positional model and selected row.
  final DataModel? cachedModel;
  final int cachedRowIndex;

  /// Original positional section models, keyed by section name.
  final Map<String, DataModel> _cachedSections;
  final Map<String, List<Set<String>>> _sectionFieldsPresent;

  /// Wire ID code for each section that declares one.
  final Map<String, String> _sectionIdentityCodes;

  /// Pending field edits, including explicit nulls, keyed by wire code.
  final Map<String, dynamic> _fieldEdits = {};

  /// Pending section edits
  final Map<String, _SectionEdit> _sectionEdits = {};

  /// Track if this record has been modified
  bool _isDirty = false;

  RecordX({
    required this.modelId,
    this.recordId,
    required this.schemaVersion,
    this.recordVersion,
    this.cachedModel,
    this.cachedRowIndex = 0,
    Map<String, DataModel> cachedSections = const {},
    Map<String, List<Set<String>>> sectionFieldsPresent = const {},
    Map<String, String> sectionIdentityCodes = const {},
  }) : _cachedSections = Map.unmodifiable(cachedSections),
       _sectionFieldsPresent = Map.unmodifiable({
         for (final entry in sectionFieldsPresent.entries)
           entry.key: List<Set<String>>.unmodifiable(
             entry.value.map(Set<String>.unmodifiable),
           ),
       }),
       _sectionIdentityCodes = Map.unmodifiable(sectionIdentityCodes);

  /// Check if record has unsaved changes
  bool get isDirty => _isDirty;

  /// Get a field by its wire code.
  dynamic getField(String fieldCode) {
    if (_fieldEdits.containsKey(fieldCode)) {
      return _fieldEdits[fieldCode];
    }
    final model = cachedModel;
    if (model == null) return null;
    return model.fieldByCode(fieldCode, cachedRowIndex);
  }

  /// Set a field by its wire code.
  /// An explicit null clears a nullable field.
  void setField(String fieldCode, dynamic value) {
    _validateEditKey(fieldCode);
    _fieldEdits[fieldCode] = value;
    _isDirty = true;
  }

  /// Get section rows (returns edited rows if changed, otherwise cached rows)
  List<Map<String, dynamic>> getSectionRows(String sectionKey) {
    final edit = _sectionEdits[sectionKey];
    if (edit != null) {
      return edit.getRows();
    }
    final model = _cachedSections[sectionKey];
    return model == null
        ? []
        : _SectionEdit.fromModel(
            model,
            identityCode: _sectionIdentityCodes[sectionKey],
            fieldsPresent: _sectionFieldsPresent[sectionKey],
          ).getRows();
  }

  /// Set entire section rows (replaces all rows)
  void setSectionRows(String sectionKey, List<Map<String, dynamic>> rows) {
    _validateEditKey(sectionKey);
    _sectionEdits[sectionKey] = _SectionEdit(
      rows,
      identityCode: _sectionIdentityCodes[sectionKey],
    );
    _isDirty = true;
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
      _sectionEdits[key] = edit;
      _isDirty = true;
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

  /// Get the original cached positional root row.
  List<dynamic>? get cachedRow => cachedModel?.data[cachedRowIndex];

  /// Reset all edits (clear dirty state)
  void reset() {
    _fieldEdits.clear();
    _sectionEdits.clear();
    _isDirty = false;
  }
}

/// A positional section row with the field codes describing its columns.
class _SectionRow {
  _SectionRow(this.codes, this.values);

  factory _SectionRow.fromMap(Map<String, dynamic> row) =>
      _SectionRow(row.keys.toList(), row.values.toList());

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
