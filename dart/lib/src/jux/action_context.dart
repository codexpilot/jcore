/// Session context for the native workspace.
class SessionContext {
  const SessionContext({
    required this.userId,
    required this.channelId,
    this.sessionToken,
  });

  final int userId;
  final int channelId;
  final String? sessionToken;
}

/// Context for global actions execution.
class ActionContext {
  const ActionContext({
    this.activeDestinationId,
    this.activePanelKey,
    this.selectedRecord,
    this.selectedRows,
  });

  final String? activeDestinationId;
  final String? activePanelKey;
  final Map<String, dynamic>? selectedRecord;
  final List<Map<String, dynamic>>? selectedRows;
}
