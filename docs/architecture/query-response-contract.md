# Query response contract

Every AIX HTTP API must use this envelope for JSON responses, including successes and errors. The rule applies across AIXHub, APIHub, and other AIX services. Authentication, metadata, version, health, and administrative endpoints follow the same contract as `/api/query/{q}`.

Each operation defines its result groups and fields. QueryX uses the published result projection for that definition. This is the target for adoption as services and clients migrate.

## Response headers

| Header | Meaning |
| --- | --- |
| `X-AIX-MXI` | ID of the main ModelX declared for the response, when the operation has one. |
| `X-AIX-CODEC` | Identifier of the codec actually used to encode the response. |

Send the main ModelX ID only in the header. Endpoints with no declared main ModelX omit `X-AIX-MXI`. For QueryX, the route identifies the operation and the existing `X-AIX-QXI` response header may also identify it. The QueryX-to-main-ModelX mapping and handling of missing or ambiguous query mappings remain open. AIXHub's current `X-AIX-OBJ` carries a schema object ID.

The codec must identify the grouped response representation and the actual scalar encodings. **Codec 8118** is selected for this contract, using the encoding formula from the [JX body encoding specification](query-request-and-jsonc-encoding.md):

**Codec 8118:** `encoding = J(8) × 1000 + N(1) × 100 + L(1) × 10 + D(8)`
- **J=8**: Full JSON objects with field codes as keys
- **N=1**: NUMERIC as JSON number
- **L=1**: INT64 as JSON number
- **D=8**: DateTime as epoch milliseconds (JSON integer)

This encoding applies to row data within each group of the grouped response format.

## Response body

Every JSON response has `data`, `meta`, and `result`. For paginated responses, `pagination` is a separate, optional top-level object.

```json
{
  "data": [
    [
      {"i": "1001", "n": "Invoice A"},
      {"i": "1002", "n": "Invoice B"}
    ],
    [
      {"i": "501", "invoice_i": "1001", "n": "Item A"},
      {"i": "502", "invoice_i": "1002", "n": "Item B"}
    ]
  ],
  "meta": [
    {},
    {}
  ],
  "result": {
    "message": "successfull"
  },
  "pagination": {
    "limit": 2,
    "offset": 0,
    "total": 120,
    "has_more": true
  }
}
```

### `data`

`data` is an array of groups; each group is an array of row objects. `data[0]` is the main group. A scalar is a field in one row in one group, for example `[[{"count":27}]]`. A single row and multiple rows use the same structure. An empty main group is `[[]]`.

The operation's result definition identifies the groups and fields. For example, `invoice_i` above expresses the relationship through a data field. The representation of relationships that cannot be expressed through returned fields remains open.

A version endpoint uses the same envelope with one group and one row.

```json
{"data":[[{"version":"1.0.0"}]],"meta":[{}],"result":{"message":"successfull"}}
```

### `meta`

`meta` is a single-level array containing one object for each data group. `meta[0]` describes `data[0]`, `meta[1]` describes `data[1]`, and so on. Thus `data` and `meta` have the same number of groups. The contents of each metadata object remain to be defined; empty objects are placeholders. JCore validates the response metadata and decodes the result into one `DataModel` containing all tables in query order. Its `data[tableIndex][rowIndex]` gives the decoded row. It uses the registered field schema for each table. The top-level `parents` field is not part of this response contract. Operation outcome and pagination belong in their separate top-level tags.

### `result`

`result.message` is `successfull` on success and follows `error-<errorMessage>` on failure. These spellings reflect the agreed design. HTTP status also indicates success or failure; do not expose internal database or stack details to clients. A structured machine-readable error code and field-level error representation remain open decisions.

### `pagination`

`pagination`, when present, applies only to the main group `data[0]`. `limit` is the page limit and `offset` is the starting offset. Include `total` only when calculated and `has_more` only when known. Child groups do not carry independent pagination information under this contract.

## Empty and error results

An empty successful main group still has its matching metadata object:

```json
{"data":[[]],"meta":[{}],"result":{"message":"successfull"}}
```

A request-wide error may have no result groups:

```json
{"data":[],"meta":[],"result":{"message":"error-Invalid filter"}}
```

## Adoption and media types

AIXHub QueryX serves the `data`, `meta`, and `result` envelope. Some other routes still need to adopt it. Migrate producers, decoders, and consumers together with explicit versioning.

The envelope applies to HTTP responses with a JSON body, including JSON failures from download endpoints. SQL and binary downloads retain their media types. HTTP responses whose semantics omit the body have no JSON envelope.
