import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../storage/library_backup_store.dart';

typedef LibraryRestoreFeedback = ({String message, bool error});

class LibraryBackupActions {
  const LibraryBackupActions({
    required this.store,
    required this.create,
    required this.restore,
    this.feedback,
  });

  final LibraryBackupStore store;
  final Future<File> Function() create;
  final Future<void> Function(File selection) restore;
  final LibraryRestoreFeedback? feedback;
}

final libraryBackupActionsProvider = Provider<LibraryBackupActions?>(
  (_) => null,
);
