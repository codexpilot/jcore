import 'package:jcore/jcore.dart';
import 'package:test/test.dart';

const _model = ModelX(
  i: 104,
  d: 0,
  e: 0,
  a: 1,
  dxi: 0,
  n: 'ModelX',
  f: 0,
  ps: [101],
  c: 'modelx',
  mtx: 370000,
);

const _field = FieldX(
  i: 400006,
  d: 0,
  e: 0,
  a: 1,
  dxi: 0,
  n: 'Enabled',
  f: 0,
  mxi: 104,
  ctx: 1,
  dt: 0,
  c: 'enabled',
  ftx: 400002,
  fp: 400005,
);

void main() {
  group('Metadata', () {
    test('projects a ModelX with zero parent and value type', () {
      final metadata = Metadata.fromModelX(_model);

      expect(metadata.i, _model.i);
      expect(metadata.c, _model.c);
      expect(metadata.n, _model.n);
      expect(metadata.t, _model.mtx);
      expect(metadata.p, 0);
      expect(metadata.dt, 0);
    });

    test('projects FieldX ownership and preserves a Boolean data type', () {
      final metadata = Metadata.fromFieldX(_field);

      expect(metadata.i, _field.i);
      expect(metadata.c, _field.c);
      expect(metadata.n, _field.n);
      expect(metadata.t, _field.ftx);
      expect(metadata.p, _model.i);
      expect(metadata.dt, 0);
    });

    test('defaults ModelX dt to zero across its TypeX range', () {
      for (final t in [300000, 399999]) {
        final metadata = Metadata(i: 1, c: 'm', n: 'Model', t: t, p: 0);
        expect(metadata.dt, 0);
      }
    });

    test('rejects nonzero parent or value type for ModelX', () {
      expect(
        () => Metadata(i: 1, c: 'm', n: 'Model', t: 300000, p: 104),
        throwsArgumentError,
      );
      expect(
        () => Metadata(i: 1, c: 'm', n: 'Model', t: 399999, p: 0, dt: 3),
        throwsArgumentError,
      );
    });

    test('requires an owning ModelX ID across the FieldX range', () {
      for (final t in [400000, 499999]) {
        expect(
          () => Metadata(i: 2, c: 'f', n: 'Field', t: t, p: 0),
          throwsArgumentError,
        );
      }
    });

    test('checks the source TypeX groups before projecting', () {
      final model = ModelX.fromJson({..._model.toJson(), 'mtx': 200000});
      final field = FieldX.fromJson({..._field.toJson(), 'ftx': 399999});

      expect(() => Metadata.fromModelX(model), throwsArgumentError);
      expect(() => Metadata.fromFieldX(field), throwsArgumentError);
    });
  });
}
