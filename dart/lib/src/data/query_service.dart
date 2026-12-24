import '../model/data_model.dart';

/// Exposes permission failures to renderers without depending on a transport.
abstract interface class QueryFailure implements Exception {
  bool get accessDenied;
}

/// A successful response no longer has the contracted field structure.
abstract interface class ProjectionMismatch implements Exception {}

/// Executes data operations for JCore applications.
abstract interface class IQueryService {
  /// Returns the result for a normal query as a single DataModel.
  Future<DataModel> executeQuery(int queryId, Map<String, dynamic> params);

  /// Returns the result for a composed query as a `List<DataModel>`.
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  );

  /// Returns the result for a paged query with its pagination metadata.
  Future<PagedQueryResult> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  );
}
