// Standalone synthetic 203 fixture using the TableX descriptor order. This is
// only a benchmark. The decoder always uses the server-supplied projection.
import 'dart:convert';
import 'dart:typed_data';

Uint8List tablex(int n) {
  const fields = [
    (1, 'i', 'ID', 3),
    (2, 'd', 'Date Last Edit', 4),
    (3, 'e', 'Last Editor', 3),
    (4, 'a', 'Active Status', 1),
    (5, 'dxi', 'Domain ID', 3),
    (6, 'n', 'Name', 10000),
    (7, 'f', 'Provenance', 3),
    (9, 'ttx', 'Table Type', 3),
    (8, 'c', 'Code', 10000),
    (10, 'px', 'Partition Interval', 3),
  ];
  final response = {
    'result': {'message': 'successfull'},
    'data': [
      [
        for (int i = 0; i < n; i++)
          {
            'a': 1,
            'c': 'order_line_$i',
            'd': 1795260577000 + i,
            'dxi': -1,
            'e': 2,
            'f': 0,
            'i': 9007199254740993 + i,
            'n': 'Order line $i',
            'px': 0,
            'ttx': 100104,
          },
      ],
    ],
    'meta': [
      [
        {'c': 'tablex', 'dt': 0, 'i': 102, 'n': 'TableX', 'p': 0, 't': 300000},
        for (final (id, code, name, dt) in fields)
          {
            'c': code,
            'dt': dt,
            'i': 200000 + id,
            'n': name,
            'p': 102,
            't': 400000,
          },
      ],
    ],
  };
  return utf8.encode('${jsonEncode(response)}\n');
}
