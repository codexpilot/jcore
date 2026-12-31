part of 'panel_workspace.dart';

/// Only navigation intents are addressable. Commands and live state are never
/// deserialized from a route.
enum RouteIntent { collection, inspect, edit, related, rules, child, compare }

enum RouteIdType {
  integer,
  bigint,
  uuid;

  static final _decimal = RegExp(r'^[1-9][0-9]{0,18}$');
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final _maxBigint = BigInt.parse('9223372036854775807');

  Object? parse(String value) {
    if (this == uuid) return _uuid.hasMatch(value) ? value.toLowerCase() : null;
    if (!_decimal.hasMatch(value)) return null;
    final id = BigInt.parse(value);
    if (this == integer) {
      return id <= BigInt.from(2147483647) ? id.toInt() : null;
    }
    return id <= _maxBigint ? id : null;
  }
}

final class RouteX {
  RouteX._(
    this.code,
    this.destination,
    this.intent,
    this.childDestination,
    this._segments,
    this.parameters,
  );
  final String code, destination;
  final String? childDestination;
  final RouteIntent intent;
  final List<String> _segments;
  final Map<String, RouteIdType> parameters;

  static final _code = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$');
  static final _literal = RegExp(r'^[a-z][a-z0-9_-]*$');

  factory RouteX._read(_Node node) {
    node.only({
      'c',
      'destination',
      'intent',
      'path',
      'parameters',
      'childDestination',
    });
    final code = node.text('c');
    if (!_code.hasMatch(code)) node.fail('c', 'invalid route name');
    final intent = RouteIntent.values.byName(
      node.oneOf('intent', RouteIntent.values.map((e) => e.name)),
    );
    final nested = intent == RouteIntent.child;
    if (!nested && node.has('childDestination')) {
      node.fail('childDestination', 'unexpected destination');
    }
    final names = [
      if (intent != RouteIntent.collection) 'id',
      if (nested) 'child',
      if (intent == RouteIntent.compare) 'other',
    ];
    final args = node.child('parameters')..only(names, exact: true);
    final types = {
      for (final key in names)
        key: RouteIdType.values.byName(
          args.oneOf(key, RouteIdType.values.map((e) => e.name)),
        ),
    };
    final path = node.text('path');
    final parts = path.split('/').skip(1).toList();
    if (!path.startsWith('/') ||
        parts.isEmpty ||
        !_literal.hasMatch(parts.first)) {
      node.fail('path', 'expected a Workspace path');
    }
    final remaining = names.toSet();
    for (final part in parts) {
      if (_literal.hasMatch(part)) continue;
      if (!part.startsWith('{') ||
          !part.endsWith('}') ||
          !remaining.remove(part.substring(1, part.length - 1))) {
        node.fail('path', 'invalid or duplicate parameter');
      }
    }
    if (remaining.isNotEmpty) node.fail('path', 'missing parameter');
    final maxLength = parts.fold<int>(0, (size, part) {
      if (!part.startsWith('{')) return size + 1 + part.length;
      final type = types[part.substring(1, part.length - 1)];
      return size +
          1 +
          switch (type!) {
            RouteIdType.integer => 10,
            RouteIdType.bigint => 19,
            RouteIdType.uuid => 36,
          };
    });
    if (maxLength > 2048) node.fail('path', 'route too long');
    return RouteX._(
      code,
      node.text('destination'),
      intent,
      nested ? node.text('childDestination') : null,
      List.unmodifiable(parts),
      Map.unmodifiable(types),
    );
  }

  String? _parameter(String part) =>
      part.startsWith('{') ? part.substring(1, part.length - 1) : null;

  bool _overlaps(RouteX other) {
    if (_segments.length != other._segments.length) return false;
    for (final (i, left) in _segments.indexed) {
      final right = other._segments[i];
      final a = parameters[_parameter(left)],
          b = other.parameters[_parameter(right)];
      final overlap = switch ((a, b)) {
        (null, null) => left == right,
        (null, final type?) => type.parse(left) != null,
        (final type?, null) => type.parse(right) != null,
        (final first?, final second?) =>
          (first == RouteIdType.uuid) == (second == RouteIdType.uuid),
      };
      if (!overlap) return false;
    }
    return true;
  }

  String path(Map<String, Object> arguments) {
    if (arguments.length != parameters.length) {
      throw ArgumentError('Wrong route arguments for $code');
    }
    final parts = <String>[];
    for (final part in _segments) {
      final key = _parameter(part);
      if (key == null) {
        parts.add(part);
        continue;
      }
      final value = arguments[key];
      final type = parameters[key]!;
      final parsed = type.parse('$value');
      if (parsed == null ||
          (type == RouteIdType.uuid
              ? value is! String
              : value is! int && value is! BigInt)) {
        throw ArgumentError('Invalid $key for $code');
      }
      parts.add('$parsed');
    }
    return '/${parts.join('/')}';
  }

  RouteMatch? _match(List<String> parts) {
    if (parts.length != _segments.length) return null;
    final values = <String, Object>{};
    for (final (i, part) in _segments.indexed) {
      final key = _parameter(part);
      if (key == null) {
        if (part != parts[i]) return null;
      } else {
        final id = parameters[key]!.parse(parts[i]);
        if (id == null) return null;
        values[key] = id;
      }
    }
    return (route: this, arguments: Map.unmodifiable(values));
  }
}

typedef RouteMatch = ({RouteX route, Map<String, Object> arguments});

/// Matches only declared, Workspace-relative paths. Origin and domain selection
/// belong to the application, outside this catalog.
final class RouteXCatalog {
  RouteXCatalog._(this.routes);
  final Map<String, RouteX> routes;

  factory RouteXCatalog.fromJson(List<dynamic> routes) {
    final entries = _Node({
      'routes': routes,
    }, 'workspace').index('routes', RouteX._read, id: 'c', allowEmpty: true);
    final seen = <RouteX>[];
    for (final route in entries.values) {
      for (final other in seen) {
        if (route._overlaps(other) ||
            (route.destination == other.destination &&
                route.intent == other.intent)) {
          throw FormatException(
            'Ambiguous routes ${route.code} and ${other.code}',
          );
        }
      }
      seen.add(route);
    }
    return RouteXCatalog._(entries);
  }

  RouteMatch? match(String path) {
    if (!path.startsWith('/') || path.length > 2048) return null;
    final segments = path.substring(1).split('/');
    for (final route in routes.values) {
      final result = route._match(segments);
      if (result != null) return result;
    }
    return null;
  }

  RouteX? find(String destination, RouteIntent intent) => routes.values
      .where((r) => r.destination == destination && r.intent == intent)
      .singleOrNull;

  /// Check authored routes against the same resolved targets, relationships
  /// and ID projections as a complete workspace load. Never changes a visit.
  void validateFor(
    PanelWorkspace document,
    Map<String, PanelModelContract> models,
  ) {
    final targets = {
      for (final d in document.workspace.destinations)
        d.id: document.surfaces[d.viewKey]!,
    };
    for (final route in routes.values) {
      Never fail(String reason) =>
          throw FormatException('workspace.routes.${route.code}: $reason');
      final surface = targets[route.destination] ?? fail('unknown destination');
      String model(PanelSurface s, String key) {
        final p = s.placements[key] ?? fail('missing $key placement');
        return p.content.definition.dataSchemaRef;
      }

      void checkType(String name, String code) {
        final expected = switch (models[code]?.fields['i']?.dt) {
          2 => RouteIdType.integer,
          3 => RouteIdType.bigint,
          6 => RouteIdType.uuid,
          _ => fail('unsupported ID type'),
        };
        if (route.parameters[name] != expected) {
          fail('incorrect type for $name');
        }
      }

      void requirePush(PanelSurface s, String source, String event, String to) {
        if (s.transitions[(source, event)]?.push != to) {
          fail('missing transition from $source to $to');
        }
      }

      final parent = model(surface, 'collection');
      if (route.intent == RouteIntent.collection) continue;
      checkType('id', parent);
      requirePush(surface, 'collection', 'select', 'inspection');
      if (model(surface, 'inspection') != parent) {
        fail('incompatible Inspection');
      }
      if (route.intent == RouteIntent.compare) {
        checkType('other', parent);
        if (!surface.userLayouts.contains('L4A') ||
            surface.placements['related']?.relationship?.parent != parent) {
          fail('comparison requires L4A and related records');
        }
      }
      if (route.intent == RouteIntent.edit) {
        if (model(surface, 'form') != parent) fail('incompatible Form');
        requirePush(surface, 'inspection', 'edit', 'form');
      }
      if (route.intent == RouteIntent.rules) {
        model(surface, 'mapx');
        requirePush(surface, 'inspection', 'open_rules', 'mapx');
      }
      if (route.intent == RouteIntent.related ||
          route.intent == RouteIntent.child) {
        requirePush(surface, 'inspection', 'open_related', 'related');
        final relationship = surface.placements['related']?.relationship;
        if (relationship == null || relationship.parent != parent) {
          fail('invalid relationship');
        }
        if (route.intent == RouteIntent.child) {
          final child =
              targets[route.childDestination] ??
              fail('unknown child destination');
          if (relationship.field == null ||
              relationship.target != model(child, 'collection') ||
              relationship.target != model(child, 'inspection')) {
            fail('wrong child relationship');
          }
          requirePush(child, 'collection', 'select', 'inspection');
          checkType('child', relationship.target);
        }
      }
    }
  }
}
