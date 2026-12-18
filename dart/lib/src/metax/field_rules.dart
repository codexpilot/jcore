/// Field update rules for MetaX entities.
///
/// Controls which authored fields are included in sparse save requests.
class FieldRules {
  /// Default exclusions for models without an editing policy override.
  ///
  /// The default policy lets the server manage:
  /// - 'i': ID - included separately to identify an update
  /// - 'd': Date/timestamp - server sets to NOW() on every update
  /// - 'e': Editor - server sets to current user on every update
  /// - 'c': Code - authored for the metadata models listed below
  static const Set<String> immutableFields = {
    'i', // Primary key (sent only in WHERE clause for updates)
    'd', // Server-managed: Last edit timestamp
    'e', // Server-managed: Last editor
    'c', // Immutable: Generated code
  };

  /// Check if a field should be included in save payload.
  static bool shouldSendField(
    String fieldKey, {
    String? modelCode,
    bool isUpdate = false,
  }) {
    return switch ((modelCode, fieldKey)) {
      ('queryx' || 'paramx', 'c') => true,
      ('modelx', 'c') => false,
      ('tablex' || 'columnx' || 'fieldx', 'c') => isUpdate,
      ('fieldx', 'mxi') || ('columnx', 'txi') => !isUpdate,
      ('modelx', 'txis' || 'mxis') || ('fieldx', 'cxis') => false,
      (_, 'f') => false,
      _ => !immutableFields.contains(fieldKey),
    };
  }

  /// Build sparse update payload: only changed fields, excluding immutable ones.
  ///
  /// For updates:
  /// - Always includes 'i' (ID) for WHERE clause
  /// - Includes only editable fields that changed
  /// - Excludes fields managed by the server
  ///
  /// For creates:
  /// - Includes all user-entered editable fields
  /// - Excludes fields managed by the server
  static Map<String, dynamic> buildSparsePayload({
    required Map<String, dynamic> draft,
    Map<String, dynamic>? original,
    String? modelCode,
  }) {
    final payload = <String, dynamic>{};
    final isUpdate = original != null && draft['i'] != null;

    if (isUpdate) {
      // Updates: ID + changed editable fields only
      payload['i'] = draft['i'];

      for (final entry in draft.entries) {
        final key = entry.key;
        final newValue = entry.value;

        if (!shouldSendField(key, modelCode: modelCode, isUpdate: true)) {
          continue;
        }

        // Include only if changed
        final oldValue = original[key];
        if (newValue != oldValue) {
          payload[key] = newValue;
        }
      }
    } else {
      // Creates: all editable fields
      for (final entry in draft.entries) {
        final key = entry.key;
        if (shouldSendField(key, modelCode: modelCode)) {
          payload[key] = entry.value;
        }
      }
    }

    return payload;
  }
}
