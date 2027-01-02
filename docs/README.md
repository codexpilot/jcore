# JCore documentation

## Current documentation

- [Discussions and decisions](discussions.md)
- [Architecture and repository layout](architecture/README.md)
- [Query response contract](architecture/query-response-contract.md) for all AIX JSON endpoints
- [Dart package API and usage](dart/README.md)
- [JNF encoding specification](dart/JNF_ENCODING_SPEC.md)
- [Integration guide](INTEGRATION.md)

## Data module migration

The Dart data module is exported from `package:jcore/data.dart`.
The implementation lives in `dart/lib/src/data/`.
`package:jcore/jdata.dart` remains a deprecated compatibility re-export.

## Historical notes

The current repository overview and release history are [at the root](../README.md).
