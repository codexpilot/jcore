import '../model/data_model.dart';

/// Executes data operations for JCore applications.
abstract interface class QueryService {
  /// Returns the result models for [queryId] in the registered query order.
  ///
  /// The first model contains the main rows and remains present when empty.
  /// Additional models contain the other groups returned by the operation.
  Future<List<DataModel>> executeQuery(
    int queryId,
    Map<String, dynamic> params,
  );
}
