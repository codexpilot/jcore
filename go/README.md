# JCore Go

The Go implementation provides two packages:

## Packages

### `metax` - AIX Metadata Schema Models

The 10 canonical AIX MetaX types:
- DomainX, TypeG, TypeX (domain and type catalog)
- TableX, ColumnX (physical schema)
- ModelX, FieldX (logical schema)
- QueryX, ParamX, SqlX (query operations)

```go
import "github.com/codexpilot/jcore/go/metax"

// Use schema models
model := &metax.ModelX{ID: 1, C: "CUST"}
```

### `data` - Data Operations Layer

Data operations, type registry, and database context:
- DbContext with model/schema registries
- DataType registry (integer-based type catalog)
- Meta structures (simplified metadata for query results)

```go
import "github.com/codexpilot/jcore/go/data"
import "github.com/codexpilot/jcore/go/metax"

// Create context and register models
ctx := data.NewDBContext()
ctx.Models.Add(&metax.ModelX{ID: 1, C: "CUST"})
```

## Testing

Run from the go directory:

```bash
cd /Users/Shared/dev/git/jcore/go
go test ./...
```
