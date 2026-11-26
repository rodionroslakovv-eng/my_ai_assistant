import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_ai_assistant/data/models.dart';
import 'package:my_ai_assistant/presentation/cubit/chat_cubit.dart';

import 'fakes.dart';

void main() {
  late FakeChatRepository repo;
  late ChatCubit cubit;

  setUp(() {
    repo = FakeChatRepository();
    cubit = ChatCubit(repo, conversationId: 'conv_001', clock: () => DateTime(2026, 11, 27, 12, 0));
  });
  tearDown(() => cubit.close());

  test('Empty: новый чат без сообщений', () {
    expect(cubit.state.isEmpty, isTrue);
    expect(cubit.state.phase, ChatPhase.idle);
  });

  group('без стриминга', () {
    setUp(() => cubit.setStreaming(false));

    test('Loading → Success: пользовательское сообщение, затем ответ AI', () async {
      repo.sendResults.add('Flutter — это UI-фреймворк');
      final phases = <ChatPhase>[];
      final sub = cubit.stream.listen((s) => phases.add(s.phase));

      await cubit.send('  Что такое Flutter?  ');
      await sub.cancel();

      expect(phases.first, ChatPhase.sending);
      expect(cubit.state.phase, ChatPhase.idle);
      expect(cubit.state.messages.map((m) => (m.fromUser, m.text)), [
        (true, 'Что такое Flutter?'),
        (false, 'Flutter — это UI-фреймворк'),
      ]);
      expect(cubit.state.sentCount, 1);
      expect(cubit.state.pending, isNull);
      expect(repo.sendCalls.single['conversationId'], 'conv_001');
    });

    test('время отправки сохраняется у каждого сообщения', () async {
      repo.sendResults.add('ok');
      await cubit.send('hi');
      expect(cubit.state.messages.every((m) => m.time == DateTime(2026, 11, 27, 12, 0)), isTrue);
    });

    test('Offline: сообщение не теряется, поле не очищается (sentCount не растёт)', () async {
      repo.sendResults.add(offline);
      await cubit.send('важный вопрос');

      expect(cubit.state.phase, ChatPhase.failure);
      expect(cubit.state.failure, offline);
      expect(cubit.state.messages, isEmpty);
      expect(cubit.state.pending?.text, 'важный вопрос');
      expect(cubit.state.sentCount, 0);
    });

    test('Timeout: то же поведение, но другой тип ошибки', () async {
      repo.sendResults.add(timeout);
      await cubit.send('q');
      expect(cubit.state.failure, timeout);
      expect(cubit.state.failure!.retryable, isTrue);
    });

    test('Повторить: после ошибки тот же текст уходит снова и проходит', () async {
      repo.sendResults.addAll([serverError, 'ответ']);
      await cubit.send('вопрос');
      expect(cubit.state.phase, ChatPhase.failure);

      await cubit.retry();

      expect(cubit.state.phase, ChatPhase.idle);
      expect(cubit.state.failure, isNull);
      expect(repo.sendCalls.map((c) => c['message']), ['вопрос', 'вопрос']);
      // сообщение пользователя в чате ровно одно
      expect(cubit.state.messages.where((m) => m.fromUser), hasLength(1));
      expect(cubit.state.sentCount, 1);
    });

    test('запрет повторной отправки во время обработки запроса', () async {
      repo.sendGate = Completer<void>();
      repo.sendResults.add('ok');
      final first = cubit.send('один');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.isSending, isTrue);

      await cubit.send('два'); // игнорируется
      expect(repo.sendCalls, hasLength(1));

      repo.sendGate!.complete();
      await first;
      expect(cubit.state.messages, hasLength(2));
    });

    test('пустое и состоящее из пробелов сообщение не отправляется', () async {
      await cubit.send('   ');
      expect(repo.sendCalls, isEmpty);
      expect(cubit.state.phase, ChatPhase.idle);
    });

    test('индикатор набора виден, пока нет ответа', () async {
      repo.sendGate = Completer<void>();
      repo.sendResults.add('ok');
      final f = cubit.send('q');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.showTyping, isTrue);
      repo.sendGate!.complete();
      await f;
      expect(cubit.state.showTyping, isFalse);
    });

    test('валидационная ошибка не предлагает повтор, баннер закрывается', () async {
      repo.sendResults.add(validation);
      await cubit.send('x');
      expect(cubit.state.failure!.retryable, isFalse);
      cubit.dismissFailure();
      expect(cubit.state.failure, isNull);
      expect(cubit.state.phase, ChatPhase.idle);
    });

    test('выбранная роль уходит на сервер', () async {
      repo.sendResults.add('ok');
      cubit.selectRole('translator');
      await cubit.send('hello');
      expect(repo.sendCalls.single['role'], 'translator');
    });

    test('картинка передаётся как data URL', () async {
      repo.sendResults.add('на фото кот');
      await cubit.send('что на фото?', imageDataUrl: 'data:image/png;base64,AAAA');
      expect(repo.sendCalls.single['image'], 'data:image/png;base64,AAAA');
      expect(cubit.state.messages.first.hasImage, isTrue);
    });
  });

  group('стриминг', () {
    test('текст ответа растёт по кускам и заканчивается Success', () async {
      repo.streamResults.add(['Hel', 'lo', ' мир']);
      final texts = <String>[];
      final sub = cubit.stream.listen((s) {
        if (s.messages.isNotEmpty && !s.messages.last.fromUser) texts.add(s.messages.last.text);
      });

      await cubit.send('hi');
      await sub.cancel();

      expect(texts, containsAllInOrder(['', 'Hel', 'Hello', 'Hello мир']));
      expect(cubit.state.phase, ChatPhase.idle);
      expect(cubit.state.messages.last.streaming, isFalse);
      expect(cubit.state.messages.last.text, 'Hello мир');
      expect(cubit.state.sentCount, 1);
    });

    test('ошибка посреди потока: частичный ответ убирается, сообщение сохранено для повтора', () async {
      repo.streamResults.add(['часть', serverError]);
      await cubit.send('вопрос');

      expect(cubit.state.phase, ChatPhase.failure);
      expect(cubit.state.messages, isEmpty);
      expect(cubit.state.pending?.text, 'вопрос');

      repo.streamResults.add(['полный ответ']);
      await cubit.retry();
      expect(cubit.state.messages.last.text, 'полный ответ');
    });
  });

  group('история', () {
    test('открытие диалога: Loading → сообщения и роль с сервера', () async {
      repo.detail = ConversationDetail(
        id: 'conv_9',
        role: 'teacher',
        messages: [
          ChatMessage(id: 'srv_1', fromUser: true, text: 'q', time: DateTime(2026)),
          ChatMessage(id: 'srv_2', fromUser: false, text: 'a', time: DateTime(2026)),
        ],
      );
      final phases = <ChatPhase>[];
      final sub = cubit.stream.listen((s) => phases.add(s.phase));
      await cubit.open('conv_9');
      await sub.cancel();

      expect(phases.first, ChatPhase.loadingHistory);
      expect(cubit.state.conversationId, 'conv_9');
      expect(cubit.state.roleId, 'teacher');
      expect(cubit.state.messages, hasLength(2));
    });

    test('ошибка загрузки истории и повтор', () async {
      repo.conversationsFailure = offline;
      await cubit.open('conv_9');
      expect(cubit.state.phase, ChatPhase.failure);
      expect(cubit.state.retryAction, RetryAction.load);

      repo.conversationsFailure = null;
      repo.detail = const ConversationDetail(id: 'conv_9', role: 'consultant', messages: []);
      await cubit.retry();
      expect(cubit.state.phase, ChatPhase.idle);
      expect(cubit.state.failure, isNull);
    });

    test('новый чат: другой id, пустые сообщения, роль сохраняется', () async {
      cubit.selectRole('cyber');
      await cubit.startNew();
      expect(cubit.state.conversationId, isNot('conv_001'));
      expect(cubit.state.conversationId, matches(RegExp(r'^[A-Za-z0-9_-]{1,64}$')));
      expect(cubit.state.roleId, 'cyber');
      expect(cubit.state.isEmpty, isTrue);
    });

    test('ответ от старого диалога игнорируется после переключения', () async {
      cubit.setStreaming(false);
      repo.sendGate = Completer<void>();
      repo.sendResults.add('поздний ответ');
      final f = cubit.send('q');
      await Future<void>.delayed(Duration.zero);

      await cubit.startNew();
      repo.sendGate!.complete();
      await f;

      expect(cubit.state.messages, isEmpty);
      expect(cubit.state.phase, ChatPhase.idle);
    });
  });
}
