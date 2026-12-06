import '../model/data_model.dart';

/// Executes data operations for JCore applications.
abstract interface class QueryService {
  /// Returns the result for [queryId] with tables in the registered order.
  ///
  /// The first table contains the main rows and remains present when empty.
  Future<DataModel> executeQuery(int queryId, Map<String, dynamic> params);
}
