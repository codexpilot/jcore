import 'package:jcore/jux.dart' show RelatedSourceDef;

import 'api_models.dart';

/// The channel picker can read domains before a workspace exists.
abstract interface class IDomainSource {
  Future<List<DomainXEntry>> getDomains({bool refresh = false});
}

/// Type selectors and inspection labels only need one group at a time.
abstract interface class ITypeSource {
  Future<List<TypeXEntry>> getTypeXCatalog({
    required int group,
    bool refresh = false,
  });
}

typedef RelatedLabels = ({List<String> labels, bool mayBeTruncated});

/// Read-only lookups for a window. Record queries go through its DbContext.
abstract interface class IWorkspaceData implements IDomainSource, ITypeSource {
  Future<RelatedLabels> resolveRelatedLabels({
    required RelatedSourceDef source,
    required Map<String, dynamic> selectedRecord,
    required int channelId,
  });
}

/// Domain-scoped choices for metadata authoring controls.
abstract interface class IAuthoringLookups {
  Future<List<int>> getDataTypeIds();
  Future<List<({Object id, String name})>> getParentChoices(
    String kind, {
    Object? excludeId,
  });
}
