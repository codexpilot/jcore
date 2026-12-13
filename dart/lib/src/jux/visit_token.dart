/// Visit token identifies one edit session at a state address.
///
/// A visit token is renewed when:
/// - Starting edit on a different record
/// - Starting Create (new draft)
/// - Re-editing same record after navigating away
///
/// ## Purpose
///
/// Visit tokens prevent stale callbacks from corrupting state. When a user navigates
/// from record 42 to record 43, delayed callbacks carrying record 42's visit token
/// are rejected.
///
/// ## Example
///
/// ```dart
/// // User edits record 42
/// controller.selectRecord('42');
/// controller.startEdit();
/// final visit1 = controller.currentVisit; // Token A
///
/// // Field edit dispatched
/// dispatch(FieldEditAction('name', 'Alice', visit1));
///
/// // User navigates to record 43 before callback arrives
/// controller.selectRecord('43');
/// controller.startEdit();
/// final visit2 = controller.currentVisit; // Token B (renewed)
///
/// // Delayed callback arrives with Token A
/// controller.updateField('name', 'Alice', visit1);
/// // ❌ Rejected - stale visit token
/// ```
///
/// ## Lifecycle
///
/// Visit tokens are **renewed** (not reused):
/// - Each `startEdit()` generates a new token
/// - Each `startCreate()` generates a new token
/// - Tokens are never shared between edit sessions
///
/// Visit tokens are **cleared**:
/// - When edit is cancelled
/// - When save succeeds with no concurrent edits
/// - When record is deselected
library;

/// Immutable visit token for edit session isolation.
class VisitToken {
  const VisitToken._(this.value);

  /// Unique token value
  final int value;

  static int _counter = 0;

  /// Generate a new unique visit token.
  factory VisitToken.generate() {
    return VisitToken._(_counter++);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisitToken && other.value == value);

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'VisitToken($value)';
}
