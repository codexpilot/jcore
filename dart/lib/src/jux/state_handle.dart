/// Immutable handle encoding slot (24 bits) + generation (8 bits).
///
/// StateRouter issues handles to registered state owners. Each handle encodes:
/// - **Slot**: Index into StateRouter's internal storage (24 bits, max 16,777,215)
/// - **Generation**: Reuse counter for the slot (8 bits, max 255)
///
/// When a state is released, its slot becomes available for reuse. The generation
/// counter increments on each reuse, invalidating all old handles that reference
/// that slot.
///
/// ## Example
///
/// ```dart
/// final handle = StateHandle.encode(slot: 42, generation: 3);
/// print(handle.slot);       // 42
/// print(handle.generation); // 3
/// ```
///
/// ## Generation Checking
///
/// StateRouter validates the generation on every access:
///
/// ```dart
/// final h1 = router.register('path.a', owner1);
/// router.release(h1);
///
/// final h2 = router.register('path.b', owner2);
/// // h2 reuses h1's slot but has incremented generation
///
/// router.read(h1); // Throws StateError - stale handle
/// router.read(h2); // Works - current generation
/// ```
library;

/// Immutable state handle with encoded slot and generation.
class StateHandle {
  const StateHandle._(this.value);

  /// Raw encoded value: (slot << 8) | generation
  final int value;

  static const int _slotBits = 24;
  static const int _genBits = 8;
  static const int _maxSlot = (1 << _slotBits) - 1; // 16,777,215
  static const int _maxGen = (1 << _genBits) - 1; // 255

  /// Encode a slot and generation into a handle.
  ///
  /// Throws [ArgumentError] if slot or generation out of range.
  factory StateHandle.encode(int slot, int generation) {
    if (slot < 0 || slot > _maxSlot) {
      throw ArgumentError('Slot $slot out of range [0, $_maxSlot]');
    }
    if (generation < 0 || generation > _maxGen) {
      throw ArgumentError('Generation $generation out of range [0, $_maxGen]');
    }
    return StateHandle._((slot << _genBits) | generation);
  }

  /// Extract the slot from this handle.
  int get slot => value >> _genBits;

  /// Extract the generation from this handle.
  int get generation => value & _maxGen;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StateHandle && other.value == value);

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'StateHandle(slot: $slot, gen: $generation)';
}
