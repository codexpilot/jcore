import 'package:jcore/data.dart';
import 'package:test/test.dart';

void main() {
  group('RecordX basic operations', () {
    test('creates editable record with model ID and record ID', () {
      final record = RecordX(modelId: 500, recordId: 1, schemaVersion: 1);

      expect(record.modelId, equals(500));
      expect(record.recordId, equals(1));
      expect(record.schemaVersion, equals(1));
      expect(record.isDirty, isFalse);
    });

    test('tracks field edits', () {
      final record = RecordX(modelId: 500, recordId: 1, schemaVersion: 1);

      record.setField('customer_name', 'New Customer');

      expect(record.isDirty, isTrue);
      expect(record.getField('customer_name'), equals('New Customer'));
    });

    test('exports to JSON with edited fields only', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 5,
        recordVersion: 9,
      );

      record.setField('customer_name', 'New Customer');
      record.setField('total_amount', '5000.00');

      final json = record.toJson();

      expect(json['i'], equals(1));
      expect(json['v'], equals(9));
      expect(json['customer_name'], equals('New Customer'));
      expect(json['total_amount'], equals('5000.00'));
      expect(json.containsKey('invoice_number'), isFalse);
    });

    test('reset clears all edits', () {
      final record = RecordX(modelId: 500, recordId: 1, schemaVersion: 1);

      record.setField('customer_name', 'New Customer');
      expect(record.isDirty, isTrue);

      record.reset();

      expect(record.isDirty, isFalse);
      expect(record.toJson(), {'i': 1});
    });

    test('uses wire codes for edits and preserves explicit nulls', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedRow: const {'notes': 'Stored value'},
      );

      expect(record.getField('notes'), 'Stored value');
      expect(record.toJson(), {'i': 1});

      record.setField('notes', null);
      expect(record.getField('notes'), isNull);
      expect(record.toJson(), {'i': 1, 'notes': null});
    });

    test('protects record ID, version, and section removal keys', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        recordVersion: 3,
        cachedRow: const {'v': 3},
      );

      for (final key in ['i', 'v', '_removed_items']) {
        expect(() => record.setField(key, 0), throwsArgumentError);
      }
      for (final key in ['i', 'v', '_removed_items']) {
        expect(() => record.setSectionRows(key, []), throwsArgumentError);
        expect(() => record.addSectionRow(key, {}), throwsArgumentError);
        expect(() => record.removeSectionRow(key, 0), throwsArgumentError);
      }
      expect(record.isDirty, isFalse);
      expect(record.toJson(), {'i': 1, 'v': 3});
    });
  });

  group('RecordX section operations', () {
    test('tracks section row edits', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedSections: _cachedSections,
        sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
      );

      // Update a line item
      record.setSectionRow('invoiceDetails', 0, {
        'line_id': 1,
        'product_name': 'Updated Widget',
        'quantity': 20,
        'unit_price': '80.00',
        'line_total': '1600.00',
      });

      expect(record.isDirty, isTrue);

      final details = record.getSectionRows('invoiceDetails');
      expect(details[0]['product_name'], equals('Updated Widget'));
      expect(details[0]['quantity'], equals(20));
    });

    test('adds new section row', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedSections: _cachedSections,
        sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
      );

      // Add a new line item
      record.addSectionRow('invoiceDetails', {
        'line_id': 3,
        'product_name': 'New Product',
        'quantity': 7,
        'unit_price': '50.00',
        'line_total': '350.00',
      });

      final details = record.getSectionRows('invoiceDetails');
      expect(details.length, equals(3));
      expect(details[2]['product_name'], equals('New Product'));
    });

    test('removes section row', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedSections: _cachedSections,
        sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
      );

      // Remove second line item
      record.removeSectionRow('invoiceDetails', 1);

      final details = record.getSectionRows('invoiceDetails');
      expect(details.length, equals(1));
      expect(details[0]['product_name'], equals('Widget Pro'));

      // Verify removed IDs tracked in toJson
      final json = record.toJson();
      expect(json['_removed_invoiceDetails'], equals([2]));
    });

    test('remove first row then edit remaining row targets correct row', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedSections: _cachedSections,
        sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
      );

      // Remove first detail (line_id: 1, was at index 0)
      record.removeSectionRow('invoiceDetails', 0);

      // Edit what's now at index 0 (originally line_id: 2, was at index 1)
      record.setSectionRow('invoiceDetails', 0, {
        'line_id': 2,
        'product_name': 'Edited Gadget',
        'quantity': 10,
        'unit_price': '200.00',
        'line_total': '2000.00',
      });

      final json = record.toJson();

      // Should have one row: the edited line_id 2
      expect(json['invoiceDetails'].length, equals(1));
      expect(json['invoiceDetails'][0]['line_id'], equals(2));
      expect(
        json['invoiceDetails'][0]['product_name'],
        equals('Edited Gadget'),
      );
      expect(json['invoiceDetails'][0]['quantity'], equals(10));

      // Should explicitly track removed ID
      expect(json['_removed_invoiceDetails'], equals([1]));
    });

    test('replaces entire section', () {
      final record = RecordX(
        modelId: 500,
        recordId: 1,
        schemaVersion: 1,
        cachedSections: _cachedSections,
        sectionIdentityCodes: const {'invoiceDetails': 'line_id'},
      );

      // Replace all line items
      record.setSectionRows('invoiceDetails', [
        {
          'line_id': 10,
          'product_name': 'Replacement Item',
          'quantity': 1,
          'unit_price': '1000.00',
          'line_total': '1000.00',
        },
      ]);

      final details = record.getSectionRows('invoiceDetails');
      expect(details.length, equals(1));
      expect(details[0]['product_name'], equals('Replacement Item'));
    });

    test('edits and removes unsaved rows without sending removal IDs', () {
      final record = RecordX(modelId: 500, schemaVersion: 1);

      record.addSectionRow('items', {'name': 'Missing ID'});
      record.addSectionRow('items', {'i': 0, 'name': 'First'});
      record.addSectionRow('items', {'i': 0, 'name': 'Second'});
      record.addSectionRow('items', {'id': 42, 'name': 'Proposed ID'});
      record.setSectionRow('items', 0, {'name': 'Updated missing ID'});
      record.setSectionRow('items', 2, {'name': 'Updated second'});

      expect(record.getSectionRows('items'), [
        {'name': 'Updated missing ID'},
        {'i': 0, 'name': 'First'},
        {'i': 0, 'name': 'Updated second'},
        {'id': 42, 'name': 'Proposed ID'},
      ]);

      record.removeSectionRow('items', 0);
      record.removeSectionRow('items', 0);
      record.removeSectionRowById('items', 42);
      expect(record.toJson(), {
        'i': 0,
        'items': [
          {'i': 0, 'name': 'Updated second'},
        ],
      });
    });

    test('uses declared section ID codes for updates and removals', () {
      final record = RecordX(
        modelId: 500,
        schemaVersion: 1,
        sectionIdentityCodes: {'items': 'item_key'},
      );
      record.setSectionRows('items', [
        {'item_key': '9007199254740993', 'i': 7, 'name': 'First'},
        {
          'item_key': 'c9ccfd13-1a26-48f9-8c63-fd62a89dc44a',
          'i': 7,
          'name': 'Second',
        },
      ]);

      record.setSectionRowById('items', '9007199254740993', {
        'name': 'Updated',
      });
      record.removeSectionRowById(
        'items',
        'c9ccfd13-1a26-48f9-8c63-fd62a89dc44a',
      );

      expect(record.toJson(), {
        'i': 0,
        'items': [
          {'item_key': '9007199254740993', 'name': 'Updated'},
        ],
        '_removed_items': ['c9ccfd13-1a26-48f9-8c63-fd62a89dc44a'],
      });
    });
  });
}

const _cachedSections = {
  'invoiceDetails': [
    {'line_id': 1, 'product_name': 'Widget Pro'},
    {'line_id': 2, 'product_name': 'Gadget Deluxe'},
  ],
};
