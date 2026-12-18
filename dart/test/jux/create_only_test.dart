import 'package:jcore/jux.dart';
import 'package:jcore/metax.dart' show FieldRules;
import 'package:test/test.dart';

void main() {
  test('create-only bindings lock on submit and stay locked after insert', () {
    final field = FieldBinding.fromJson({
      'key': 'owner',
      'label': 'Owner',
      'control': 'parent_model',
      'createOnly': true,
    }, 'form');
    for (final id in [null, 0, BigInt.zero]) {
      expect(field.canEdit(recordId: id), isTrue);
      expect(field.canEdit(recordId: id, saving: true), isFalse);
    }
    for (final id in [1, BigInt.parse('9007199254740993')]) {
      expect(field.canEdit(recordId: id), isFalse);
    }
  });

  test('sparse edits exclude owners and preserve independent associations', () {
    for (final (model, key) in [('fieldx', 'mxi'), ('columnx', 'txi')]) {
      expect(FieldRules.buildSparsePayload(modelCode: model, draft: {key: 5}), {
        key: 5,
      });
      expect(
        FieldRules.buildSparsePayload(
          modelCode: model,
          original: {'i': 1, key: 5},
          draft: {'i': 1, key: 6, 'n': 'Edited'},
        ),
        {'i': 1, 'n': 'Edited'},
      );
    }
    for (final (model, key) in [
      ('modelx', 'ps'),
      ('queryx', 'model_id'),
      ('queryx', 'table_id'),
    ]) {
      expect(
        FieldRules.shouldSendField(key, modelCode: model, isUpdate: true),
        isTrue,
      );
    }
  });
}
