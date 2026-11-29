# DbContext Architecture Explained

## What is DbContext?

**DbContext** is the central coordinator for a JCore application session. Think of it as the "brain" that manages:
- **Metadata** (what queries, models, and fields exist)
- **Query execution** (how to run queries and get results)
- **Result caching** (storing results to avoid redundant fetches)
- **UI bindings** (notifying UI components when data changes)
- **Request deduplication** (preventing duplicate concurrent requests)

It's similar to Entity Framework's DbContext or Room's Database in Android, but designed for JCore's metadata-driven architecture.

---

## Core Architecture

### 1. The Four Registries (Metadata Storage)

DbContext contains four registries that act as in-memory metadata lookups:

```
┌─────────────────────────────────────────────────────────────┐
│                     Metadata Layer                           │
├─────────────────────────────────────────────────────────────┤
│  ModelRegistry   │  SchemaRegistry  │  QueryRegistry        │
│  (Business       │  (Table          │  (Available           │
│   Models)        │   Schemas)       │   Queries)            │
│                  │                  │                        │
│  ParamRegistry                                               │
│  (Query Parameters)                                          │
└─────────────────────────────────────────────────────────────┘
```

**ModelRegistry**
- Stores `ModelX` metadata (business entities like Invoice, Customer)
- Provides lookup by: ID, name, or code
- Example: `models.byCode('invoice')` returns the Invoice model metadata

**SchemaRegistry**
- Stores `JxSchema` (ordered field definitions for tables)
- Maps modelId → schema
- Example: `schemas.byModelId(104)` returns the field schema for model 104

**QueryRegistry**
- Stores `QueryX` metadata (available operations like GET, SET, DELETE)
- Provides lookup by: ID or code
- Example: `queries.byCode('getinvoice')` returns the query definition

**ParamRegistry**
- Stores `ParamX` metadata (query parameters with validation rules)
- Groups parameters by queryId
- Example: `params.byQuery(207)` returns all parameters for query 207

**Why Registries?**
- Fast in-memory lookup (no database queries for metadata)
- Type-safe access to metadata
- Centralized validation rules
- Single source of truth for the session

---

## 2. Query Execution Pipeline

When you call `executeQuery()`, here's what happens:

```
User Code
   │
   ▼
┌──────────────────────────────────────────────────────────────┐
│ 1. VALIDATION (Fast Fail)                                    │
│    - Query exists?                                            │
│    - Parameters valid?                                        │
│    - Request shape correct?                                   │
└───────────────────────┬──────────────────────────────────────┘
                        │
                        ▼
┌──────────────────────────────────────────────────────────────┐
│ 2. DEDUPLICATION CHECK  [NEW FEATURE]                        │
│    - Create request key: "queryId:params:data"               │
│    - Already in-flight? → Return existing Future             │
│    - New request? → Continue to execution                     │
└───────────────────────┬──────────────────────────────────────┘
                        │
                        ▼
┌──────────────────────────────────────────────────────────────┐
│ 3. EXECUTION (_executeQueryImpl)                             │
│    - Encode request                                           │
│    - Call JxQueryService or QueryService                     │
│    - Decode response into JxTable                            │
└───────────────────────┬──────────────────────────────────────┘
                        │
                        ▼
┌──────────────────────────────────────────────────────────────┐
│ 4. CACHING (_cacheAndNotify)                                 │
│    - Assign revision number                                   │
│    - Check if newer than cached (prevent race conditions)    │
│    - Store in _modelTables                                   │
└───────────────────────┬──────────────────────────────────────┘
                        │
                        ▼
┌──────────────────────────────────────────────────────────────┐
│ 5. NOTIFICATION (_notifyBindings)                            │
│    - Find all UI bindings for this model                     │
│    - Call each callback with new table + revision            │
└───────────────────────┬──────────────────────────────────────┘
                        │
                        ▼
                   Return JxTable
```

### Key Points:

**Step 1: Validation Happens First**
- Invalid requests fail immediately (before network call)
- Checks parameters against ParamRegistry rules
- Validates data shape (GET needs List, SET needs records)

**Step 2: Deduplication (NEW)**
- Request key = `queryId + parameters + data`
- If same request already in-flight → returns same Future
- Different queryIds → different keys → no deduplication
- Different parameters → different keys → no deduplication

**Step 3: Execution**
- Two service types: `JxQueryService` (returns JxTable) or `QueryService` (returns raw JSON)
- JxQueryService preferred for cached queries (proper JxTable decoding)
- Tracks scope to detect stale results (if service changes mid-request)

**Step 4: Caching with Revision Tracking**
- Each cache update gets monotonically increasing revision number
- Older requests cannot overwrite newer cache (race condition prevention)
- Example: Request A (rev 1) starts, Request B (rev 2) starts and completes first
  - When A completes, it sees cached rev=2 > request rev=1, so skips cache update
  - Both callers still get their results, but B's result stays in cache

**Step 5: UI Notification**
- All bound UI components get callback with new data
- Callback includes revision number (UI can track freshness)
- Errors in one callback don't affect others (isolated failure)

---

## 3. Request Deduplication System (NEW)

### The Problem It Solves

Without deduplication:
```
Time  UI Component A         UI Component B         Server
0ms   executeQuery(207) ───────────────────────────► 
1ms                          executeQuery(207) ─────► 
                                                    (2 identical requests!)
```

With deduplication:
```
Time  UI Component A         UI Component B         Server
0ms   executeQuery(207) ───────────────────────────► 
1ms                          executeQuery(207) 
                             └─ Returns same Future
                                                    (1 request, both get result)
```

### How It Works

**1. Request Key Generation**
```dart
String _makeRequestKey(int queryId, Map<String, dynamic> op, dynamic data) {
  final sortedKeys = op.keys.toList()..sort();
  final opStr = sortedKeys.map((k) => '$k=${op[k]}').join(',');
  final dataStr = data.toString();
  return '$queryId:$opStr:$dataStr';
}
```

**Examples:**
- `executeQuery(queryId: 207, op: {'dxi': 1}, data: [])` 
  → Key: `"207:dxi=1:[]"`
  
- `executeQuery(queryId: 207, op: {'dxi': 2}, data: [])` 
  → Key: `"207:dxi=2:[]"` (different!)
  
- `executeQuery(queryId: 208, op: {'dxi': 1}, data: [])` 
  → Key: `"208:dxi=1:[]"` (different!)

**2. Tracking In-Flight Requests**
```dart
Map<String, Future<dynamic>> _inflightRequests = {};
```

- Key: Request key string
- Value: The Future for that request
- Automatically cleaned up when request completes (success or failure)

**3. The Deduplication Flow**
```dart
Future<dynamic> executeQuery(...) async {
  // 1. Validate first
  _validateParams(...);
  
  // 2. Generate key
  final requestKey = _makeRequestKey(queryId, op, data);
  
  // 3. Check for duplicate
  final existing = _inflightRequests[requestKey];
  if (existing != null) {
    _logCacheOperation('FETCH_DEDUP', ...);
    return existing;  // Return same Future!
  }
  
  // 4. Start new request
  final future = _executeQueryImpl(...);
  _inflightRequests[requestKey] = future;
  
  // 5. Clean up when done
  future.whenComplete(() {
    _inflightRequests.remove(requestKey);
  });
  
  return future;
}
```

**When Does Deduplication Apply?**

✅ **DEDUPLICATED** (same Future returned):
- Same queryId + same parameters + same data
- Both callers get result when it completes

❌ **NOT DEDUPLICATED** (separate requests):
- Different queryId (even if params/data identical)
- Different parameters (even if queryId/data identical)
- Different data (even if queryId/params identical)

---

## 4. Cache System with Revision Tracking

### Cache Structure

```dart
Map<int, _CachedTable> _modelTables = {};

typedef _CachedTable = ({
  JxTable table,              // The actual result data
  int revision,               // Monotonically increasing number
  Object scope,               // Service instance that created it
  int fetchRequestTime,       // When request started (epoch ms)
  int fetchResponseTime,      // When response arrived (epoch ms)
  int queryId,                // Which query populated this cache
});
```

### Why Revision Numbers?

**Problem: Race Conditions**

Without revisions:
```
Time  Request A (slow)        Request B (fast)         Cache
0ms   Start (filter=old) ──►                           empty
1ms                           Start (filter=new) ──►   empty
5ms                           Complete ──────────────► {data: B}
10ms  Complete ─────────────────────────────────────► {data: A} ← WRONG!
```
Result: Older data (A) overwrites newer data (B)

With revisions:
```
Time  Request A (slow)        Request B (fast)         Cache
0ms   Start (rev=1) ───────►                           empty
1ms                           Start (rev=2) ────────► empty
5ms                           Complete ───────────────► {data: B, rev=2}
10ms  Complete (rev=1)
      └─ Check: rev=1 < cached rev=2
      └─ SKIP cache update (but return result to A)  {data: B, rev=2} ✓
```
Result: Newer data stays in cache

### Cache Operations

**Store**
```dart
_modelTables[modelId] = (
  table: result,
  revision: _revision++,  // Increment global counter
  scope: _scope,
  fetchRequestTime: startTime,
  fetchResponseTime: endTime,
  queryId: queryId,
);
```

**Retrieve**
```dart
JxTable? getCachedTable(int modelId) {
  final cached = _modelTables[modelId];
  return cached?.table;
}
```

**Clear**
```dart
void clear() {
  _modelTables = {};      // Clear cache
  _modelBindings = {};    // Clear UI bindings
  _inflightRequests = {}; // Clear in-flight requests
  _revision = 0;          // Reset revision counter
  _scope = Object();      // New scope (invalidate old results)
}
```

---

## 5. UI Binding System (Observer Pattern)

### The Pattern

UI components can "bind" to a model to receive automatic updates:

```dart
// UI Component
context.bindModel(
  modelId: 104,
  uiId: 'invoice-list-widget',
  callback: (JxTable table, int revision) {
    setState(() {
      _data = table;
    });
  },
);
```

### Binding Storage

```dart
Map<int, Map<String, _Binding>> _modelBindings = {};
//  │        │             │
//  │        │             └─ Binding (uiId + callback)
//  │        └─ Map of bindings for this model
//  └─ Model ID
```

**Structure:**
```
_modelBindings = {
  104: {                              // Model: Invoice
    'invoice-list': Binding(...),
    'invoice-chart': Binding(...),
  },
  105: {                              // Model: Customer
    'customer-list': Binding(...),
  },
}
```

### Binding Lifecycle

**1. Bind**
```dart
bindModel(modelId: 104, uiId: 'widget-1', callback: ...)
```
- Stores callback in `_modelBindings[104]['widget-1']`
- If cache exists → delivers immediately
- Future updates → delivers via callback

**2. Update**
```dart
// When executeQuery completes for model 104
_notifyBindings(104, newTable, revision)
```
- Finds all bindings for model 104
- Calls each callback with new data
- Errors in one callback don't affect others

**3. Unbind**
```dart
unbindModel(modelId: 104, uiId: 'widget-1')
```
- Removes callback from map
- Widget won't receive future updates
- Prevents memory leaks when widgets disposed

### Why This Pattern?

**Benefits:**
- ✅ Automatic updates (no manual refresh)
- ✅ Multiple UI components can bind to same model
- ✅ One fetch updates all bound components
- ✅ Type-safe (JxTable + revision)
- ✅ Isolated failures (one callback error doesn't break others)

**When to Use:**
- List screens that auto-refresh
- Dashboard widgets showing live data
- Multiple views of same data
- Real-time collaboration features

---

## 6. Service Abstraction (Strategy Pattern)

### Transport Layer

```
┌────────────────────────────────────────┐
│         QueryTransport                 │
│         (Interface)                    │
└──────────┬─────────────────────────────┘
           │
           ├─────────────────────────────┐
           │                             │
┌──────────▼──────────┐   ┌─────────────▼──────────┐
│   QueryService      │   │   JxQueryService       │
│   (Basic JSON)      │   │   (JxTable-aware)      │
└─────────────────────┘   └────────────────────────┘
```

**QueryService**
- Returns raw JSON: `Future<dynamic> executeQuery(...)`
- Used for non-cached queries
- Simple request/response

**JxQueryService** (extends QueryTransport)
- Returns typed response: `Future<JxQueryResponse> executeJxQuery(...)`
- Includes encoding metadata for proper JxTable decoding
- Used for cached collection queries
- Preserves data types (dates, decimals, etc.)

**Why Two Services?**
- Not all queries return tables (some return scalars, records, or custom JSON)
- JxQueryService provides richer metadata for table queries
- Allows different implementations (HTTP, WebSocket, local database, mock)

---

## 7. Complete Request Flow Example

Let's trace a real request from start to finish:

```dart
// User code
final result = await context.executeQuery(
  queryId: 207,
  op: {'dxi': 1, 'active': true},
  data: const [],
);
```

**Timeline:**

```
1. VALIDATION [executeQuery]
   ├─ Query 207 exists? ✓ (from QueryRegistry)
   ├─ Parameters valid? ✓ (dxi and active are defined in ParamRegistry)
   └─ Request shape correct? ✓ (GET query needs List data)

2. DEDUPLICATION [executeQuery]
   ├─ Generate key: "207:active=true,dxi=1:[]"
   ├─ Check _inflightRequests["207:active=true,dxi=1:[]"]
   └─ Not found → Continue to execution

3. MARK IN-FLIGHT [executeQuery]
   └─ _inflightRequests["207:active=true,dxi=1:[]"] = Future<dynamic>

4. ENCODE REQUEST [_executeQueryImpl]
   ├─ Build op array: [{'k': 'dxi', 'v': 1}, {'k': 'active', 'v': true}]
   ├─ Encode data: []
   └─ Request: {'op': [...], 'data': []}

5. EXECUTE [_executeQueryImpl]
   ├─ service.executeJxQuery(207, request)
   ├─ Server processing...
   └─ Response: JxQueryResponse{body: '{"data":[...]}', encoding: 1018}

6. DECODE [_executeQueryImpl]
   ├─ Get schema from SchemaRegistry.byModelId(104)
   └─ JxTable.fromJson(body, encoding, schema) → JxTable

7. CACHE [_cacheAndNotify]
   ├─ Assign revision: _revision++ → 5
   ├─ Check cached revision: none (or 5 > 4) → Update allowed
   └─ Store in _modelTables[104] = {table, rev: 5, ...}

8. NOTIFY [_notifyBindings]
   ├─ Find bindings: _modelBindings[104] → {'widget-1': ..., 'widget-2': ...}
   ├─ Call widget-1.callback(table, 5)
   └─ Call widget-2.callback(table, 5)

9. CLEANUP [executeQuery.whenComplete]
   └─ Remove from _inflightRequests["207:active=true,dxi=1:[]"]

10. RETURN
    └─ Return JxTable to caller
```

**Logging Output:**
```
[1234567890123] DbContext.FETCH_START model=104 query=207 rev=4 reqTime=1234567890123
[1234567890150] DbContext.FETCH_COMPLETE model=104 query=207 rev=4 reqTime=1234567890123 respTime=1234567890150 duration=27ms rows=42
[1234567890151] DbContext.CACHE_UPDATE model=104 query=207 rev=5 prevRev=4 reqTime=1234567890123 respTime=1234567890150 rows=42
[1234567890151] DbContext.NOTIFY_BINDINGS model=104 rev=5 bindings=2
```

---

## 8. Design Patterns Used

### Registry Pattern
- **Purpose:** Centralized lookup for metadata
- **Classes:** ModelRegistry, SchemaRegistry, QueryRegistry, ParamRegistry
- **Benefits:** Fast lookups, single source of truth, type safety

### Observer Pattern
- **Purpose:** Notify UI when data changes
- **Implementation:** bindModel/unbindModel + callbacks
- **Benefits:** Automatic updates, loose coupling, one-to-many relationships

### Strategy Pattern
- **Purpose:** Pluggable query execution
- **Interface:** QueryTransport
- **Implementations:** QueryService, JxQueryService
- **Benefits:** Different backends (HTTP, mock, local), testability

### Request Deduplication Pattern
- **Purpose:** Prevent redundant concurrent requests
- **Implementation:** Request key + in-flight tracking
- **Benefits:** Reduced network load, faster responses, server load reduction

### Optimistic Locking Pattern
- **Purpose:** Handle concurrent cache updates
- **Implementation:** Revision numbers
- **Benefits:** Prevents race conditions, maintains cache consistency

---

## 9. Key State Variables Explained

### `_revision: int`
- Monotonically increasing counter
- Incremented on each cache update
- Used to detect stale results
- Never decreases (even after clear, it resets to 0)

### `_scope: Object`
- Unique object instance for this service configuration
- Changes when `setQueryService()` called
- Used to invalidate results from old service
- Prevents mixing results from different services

### `_inflightRequests: Map<String, Future<dynamic>>`
- Tracks currently executing requests
- Key: Request signature (queryId + params + data)
- Value: The Future for that request
- Automatically cleaned up on completion

### `_modelTables: Map<int, _CachedTable>`
- Stores cached results per model
- Key: Model ID
- Value: Table + metadata (revision, timestamps, queryId)
- One entry per model (latest query result)

### `_modelBindings: Map<int, Map<String, _Binding>>`
- Stores UI callbacks per model
- Outer key: Model ID
- Inner key: UI component ID (uiId)
- Value: Callback function
- Allows multiple components to bind to same model

---

## 10. Common Usage Patterns

### Pattern 1: Simple Query
```dart
final context = DbContext();
context.setQueryService(MyJxQueryService());
context.activate(models: [...], schemas: {...}, queries: [...]);

final table = await context.executeQuery(queryId: 207);
print('Got ${table.rowCount} rows');
```

### Pattern 2: Reactive List Screen
```dart
class InvoiceListScreen extends StatefulWidget {
  @override
  _InvoiceListScreenState createState() => _InvoiceListScreenState();
}

class _InvoiceListScreenState extends State<InvoiceListScreen> {
  JxTable? _data;
  
  @override
  void initState() {
    super.initState();
    
    // Bind to model
    context.bindModel(
      modelId: 104,
      uiId: 'invoice-list-${widget.hashCode}',
      callback: (table, revision) {
        setState(() => _data = table);
      },
    );
    
    // Initial fetch
    context.fetchModelList(modelId: 104);
  }
  
  @override
  void dispose() {
    // Clean up binding
    context.unbindModel(
      modelId: 104,
      uiId: 'invoice-list-${widget.hashCode}',
    );
    super.dispose();
  }
  
  @override
  Widget build(BuildContext context) {
    if (_data == null) return CircularProgressIndicator();
    return ListView.builder(
      itemCount: _data!.rowCount,
      itemBuilder: (ctx, i) => ListTile(
        title: Text(_data!.row(i).text('n')),
      ),
    );
  }
}
```

### Pattern 3: Concurrent Requests (Different Queries)
```dart
// These execute in parallel (different queryIds)
final invoicesFuture = context.executeQuery(queryId: 207);
final customersFuture = context.executeQuery(queryId: 301);

final results = await Future.wait([invoicesFuture, customersFuture]);
```

### Pattern 4: Deduplication (Same Query)
```dart
// Widget A starts request
final future1 = context.executeQuery(queryId: 207, op: {'dxi': 1});

// Widget B starts SAME request 1ms later
final future2 = context.executeQuery(queryId: 207, op: {'dxi': 1});

// future1 and future2 are identical!
// Only 1 network request executes
// Both widgets get the result
```

---

## 11. Performance Characteristics

### Time Complexity

| Operation | Complexity | Notes |
|-----------|-----------|-------|
| Registry lookup | O(1) | Hash map lookup |
| Cache lookup | O(1) | Hash map lookup |
| Deduplication check | O(1) | Hash map lookup |
| Bind UI | O(1) | Add to hash map |
| Notify bindings | O(n) | n = number of bindings for model |
| Validation | O(m) | m = number of parameters |

### Space Complexity

| Structure | Space | Notes |
|-----------|-------|-------|
| Registries | O(metadata size) | Fixed per session |
| Cache | O(k × r) | k = cached models, r = rows per model |
| Bindings | O(b) | b = total bound UI components |
| In-flight | O(concurrent requests) | Usually small (1-10) |

### Memory Management

**Automatic Cleanup:**
- ✅ In-flight requests removed on completion
- ✅ Empty binding maps removed when last binding unbound
- ✅ Cache cleared on `clear()`

**Manual Cleanup Required:**
- ⚠️ UI components must call `unbindModel()` on dispose
- ⚠️ Large cached tables stay until `clear()` or overwritten

---

## 12. Thread Safety & Async Considerations

### Single-Threaded (Dart Isolate Model)
DbContext is designed for single-threaded use within one Dart isolate:
- No mutex/locks needed
- State changes are synchronous
- Async operations (network) use Futures

### Concurrent Request Handling
Multiple `executeQuery()` calls can run concurrently:
- Each gets its own Future
- Deduplication prevents duplicate network calls
- Revision numbers prevent cache race conditions
- Callbacks isolated (error in one doesn't affect others)

### Scope Invalidation
The `_scope` object protects against service changes:
```dart
void setQueryService(QueryTransport service) {
  _queryService = service;
  _scope = Object();  // Invalidate all in-flight requests
}
```
In-flight requests check scope after `await` - if service changed, they reject the result.

---

## Summary

**DbContext is:**
- 🗄️ **Metadata Registry** - Fast lookup for models, schemas, queries, parameters
- 🚀 **Query Executor** - Validates, executes, and decodes queries
- 💾 **Result Cache** - Stores latest results with revision tracking
- 🔔 **Change Notifier** - Notifies UI components when data updates
- 🛡️ **Request Deduplicator** - Prevents redundant concurrent requests
- 🎯 **Session Coordinator** - Single point of coordination for data access

**Key Innovations:**
1. **Revision-based caching** - Prevents race conditions in concurrent requests
2. **Request deduplication** - Saves network bandwidth and server load
3. **Observer pattern for UI** - Automatic updates without manual refresh
4. **Metadata-driven validation** - Catch errors before network calls
5. **Pluggable services** - Testable, mockable, swappable backends

**Use DbContext when you need:**
- Metadata-driven query execution
- Automatic caching with race condition protection
- Reactive UI updates
- Request deduplication
- Type-safe data access
