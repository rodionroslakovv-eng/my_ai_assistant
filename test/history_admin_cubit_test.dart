import 'package:flutter_test/flutter_test.dart';
import 'package:my_ai_assistant/core/failure.dart';
import 'package:my_ai_assistant/data/models.dart';
import 'package:my_ai_assistant/presentation/cubit/admin_cubit.dart';
import 'package:my_ai_assistant/presentation/cubit/history_cubit.dart';

import 'fakes.dart';

void main() {
  group('HistoryCubit', () {
    test('Loading → Loaded', () async {
      final repo = FakeChatRepository()..conversationList = [conv('a', 'A'), conv('b', 'B')];
      final cubit = HistoryCubit(repo);
      final statuses = <HistoryStatus>[];
      final sub = cubit.stream.listen((s) => statuses.add(s.status));
      await cubit.load();
      await sub.cancel();
      expect(statuses, [HistoryStatus.loading, HistoryStatus.loaded]);
      expect(cubit.state.items, hasLength(2));
      await cubit.close();
    });

    test('Empty и Error с повтором', () async {
      final repo = FakeChatRepository();
      final cubit = HistoryCubit(repo);
      await cubit.load();
      expect(cubit.state.status, HistoryStatus.empty);

      repo.conversationsFailure = offline;
      await cubit.load();
      expect(cubit.state.status, HistoryStatus.error);
      expect(cubit.state.failure, offline);

      repo.conversationsFailure = null;
      repo.conversationList = [conv('a', 'A')];
      await cubit.load();
      expect(cubit.state.status, HistoryStatus.loaded);
      await cubit.close();
    });

    test('удаление: успех убирает элемент, последний → Empty', () async {
      final repo = FakeChatRepository()..conversationList = [conv('a', 'A'), conv('b', 'B')];
      final cubit = HistoryCubit(repo);
      await cubit.load();
      expect(await cubit.delete('a'), isNull);
      expect(cubit.state.items.map((c) => c.id), ['b']);
      expect(await cubit.delete('b'), isNull);
      expect(cubit.state.status, HistoryStatus.empty);
      await cubit.close();
    });

    test('удаление: ошибка возвращается, список не меняется', () async {
      final repo = FakeChatRepository()..conversationList = [conv('a', 'A')];
      final cubit = HistoryCubit(repo);
      await cubit.load();
      repo.deleteFailure = offline;
      expect(await cubit.delete('a'), offline);
      expect(cubit.state.items, hasLength(1));
      await cubit.close();
    });
  });

  group('AdminCubit', () {
    const stats = AdminStats(
      requests: 1, ok: 1, errors: 0, avgLatencyMs: 10, promptTokens: 1, completionTokens: 1,
      costUsd: 0.1, users: 1, conversations: 1, messages: 2, topUsers: [], errorsByCode: {},
    );

    test('пустой токен не отправляется', () async {
      final cubit = AdminCubit(FakeChatRepository());
      await cubit.load('  ');
      expect(cubit.state.status, AdminStatus.error);
      await cubit.close();
    });

    test('успех и ошибка доступа', () async {
      final repo = FakeChatRepository()..stats = stats;
      final cubit = AdminCubit(repo);
      await cubit.load('tok');
      expect(cubit.state.status, AdminStatus.loaded);

      repo.statsFailure = const ChatFailure(FailureKind.forbidden, 'Доступ запрещён');
      await cubit.load('bad');
      expect(cubit.state.status, AdminStatus.error);
      await cubit.close();
    });
  });
}
