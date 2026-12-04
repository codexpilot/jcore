# QueryX response contract

This document records the agreed target response composition for QueryX. It is a design contract, not a claim that the current AIXHub, APIHub, or JCore implementation already emits or decodes this shape. The QueryX-to-ModelX mapping, codec identifier and codec details remain to be defined before implementation.

## Response headers

| Header | Meaning |
| --- | --- |
| `X-AIX-MXI` | ID of the main ModelX represented by the response. |
| `X-AIX-CODEC` | Identifier of the codec actually used to encode the response. |

The main ModelX ID belongs in the response header, not the body. The route already identifies the QueryX operation; an existing `X-AIX-QXI` response header may also identify it. Do not infer a ModelX ID from the current `X-AIX-OBJ`: the current object ID is not established as a ModelX ID. Define an explicit QueryX-to-main-ModelX mapping and its behavior when missing or ambiguous.

The codec must identify the grouped response representation and the actual scalar encodings. A codec identifier, including `8008`, has not been selected for this contract. The earlier [JX body encoding draft](query-request-and-jsonc-encoding.md) describes a different flat response and its identifiers must not be assumed to identify this grouped body.

## Response body

A JSON response has `data`, `meta`, and `result`. A paginated response can also have a top-level `pagination` object.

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

The published QueryX projection identifies the groups and their fields. For example, `invoice_i` above expresses the relationship through a data field; a `parent` field is not required merely because groups are related. The representation of relationships that cannot be expressed through returned fields remains open.

### `meta`

`meta` is a single-level array containing one object for each data group. `meta[0]` describes `data[0]`, `meta[1]` describes `data[1]`, and so on. Thus `data` and `meta` have the same number of groups. The contents of each metadata object remain to be defined; empty objects are placeholders. Operation outcome and pagination belong in their separate top-level tags.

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

## Implementation boundaries

The active AIXHub grouped QueryX response uses a different shape, including a top-level `parents` array. Its current grouped handler does not negotiate a codec. Introduce the new contract with explicit versioning and migrate producers, decoders, documentation and consumers together. Do not label current output with a codec whose definition it does not satisfy. SQL or binary downloads and HTTP responses without a body are outside this JSON body contract.
