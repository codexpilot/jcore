// Only JCore imports these implementations. Web builds never import dart:ffi.
export 'portable.dart' if (dart.library.ffi) 'native.dart';
