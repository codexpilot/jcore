# DbContext Cache Logging Reference

## Overview
DbContext now includes comprehensive logging for all cache operations, tracking epoch millisecond timestamps for request/response timing, cache management, and UI binding lifecycle.

## Log Format

```
[epochMs] DbContext.OPERATION param=value param=value ...
```

- **epochMs**: Current timestamp in milliseconds since epoch (when log entry is written)
- **OPERATION**: Operation type (see below)
- **params**: Key-value pairs specific to each operation

## Operations Logged

### Query Execution

#### FETCH_START
Logged when executeQuery begins a cache-eligible query.

```
[1795912654041] DbContext.FETCH_START model=104 query=207 rev=0 reqTime=1795912654041
```

**Parameters:**
- `model`: ModelX ID being queried
- `query`: QueryX ID being executed
- `rev`: Current revision number at request time
- `reqTime`: Epoch ms when request was initiated

#### FETCH_DEDUP
Logged when a duplicate request is detected and deduplicated.

```
[1795912654042] DbContext.FETCH_DEDUP model=104 query=207 reason="Request already in-flight"
```

**Parameters:**
- `model`: ModelX ID
- `query`: QueryX ID
- `reason`: Why the request was deduplicated

**Note:** Request deduplication prevents redundant network calls when the exact same query (same queryId, same parameters, same data) is executed concurrently. The second caller receives the same Future as the first, so both get the result when it completes. Different queryIds or different parameters execute independently without deduplication.

#### FETCH_COMPLETE
Logged when query response is received and decoded.

```
[1795912654041] DbContext.FETCH_COMPLETE model=104 query=207 rev=0 reqTime=1795912654041 respTime=1795912654041 duration=0ms rows=0
```

**Parameters:**
- `model`: ModelX ID
- `query`: QueryX ID
- `rev`: Revision at request time
- `reqTime`: Epoch ms when request started
- `respTime`: Epoch ms when response received
- `duration`: Response time in milliseconds (respTime - reqTime)
- `rows`: Number of rows in returned table

#### FETCH_NO_CACHE
Logged when query executes without caching (cache=false or QueryService used instead of JxQueryService).

```
[1795912654041] DbContext.FETCH_NO_CACHE model=104 query=207 reqTime=1795912654041 respTime=1795912654041 duration=0ms
```

**Parameters:**
- `model`: ModelX ID
- `query`: QueryX ID
- `reqTime`: Request start epoch ms
- `respTime`: Response received epoch ms
- `duration`: Duration in milliseconds

### Cache Management

#### CACHE_UPDATE
Logged when cache is successfully updated with new table.

```
[1795912654041] DbContext.CACHE_UPDATE model=104 query=207 rev=1 reqTime=1795912654041 respTime=1795912654041 rows=0
[1795912654042] DbContext.CACHE_UPDATE model=104 query=207 rev=2 prevRev=1 reqTime=1795912654042 respTime=1795912654042 rows=0
```

**Parameters:**
- `model`: ModelX ID
- `query`: QueryX ID that populated cache
- `rev`: New revision number assigned to cache entry
- `reqTime`: Request start epoch ms
- `respTime`: Response received epoch ms
- `rows`: Number of rows in cached table
- `prevRev`: Previous revision (if cache was replaced, absent if first cache)

#### CACHE_SKIP_OLD
Logged when older request arrives after newer request already updated cache.

```
[1795912654045] DbContext.CACHE_SKIP_OLD model=104 query=207 reqTime=1795912654040 respTime=1795912654045 rev=1 cachedRev=2 reason="Older request (rev 1 < cached rev 2)"
```

**Parameters:**
- `model`: ModelX ID
- `query`: QueryX ID
- `reqTime`: Old request start epoch ms
- `respTime`: Old request response epoch ms
- `rev`: Revision of this (old) request
- `cachedRev`: Current cache revision (newer)
- `reason`: Human-readable explanation

#### CACHE_HIT
Logged when getCachedTable() finds cached table.

```
[1795912654050] DbContext.CACHE_HIT model=104 rev=2 query=207 reqTime=1795912654041 respTime=1795912654041 rows=10 reason="age=9ms"
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Cached table revision
- `query`: QueryX ID that populated cache
- `reqTime`: Original fetch request epoch ms
- `respTime`: Original fetch response epoch ms
- `rows`: Number of rows in cached table
- `reason`: Cache age in milliseconds

#### CACHE_MISS
Logged when getCachedTable() finds no cached table.

```
[1795912654050] DbContext.CACHE_MISS model=104
```

**Parameters:**
- `model`: ModelX ID with no cache

### UI Binding

#### BIND
Logged when UI instance binds to a model.

```
[1795912654041] DbContext.BIND model=104 reason="uiId="test-ui-1" totalBindings=1 hasCache=false"
[1795912654042] DbContext.BIND model=104 rev=1 reason="uiId="widget-2" totalBindings=2 hasCache=true"
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Current cache revision (if cache exists)
- `reason`: Contains:
  - `uiId`: UI instance identifier
  - `totalBindings`: Total bindings for this model after bind
  - `hasCache`: Whether cache exists for immediate delivery

#### BIND_IMMEDIATE_DELIVERY
Logged when binding delivers cached table immediately.

```
[1795912654041] DbContext.BIND_IMMEDIATE_DELIVERY model=104 rev=1 query=207 reqTime=1795912654040 respTime=1795912654040 rows=10 reason="uiId="test-ui-1" delivered cached table"
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Cache revision delivered
- `query`: QueryX that populated cache
- `reqTime`: Original fetch request epoch ms
- `respTime`: Original fetch response epoch ms
- `rows`: Number of rows delivered
- `reason`: UI instance that received delivery

#### BIND_IMMEDIATE_ERROR
Logged when immediate delivery callback throws.

```
[1795912654041] DbContext.BIND_IMMEDIATE_ERROR model=104 rev=1 reason="uiId="bad-widget" callback failed: Exception: boom"
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Cache revision
- `reason`: UI instance and error details

#### UNBIND
Logged when UI instance unbinds from model.

```
[1795912654042] DbContext.UNBIND model=104 reason="uiId="test-ui-1" existed=true remainingBindings=0"
```

**Parameters:**
- `model`: ModelX ID
- `reason`: Contains:
  - `uiId`: UI instance identifier
  - `existed`: Whether binding actually existed (false if already unbound)
  - `remainingBindings`: Bindings remaining for this model

### Notifications

#### NOTIFY_BINDINGS
Logged when cache update notifies bound UI instances.

```
[1795912654041] DbContext.NOTIFY_BINDINGS model=104 rev=1 bindings=1
[1795912654042] DbContext.NOTIFY_BINDINGS model=104 rev=2 bindings=2
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Cache revision being delivered
- `bindings`: Number of UI instances notified

#### NOTIFY_ERROR
Logged when notification callback throws.

```
[1795912654041] DbContext.NOTIFY_ERROR model=104 rev=1 reason="Binding bad-widget failed: Exception: boom"
```

**Parameters:**
- `model`: ModelX ID
- `rev`: Cache revision
- `reason`: Binding ID and error details

### Lifecycle

#### CLEAR
Logged when DbContext.clear() is called.

```
[1795912654050] DbContext.CLEAR reason="cleared cachedModels=3 totalBindings=5"
```

**Parameters:**
- `reason`: Contains:
  - `cachedModels`: Number of cached model tables cleared
  - `totalBindings`: Total UI bindings cleared

## Timestamp Fields in Cache

Each cached table stores timing information:

```dart
_CachedTable = ({
  JxTable table,
  int revision,
  Object scope,
  int fetchRequestTime,   // Epoch ms when query started
  int fetchResponseTime,  // Epoch ms when response received
  int queryId,            // QueryX ID that populated cache
});
```

## Usage Examples

### Analyzing Cache Performance

```bash
# Extract all FETCH operations with timing
grep "FETCH_COMPLETE" app.log | \
  awk '{print $5, $9}' | \
  sed 's/duration=//g' | \
  sed 's/ms//g'

# Example output:
# query=207 0
# query=208 150
# query=207 2
```

### Tracking Cache Hit Rate

```bash
# Count hits vs misses per model
grep "CACHE_HIT\|CACHE_MISS" app.log | \
  awk '{print $3, $2}' | \
  sort | uniq -c

# Example output:
#   15 model=104 DbContext.CACHE_HIT
#    3 model=104 DbContext.CACHE_MISS
#   22 model=105 DbContext.CACHE_HIT
#    1 model=105 DbContext.CACHE_MISS
```

### Monitoring UI Binding Lifecycle

```bash
# Track binding counts over time
grep "BIND\|UNBIND" app.log | \
  grep -v "IMMEDIATE\|ERROR" | \
  awk '{print $1, $3, $4}'

# Example output:
# [1795912654041] model=104 reason="uiId="ui-1"
# [1795912654042] model=104 reason="uiId="ui-2"
# [1795912654050] model=104 reason="uiId="ui-1"
```

### Finding Slow Queries

```bash
# Find queries taking > 100ms
grep "FETCH_COMPLETE" app.log | \
  awk '{for(i=1;i<=NF;i++) if($i~/duration=/) print $1,$3,$5,$i}' | \
  sed 's/duration=//g' | sed 's/ms//g' | \
  awk '$NF > 100'

# Example output:
# [1795912654041] model=104 query=208 150
# [1795912654100] model=105 query=301 250
```

### Detecting Concurrent Request Conflicts

```bash
# Find CACHE_SKIP_OLD events (older requests discarded)
grep "CACHE_SKIP_OLD" app.log

# Example output:
# [1795912654045] DbContext.CACHE_SKIP_OLD model=104 query=207 reqTime=1795912654040 respTime=1795912654045 rev=1 cachedRev=2 reason="Older request (rev 1 < cached rev 2)"
```

### Cache Freshness Analysis

```bash
# Calculate cache age when accessed
grep "CACHE_HIT" app.log | \
  awk '{for(i=1;i<=NF;i++) if($i~/reason=/) print $1,$3,$i}' | \
  sed 's/.*age=//g' | sed 's/ms.*//' | \
  awk '{print $2, $3}'

# Example output:
# model=104 9
# model=104 25
# model=105 150
```

## Integration with Monitoring Systems

### Structured Logging Parser

```dart
class DbContextLogEntry {
  final int timestamp;
  final String operation;
  final Map<String, dynamic> params;

  static DbContextLogEntry? parse(String line) {
    final match = RegExp(r'\[(\d+)\] DbContext\.(\w+)(.*)').firstMatch(line);
    if (match == null) return null;

    final timestamp = int.parse(match.group(1)!);
    final operation = match.group(2)!;
    final paramsStr = match.group(3)!;

    final params = <String, dynamic>{};
    final paramPattern = RegExp(r'(\w+)=([^\s]+)');
    for (final m in paramPattern.allMatches(paramsStr)) {
      final key = m.group(1)!;
      final value = m.group(2)!;
      params[key] = int.tryParse(value) ?? value;
    }

    return DbContextLogEntry(timestamp, operation, params);
  }
}
```

### Metrics Collection

```dart
class CacheMetrics {
  int fetchCount = 0;
  int totalDuration = 0;
  int hitCount = 0;
  int missCount = 0;
  int bindCount = 0;
  int notifyCount = 0;

  void processLog(String line) {
    final entry = DbContextLogEntry.parse(line);
    if (entry == null) return;

    switch (entry.operation) {
      case 'FETCH_COMPLETE':
        fetchCount++;
        totalDuration += entry.params['duration'] as int? ?? 0;
        break;
      case 'CACHE_HIT':
        hitCount++;
        break;
      case 'CACHE_MISS':
        missCount++;
        break;
      case 'BIND':
        bindCount++;
        break;
      case 'NOTIFY_BINDINGS':
        notifyCount += entry.params['bindings'] as int? ?? 0;
        break;
    }
  }

  double get averageFetchDuration => 
      fetchCount > 0 ? totalDuration / fetchCount : 0;
  double get cacheHitRate => 
      (hitCount + missCount) > 0 ? hitCount / (hitCount + missCount) : 0;
}
```

## Production Considerations

### Log Volume

Typical log volume per cache operation:
- 1 FETCH_START + 1 FETCH_COMPLETE + 1 CACHE_UPDATE per query execution
- 1 NOTIFY_BINDINGS per cache update (if bindings exist)
- 1 BIND per UI instance bind
- 1 UNBIND per UI instance unbind
- 1 CACHE_HIT or CACHE_MISS per getCachedTable() call

For a busy app with 100 queries/sec and 50 UI bindings:
- ~300 log lines/sec for query operations
- ~100 log lines/sec for notifications
- ~10-20 log lines/sec for bind/unbind operations
- **Total: ~400-420 log lines/second**

### Log Filtering

For production, consider filtering by operation type:

```dart
// In _logCacheOperation, add level filtering
void _logCacheOperation(
  String operation, {
  LogLevel level = LogLevel.debug,
  // ... other params
}) {
  if (!_shouldLog(level)) return;
  // ... rest of implementation
}

enum LogLevel { debug, info, warning, error }
```

Recommended production levels:
- **INFO**: CACHE_UPDATE, CLEAR
- **DEBUG**: FETCH_START, FETCH_COMPLETE, BIND, UNBIND, NOTIFY_BINDINGS
- **WARNING**: CACHE_SKIP_OLD, BIND_IMMEDIATE_ERROR, NOTIFY_ERROR
- **ERROR**: None (errors throw exceptions)

### Performance Impact

Logging overhead is minimal:
- String interpolation only when logging (not evaluated if filtered)
- No JSON serialization
- Direct print() call (buffered I/O)
- Estimated: <0.1ms per log entry

For critical paths, consider:
1. Conditional compilation (`kDebugMode` checks)
2. Log level filtering
3. Async log writing
4. Log sampling (every Nth operation)

## Troubleshooting Guide

### Problem: Cache not updating
**Check for:**
```bash
grep "CACHE_SKIP_OLD" app.log
```
Indicates concurrent requests where older one arrives after newer one.

### Problem: UI not receiving updates
**Check for:**
```bash
grep "model=104" app.log | grep "BIND\|NOTIFY"
```
Verify BIND succeeded and NOTIFY_BINDINGS shows correct binding count.

### Problem: Slow queries
**Check for:**
```bash
grep "FETCH_COMPLETE.*duration=" app.log | awk '{for(i=1;i<=NF;i++) if($i~/duration=/) print $i}' | sort -t= -k2 -n
```
Shows all durations sorted by time.

### Problem: Memory leak (bindings not cleaned up)
**Check for:**
```bash
grep "UNBIND.*remainingBindings=" app.log | tail -20
```
Verify remainingBindings decreases over time.
