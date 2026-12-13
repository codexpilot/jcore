import 'dart:convert';

import 'package:jcore/data.dart';
import 'package:jcore/jux.dart' as jux;

import 'metax_models.dart';
import 'metax_workspace_schema.dart';

/// The operations needed by MetaX controls and the account dialog.
abstract interface class MetaXDomainSource {
  Future<List<DomainXEntry>> getDomains();
}

abstract interface class MetaXDataSource implements MetaXDomainSource {
  Future<List<TypeXEntry>> getTypeXCatalog({required int group});
  Future<({List<String> labels, bool mayBeTruncated})> resolveRelatedLabels({
    required jux.RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
  });
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  });
}

/// The host returns the response bytes untouched, including for non-2xx statuses.
typedef MetaXResponse = ({int statusCode, List<int> bodyBytes});

/// The gateway supplies a fully encoded body to preserve exact numeric tokens.
/// The host owns the network client, its credentials policy and its lifetime.
typedef MetaXTransport = Future<MetaXResponse> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// Session-scoped MetaX operations. Credentials stay in memory.
class MetaXGateway implements MetaXDataSource {
  MetaXGateway({required this.baseUri, required this._transport});

  static const _versionKeys = {
    'jcore': 'X-AIX-JCore',
    'mjux': 'X-AIX-MJUX',
    'axi': 'X-AIX-AXI',
    'appx': 'X-AIX-APPX',
    'dxv': 'X-AIX-DXV',
    'uxv': 'X-AIX-UXV',
  };

  final Uri baseUri;
  final MetaXTransport _transport;
  _MetaXSession? _session;
  int? get userId => _session?.userId;
  Iterable<MetaXModel> get relatedModels =>
      _session?.relatedSources.values.map((b) => b.relationship) ?? const [];

  Future<List<MetaXModel>> signIn(String username, String password) async {
    await authenticate(username, password);
    final session = _requireSession();
    try {
      return await _loadCatalogs(session);
    } catch (_) {
      if (identical(_session, session)) _session = null;
      rethrow;
    }
  }

  Future<void> authenticate(String username, String password) async {
    final login = _singleRow(
      await _request(
        'POST',
        '/api/auth/login',
        values: {'username': username, 'password': password},
      ),
      'sign-in response',
    );
    final credential = login['credential'];
    if (login['success'] != true ||
        credential is! String ||
        credential.isEmpty) {
      throw const MetaXApiException('AIXHub did not return a session.');
    }

    _session = _MetaXSession(
      credential,
      userId: int.tryParse('${login['userId']}'),
    );
  }

  Future<
    ({
      MetaXModel model,
      Map<String, MetaXModel> models,
      MetaXWorkspaceSchema ux,
    })
  >
  syncWorkspace() async {
    final activeSession = _requireSession();
    final session =
        _MetaXSession(
            activeSession.credential,
            authIdentity: activeSession.authIdentity,
            userId: activeSession.userId,
          )
          ..activationOwner = activeSession
          ..activationAttempt = ++activeSession.activationAttempts;
    final sources = await Future.wait<Object>([
      _loadCatalogs(session),
      _request('GET', '/api/mjux', headers: session.authHeaders),
    ]);
    final models = sources[0] as List<MetaXModel>;
    final payload = _singleRow(sources[1] as MetaXResponse, 'UX schema');
    final MetaXWorkspaceSchema ux;
    try {
      ux = MetaXWorkspaceSchema.fromJson(payload);
    } on TypeError {
      throw const MetaXApiException('AIXHub returned an invalid UX schema.');
    }
    final workspaceModels = <String, MetaXModel>{};
    final relatedSources = <jux.RelatedSourceDef, _RelatedSourceBinding>{};
    for (final surface in ux.surfaces.values) {
      final code = ux.modelCodeForSurface(surface);
      if (workspaceModels.containsKey(code)) continue;
      final model = models.where((model) => model.code == code).singleOrNull;
      if (model == null) {
        throw MetaXApiException('AIXHub has no active $code model.');
      }
      final projections = await Future.wait([
        _fields(session, model.readQueryId),
        _fields(session, model.writeQueryId),
      ]);
      final catalogCodes = {
        for (final field in session.catalogFields[model.id] ?? const [])
          field['c'],
      };
      ux.validateBindings(
        modelCode: code,
        readFields: {for (final field in projections[0]) field.code}
            .intersection(catalogCodes.whereType<String>().toSet()),
        writeFields: {for (final field in projections[1]) field.code},
        readQueryId: model.readQueryId,
        writeQueryId: model.writeQueryId,
      );
      workspaceModels[code] = model;
    }
    for (final panel in ux.panels.values) {
      if (panel.auxiliarySources.isEmpty) continue;
      final primary = workspaceModels[panel.dataSchemaRef];
      if (primary == null) {
        throw MetaXApiException('${panel.key} has no active primary model.');
      }
      for (final source in panel.auxiliarySources) {
        final related = models
            .where(
              (model) =>
                  model.readQueryId == source.relationshipQuery &&
                  model.code == 'mapx',
            )
            .singleOrNull;
        if (related == null ||
            source.targetQuery != primary.readQueryId ||
            source.relationshipType != 940200 ||
            source.sourceField != 'x1' ||
            source.targetField != 'x2' ||
            source.targetIdField != 'i') {
          throw MetaXApiException(
            '${panel.key} has an unsupported related source.',
          );
        }
        final projections = await Future.wait([
          _fields(session, related.readQueryId),
          _fields(session, primary.readQueryId),
        ]);
        final relationFields = {
          for (final field in projections[0]) field.code: field,
        };
        final targetFields = {
          for (final field in projections[1]) field.code: field,
        };
        final relationCatalog = {
          for (final field in session.catalogFields[related.id] ?? const [])
            field['c']: field,
        };
        final targetCatalog = {
          for (final field in session.catalogFields[primary.id] ?? const [])
            field['c']: field,
        };
        if (session.schemaModels[related.readQueryId] != related.id ||
            session.schemaModels[primary.readQueryId] != primary.id ||
            !{
              'i',
              'a',
              'dxi',
              'mpx',
              source.sourceField,
              source.targetField,
            }.every(relationFields.containsKey) ||
            !{
              'a',
              'dxi',
              source.targetIdField,
              source.targetLabelField,
            }.every(targetFields.containsKey) ||
            !{
              'i',
              'a',
              'dxi',
              'mpx',
              source.sourceField,
              source.targetField,
            }.every(relationCatalog.containsKey) ||
            !{
              'a',
              'dxi',
              source.targetIdField,
              source.targetLabelField,
            }.every(targetCatalog.containsKey) ||
            relationCatalog[source.sourceField]!['dt'] != 3 ||
            relationCatalog[source.targetField]!['dt'] != 3 ||
            targetCatalog[source.targetIdField]!['dt'] != 3 ||
            targetCatalog[source.targetLabelField]!['dt'] != 10000) {
          throw MetaXApiException(
            '${panel.key} has invalid related source projections.',
          );
        }
        relatedSources[source] = _RelatedSourceBinding(related, primary);
      }
    }
    if (!_canUseSession(session)) {
      throw const MetaXApiException('The AIXHub session ended during sync.');
    }
    session.relatedSources.addAll(relatedSources);
    session.activationOwner = null;
    _session = session;
    return (
      model: workspaceModels[ux.modelCode]!,
      models: Map<String, MetaXModel>.unmodifiable(workspaceModels),
      ux: ux,
    );
  }

  Future<List<MetaXModel>> _loadCatalogs(_MetaXSession session) async {
    final responses = await Future.wait([
      _request('GET', '/api/versions'),
      _request('POST', '/api/core/getmodelx', headers: session.authHeaders),
      _request('POST', '/api/core/getqueryx', headers: session.authHeaders),
      _request('POST', '/api/core/getfieldx', headers: session.authHeaders),
    ]);
    if (!_canUseSession(session)) {
      throw const MetaXApiException('The AIXHub session ended during sync.');
    }
    final release = _singleRow(responses[0], 'release');
    final versionHeaders = <String, String>{};
    for (final entry in _versionKeys.entries) {
      final value = release[entry.key];
      if (value is! String || value.trim().isEmpty) {
        throw MetaXApiException('AIXHub release is missing ${entry.key}.');
      }
      versionHeaders[entry.value] = value;
    }

    final models = _catalog(responses[1], responses[2]);
    final catalogFields = _fieldCatalog(responses[3]);
    session.versions.addAll(versionHeaders);
    session.catalogFields
      ..clear()
      ..addAll(catalogFields);
    return models;
  }

  Future<void> signOut() async {
    final session = _session;
    _session = null;
    if (session != null) {
      await _request('POST', '/api/auth/logout', headers: session.authHeaders);
    }
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final session = _requireSession();
    final response = await _request(
      'POST',
      '/api/auth/change-password',
      headers: session.authHeaders,
      values: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      },
    );
    if (!identical(_session?.authIdentity, session.authIdentity)) {
      throw const MetaXApiException(
        'The AIXHub session ended during the request.',
      );
    }
    final result = _singleRow(response, 'password change response');
    if (result['success'] != true) {
      throw const MetaXApiException(
        'AIXHub did not confirm the password change.',
      );
    }
  }

  Future<List<MetaXField>> fields(MetaXModel model) async {
    final session = _requireSession();
    final projection = await _fields(session, model.readQueryId);
    final byCode = {for (final field in projection) field.code: field};
    final fields = [
      for (final definition in session.catalogFields[model.id] ?? const [])
        if (byCode[definition['c']] case final field?)
          field.asCatalogField(definition),
    ];
    if (fields.isEmpty) {
      throw MetaXApiException('AIXHub has no projected ${model.name} columns.');
    }
    return List.unmodifiable(fields);
  }

  /// Returns the result groups for the model's registered read query.
  Future<DataModel> list(
    MetaXModel model, {
    Map<String, dynamic> filters = const {},
  }) => _query(model.readQueryId, filters);

  /// Executes a registered composed read for this model.
  Future<List<DataModel>> composed(
    MetaXModel model,
    int queryId,
    Map<String, dynamic> values,
  ) async {
    if (!model.composedQueryIds.contains(queryId)) {
      throw MetaXApiException(
        'Query $queryId is unavailable for ${model.name}.',
      );
    }
    final session = _requireSession();
    if (!session.composedSchemas.containsKey(queryId)) {
      final schema = _singleRow(
        await _request(
          'GET',
          '/api/meta/fields/$queryId',
          headers: session.authHeaders,
          parameters: {'dxv': session.versions['X-AIX-DXV']!},
        ),
        'query $queryId schema',
      );
      final groups = schema['additionalGroups'];
      if (schema['qxi'] != queryId ||
          schema['mxi'] != model.id ||
          groups is! List ||
          groups.isEmpty ||
          groups.any(
            (group) =>
                group is! Map ||
                group['mxi'] is! int ||
                (group['mxi'] as int) <= 0 ||
                group['fields'] is! List,
          )) {
        throw MetaXApiException(
          'AIXHub returned an invalid composed query $queryId schema.',
        );
      }
      if (!identical(_session, session)) {
        throw const MetaXApiException(
          'The AIXHub session ended during the query.',
        );
      }
      session.composedSchemas[queryId] = [
        model.id,
        for (final group in groups) (group as Map)['mxi'] as int,
      ];
    }
    final response = await _request(
      'POST',
      '/api/query/$queryId',
      headers: {...session.authHeaders, ...session.versions},
      values: values,
    );
    if (!identical(_session, session)) {
      throw const MetaXApiException(
        'The AIXHub session ended during the query.',
      );
    }
    try {
      final result = DataModel.decodeComposedResponse(body: _body(response));
      final modelIds = session.composedSchemas[queryId]!;
      if (result.length != modelIds.length ||
          result.indexed.any(
            (entry) => entry.$2.meta.first.i != modelIds[entry.$1],
          )) {
        throw const FormatException(
          'The result models do not match the query.',
        );
      }
      return List.unmodifiable(result);
    } on FormatException catch (error) {
      throw MetaXApiException(
        'Invalid grouped JSON for query $queryId. ${error.message}',
      );
    } on TypeError catch (error) {
      throw MetaXApiException(
        'AIXHub returned invalid grouped JSON for query $queryId. $error',
      );
    }
  }

  Future<Map<String, dynamic>?> read(MetaXModel model, Object id) async {
    final result = await _query(model.readQueryId, {'i': id});
    if (result.data.length > 1) {
      throw MetaXApiException(
        'AIXHub returned multiple ${model.name} records.',
      );
    }
    if (result.data.isEmpty) return null;

    return result.rowsByCode.single;
  }

  Future<Map<String, dynamic>> save(
    MetaXModel model,
    Map<String, dynamic> values,
  ) async {
    final result = await saveResult(model, values);
    return result.rowsByCode.single;
  }

  /// Saves a record and returns all result groups.
  Future<DataModel> saveResult(
    MetaXModel model,
    Map<String, dynamic> values,
  ) async {
    final result = await _query(model.writeQueryId, values);
    final idColumn = result.columnIndexByCode('i');
    if (result.data.length != 1 ||
        result.modelId != model.id ||
        idColumn < 0 ||
        result.fieldAt(0, idColumn) == null) {
      throw MetaXApiException(
        'AIXHub did not return a saved ${model.name} record.',
      );
    }
    const int64DataTypeId = 3;
    if (result.meta[idColumn + 1].dt == int64DataTypeId) {
      try {
        result.bindField<BigInt>(
          'i',
          modelId: model.id,
          dataTypeId: int64DataTypeId,
        )(0);
      } on FormatException {
        throw MetaXApiException(
          'AIXHub did not return a saved ${model.name} record.',
        );
      }
    }
    return result;
  }

  @override
  Future<List<DomainXEntry>> getDomains() async {
    final session = _requireSession();
    final response = await _request(
      'POST',
      '/api/getdomainx',
      headers: session.authHeaders,
      values: {'a': 1},
    );
    try {
      final entries = (jsonDecode(_body(response)) as List)
          .cast<Map<String, dynamic>>();
      return entries.map(DomainXEntry.fromJson).toList();
    } on FormatException {
      throw const MetaXApiException('AIXHub returned invalid domains.');
    } on TypeError {
      throw const MetaXApiException('AIXHub returned invalid domains.');
    }
  }

  /// Resolve one validated relationship source in the selected session scope.
  @override
  Future<({List<String> labels, bool mayBeTruncated})> resolveRelatedLabels({
    required jux.RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
  }) => readRelatedLabels(
    source: source,
    selectedRecord: selectedRecord,
    channelId: channelId,
    read: _query,
    domains: getDomains,
  );

  Future<({List<String> labels, bool mayBeTruncated})> readRelatedLabels({
    required jux.RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
    required Future<DataModel> Function(int, Map<String, dynamic>) read,
    required Future<List<DomainXEntry>> Function() domains,
  }) async {
    final session = _requireSession();
    final binding = session.relatedSources[source];
    if (binding == null) {
      throw const MetaXApiException(
        'The related source is unavailable in this session.',
      );
    }
    void checkSession() {
      if (!identical(_session, session)) {
        throw const MetaXApiException(
          'The AIXHub session ended during the query.',
        );
      }
    }

    final id = _relatedId(selectedRecord['i']);
    final domain = _relatedId(selectedRecord['dxi']);
    if (id == null ||
        id <= BigInt.zero ||
        domain == null ||
        domain != BigInt.from(domain.toInt())) {
      throw const MetaXApiException(
        'The selected record has an invalid identity or domain.',
      );
    }
    final entries = await domains();
    checkSession();
    if (!entries.any(
      (item) =>
          item.id == domain.toInt() &&
          item.active == 1 &&
          item.parent == channelId,
    )) {
      throw const MetaXApiException(
        'The selected record is outside the active channel.',
      );
    }
    final relationships = await read(binding.relationship.readQueryId, {
      'dxi': domain.toInt(),
      'a': 1,
      'mpx': source.relationshipType,
      source.sourceField: id,
      'limit': 1000,
    });
    checkSession();
    _checkRelatedProjection(relationships, session, binding.relationship, {
      'i',
      'a',
      'dxi',
      'mpx',
      source.sourceField,
      source.targetField,
    });
    final labels = <String>[];
    for (var index = 0; index < relationships.data.length; index++) {
      final target = _relatedId(
        relationships.fieldByCode(source.targetField, index),
      );
      final sourceId = _relatedId(
        relationships.fieldByCode(source.sourceField, index),
      );
      final relationDomain = _relatedId(
        relationships.fieldByCode('dxi', index),
      );
      final type = _relatedId(relationships.fieldByCode('mpx', index));
      final active = relationships.fieldByCode('a', index);
      if (target == null ||
          target <= BigInt.zero ||
          sourceId != id ||
          relationDomain != domain ||
          type != BigInt.from(source.relationshipType) ||
          !_relatedActive(active)) {
        throw const MetaXApiException('The relationship result is invalid.');
      }
      final result = await read(binding.target.readQueryId, {
        source.targetIdField: target,
        'dxi': domain.toInt(),
        'a': 1,
      });
      checkSession();
      _checkRelatedProjection(result, session, binding.target, {
        'a',
        'dxi',
        source.targetIdField,
        source.targetLabelField,
      });
      if (result.data.length > 1) {
        throw const MetaXApiException('The related target result is invalid.');
      }
      if (result.data.isEmpty) continue;
      final targetId = _relatedId(result.fieldByCode(source.targetIdField, 0));
      final targetDomain = _relatedId(result.fieldByCode('dxi', 0));
      final label = result.fieldByCode(source.targetLabelField, 0);
      if (targetId != target ||
          targetDomain != domain ||
          !_relatedActive(result.fieldByCode('a', 0)) ||
          label is! String) {
        throw const MetaXApiException('The related target result is invalid.');
      }
      labels.add(label);
    }
    return (
      labels: List<String>.unmodifiable(labels),
      mayBeTruncated: relationships.data.length >= 1000,
    );
  }

  static BigInt? _relatedId(Object? value) => switch (value) {
    int() => BigInt.from(value),
    BigInt() => value,
    _ => null,
  };

  static bool _relatedActive(Object? value) =>
      value == true || value == 1 || value == BigInt.one;

  static void _checkRelatedProjection(
    DataModel model,
    _MetaXSession session,
    MetaXModel expected,
    Set<String> requiredFields,
  ) {
    if (model.modelId != expected.id) {
      throw const MetaXApiException('The related result has the wrong model.');
    }
    // AIXHub constructs result descriptors from FieldX. Projection type names
    // can differ from the corresponding FieldX data type IDs.
    final expectedFields = {
      for (final field in session.catalogFields[expected.id] ?? const [])
        field['c']: field,
    };
    for (final code in requiredFields) {
      final column = model.columnIndexByCode(code);
      if (column < 0 ||
          expectedFields[code] == null ||
          model.meta[column + 1].p != expected.id ||
          model.meta[column + 1].i != expectedFields[code]!['i'] ||
          model.meta[column + 1].dt != expectedFields[code]!['dt']) {
        throw MetaXApiException(
          'The related result has an invalid $code projection.',
        );
      }
    }
  }

  /// Fetches TypeX catalog entries for a specific type group.
  ///
  /// - group 4: Table types (TableX ttx field)
  /// - group 6: Model types (ModelX mtx field)
  @override
  Future<List<TypeXEntry>> getTypeXCatalog({required int group}) async {
    final session = _requireSession();
    final response = await _request(
      'POST',
      '/api/core/gettypex',
      headers: session.authHeaders,
      values: {'tgi': group, 'a': 1},
    );

    try {
      final entries = _mainGroup(response, 'TypeX catalog');
      return entries.map(TypeXEntry.fromJson).toList();
    } on FormatException {
      throw const MetaXApiException('AIXHub returned invalid TypeX catalog.');
    } on TypeError {
      throw const MetaXApiException('AIXHub returned invalid TypeX catalog.');
    }
  }

  _MetaXSession _requireSession() =>
      _session ??
      (throw const MetaXApiException(
        'Sign in to AIXHub first.',
        statusCode: 401,
      ));

  bool _canUseSession(_MetaXSession session) {
    if (identical(_session, session)) return true;
    final owner = session.activationOwner;
    return owner != null &&
        identical(_session, owner) &&
        session.activationAttempt == owner.activationAttempts;
  }

  List<MetaXModel> _catalog(MetaXResponse models, MetaXResponse queries) {
    try {
      final reads = <int, Map<String, int>>{};
      final writes = <int, Map<String, int>>{};
      final composed = <int, Set<int>>{};
      for (final query in _mainGroup(queries, 'query catalog')) {
        if (query['a'] != 1 || query['target_kind'] != 'table') continue;
        final resources = query['read_resources'];
        if (query['qtx'] == 510000 &&
            resources is List &&
            resources.length > 1 &&
            resources.every(
              (resource) => resource is String && resource.isNotEmpty,
            )) {
          composed
              .putIfAbsent(query['table_id'] as int, () => {})
              .add(query['i'] as int);
        }
        final byTable = switch (query['qtx']) {
          510000 => reads,
          510001 => writes,
          _ => null,
        };
        byTable?.putIfAbsent(
          query['table_id'] as int,
          () => {},
        )[query['c'] as String] = query['i'] as int;
      }

      final enabled = <MetaXModel>[];
      for (final model in _mainGroup(models, 'model catalog')) {
        if (model['a'] != 1) continue;
        final id = model['i'] as int;
        final code = model['c'] as String;
        final read = reads[id]?['get$code'];
        final write = writes[id]?['set$code'];
        if (read == null || write == null) continue;
        enabled.add(
          MetaXModel(
            id: id,
            code: code,
            name: model['n'] as String,
            readQueryId: read,
            writeQueryId: write,
            composedQueryIds: Set.unmodifiable(composed[id] ?? const <int>{}),
          ),
        );
      }
      return List.unmodifiable(enabled);
    } on FormatException {
      throw const MetaXApiException(
        'AIXHub returned invalid MetaX catalog JSON.',
      );
    } on TypeError {
      throw const MetaXApiException(
        'AIXHub returned an invalid MetaX catalog.',
      );
    }
  }

  Map<int, List<Map<String, dynamic>>> _fieldCatalog(MetaXResponse response) {
    try {
      final byModel = <int, List<Map<String, dynamic>>>{};
      for (final field in _mainGroup(response, 'field catalog')) {
        if (field['a'] == 1) {
          byModel.putIfAbsent(field['mxi'] as int, () => []).add(field);
        }
      }
      return byModel;
    } on FormatException {
      throw const MetaXApiException(
        'AIXHub returned invalid MetaX field JSON.',
      );
    } on TypeError {
      throw const MetaXApiException(
        'AIXHub returned an invalid MetaX field catalog.',
      );
    }
  }

  Future<List<MetaXField>> _fields(_MetaXSession session, int queryId) async {
    final cached = session.schemas[queryId];
    if (cached != null) return cached;
    final response = await _request(
      'GET',
      '/api/meta/fields/$queryId',
      headers: session.authHeaders,
      parameters: {'dxv': session.versions['X-AIX-DXV']!},
    );
    if (!_canUseSession(session)) {
      throw const MetaXApiException('The AIXHub session ended during sync.');
    }
    final schema = _singleRow(response, 'query $queryId schema');
    try {
      if (schema['qxi'] != queryId) {
        throw const FormatException('Mismatched query ID');
      }
      if (schema['mxi'] is int) {
        session.schemaModels[queryId] = schema['mxi'] as int;
      }
      final fields =
          (schema['fields'] as List)
              .cast<Map<String, dynamic>>()
              .map(MetaXField.fromProjection)
              .toList()
            ..sort((a, b) => a.position.compareTo(b.position));
      final codes = <String>{};
      for (final (index, field) in fields.indexed) {
        if (field.position != index ||
            field.code.isEmpty ||
            !codes.add(field.code)) {
          throw const FormatException('Invalid or duplicate field position');
        }
      }
      if (!codes.contains('i')) {
        throw const FormatException('Missing record ID');
      }
      return session.schemas[queryId] = List.unmodifiable(fields);
    } on FormatException catch (error) {
      throw MetaXApiException(
        'Invalid schema for query $queryId. ${error.message}',
      );
    } on TypeError {
      throw MetaXApiException(
        'AIXHub returned an invalid schema for query $queryId.',
      );
    }
  }

  Future<DataModel> _query(int queryId, Map<String, dynamic> values) async {
    final session = _requireSession();

    if (session.versions.isEmpty) {
      throw const MetaXApiException('Load the MetaX catalog before querying.');
    }
    final queryHeaders = {...session.authHeaders, ...session.versions};

    final response = await _request(
      'POST',
      '/api/query/$queryId',
      headers: queryHeaders,
      values: values,
    );

    if (!identical(_session, session)) {
      throw const MetaXApiException(
        'The AIXHub session ended during the query.',
      );
    }
    try {
      final responseBody = _body(response);

      return DataModel.decodeResponse(body: responseBody);
    } on FormatException catch (error) {
      throw MetaXApiException(
        'Invalid grouped JSON for query $queryId. ${error.message}',
      );
    } on TypeError catch (error) {
      throw MetaXApiException(
        'AIXHub returned invalid grouped JSON for query $queryId. $error',
      );
    }
  }

  Future<MetaXResponse> _request(
    String method,
    String path, {
    Map<String, String> headers = const {},
    Map<String, String>? parameters,
    Map<String, dynamic>? values,
  }) async {
    final prefix = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
    final uri = baseUri.replace(
      path: '$prefix$path',
      queryParameters: parameters,
    );
    final response = await _transport(method, uri, {
      'Accept': 'application/json',
      ...headers,
      if (values != null) 'Content-Type': 'application/json; charset=utf-8',
    }, values == null ? null : _encodeJson(values));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }

    final detail = _errorDetail(response);
    throw MetaXApiException(
      'AIXHub $method $path returned ${response.statusCode}.$detail',
      statusCode: response.statusCode,
    );
  }

  static String _body(MetaXResponse response) =>
      utf8.decode(response.bodyBytes);

  static Map<String, dynamic> _object(MetaXResponse response, String label) {
    try {
      final payload = jsonDecode(_body(response));
      if (payload is Map<String, dynamic>) return payload;
    } on FormatException {
      // Include the endpoint context without forwarding invalid JSON.
    }
    throw MetaXApiException('AIXHub returned an invalid $label.');
  }

  static Map<String, dynamic> _singleRow(MetaXResponse response, String label) {
    final rows = _mainGroup(response, label);
    if (rows.length == 1) return rows.single;
    throw MetaXApiException('AIXHub returned an invalid $label.');
  }

  static List<Map<String, dynamic>> _mainGroup(
    MetaXResponse response,
    String label,
  ) {
    final payload = _object(response, label);
    final data = payload['data'];
    final meta = payload['meta'];
    final result = payload['result'];
    if (!payload.containsKey('parents') &&
        data is List &&
        data.length == 1 &&
        data[0] is List &&
        (data[0] as List).every((row) => row is Map<String, dynamic>) &&
        meta is List &&
        meta.length == 1 &&
        meta[0] is List &&
        (meta[0] as List).every((entry) => entry is Map<String, dynamic>) &&
        result is Map &&
        result['message'] == 'successfull') {
      return (data[0] as List).cast<Map<String, dynamic>>();
    }
    throw MetaXApiException('AIXHub returned an invalid $label.');
  }

  static String _errorDetail(MetaXResponse response) {
    try {
      final payload = jsonDecode(_body(response));
      if (payload is Map<String, dynamic>) {
        final result = payload['result'];
        final message = result is Map ? result['message'] : null;
        if (message is String && message.startsWith('error-')) {
          return ' ${message.substring(6)}';
        }
      }
    } on FormatException {
      // Invalid response bodies do not have a contract error message.
    }
    return '';
  }

  static String _encodeJson(Object? value) => switch (value) {
    BigInt() || Numeric() => value.toString(),
    List() => '[${value.map(_encodeJson).join(',')}]',
    Map<String, dynamic>() =>
      '{${value.entries.map((e) => '${jsonEncode(e.key)}:${_encodeJson(e.value)}').join(',')}}',
    _ => jsonEncode(value),
  };
}

class _MetaXSession {
  _MetaXSession(this.credential, {Object? authIdentity, this.userId})
    : authIdentity = authIdentity ?? Object();

  final String credential;
  final int? userId;
  final Object authIdentity;
  int activationAttempts = 0;
  _MetaXSession? activationOwner;
  int? activationAttempt;
  final versions = <String, String>{};
  final schemas = <int, List<MetaXField>>{};
  final schemaModels = <int, int>{};
  final composedSchemas = <int, List<int>>{};
  final catalogFields = <int, List<Map<String, dynamic>>>{};
  final relatedSources = <jux.RelatedSourceDef, _RelatedSourceBinding>{};

  Map<String, String> get authHeaders => {
    'Authorization': 'Bearer $credential',
  };
}

class _RelatedSourceBinding {
  const _RelatedSourceBinding(this.relationship, this.target);
  final MetaXModel relationship;
  final MetaXModel target;
}
