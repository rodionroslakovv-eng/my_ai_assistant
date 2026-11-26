import 'package:flutter/material.dart';

import '../../core/failure.dart';
import '../../core/theme.dart';
import 'state_views.dart';

/// Баннер над полем ввода: текст ошибки + «Повторить» / «Закрыть».
/// Для offline и timeout текст и иконка свои (Offline / Timeout из задания).
class FailureBanner extends StatelessWidget {
  const FailureBanner({
    super.key,
    required this.failure,
    required this.onRetry,
    required this.onDismiss,
  });

  final ChatFailure failure;
  final VoidCallback? onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('failureBanner_${failure.kind.name}'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      color: const Color(0xFF3A1417),
      child: Row(
        children: [
          Icon(iconForFailure(failure.kind), color: AppColors.red, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(failure.message, style: const TextStyle(fontSize: 13.5))),
          if (onRetry != null)
            TextButton(
              key: const Key('retryButton'),
              onPressed: onRetry,
              child: const Text('Повторить'),
            ),
          IconButton(
            key: const Key('dismissFailure'),
            tooltip: 'Закрыть',
            onPressed: onDismiss,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}
