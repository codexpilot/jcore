# Query response contract

Every AIX HTTP API must use this envelope for JSON responses, including successes and errors. The rule applies across AIXHub, APIHub, and other AIX services. Authentication, metadata, version, health, and administrative endpoints follow the same contract as `/api/query/{q}`.

Each operation defines its result groups and fields. QueryX uses the published result projection for that definition. This is the target for adoption as services and clients migrate.

## Response headers

| Header | Meaning |
| --- | --- |
| `X-AIX-QXI` | ID of the executed QueryX operation when supplied. |
| `X-AIX-CODEC` | Identifier of the codec actually used to encode the response. |

For a ModelX-backed result, `meta[0][0].i` gives the main ModelX ID. QueryX
identifies the operation in its route and can return that ID in `X-AIX-QXI`.

The codec must identify the grouped response representation and the actual scalar encodings. **Codec 8118** is selected for this contract, using the encoding formula from the [JX body encoding specification](query-request-and-jsonc-encoding.md):

**Codec 8118:** `encoding = J(8) × 1000 + N(1) × 100 + L(1) × 10 + D(8)`
- **J=8**: Full JSON objects with field codes as keys
- **N=1**: NUMERIC as JSON number
- **L=1**: INT64 as JSON number
- **D=8**: DateTime as epoch milliseconds (JSON integer)

This encoding applies to row data within each group of the grouped response format.
The [shared QueryX fixtures](../../contracts/queryx/README.md) exercise this
representation on both sides of the HTTP boundary.

## Response body

Every JSON response has `data`, `meta`, and `result`. For paginated responses, `pagination` is a separate, optional top-level object.

```json
{
  "data": [
    [{"n": "Ada"}],
    []
  ],
  "meta": [
    [
      {"i": 501, "c": "customer", "n": "Customer", "t": 300000, "p": 0, "dt": 0},
      {"i": 501001, "c": "n", "n": "Name", "t": 400000, "p": 501, "dt": 10000}
    ],
    [
      {"i": 501, "c": "customer", "n": "Customer", "t": 300000, "p": 0, "dt": 0},
      {"i": 501002, "c": "email", "n": "Email", "t": 400000, "p": 501, "dt": 10000}
    ]
  ],
  "result": {"message": "successfull"}
}
```

### `data`

`data` is an array of groups; each group is an array of row objects. `data[0]` is the main group. A scalar is a field in one row in one group, for example `[[{"count":27}]]`. A single row and multiple rows use the same structure. An empty main group is `[[]]`.

The operation's result definition identifies the tables and fields. Related
rows use the relationship keys returned by the operation, such as `invoice_i`
for a row related to an invoice.

A version endpoint uses the same envelope with one group and one row.

```json
{"data":[[{"version":"1.0.0"}]],"meta":[[]],"result":{"message":"successfull"}}
```

### `meta`

`meta` is an array of descriptor lists, with one list for each table in
`data`. Both outer arrays have the same length and use the operation's result
order. Each [descriptor](metadata.md) contains `i`, `c`, `n`, `t`, `p`, and
`dt`.

A ModelX-backed list starts with the ModelX descriptor followed by the
projected FieldX descriptors in column order. ModelX uses `t: ModelX.mtx`
and sets `p` and `dt` to zero. Each FieldX uses `t: FieldX.ftx`,
`p: FieldX.mxi`, and `dt: FieldX.dt`. Its `p` equals the first descriptor's
`i` in that table, and its `c` is the key in a row object. Field IDs and codes
are unique within each table. Two result tables can describe the same ModelX
with distinct field projections.

`data[tableIndex][rowIndex]` gives the row.
`meta[tableIndex]` gives the ordered descriptors in JCore's `DataModel`.
A zero-row ModelX table still carries its projection. An operation with a
result table that declares no descriptors, such as a version check, uses an
empty metadata list for that table.

### `result`

`result.message` is `successfull` on success and follows `error-<errorMessage>` on failure. These spellings reflect the agreed design. HTTP status also indicates success or failure; do not expose internal database or stack details to clients. A structured machine-readable error code and field-level error representation remain open decisions.

### `pagination`

`pagination`, when present, applies only to the main group `data[0]`. `limit` is the page limit and `offset` is the starting offset. Include `total` only when calculated and `has_more` only when known. Child groups do not carry independent pagination information under this contract.

## Empty and error results

An empty successful ModelX table carries its full projection. In the example
above, the second result table has zero rows and still describes its Email
column.

A request-wide error may have no result groups:

```json
{"data":[],"meta":[],"result":{"message":"error-Invalid filter"}}
```

## Adoption and media types

JCore decodes the nested metadata shape into one `DataModel`. AIXHub uses each
registered query projection's explicit ModelX association and the bundled
FieldX catalog to produce the descriptors for its MetaX QueryX responses.
APIHub runtime ModelX queries require an authorized dispatcher. TableX,
ColumnX, and computed projections need their own descriptor rules.

The envelope applies to HTTP responses with a JSON body, including JSON failures from download endpoints. SQL and binary downloads retain their media types. HTTP responses whose semantics omit the body have no JSON envelope.
