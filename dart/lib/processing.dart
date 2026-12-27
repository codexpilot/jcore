/// JSON operations using the host application's JCore processing policy.
library;

import 'src/processing/backend.dart' as engine;

/// Decode ordinary JSON from a string or UTF-8 bytes.
dynamic decodeJson(Object document) => engine.decodeJson(document);

/// Encode a document with exact BigInt and Numeric values.
String encodeJson(Object? value) => engine.encode(value);
