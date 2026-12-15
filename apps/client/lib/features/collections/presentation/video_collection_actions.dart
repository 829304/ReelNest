import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/widgets/app_feedback.dart';
import '../../sources/application/source_providers.dart';
import '../application/manual_video_collection_providers.dart';
import '../application/smart_video_collection_providers.dart';
import 'manual_video_collection_editor.dart';
import 'smart_video_collection_editor.dart';

Future<void> withCollectionFeedback(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (context.mounted && success != null) {
      showAppToast(context, success, kind: AppFeedbackKind.success);
    }
  } catch (error) {
    if (context.mounted) {
      showAppToast(
        context,
        sourceErrorMessage(error),
        kind: AppFeedbackKind.error,
      );
    }
  }
}

Future<bool> editManualCollection(
  BuildContext context,
  WidgetRef ref,
  ManualVideoCollection collection,
) async {
  final edit = await showManualVideoCollectionEditor(
    context,
    name: collection.name,
    showOnHome: collection.showOnHome,
    renaming: true,
  );
  if (edit == null || !context.mounted) return false;
  await ref
      .read(manualVideoCollectionRepositoryProvider)
      .update(collection.id, name: edit.name, showOnHome: edit.showOnHome);
  return true;
}

Future<bool> editSmartCollection(
  BuildContext context,
  WidgetRef ref,
  SmartVideoCollection collection,
) async {
  final edit = await showSmartVideoCollectionEditor(
    context,
    collection: collection,
  );
  if (edit == null || !context.mounted) return false;
  await ref
      .read(smartVideoCollectionRepositoryProvider)
      .update(
        collection.id,
        name: edit.name,
        mediaScope: edit.mediaScope,
        stateFilter: edit.stateFilter,
        recency: edit.recency,
        rules: edit.rules,
        showOnHome: edit.showOnHome,
      );
  return true;
}

Future<void> toggleManualCollectionHome(
  WidgetRef ref,
  ManualVideoCollection collection,
) async {
  await ref
      .read(manualVideoCollectionRepositoryProvider)
      .update(collection.id, showOnHome: !collection.showOnHome);
}

Future<void> toggleSmartCollectionHome(
  WidgetRef ref,
  SmartVideoCollection collection,
) async {
  await ref
      .read(smartVideoCollectionRepositoryProvider)
      .update(collection.id, showOnHome: !collection.showOnHome);
}
