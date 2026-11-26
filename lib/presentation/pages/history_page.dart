import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/di.dart';
import '../../core/theme.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';
import '../cubit/history_cubit.dart';
import '../widgets/state_views.dart';
import 'admin_page.dart';

/// Результат выбора на экране истории: `null` в [conversationId] = новый чат.
class HistoryResult {
  const HistoryResult(this.conversationId);
  final String? conversationId;
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({
    super.key,
    required this.currentConversationId,
    this.onDeleted,
  });

  final String currentConversationId;
  final void Function(String id)? onDeleted;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => HistoryCubit(getIt<ChatRepository>())..load(),
      child: _HistoryView(currentId: currentConversationId, onDeleted: onDeleted),
    );
  }
}

class _HistoryView extends StatelessWidget {
  const _HistoryView({required this.currentId, this.onDeleted});
  final String currentId;
  final void Function(String id)? onDeleted;

  static final _fmt = DateFormat('dd.MM.yyyy HH:mm');

  Future<bool> _confirm(BuildContext context, ConversationSummary c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить диалог?'),
        content: Text('«${c.title}» будет удалён без возможности восстановления.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            key: const Key('confirmDelete'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _delete(BuildContext context, ConversationSummary c) async {
    if (!await _confirm(context, c) || !context.mounted) return;
    final failure = await context.read<HistoryCubit>().delete(c.id);
    if (!context.mounted) return;
    if (failure != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failure.message)));
    } else {
      onDeleted?.call(c.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('История чатов'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (_) => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AdminPage()),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'admin', child: Text('Панель администратора')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('newChatFab'),
        backgroundColor: AppColors.blueDark,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.pop(context, const HistoryResult(null)),
        icon: const Icon(Icons.add),
        label: const Text('Новый чат'),
      ),
      body: BlocBuilder<HistoryCubit, HistoryState>(
        builder: (context, state) {
          switch (state.status) {
            case HistoryStatus.loading:
              return const LoadingView();
            case HistoryStatus.error:
              return ErrorView(failure: state.failure!, onRetry: context.read<HistoryCubit>().load);
            case HistoryStatus.empty:
              return const MessageView(
                key: Key('emptyHistory'),
                icon: Icons.forum_outlined,
                title: 'Диалогов пока нет',
                subtitle: 'Создайте новый чат, и он появится здесь',
              );
            case HistoryStatus.loaded:
              return RefreshIndicator(
                onRefresh: context.read<HistoryCubit>().load,
                child: ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: state.items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final c = state.items[i];
                    final role = roleById(c.role);
                    return ListTile(
                      key: Key('conversation_${c.id}'),
                      selected: c.id == currentId,
                      leading: CircleAvatar(
                        backgroundColor: AppColors.panel,
                        child: Text(role.icon),
                      ),
                      title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${_fmt.format(c.createdAt)} · ${role.title}',
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                      trailing: IconButton(
                        key: Key('delete_${c.id}'),
                        tooltip: 'Удалить',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(context, c),
                      ),
                      onTap: () => Navigator.pop(context, HistoryResult(c.id)),
                    );
                  },
                ),
              );
          }
        },
      ),
    );
  }
}
