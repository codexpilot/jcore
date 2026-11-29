# DbContext Class Diagram

## Overview
DbContext coordinates metadata, query execution, result caching, UI bindings, and request deduplication for a JCore session.

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                                 DbContext                                    │
├─────────────────────────────────────────────────────────────────────────────┤
│ Static Fields:                                                               │
│ + instance: DbContext                                                        │
│ - _rowOrigins: Expando<_RecordOrigin>                                      │
│ - _draftScopes: Expando<Object>                                            │
│                                                                              │
│ Instance Fields:                                                             │
│ + models: ModelRegistry                                                      │
│ + schemas: SchemaRegistry                                                    │
│ + queries: QueryRegistry                                                     │
│ + params: ParamRegistry                                                      │
│ - _queryService: QueryTransport?                                            │
│ - _projections: Map<int, JxResultProjection>                               │
│ - _modelTables: Map<int, _CachedTable>                                     │
│ - _modelBindings: Map<int, Map<String, _Binding>>                          │
│ - _inflightRequests: Map<String, Future<dynamic>>        [NEW]             │
│ - _revision: int                                                            │
│ - _scope: Object                                                            │
├─────────────────────────────────────────────────────────────────────────────┤
│ Public Methods:                                                              │
│ + DbContext({QueryTransport? service})                                      │
│ + setQueryService(QueryTransport service): void                             │
│ + activate({required models, required schemas, projections,                 │
│             queries, params}): void                                          │
│ + clear(): void                                                             │
│                                                                              │
│ Query Execution:                                                             │
│ + executeQuery({required queryId, op, data, cache}): Future<dynamic>       │
│ + fetchTable({required queryId, schema, params, timezone}): Future<JxTable>│
│ + fetchRecord({required modelId, required recordId, queryId}): Future<JxRow>│
│ + fetchModelList({required modelId, filters}): Future<JxTable>             │
│                                                                              │
│ Record Operations:                                                           │
│ + openForEdit(JxRow row, {required modelId, recordId}): RecordX           │
│ + openForCreate({required modelId, queryId}): RecordX                      │
│ + saveChanges(RecordX record, {queryId}): Future<JxRow>                    │
│                                                                              │
│ Cache & Binding:                                                             │
│ + bindModel({required modelId, required uiId, required callback}): void    │
│ + unbindModel({required modelId, required uiId}): void                     │
│ + getCachedTable(int modelId): JxTable?                                     │
│ + getModelListQuery(int modelId): QueryX                                    │
│                                                                              │
│ Private Methods:                                                             │
│ - _makeRequestKey(queryId, op, data): String                  [NEW]         │
│ - _executeQueryImpl(queryId, query, op, data, cache,         [NEW]         │
│                     queryParams): Future<dynamic>                            │
│ - _queryRecord(queryId, modelId, recordId, {draft}): Future<JxRow>        │
│ - _requireService<T>(): T                                                   │
│ - _requireScope(Object scope): void                                         │
│ - _checkDraft(RecordX draft): void                                          │
│ - _checkRow(JxRow row, modelId, recordId): _RecordOrigin?                 │
│ - _recordProjection(modelId, queryId): JxResultProjection?                │
│ - _decodeResult(result, projection, modelId, recordId): JxRow             │
│ - _validateParams(op, params): void                                         │
│ - _validateRequestShape(query, data): void                                  │
│ - _encodeRequest(op, data, params): Map<String, dynamic>                   │
│ - _encodeData(data): dynamic                                                │
│ - _encodeValue(value): dynamic                                              │
│ - _buildOpArray(op, params): List<Map<String, dynamic>>                    │
│ - _cacheAndNotify(modelId, queryId, table, scope,                          │
│                   requestScope, fetchRequestTime,                            │
│                   fetchResponseTime): JxTable                                │
│ - _notifyBindings(modelId, table, revision): int                           │
│ - _logCacheOperation(operation, {...}): void                               │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Registry Classes

```
┌──────────────────────────────┐
│      ModelRegistry           │
├──────────────────────────────┤
│ - _byId: Map<int, ModelX>    │
│ - _byName: Map<String, List> │
│ - _byCode: Map<String, ModelX>│
├──────────────────────────────┤
│ + byId(int): ModelX?         │
│ + byName(String): ModelX?    │
│ + byCode(String): ModelX?    │
│ + ids: Iterable<int>         │
│ + all: Iterable<ModelX>      │
│ + contains(int): bool        │
│ - _activate(...)             │
│ - _clear()                   │
└──────────────────────────────┘

┌──────────────────────────────┐
│      SchemaRegistry          │
├──────────────────────────────┤
│ - _schemas: Map<int, JxSchema>│
├──────────────────────────────┤
│ + byModelId(int): JxSchema?  │
│ + ids: Iterable<int>         │
│ + contains(int): bool        │
│ - _activate(...)             │
│ - _clear()                   │
└──────────────────────────────┘

┌──────────────────────────────┐
│      QueryRegistry           │
├──────────────────────────────┤
│ - _byId: Map<int, QueryX>    │
│ - _byCode: Map<String, QueryX>│
├──────────────────────────────┤
│ + byId(int): QueryX?         │
│ + byCode(String): QueryX?    │
│ + ids: Iterable<int>         │
│ + all: Iterable<QueryX>      │
│ + contains(int): bool        │
│ - _activate(...)             │
│ - _clear()                   │
└──────────────────────────────┘

┌──────────────────────────────────────┐
│         ParamRegistry                │
├──────────────────────────────────────┤
│ - _byQuery: Map<int, List<ParamX>>   │
│ - _byQueryCode: Map<int, Map<String, │
│                           ParamX>>   │
├──────────────────────────────────────┤
│ + byQuery(int): List<ParamX>         │
│ + byCode(queryId, code): ParamX?     │
│ + queryIds: Iterable<int>            │
│ - _activate(...)                     │
│ - _clear()                           │
└──────────────────────────────────────┘
```

## Type Definitions

```
┌──────────────────────────────────────┐
│      _RecordOrigin (typedef)         │
├──────────────────────────────────────┤
│ + scope: Object                      │
│ + modelId: int                       │
│ + recordId: int?                     │
│ + recordVersion: int?                │
│ + sectionIdentityCodes: Map<String,  │
│                             String>  │
└──────────────────────────────────────┘

┌──────────────────────────────────────┐
│      _CachedTable (typedef)          │
├──────────────────────────────────────┤
│ + table: JxTable                     │
│ + revision: int                      │
│ + scope: Object                      │
└──────────────────────────────────────┘

┌──────────────────────────────────────┐
│      _Binding (typedef)              │
├──────────────────────────────────────┤
│ + uiId: String                       │
│ + callback: (JxTable, int) → void    │
└──────────────────────────────────────┘
```

## MetaX Types (Dependencies)

```
┌───────────────────────────────────────────────────────────────────┐
│                            ModelX                                  │
├───────────────────────────────────────────────────────────────────┤
│ + i: int (ID)                                                      │
│ + n: String (name)                                                 │
│ + c: String (code)                                                 │
│ + mtx: int (model type)                                            │
│ + isComposed: bool                                                 │
│ ... (other fields)                                                 │
└───────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────┐
│                            QueryX                                  │
├───────────────────────────────────────────────────────────────────┤
│ + i: int (ID)                                                      │
│ + c: String (code)                                                 │
│ + n: String (name)                                                 │
│ + modelId: int?                                                    │
│ + qtx: int (query type)                                            │
│ + p: int (parent query ID)                                         │
│ + role: String? (designated role)                                  │
│ + mapx_ids: List<int> (MapX dependencies)                          │
│ + model_output: bool                                               │
│ + is_single: bool                                                  │
│ + is_paged: bool                                                   │
│ + requires_id: bool                                                │
│ + isGet: bool (computed)                                           │
│ + isSet: bool (computed)                                           │
│ ... (other fields)                                                 │
└───────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────┐
│                            ParamX                                  │
├───────────────────────────────────────────────────────────────────┤
│ + i: int (ID)                                                      │
│ + qxi: int (query ID reference)                                    │
│ + c: String (code)                                                 │
│ + n: String (name)                                                 │
│ + ptx: int (parameter type)                                        │
│ + dt: int (data type)                                              │
│ + direction: String (input/output/both)                            │
│ + req: bool (required)                                             │
│ + metadata: Map<String, dynamic>                                   │
│ ... (other fields)                                                 │
└───────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────┐
│                            MapX                                    │
├───────────────────────────────────────────────────────────────────┤
│ + i: int (ID)                                                      │
│ + c: String (code)                                                 │
│ + n: String (name)                                                 │
│ + mpx: int (MapX operation type)                                   │
│ + x1: int (first container ID)                                     │
│ + x2: int (second container ID)                                    │
│ + options: Map<String, dynamic>                                    │
│ ... (other fields)                                                 │
└───────────────────────────────────────────────────────────────────┘
```

## Service Interfaces

```
┌───────────────────────────────────────────────────────────────────┐
│                    QueryTransport (interface)                      │
└───────────────────────────────────────────────────────────────────┘
                              ▲
                              │
                 ┌────────────┴────────────┐
                 │                         │
┌────────────────┴──────────────┐  ┌──────┴──────────────────────┐
│      QueryService             │  │   JxQueryService            │
├───────────────────────────────┤  ├─────────────────────────────┤
│ + executeQuery(queryId,       │  │ + executeJxQuery(queryId,   │
│     params): Future<dynamic>  │  │     params): Future<        │
└───────────────────────────────┘  │     JxQueryResponse>        │
                                   └─────────────────────────────┘

┌───────────────────────────────────────────────────────────────────┐
│                    JxQueryResponse                                 │
├───────────────────────────────────────────────────────────────────┤
│ + body: String (original JSON text)                                │
│ + encoding: int (JX encoding: 1018, 1118, etc.)                    │
└───────────────────────────────────────────────────────────────────┘
```

## Data Flow Diagrams

### executeQuery Flow

```
┌─────────────┐
│   UI/App    │
└──────┬──────┘
       │ executeQuery(queryId, op, data, cache)
       ▼
┌──────────────────────────────────────────────────────────────┐
│                        DbContext                             │
│  1. Lookup QueryX                                            │
│  2. Validate params (unknown, required, direction)           │
│  3. Validate request shape (GET vs SET)                      │
│  4. Encode request (op array + data)                         │
│  5. Check service type                                       │
└──────┬───────────────────────────────────┬───────────────────┘
       │                                   │
       │ if JxQueryService                 │ if QueryService
       │ & cache=true                      │ or cache=false
       ▼                                   ▼
┌─────────────────────────┐      ┌──────────────────┐
│  executeJxQuery()       │      │  executeQuery()  │
│  Returns JxQueryResponse│      │  Returns dynamic │
└──────┬──────────────────┘      └────────┬─────────┘
       │                                   │
       │ JxTable.fromJson()               │ return raw
       ▼                                   ▼
┌─────────────────────────┐      ┌──────────────────┐
│  Decode to JxTable      │      │  Raw result      │
└──────┬──────────────────┘      └────────┬─────────┘
       │                                   │
       │ Check revision                    │
       ▼                                   │
┌─────────────────────────┐              │
│  Cache in _modelTables  │              │
│  with new revision      │              │
└──────┬──────────────────┘              │
       │                                   │
       │ Notify bindings                   │
       ▼                                   │
┌─────────────────────────┐              │
│  Call all UI callbacks  │              │
└──────┬──────────────────┘              │
       │                                   │
       └───────────────┬───────────────────┘
                       │
                       ▼
                 ┌──────────┐
                 │  Result  │
                 └──────────┘
```

### UI Binding Flow

```
┌─────────────┐
│   UI Widget │
└──────┬──────┘
       │
       │ bindModel(modelId, uiId, callback)
       ▼
┌──────────────────────────────────────────────────────────┐
│                     DbContext                            │
│  1. Add to _modelBindings[modelId][uiId]                 │
│  2. Check _modelTables[modelId]                          │
│  3. If cached table exists, call callback immediately    │
└──────────────────────────────────────────────────────────┘
       │
       │ Future cache updates trigger notifications
       ▼
┌──────────────────────────────────────────────────────────┐
│  executeQuery() → _cacheAndNotify()                      │
│    1. Update _modelTables[modelId]                       │
│    2. Increment revision                                 │
│    3. Call _notifyBindings()                             │
│       └→ Calls all registered callbacks                  │
└──────────────────────────────────────────────────────────┘
       │
       │ callback(table, revision)
       ▼
┌─────────────┐
│   UI Update │
└─────────────┘
```

### Cache Management Flow

```
Request 1 (rev=1)                  Request 2 (rev=2)
      │                                  │
      ▼                                  ▼
┌──────────────┐                   ┌──────────────┐
│ executeQuery │                   │ executeQuery │
└──────┬───────┘                   └──────┬───────┘
       │                                  │
       │ Slow network                     │ Fast response
       │                                  │
       │                                  ▼
       │                            ┌──────────────────┐
       │                            │ Check requestScope│
       │                            │ vs cached.revision│
       │                            │ (2 > 0) → Update  │
       │                            └────────┬─────────┘
       │                                     │
       │                                     ▼
       │                            ┌──────────────────┐
       │                            │ Cache new table  │
       │                            │ _revision = 2    │
       │                            └────────┬─────────┘
       │                                     │
       │                                     ▼
       │                            ┌──────────────────┐
       │                            │ Notify UIs       │
       │                            └──────────────────┘
       ▼
┌──────────────────┐
│ Finally arrives  │
│ Check requestScope│
│ vs cached.revision│
│ (1 < 2) → Discard │
└──────────────────┘
  (Older request doesn't
   update cache)
```

## Relationships

```
DbContext "1" *-- "1" ModelRegistry : contains
DbContext "1" *-- "1" SchemaRegistry : contains
DbContext "1" *-- "1" QueryRegistry : contains
DbContext "1" *-- "1" ParamRegistry : contains
DbContext "1" o-- "0..1" QueryTransport : uses
DbContext "1" *-- "0..*" _CachedTable : caches
DbContext "1" *-- "0..*" _Binding : tracks

ModelRegistry "1" -- "0..*" ModelX : manages
SchemaRegistry "1" -- "0..*" JxSchema : manages
QueryRegistry "1" -- "0..*" QueryX : manages
ParamRegistry "1" -- "0..*" ParamX : manages

QueryX "*" -- "1" ModelX : targets
ParamX "*" -- "1" QueryX : belongs to
QueryX "*" -- "*" MapX : references

DbContext ..> JxTable : creates/caches
DbContext ..> JxRow : creates
DbContext ..> RecordX : manages drafts
```

## Key Design Patterns

### 1. Registry Pattern
- Centralized metadata lookup by ID, code, name
- Validation at activation time
- Immutable after activation (until clear/reactivate)

### 2. Scope Pattern
- Object-based scope tracking prevents stale results
- Each activation creates new scope
- Results validated against request scope

### 3. Cache with Revision Tracking
- One table per model (keyed by ModelX.i)
- Revision counter prevents older requests from overwriting newer cache
- Automatic invalidation on scope changes

### 4. Observer Pattern (UI Bindings)
- UI instances register callbacks per model
- Immediate delivery of current cached table on bind
- Automatic notification on cache updates
- Idempotent unbind

### 5. Strategy Pattern (Service Abstraction)
- QueryTransport interface
- JxQueryService for JxTable results
- QueryService for raw results
- Runtime selection based on cache requirements

### 6. Validation Pipeline
- Parameter validation (unknown, required, direction)
- Request shape validation (GET/SET patterns)
- Schema validation (data-contract version)
- Scope validation (request vs current)

## Usage Examples

### Basic Query Execution
```dart
final context = DbContext();
context.setQueryService(myService);

// Activate metadata
context.activate(
  models: [modelX],
  schemas: {104: schema},
  queries: [query207],
  params: [param1, param2],
);

// Execute query with caching
final table = await context.executeQuery(
  queryId: 207,
  op: {'dxi': 1, 'limit': 20},
  data: const [],
);
```

### UI Binding
```dart
// Bind UI to model
context.bindModel(
  modelId: 104,
  uiId: 'my-list-widget',
  callback: (table, revision) {
    setState(() {
      _data = table;
      _revision = revision;
    });
  },
);

// Refresh - all bound UIs notified automatically
await context.fetchModelList(modelId: 104);

// Unbind when widget disposed
context.unbindModel(modelId: 104, uiId: 'my-list-widget');
```

### Record Editing
```dart
// Fetch record
final row = await context.fetchRecord(modelId: 104, recordId: 42);

// Open for editing
final draft = context.openForEdit(row, modelId: 104);

// Modify
draft['name'] = 'Updated Name';

// Save
final updated = await context.saveChanges(draft);
```
