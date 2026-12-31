import 'dart:async';

import 'package:jcore/data.dart';
import 'package:jcore/jux.dart' as jux;

import '../model/data_model.dart' show decodeQueryBytes, decodeComposedBytes;
import '../processing/backend.dart' as engine;
import 'api_models.dart';
import 'workspace_schema.dart';
import 'workspace_data.dart';

/// The host preserves headers and body bytes, including for non-2xx statuses.
typedef ApiResponse = ({
  int statusCode,
  Map<String, String> headers,
  List<int> bodyBytes,
});

/// The gateway supplies a fully encoded body to preserve exact numeric tokens.
/// The host owns the network client, its credentials policy and its lifetime.
typedef ApiTransport = Future<ApiResponse> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// Session-scoped MetaX operations. Credentials stay in memory.
class ApiGateway {
  ApiGateway({
    required this._baseUri,
    required this._transport,
    this.destinationId,
    bool? validateProjections,
  }) : _validateProjections = validateProjections ?? destinationId != null;

  static const _versionKeys = {
    'jcore': 'X-AIX-JCore',
    'mjux': 'X-AIX-MJUX',
    'axi': 'X-AIX-AXI',
    'appx': 'X-AIX-APPX',
    'dxv': 'X-AIX-DXV',
    'uxv': 'X-AIX-UXV',
  };

  final String? destinationId;
  // Full-catalog hosts can require the same checks as single-editor hosts.
  final bool _validateProjections;
  Uri _baseUri;
  Uri get baseUri => _baseUri;

  /// Hosts with an editable endpoint may change it only before authentication.
  void setEndpoint(String value) {
    if (_session != null) throw StateError('Sign out before changing servers.');
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const ApiException('Enter a valid HTTP or HTTPS server URL.');
    }
    _baseUri = uri;
  }

  final ApiTransport _transport;
  _ApiSession? _local;
  ApiGateway? _parent;
  Object? _identity;
  _DomainToken? _pinned;
  _ApiSession? get _session {
    if (_parent == null) return _local;
    final current = _parent!._session;
    return current?.authIdentity == _identity ? current : null;
  }

  set _session(_ApiSession? value) {
    if (_parent != null) {
      if (value != null) throw StateError('A domain view cannot sign in.');
      if (_session != null) _parent!._session = null;
    } else {
      _local = value;
    }
  }

  int? get userId => _session?.userId;
  int? get selectedDomainId =>
      _session == null ? null : (_pinned ?? _session!.scope)?.domainId;

  /// A window holds a confirmed domain without changing other windows' logical
  /// scopes. All views are retired with their original signed-in identity.
  Future<ApiGateway> preparePanelDomain(int domain) async {
    final session = _requireSession();
    final scope = await session.domains.run(
      domain,
      () => _confirmDomain(session, domain),
      (token) async => token,
    );
    if (!identical(session, _session)) throw StateError('Session ended.');
    return ApiGateway(
        baseUri: baseUri,
        transport: _transport,
        destinationId: destinationId,
        validateProjections: _validateProjections,
      )
      .._parent = this
      .._identity = session.authIdentity
      .._pinned = scope;
  }

  void adoptPanelDomain(ApiGateway view) {
    final session = _requireSession();
    if (view._parent != this ||
        view._session != session ||
        view._pinned == null) {
      throw StateError('Invalid domain attachment.');
    }
    session.scope = view._pinned;
  }

  Future<void> restorePanelDomain() async {
    final session = _requireSession();
    final domain = _pinned!.domainId;
    await session.domains.run(domain, () => _confirmDomain(session, domain), (
      token,
    ) async {
      if (token != _pinned) {
        throw const ApiException('Workspace scope changed.');
      }
    });
  }

  Iterable<ApiModel> get relatedModels sync* {
    final session = _session;
    if (session == null) return;
    yield* session.relatedSources.values.map((b) => b.relationship);
    yield* session.relatedReads.values;
  }

  Future<List<ApiModel>> signIn(String username, String password) async {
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
        headers: const {'X-AIX-Contract': '2'},
        values: {'username': username, 'password': password},
      ),
      'sign-in response',
    );
    final credential = login['credential'];
    if (login['success'] != true ||
        credential is! String ||
        credential.isEmpty) {
      throw const ApiException('AIXHub did not return a session.');
    }

    _session = _ApiSession(
      credential,
      userId: int.tryParse('${login['userId']}'),
    );
  }

  static const _scopeHeader = 'X-SCOPE-ID';

  // The first signed ID is the domain. Preserve any later IDs exactly,
  // including negative signs and integers beyond JavaScript's safe range.
  static final _scopeFormat = RegExp(r'^-?[1-9][0-9]*(?:_-?[1-9][0-9]*)*$');

  static String? _responseScope(ApiResponse response) {
    String? value;
    for (final entry in response.headers.entries) {
      if (entry.key.toUpperCase() != _scopeHeader) continue;
      if (value != null || !_scopeFormat.hasMatch(entry.value)) {
        throw const ApiException('AIXHub returned an invalid X-SCOPE-ID.');
      }
      value = entry.value;
    }
    return value;
  }

  /// Confirm the domain before binding the server-issued scope to this session.
  Future<void> selectDomain(int domainId) async {
    final session = _requireSession();
    if (_pinned != null) throw StateError('Fixed window scope.');
    final attempt = ++session.selectionAttempt;
    final token = await _confirmDomain(session, domainId);
    if (attempt != session.selectionAttempt) {
      throw const ApiException('The session changed during domain selection.');
    }
    session.scope = token;
  }

  Future<_DomainToken> _confirmDomain(_ApiSession session, int domainId) async {
    if (session != _session) throw StateError('Session ended.');
    final response = await _request(
      'POST',
      '/api/workspace/select-domain',
      headers: session.authHeaders,
      values: {'domainId': domainId},
    );
    if (!identical(_session, session)) {
      throw const ApiException('The session changed during domain selection.');
    }
    final result = _singleRow(response, 'domain selection response');
    final value = _responseScope(response);
    if (result['success'] != true ||
        result['domainId'] != domainId ||
        value == null ||
        value.split('_').first != '$domainId') {
      throw const ApiException('AIXHub did not confirm the selected scope.');
    }
    return (domainId: domainId, value: value);
  }

  Future<({ApiModel model, Map<String, ApiModel> models, WorkspaceSchema ux})>
  syncWorkspace() async {
    final activeSession = _requireSession();
    final session =
        _ApiSession(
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
    final models = sources[0] as List<ApiModel>;
    final payload = _singleRow(sources[1] as ApiResponse, 'UX schema');
    final WorkspaceSchema ux;
    try {
      ux = WorkspaceSchema.fromJson(payload, destinationId: destinationId);
    } on TypeError {
      throw const ApiException('AIXHub returned an invalid UX schema.');
    }
    final workspaceModels = <String, ApiModel>{};
    final relatedSources = <jux.RelatedSourceDef, _RelatedSourceBinding>{};
    for (final surface in ux.surfaces.values) {
      final code = ux.modelCodeForSurface(surface);
      if (workspaceModels.containsKey(code)) continue;
      final model = models.where((model) => model.code == code).singleOrNull;
      if (model == null) {
        throw ApiException('AIXHub has no active $code model.');
      }
      final projections = await Future.wait([
        _fields(session, model.readQueryId),
        _fields(session, model.writeQueryId),
      ]);
      if (_validateProjections &&
          (session.schemaModels[model.readQueryId] != model.id ||
              session.schemaModels[model.writeQueryId] != model.id)) {
        throw ApiException('Unexpected model for the $code query pair.');
      }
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
    // A single-destination workspace can read linked tables without
    // activating the table editor or registering its write operation.
    for (final surface in ux.surfaces.values) {
      final desktop = surface.panels!.desktop;
      final parent = desktop.relatedParentField;
      if (parent != null) {
        final primary = workspaceModels[ux.modelCodeForSurface(surface)]!;
        final panel = ux.panels[desktop.right]!;
        final fields =
            session.catalogFields[desktop.relatedModelId] ?? const [];
        final fieldModel = models
            .where((m) => m.id == desktop.relatedModelId && m.code == 'fieldx')
            .singleOrNull;
        if (!primary.composedQueryIds.contains(desktop.relatedQueryId) ||
            panel.uix != jux.UIX.collectionPanel ||
            fieldModel == null ||
            !fields.any((field) => field['c'] == parent)) {
          throw ApiException('${surface.key} has an invalid related binding.');
        }
      }
      final mapQueryId = desktop.relatedMapQueryId;
      if (mapQueryId != null) {
        final mapPanel = ux.panels[desktop.right]!;
        final ownerCode = ux.modelCodeForSurface(surface);
        final expectedOwnerKind = switch (ownerCode) {
          'modelx' => 'model',
          'tablex' => 'table',
          'queryx' => 'query',
          'fieldx' => 'field',
          'columnx' => 'column',
          _ => null,
        };
        final mapModel = models
            .where(
              (m) =>
                  m.id == desktop.relatedMapModelId &&
                  m.code == 'mapx' &&
                  m.readQueryId == mapQueryId,
            )
            .singleOrNull;
        if (expectedOwnerKind == null ||
            desktop.relatedMapOwnerKind != expectedOwnerKind ||
            mapPanel.uix != jux.UIX.collectionPanel ||
            mapPanel.dataSchemaRef != 'mapx' ||
            mapModel == null) {
          throw ApiException('${surface.key} has an invalid MapX read.');
        }
        final fields = await _fields(session, mapQueryId);
        if (session.schemaModels[mapQueryId] != mapModel.id ||
            !{
              'i',
              'a',
              'dxi',
              'n',
              'c',
              'mpx',
              'x1',
              'x2',
              'options',
            }.every((code) => fields.any((field) => field.code == code))) {
          throw ApiException('${surface.key} has an invalid MapX projection.');
        }
        session.relatedReads[mapQueryId] = mapModel;
      }
      final itemsQuery = desktop.relatedItemsQueryId;
      if (itemsQuery != null) {
        final owner = ux.modelCodeForSurface(surface);
        final (
          expectedOwner,
          childCode,
          parentCode,
        ) = switch (desktop.relatedItemsKind) {
          'table_columns' => ('tablex', 'columnx', 'txi'),
          'model_fields' => ('modelx', 'fieldx', 'mxi'),
          'field_columns' => ('fieldx', 'columnx', 'txi'),
          'column_fields' => ('columnx', 'fieldx', 'mxi'),
          _ => throw ApiException('${surface.key} has invalid related items.'),
        };
        final child = models
            .where((m) => m.code == childCode && m.readQueryId == itemsQuery)
            .singleOrNull;
        if (owner != expectedOwner || child == null) {
          throw ApiException('${surface.key} has invalid related items.');
        }
        final fields = await _fields(session, itemsQuery);
        if (session.schemaModels[itemsQuery] != child.id ||
            !{
              'i',
              'n',
              'a',
              'dxi',
              parentCode,
            }.every((code) => fields.any((f) => f.code == code))) {
          throw ApiException(
            '${surface.key} has invalid related items projection.',
          );
        }
        if (!workspaceModels.containsKey(childCode)) {
          session.relatedReads[itemsQuery] = child;
        }
      }
      final queryId = desktop.relatedTableQueryId;
      if (queryId == null) continue;
      final table = models.where((m) => m.code == 'tablex').singleOrNull;
      if (table == null || table.readQueryId != queryId) {
        throw ApiException('${surface.key} has an invalid TableX read.');
      }
      if (!workspaceModels.containsKey('tablex')) {
        session.relatedReads[queryId] = table;
      }
    }
    for (final panel in ux.panels.values) {
      if (panel.auxiliarySources.isEmpty) continue;
      final primary = workspaceModels[panel.dataSchemaRef];
      if (primary == null) {
        throw ApiException('${panel.key} has no active primary model.');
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
          throw ApiException('${panel.key} has an unsupported related source.');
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
          throw ApiException(
            '${panel.key} has invalid related source projections.',
          );
        }
        relatedSources[source] = _RelatedSourceBinding(related, primary);
      }
    }
    if (!_canUseSession(session)) {
      throw const ApiException('The AIXHub session ended during sync.');
    }
    session.relatedSources.addAll(relatedSources);
    session.scope = activeSession.scope;
    session.activationOwner = null;
    _session = session;
    return (
      model: workspaceModels[ux.modelCode]!,
      models: Map<String, ApiModel>.unmodifiable(workspaceModels),
      ux: ux,
    );
  }

  /// Application-owned Workspaces synchronize catalogs without fetching UX.
  Future<List<ApiModel>> syncModels() =>
      _loadCatalogs(_requireSession(), includeReadOnly: true);

  /// Resolve the ordered read projection and verify the registered write.
  /// Editor grants come from the application, never from the returned columns.
  Future<List<Metadata>> panelProjection(
    ApiModel model, {
    required Set<String> editors,
  }) async {
    final session = _requireSession();
    final domain = selectedDomainId;
    if (domain == null) throw const ApiException('Select a domain first.');
    final fields = await _fields(session, model.readQueryId);
    final editable = editors.isNotEmpty;
    if (editable) {
      final write = await _fields(session, model.writeQueryId);
      if (!write.map((f) => f.code).toSet().containsAll(editors)) {
        throw const ApiException('Missing authorized editor fields.');
      }
    }
    if (!identical(_session, session) ||
        selectedDomainId != domain ||
        session.schemaModels[model.readQueryId] != model.id ||
        editable && session.schemaModels[model.writeQueryId] != model.id) {
      throw const ApiException('Invalid domain or operation owner.');
    }
    final catalog = {
      for (final f in session.catalogFields[model.id] ?? const []) f['c']: f,
    };
    final projection = [
      Metadata(
        i: model.id,
        c: model.code,
        n: model.name,
        t: model.modelType,
        p: 0,
      ),
    ];
    for (final item in fields) {
      final f = catalog[item.code];
      if (f == null || f['ftx'] is! int || f['dt'] is! int) {
        throw ApiException(
          'Missing field definition for ${model.code}.${item.code}.',
        );
      }
      projection.add(
        Metadata(
          i: f['i'] as int,
          c: item.code,
          n: item.name,
          t: f['ftx'],
          p: model.id,
          dt: f['dt'],
        ),
      );
    }
    return List.unmodifiable(projection);
  }

  Future<List<ApiModel>> _loadCatalogs(
    _ApiSession session, {
    bool includeReadOnly = false,
  }) async {
    final responses = await Future.wait([
      _request('GET', '/api/versions'),
      _request('POST', '/api/core/getmodelx', headers: session.authHeaders),
      _request('POST', '/api/core/getqueryx', headers: session.authHeaders),
      _request('POST', '/api/core/getfieldx', headers: session.authHeaders),
    ]);
    if (!_canUseSession(session)) {
      throw const ApiException('The AIXHub session ended during sync.');
    }
    final release = _singleRow(responses[0], 'release');
    final versionHeaders = <String, String>{};
    for (final entry in _versionKeys.entries) {
      final value = release[entry.key];
      if (value is! String || value.trim().isEmpty) {
        throw ApiException('AIXHub release is missing ${entry.key}.');
      }
      versionHeaders[entry.value] = value;
    }

    final models = _catalog(
      responses[1],
      responses[2],
      includeReadOnly: includeReadOnly,
    );
    final catalogFields = _fieldCatalog(responses[3]);
    for (final model in models.where((m) => m.code == 'domainx')) {
      session.domainCatalogQueries.addAll([
        model.readQueryId,
        ?model.registeredWrite,
      ]);
    }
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
      throw const ApiException('The AIXHub session ended during the request.');
    }
    final result = _singleRow(response, 'password change response');
    if (result['success'] != true) {
      throw const ApiException('AIXHub did not confirm the password change.');
    }
    _session = null;
  }

  Future<List<ApiField>> fields(ApiModel model) async {
    final session = _requireSession();
    final projection = await _fields(session, model.readQueryId);
    final byCode = {for (final field in projection) field.code: field};
    final fields = [
      for (final definition in session.catalogFields[model.id] ?? const [])
        if (byCode[definition['c']] case final field?)
          field.asCatalogField(definition),
    ];
    if (fields.isEmpty) {
      throw ApiException('AIXHub has no projected ${model.name} columns.');
    }
    return List.unmodifiable(fields);
  }

  /// Returns the result groups for the model's registered read query.
  Future<DataModel> list(
    ApiModel model, {
    Map<String, dynamic> filters = const {},
  }) async {
    final session = _requireSession();
    final query = model.readQueryId;
    if (session.relatedReads.containsKey(query)) {
      final fields = await _fields(session, query);
      final codes = fields.map((field) => field.code).toSet();
      if (!identical(session, _session) ||
          session.schemaModels[query] != model.id ||
          !codes.containsAll({'i', 'dxi', 'a', 'n'})) {
        throw const ApiException('Invalid related read projection.');
      }
    }
    return _query(query, filters);
  }

  /// Executes a registered composed read for this model.
  Future<List<DataModel>> composed(
    ApiModel model,
    int queryId,
    Map<String, dynamic> values,
  ) async {
    if (!model.composedQueryIds.contains(queryId)) {
      throw ApiException('Query $queryId is unavailable for ${model.name}.');
    }
    final session = _requireSession();
    var projections = session.composedSchemas[queryId];
    if (projections == null) {
      // A reselection can keep the same scope value but replace the workspace.
      final selection = session.selectionAttempt;
      final scope = _pinned ?? session.scope;
      final schema = _singleRow(
        await _request(
          'GET',
          '/api/meta/fields/$queryId',
          headers: session.authHeaders,
          parameters: {'dxv': session.versions['X-AIX-DXV']!},
        ),
        'query $queryId schema',
      );
      if (!identical(_session, session) ||
          selection != session.selectionAttempt ||
          scope != (_pinned ?? session.scope)) {
        throw const ApiException(
          'The workspace changed during schema loading.',
        );
      }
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
        throw ApiException(
          'AIXHub returned an invalid composed query $queryId schema.',
        );
      }
      projections = [
        for (final group in [schema, ...groups.cast<Map<String, dynamic>>()])
          (
            modelId: group['mxi'] as int,
            fields: _validateProjections
                ? _projectionFields(group['fields'], queryId)
                : null,
          ),
      ];
      session.composedSchemas[queryId] = projections;
    }
    if (projections.first.modelId != model.id) {
      throw const ApiProjectionMismatch('Unexpected composed query model.');
    }
    final response = await _queryResponse(session, queryId, values);
    try {
      final result = decodeComposedBytes(response.bodyBytes);
      if (result.length != projections.length) {
        throw const ApiProjectionMismatch('Unexpected result group count.');
      }
      for (final (index, group) in result.indexed) {
        final expected = projections[index];
        if (group.modelId != expected.modelId ||
            !_matchesFields(group, expected.fields)) {
          throw ApiProjectionMismatch(
            'Group $index does not match the projection for query $queryId.',
          );
        }
      }
      return List.unmodifiable(result);
    } on FormatException catch (error) {
      throw ApiException(
        'Invalid grouped JSON for query $queryId. ${error.message}',
      );
    } on TypeError catch (error) {
      throw ApiException(
        'AIXHub returned invalid grouped JSON for query $queryId. $error',
      );
    }
  }

  Future<Map<String, dynamic>?> read(ApiModel model, Object id) async {
    final result = await _query(model.readQueryId, {'i': id});
    if (result.data.length > 1) {
      throw ApiException('AIXHub returned multiple ${model.name} records.');
    }
    if (result.data.isEmpty) return null;

    return result.rowsByCode.single;
  }

  Future<Map<String, dynamic>> save(
    ApiModel model,
    Map<String, dynamic> values,
  ) async {
    final result = await saveResult(model, values);
    return result.rowsByCode.single;
  }

  /// Saves a record and returns all result groups.
  Future<DataModel> saveResult(
    ApiModel model,
    Map<String, dynamic> values,
  ) async {
    final result = await _query(model.writeQueryId, values, write: true);
    final idColumn = result.columnIndexByCode('i');
    if (result.data.length != 1 ||
        result.modelId != model.id ||
        idColumn < 0 ||
        result.fieldAt(0, idColumn) == null) {
      throw ApiException('AIXHub did not return a saved ${model.name} record.');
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
        throw ApiException(
          'AIXHub did not return a saved ${model.name} record.',
        );
      }
    }
    return result;
  }

  Future<List<DomainXEntry>> getDomains() async {
    final session = _requireSession();
    if (!session.domainCatalogQueries.contains(201)) {
      throw const ApiException('Load the DomainX catalog before discovery.');
    }
    final domains = await _query(201, const {'a': 1});
    if (!identical(_session, session) || domains.modelId != 101) {
      throw const ApiException('The session or DomainX projection changed.');
    }
    try {
      return domains.rowsByCode.map(DomainXEntry.fromQueryRow).toList();
    } on FormatException {
      throw const ApiException('AIXHub returned invalid domains.');
    } on TypeError {
      throw const ApiException('AIXHub returned invalid domains.');
    }
  }

  /// Resolve one validated relationship source in the selected session scope.
  Future<RelatedLabels> resolveRelatedLabels({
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

  Future<RelatedLabels> readRelatedLabels({
    required jux.RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
    required Future<DataModel> Function(int, Map<String, dynamic>) read,
    required Future<List<DomainXEntry>> Function() domains,
  }) async {
    final session = _requireSession();
    final binding = session.relatedSources[source];
    if (binding == null) {
      throw const ApiException(
        'The related source is unavailable in this session.',
      );
    }
    void checkSession() {
      if (!identical(_session, session)) {
        throw const ApiException('The AIXHub session ended during the query.');
      }
    }

    final id = _relatedId(selectedRecord['i']);
    final domain = _relatedId(selectedRecord['dxi']);
    if (id == null ||
        id <= BigInt.zero ||
        domain == null ||
        domain != BigInt.from(domain.toInt())) {
      throw const ApiException(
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
      throw const ApiException(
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
        throw const ApiException('The relationship result is invalid.');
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
        throw const ApiException('The related target result is invalid.');
      }
      if (result.data.isEmpty) continue;
      final targetId = _relatedId(result.fieldByCode(source.targetIdField, 0));
      final targetDomain = _relatedId(result.fieldByCode('dxi', 0));
      final label = result.fieldByCode(source.targetLabelField, 0);
      if (targetId != target ||
          targetDomain != domain ||
          !_relatedActive(result.fieldByCode('a', 0)) ||
          label is! String) {
        throw const ApiException('The related target result is invalid.');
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
    _ApiSession session,
    ApiModel expected,
    Set<String> requiredFields,
  ) {
    if (model.modelId != expected.id) {
      throw const ApiException('The related result has the wrong model.');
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
        throw ApiException(
          'The related result has an invalid $code projection.',
        );
      }
    }
  }

  /// Fetches TypeX catalog entries for a specific type group.
  ///
  /// - group 4: Table types (TableX ttx field)
  /// - group 6: Model types (ModelX mtx field)
  Future<List<TypeXEntry>> getTypeXCatalog({required int group}) async {
    final session = _requireSession();
    final response = await _request(
      'POST',
      '/api/core/gettypex',
      headers: session.authHeaders,
      values: {'tgi': group, 'a': 1},
    );

    if (!identical(_session, session)) {
      throw const ApiException('The session changed during catalog loading.');
    }
    try {
      final entries = _mainGroup(response, 'TypeX catalog');
      return entries.map(TypeXEntry.fromJson).toList();
    } on FormatException {
      throw const ApiException('AIXHub returned invalid TypeX catalog.');
    } on TypeError {
      throw const ApiException('AIXHub returned invalid TypeX catalog.');
    }
  }

  Future<List<int>> getDataTypeIds() async {
    final session = _requireSession();
    final response = await _request(
      'POST',
      '/api/core/getdatatypex',
      headers: session.authHeaders,
      values: const {},
    );
    if (!identical(_session, session)) {
      throw const ApiException('The session changed during catalog loading.');
    }
    try {
      final ids = _mainGroup(
        response,
        'DataTypeX catalog',
      ).map((row) => row['i'] as int).toList();
      if (ids.toSet().length != ids.length ||
          ids.any((id) => id < 0 || id >= 30000)) {
        throw const FormatException('Invalid DataTypeX IDs.');
      }
      return List.unmodifiable(ids);
    } on TypeError {
      throw const ApiException('AIXHub returned an invalid DataTypeX catalog.');
    }
  }

  _ApiSession _requireSession() =>
      _session ??
      (throw const ApiException('Sign in to AIXHub first.', statusCode: 401));

  bool _canUseSession(_ApiSession session) {
    if (identical(_session, session)) return true;
    final owner = session.activationOwner;
    return owner != null &&
        identical(_session, owner) &&
        session.activationAttempt == owner.activationAttempts;
  }

  List<ApiModel> _catalog(
    ApiResponse models,
    ApiResponse queries, {
    required bool includeReadOnly,
  }) {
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

      final enabled = <ApiModel>[];
      for (final model in _mainGroup(models, 'model catalog')) {
        if (model['a'] != 1) continue;
        final id = model['i'] as int;
        final code = model['c'] as String;
        final read = reads[id]?['get$code'];
        final write = writes[id]?['set$code'];
        if (read == null || write == null && !includeReadOnly) continue;
        enabled.add(
          ApiModel(
            id: id,
            code: code,
            name: model['n'] as String,
            modelType: model['mtx'] as int? ?? 300000,
            readQueryId: read,
            writeQueryId: write,
            composedQueryIds: Set.unmodifiable(composed[id] ?? const <int>{}),
          ),
        );
      }
      return List.unmodifiable(enabled);
    } on FormatException {
      throw const ApiException('AIXHub returned invalid MetaX catalog JSON.');
    } on TypeError {
      throw const ApiException('AIXHub returned an invalid MetaX catalog.');
    }
  }

  Map<int, List<Map<String, dynamic>>> _fieldCatalog(ApiResponse response) {
    try {
      final byModel = <int, List<Map<String, dynamic>>>{};
      for (final field in _mainGroup(response, 'field catalog')) {
        if (field['a'] == 1) {
          byModel.putIfAbsent(field['mxi'] as int, () => []).add(field);
        }
      }
      return byModel;
    } on FormatException {
      throw const ApiException('AIXHub returned invalid MetaX field JSON.');
    } on TypeError {
      throw const ApiException(
        'AIXHub returned an invalid MetaX field catalog.',
      );
    }
  }

  Future<List<ApiField>> _fields(_ApiSession session, int queryId) async {
    final cached = session.schemas[queryId];
    if (cached != null) return cached;
    final response = await _request(
      'GET',
      '/api/meta/fields/$queryId',
      headers: session.authHeaders,
      parameters: {'dxv': session.versions['X-AIX-DXV']!},
    );
    if (!_canUseSession(session)) {
      throw const ApiException('The AIXHub session ended during sync.');
    }
    final schema = _singleRow(response, 'query $queryId schema');
    if (schema['qxi'] != queryId) {
      throw ApiException(
        'Invalid schema for query $queryId. Mismatched query ID',
      );
    }
    final fields = _projectionFields(schema['fields'], queryId);
    if (schema['mxi'] is int) {
      session.schemaModels[queryId] = schema['mxi'] as int;
    }
    return session.schemas[queryId] = fields;
  }

  static List<ApiField> _projectionFields(Object? raw, int queryId) {
    try {
      final fields =
          (raw as List)
              .cast<Map<String, dynamic>>()
              .map(ApiField.fromProjection)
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
      return List.unmodifiable(fields);
    } on FormatException catch (error) {
      throw ApiException('Invalid schema for query $queryId. ${error.message}');
    } on TypeError {
      throw ApiException(
        'AIXHub returned an invalid schema for query $queryId.',
      );
    }
  }

  static bool _matchesFields(DataModel result, List<ApiField>? fields) =>
      fields == null ||
      (result.meta.length == fields.length + 1 &&
          fields.every(
            (field) => result.meta[field.position + 1].c == field.code,
          ));

  Future<ApiResponse> _queryResponse(
    _ApiSession session,
    int queryId,
    Map<String, dynamic> values, {
    bool write = false,
  }) async {
    if (session.versions.isEmpty) {
      throw const ApiException('Load the MetaX catalog before querying.');
    }
    final scope = _pinned ?? session.scope;
    final selection = session.selectionAttempt;
    if (scope == null && !session.domainCatalogQueries.contains(queryId)) {
      throw const ApiException('Select a domain before querying.');
    }
    final expected = session.domainCatalogQueries.contains(queryId)
        ? null
        : scope?.value;
    Future<ApiResponse> send() => _request(
      'POST',
      '/api/query/$queryId',
      headers: {
        ...session.authHeaders,
        ...session.versions,
        _scopeHeader: ?expected,
      },
      values: {
        if (!write && values.isNotEmpty)
          'op': [
            for (final e in values.entries) {e.key: e.value},
          ],
        'data': [if (write) values],
      },
    );
    final response = expected != null && session.domains.inUse
        ? await session.domains.run(
            scope!.domainId,
            () => _confirmDomain(session, scope.domainId),
            (confirmed) {
              if (_session != session || confirmed != scope) {
                throw const ApiException('Workspace scope changed.');
              }
              return send();
            },
          )
        : await send();
    if (!identical(_session, session)) {
      throw const ApiException('The AIXHub session changed during the query.');
    }
    if (selection != session.selectionAttempt ||
        scope != (_pinned ?? session.scope) ||
        _responseScope(response) != expected) {
      throw const ApiException('AIXHub returned a different workspace scope.');
    }
    for (final header in {
      ...session.versions,
      'X-AIX-QXI': '$queryId',
      'X-AIX-CODEC': '8118',
    }.entries) {
      final matches = response.headers.entries.where(
        (e) => e.key.toLowerCase() == header.key.toLowerCase(),
      );
      if (matches.singleOrNull?.value != header.value) {
        throw const ApiException(
          'AIXHub returned an incompatible QueryX release.',
        );
      }
    }
    return response;
  }

  Future<DataModel> _query(
    int queryId,
    Map<String, dynamic> values, {
    bool write = false,
  }) async {
    final session = _requireSession();
    final response = await _queryResponse(
      session,
      queryId,
      values,
      write: write,
    );
    try {
      final result = decodeQueryBytes(response.bodyBytes);
      final fields = session.schemas[queryId];
      if (_validateProjections &&
          fields != null &&
          (result.modelId != session.schemaModels[queryId] ||
              !_matchesFields(result, fields))) {
        throw const ApiProjectionMismatch(
          'Result does not match the query projection.',
        );
      }
      return result;
    } on FormatException catch (error) {
      throw ApiException(
        'Invalid grouped JSON for query $queryId. ${error.message}',
      );
    } on TypeError catch (error) {
      throw ApiException(
        'AIXHub returned invalid grouped JSON for query $queryId. $error',
      );
    }
  }

  Future<ApiResponse> _request(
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
    }, values == null ? null : engine.encode(values));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }

    final detail = _errorDetail(response);
    throw ApiException(
      'AIXHub $method $path returned ${response.statusCode}.$detail',
      statusCode: response.statusCode,
    );
  }

  static Map<String, dynamic> _object(ApiResponse response, String label) {
    try {
      final payload = engine.decodeJson(response.bodyBytes);
      if (payload is Map<String, dynamic>) return payload;
    } on FormatException {
      // Include the endpoint context without forwarding invalid JSON.
    }
    throw ApiException('AIXHub returned an invalid $label.');
  }

  static Map<String, dynamic> _singleRow(ApiResponse response, String label) {
    final rows = _mainGroup(response, label);
    if (rows.length == 1) return rows.single;
    throw ApiException('AIXHub returned an invalid $label.');
  }

  static List<Map<String, dynamic>> _mainGroup(
    ApiResponse response,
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
    throw ApiException('AIXHub returned an invalid $label.');
  }

  static String _errorDetail(ApiResponse response) {
    try {
      final payload = engine.decodeJson(response.bodyBytes);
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
}

typedef _DomainToken = ({int domainId, String value});

/// AIXHub has one working_domain per authentication session. Concurrent reads
/// in that domain can overlap. A domain change must drain the previous group
/// before selecting again. Never replay an operation, especially a write.
final class _DomainGate {
  int? _domain;
  Future<_DomainToken>? _confirmation;
  final _running = <Future<void>>{};
  bool get inUse => _confirmation != null;

  Future<T> run<T>(
    int domain,
    Future<_DomainToken> Function() confirm,
    Future<T> Function(_DomainToken) action,
  ) async {
    if (_domain != domain) {
      final prior = Future.wait(_running);
      _domain = domain;
      _confirmation = prior.then((_) => confirm());
    }
    final confirmation = _confirmation!;
    final done = Completer<void>();
    _running.add(done.future);
    try {
      late final _DomainToken token;
      try {
        token = await confirmation;
      } catch (_) {
        if (identical(confirmation, _confirmation)) _domain = null;
        rethrow;
      }
      return await action(token);
    } finally {
      _running.remove(done.future);
      done.complete();
    }
  }
}

class _ApiSession {
  _ApiSession(this.credential, {Object? authIdentity, this.userId})
    : authIdentity = authIdentity ?? Object();

  final String credential;
  final int? userId;
  final Object authIdentity;
  _DomainToken? scope;
  final domains = _DomainGate();
  int selectionAttempt = 0;
  final domainCatalogQueries = <int>{};
  int activationAttempts = 0;
  _ApiSession? activationOwner;
  int? activationAttempt;
  final versions = <String, String>{};
  final schemas = <int, List<ApiField>>{};
  final schemaModels = <int, int>{};
  final composedSchemas =
      <int, List<({int modelId, List<ApiField>? fields})>>{};
  final catalogFields = <int, List<Map<String, dynamic>>>{};
  final relatedSources = <jux.RelatedSourceDef, _RelatedSourceBinding>{};
  final relatedReads = <int, ApiModel>{};

  Map<String, String> get authHeaders => {
    'Authorization': 'Bearer $credential',
  };
}

class _RelatedSourceBinding {
  const _RelatedSourceBinding(this.relationship, this.target);
  final ApiModel relationship;
  final ApiModel target;
}
