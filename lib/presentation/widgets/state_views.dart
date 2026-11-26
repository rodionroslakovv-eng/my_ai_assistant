import 'package:flutter/material.dart';

import '../../core/failure.dart';
import '../../core/theme.dart';

/// Центрированное сообщение: иконка, заголовок, подсказка и необязательная кнопка.
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.color = AppColors.muted,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: color),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(key: Key('loadingIndicator')),
          if (label != null) ...[
            const SizedBox(height: 12),
            Text(label!, style: const TextStyle(color: AppColors.muted)),
          ],
        ],
      ),
    );
  }
}

IconData iconForFailure(FailureKind kind) => switch (kind) {
      FailureKind.offline => Icons.wifi_off_rounded,
      FailureKind.timeout => Icons.timer_off_rounded,
      FailureKind.rateLimited => Icons.speed_rounded,
      FailureKind.forbidden => Icons.lock_outline_rounded,
      FailureKind.validation => Icons.error_outline_rounded,
      _ => Icons.cloud_off_rounded,
    };

/// Полноэкранная ошибка с кнопкой «Повторить».
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.failure, this.onRetry});
  final ChatFailure failure;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return MessageView(
      icon: iconForFailure(failure.kind),
      color: AppColors.red,
      title: failure.message,
      action: onRetry == null
          ? null
          : FilledButton.icon(
              key: const Key('retryButton'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Повторить'),
            ),
    );
  }
}
