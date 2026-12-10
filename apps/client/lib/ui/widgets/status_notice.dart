import 'package:flutter/material.dart';

import 'app_feedback.dart';

class StatusNotice extends StatelessWidget {
  const StatusNotice({
    required this.message,
    this.onRetry,
    this.actionLabel = '重试',
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final String actionLabel;

  @override
  Widget build(BuildContext context) => AppInlineNotice(
    message: message,
    kind: AppFeedbackKind.error,
    actionLabel: onRetry == null ? null : actionLabel,
    onAction: onRetry,
  );
}
