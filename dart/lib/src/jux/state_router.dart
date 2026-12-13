/// Framework-neutral state router with indexed storage and generation checking.
///
/// StateRouter mediates access to state owners (controllers) via integer handles.
/// It provides:
/// - Hierarchical path registration (e.g., "app.workspace.surface.panel")
/// - Indexed storage with slot reuse and generation checking
/// - Targeted notifications to subscribed observers only
/// - Type-safe state access
///
/// ## Lifecycle
///
/// 1. **Register** a state owner at a path → receive handle
/// 2. **Enroll** observers to receive notifications → receive token
/// 3. **Notify** changes → only enrolled observers receive updates
/// 4. **Unroll** observers when no longer needed
/// 5. **Release** state → handle invalidated, slot recycled
///
/// ## Example
///
/// ```dart
/// final router = StateRouter();
///
/// // Register state owner
/// final handle = router.register('app.surface', surfaceController);
///
/// // Enroll observer
/// final (initialState, token) = router.enroll<SurfaceState>(
///   handle,
///   (state) => print('State changed: $state'),
/// );
///
/// // Owner notifies changes
/// router.notify(handle, {'field': 'value'});
///
/// // Unroll when done
/// router.unroll(handle, token);
///
/// // Release when owner disposes
/// router.release(handle);
/// ```
///
/// ## Slot Reuse
///
/// When a state is released, its slot becomes available for reuse. The generation
/// counter increments, invalidating all old handles:
///
/// ```dart
/// final h1 = router.register('path.a', owner1);
/// router.release(h1);
///
/// final h2 = router.register('path.b', owner2);
/// // h2 reuses h1's slot with incremented generation
///
/// router.read(h1); // Throws - stale handle
/// router.read(h2); // Works - current generation
/// ```
library;

import 'state_handle.dart';
import 'state_entry.dart';

export 'state_handle.dart';
export 'state_entry.dart';

/// Framework-neutral state router.
class StateRouter {
  /// Path-to-handle registry
  final Map<String, StateHandle> _registry = {};

  /// Indexed state storage (null = freed slot)
  final List<StateEntry?> _states = [];

  /// Recycled slots available for reuse
  final List<int> _freeSlots = [];

  /// Per-slot generation counters
  final Map<int, int> _generations = {};

  /// Register a state owner at a hierarchical path.
  ///
  /// Throws [StateError] if path already registered.
  ///
  /// Returns a handle for use with enroll/notify/release.
  StateHandle register(String path, dynamic owner) {
    if (_registry.containsKey(path)) {
      throw StateError('Path already registered: $path');
    }

    // Allocate or reuse slot
    final slot = _freeSlots.isNotEmpty
        ? _freeSlots.removeLast()
        : _states.length;

    // Increment generation
    final generation = (_generations[slot] ?? 0) + 1;
    if (generation > 255) {
      throw StateError('Slot $slot exhausted after 255 reuses');
    }
    _generations[slot] = generation;

    // Create entry
    final handle = StateHandle.encode(slot, generation);
    final entry = StateEntry(path: path, owner: owner, generation: generation);

    // Store
    if (slot == _states.length) {
      _states.add(entry);
    } else {
      _states[slot] = entry;
    }

    _registry[path] = handle;
    return handle;
  }

  /// Release a state handle and recycle its slot.
  ///
  /// Idempotent - safe to call multiple times with same handle.
  /// All observers are removed before the entry is cleared.
  void release(StateHandle handle) {
    final entry = _getEntry(handle);
    if (entry == null) return; // Already released or stale

    // Remove from registry
    _registry.remove(entry.path);

    // Clear entry (invalidates handle)
    _states[handle.slot] = null;

    // Recycle slot
    entry.observers.clear();
    if (entry.generation < 255) _freeSlots.add(handle.slot);
    // Note: generation counter stays incremented in _generations
  }

  /// Enroll an observer to receive notifications.
  ///
  /// Returns (currentState, observerToken).
  /// The observer receives notifications until unroll() or release() is called.
  ///
  /// Type parameter [T] is the state type expected by the observer.
  (T state, int token) enroll<T>(
    StateHandle handle,
    void Function(T state) onChanged, {
    Set<String>? interests,
  }) {
    final entry = _getEntryOrThrow(handle);
    final state = entry.owner as T;

    final observer = StateObserver((changes) {
      onChanged(changes as T);
    }, interests: interests == null ? null : Set.unmodifiable(interests));

    final token = entry.addObserver(observer);

    return (state, token);
  }

  /// Unroll an observer from receiving notifications.
  ///
  /// Idempotent - safe to call multiple times with same token.
  void unroll(StateHandle handle, int token) {
    final entry = _getEntry(handle);
    if (entry == null) return;
    entry.removeObserver(token);
  }

  /// Notify subscribed observers of state changes.
  ///
  /// Only enrolled observers receive the notification.
  /// The [changes] value is passed directly to observer callbacks.
  void notify(StateHandle handle, dynamic changes, {Set<String>? fields}) {
    final entry = _getEntryOrThrow(handle);
    // Callbacks can unroll themselves, replace a renderer or release the owner.
    for (final token in entry.observers.keys.toList()) {
      final observer = entry.observers[token];
      if (observer == null) continue;
      final interests = observer.interests;
      if (interests == null ||
          fields == null ||
          fields.any(interests.contains)) {
        observer.notify(changes);
      }
    }
  }

  /// A delayed UI action cannot reach a released or replaced owner.
  void dispatch<T>(StateHandle handle, void Function(T) action) {
    final entry = _getEntry(handle);
    if (entry != null) action(entry.owner as T);
  }

  /// Read current state owner (typed).
  ///
  /// Throws [StateError] if handle is invalid or stale.
  T read<T>(StateHandle handle) {
    final entry = _getEntryOrThrow(handle);
    return entry.owner as T;
  }

  /// Lookup handle by path.
  ///
  /// Returns null if path not registered.
  StateHandle? lookup(String path) => _registry[path];

  // Private helpers

  StateEntry? _getEntry(StateHandle handle) {
    if (handle.slot >= _states.length) return null;
    final entry = _states[handle.slot];
    if (entry == null) return null;
    if (entry.generation != handle.generation) return null;
    // Two scopes can allocate the same packed value. Only the original
    // registration (also returned by lookup) is live on this router.
    if (!identical(_registry[entry.path], handle)) return null;
    return entry;
  }

  StateEntry _getEntryOrThrow(StateHandle handle) {
    final entry = _getEntry(handle);
    if (entry == null) {
      throw StateError(
        'Invalid handle: slot ${handle.slot}, gen ${handle.generation}',
      );
    }
    return entry;
  }
}
