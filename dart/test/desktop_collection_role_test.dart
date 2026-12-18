import 'package:jcore/jux.dart';
import 'package:test/test.dart';

void main() {
  test('desktop Collection role defaults to minor and supports major', () {
    expect(DesktopPanels.fromJson({}, 'surface').collectionRole, 'minor');
    expect(
      DesktopPanels.fromJson({
        'collectionRole': 'major',
      }, 'surface').collectionRole,
      'major',
    );
    expect(
      () => DesktopPanels.fromJson({'collectionRole': 'other'}, 'surface'),
      throwsFormatException,
    );
  });

  test('related slots require valid query and model IDs', () {
    final layout = DesktopPanels.fromJson({
      'right': 'related',
      'relatedQueryId': 217,
      'relatedModelId': 105,
      'relatedTableQueryId': 203,
    }, 'surface');
    expect(layout.relatedQueryId, 217);
    expect(layout.relatedModelId, 105);
    expect(layout.relatedTableQueryId, 203);
    expect(
      () => DesktopPanels.fromJson({
        'right': 'related',
        'relatedQueryId': 217,
      }, 'surface'),
      throwsFormatException,
    );
    expect(
      () => DesktopPanels.fromJson({'relatedTableQueryId': 203}, 'surface'),
      throwsFormatException,
    );
  });

  test('MapX Related requires both the MapX model and Query 215 binding', () {
    final layout = DesktopPanels.fromJson({
      'right': 'related',
      'relatedMapModelId': 111,
      'relatedMapQueryId': 215,
      'relatedMapOwnerKind': 'table',
    }, 'surface');
    expect(layout.relatedMapModelId, 111);
    expect(layout.relatedMapQueryId, 215);
    expect(layout.relatedMapOwnerKind, 'table');
    expect(
      () => DesktopPanels.fromJson({
        'right': 'related',
        'relatedMapModelId': 111,
      }, 'surface'),
      throwsFormatException,
    );
    expect(
      () => DesktopPanels.fromJson({
        'right': 'related',
        'relatedMapQueryId': 215,
      }, 'surface'),
      throwsFormatException,
    );
  });
}
