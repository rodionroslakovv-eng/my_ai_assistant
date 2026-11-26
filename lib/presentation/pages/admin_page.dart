import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/theme.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';
import '../cubit/admin_cubit.dart';
import '../widgets/state_views.dart';

/// Панель администратора: статистика запросов, активность пользователей, расходы на API.
class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AdminCubit(getIt<ChatRepository>()),
      child: const _AdminView(),
    );
  }
}

class _AdminView extends StatefulWidget {
  const _AdminView();

  @override
  State<_AdminView> createState() => _AdminViewState();
}

class _AdminViewState extends State<_AdminView> {
  final _token = TextEditingController();

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Панель администратора')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('adminToken'),
                    controller: _token,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(hintText: 'Токен администратора'),
                    onSubmitted: (v) => context.read<AdminCubit>().load(v),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('loadStats'),
                  onPressed: () => context.read<AdminCubit>().load(_token.text),
                  child: const Text('Показать'),
                ),
              ],
            ),
          ),
          Expanded(
            child: BlocBuilder<AdminCubit, AdminState>(
              builder: (context, state) {
                switch (state.status) {
                  case AdminStatus.initial:
                    return const MessageView(
                      icon: Icons.insights_outlined,
                      title: 'Введите токен',
                      subtitle: 'Токен задаётся на сервере (ADMIN_TOKEN) и нигде не сохраняется в приложении',
                    );
                  case AdminStatus.loading:
                    return const LoadingView();
                  case AdminStatus.error:
                    return ErrorView(
                      failure: state.failure!,
                      onRetry: () => context.read<AdminCubit>().load(_token.text),
                    );
                  case AdminStatus.loaded:
                    return _Stats(stats: state.stats!);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.stats});
  final AdminStats stats;

  @override
  Widget build(BuildContext context) {
    Widget tile(String label, String value, {Color? color}) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.panel,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const SizedBox(height: 4),
              Text(
                value,
                key: Key('stat_$label'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.1,
          children: [
            tile('Запросов', '${stats.requests}'),
            tile('Ошибок', '${stats.errors}', color: stats.errors > 0 ? AppColors.red : null),
            tile('Пользователей', '${stats.users}'),
            tile('Диалогов', '${stats.conversations}'),
            tile('Токенов', '${stats.promptTokens + stats.completionTokens}'),
            tile('Расходы, \$', stats.costUsd.toStringAsFixed(4), color: AppColors.yellow),
            tile('Среднее время, мс', '${stats.avgLatencyMs}'),
            tile('Сообщений', '${stats.messages}'),
          ],
        ),
        const SizedBox(height: 18),
        const Text('Самые активные пользователи', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (stats.topUsers.isEmpty)
          const Text('Нет данных', style: TextStyle(color: AppColors.muted))
        else
          for (final u in stats.topUsers)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(u.clientId, overflow: TextOverflow.ellipsis),
              subtitle: Text('Запросов: ${u.requests}'),
              trailing: Text('\$${u.costUsd.toStringAsFixed(4)}'),
            ),
        if (stats.errorsByCode.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Ошибки по кодам', style: TextStyle(fontWeight: FontWeight.w600)),
          for (final e in stats.errorsByCode.entries)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(e.key),
              trailing: Text('${e.value}'),
            ),
        ],
      ],
    );
  }
}
