import '../model/data_model.dart';

/// Executes data operations for JCore applications.
abstract interface class QueryService {
  /// Returns the result for a normal query as a single DataModel.
  Future<DataModel> executeQuery(int queryId, Map<String, dynamic> params);

  /// Returns the result for a composed query as a List<DataModel>.
  Future<List<DataModel>> executeComposedQuery(
    int queryId,
    Map<String, dynamic> params,
  );

  /// Returns the result for a paged query with its pagination metadata.
  Future<({DataModel model, Pagination? pagination})> executePagedQuery(
    int queryId,
    Map<String, dynamic> params,
  );
}
