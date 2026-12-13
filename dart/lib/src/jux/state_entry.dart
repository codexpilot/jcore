/// Internal storage entry for one registered state owner.
///
/// StateRouter maintains a list of StateEntry objects, indexed by handle slot.
/// Each entry tracks:
/// - The hierarchical path where this state is registered
/// - The owner instance (controller, service, etc.)
/// - The current generation for this slot
/// - Subscribed observers receiving notifications
library;

/// Entry for one registered state owner.
class StateEntry<TOwner> {
  StateEntry({
    required this.path,
    required this.owner,
    required this.generation,
  });

  /// Hierarchical path (e.g., "app.workspace.surface.panel")
  final String path;

  /// Owner instance (e.g., SurfaceController)
  final TOwner owner;

  /// Current generation for validation
  final int generation;

  /// Observers receiving notifications (token → observer)
  final Map<int, StateObserver> observers = {};

  int _nextObserverToken = 1;

  /// Add an observer and return its token.
  ///
  /// The token is used to unroll the observer later.
  int addObserver(StateObserver observer) {
    final token = _nextObserverToken++;
    observers[token] = observer;
    return token;
  }

  /// Remove an observer by token.
  ///
  /// Returns true if the observer was found and removed.
  bool removeObserver(int token) {
    return observers.remove(token) != null;
  }
}

/// Observer callback for state change notifications.
class StateObserver {
  StateObserver(this.notify, {this.interests});

  final Set<String>? interests;

  /// Callback invoked when state changes
  final void Function(dynamic changes) notify;
}
