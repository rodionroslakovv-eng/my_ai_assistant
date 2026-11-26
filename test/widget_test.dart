import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_ai_assistant/app.dart';
import 'package:my_ai_assistant/core/di.dart';
import 'package:my_ai_assistant/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  late FakeChatRepository repo;
  late FakeVoice voice;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await resetDependencies();
    repo = FakeChatRepository();
    voice = FakeVoice();
    await configureDependencies(
      preferences: await SharedPreferences.getInstance(),
      repository: repo,
      voice: voice,
    );
  });
  tearDown(resetDependencies);

  Future<void> openChat(WidgetTester tester) async {
    await tester.pumpWidget(const MyAiAssistantApp());
    await tester.tap(find.byKey(const Key('startChat')));
    await tester.pumpAndSettle();
  }

  testWidgets('Welcome: логотип, название, описание и кнопка перехода в чат', (tester) async {
    await tester.pumpWidget(const MyAiAssistantApp());
    expect(find.byKey(const Key('appTitle')), findsOneWidget);
    expect(find.text('Начать общение'), findsOneWidget);

    await tester.tap(find.byKey(const Key('startChat')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('messageField')), findsOneWidget);
  });

  testWidgets('Empty: пустой чат показывает экран без сообщений', (tester) async {
    await openChat(tester);
    expect(find.byKey(const Key('emptyChat')), findsOneWidget);
    expect(find.text('Сообщений пока нет'), findsOneWidget);
  });

  testWidgets('кнопка отправки неактивна для пустого поля', (tester) async {
    await openChat(tester);
    expect(tester.widget<IconButton>(find.byKey(const Key('sendButton'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('messageField')), 'привет');
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(const Key('sendButton'))).onPressed, isNotNull);
  });

  testWidgets('Success: вопрос и ответ видны со временем, поле очищено', (tester) async {
    repo.streamResults.add(['Flutter — ', 'это UI-фреймворк']);
    await openChat(tester);

    await tester.enterText(find.byKey(const Key('messageField')), 'Что такое Flutter?');
    await tester.pump();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.text('Что такое Flutter?'), findsOneWidget);
    expect(find.text('Flutter — это UI-фреймворк'), findsOneWidget);
    expect(find.byKey(const Key('messageTime')), findsNWidgets(2));
    expect(find.byKey(const Key('emptyChat')), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const Key('messageField'))).controller!.text, isEmpty);
  });

  testWidgets('Loading: индикатор набора и заблокированная отправка во время запроса', (tester) async {
    repo.sendGate = Completer<void>();
    repo.streamResults.add(['ok']);
    await openChat(tester);

    await tester.enterText(find.byKey(const Key('messageField')), 'вопрос');
    await tester.pump();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pump();

    expect(find.byKey(const Key('typingIndicator')), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('sendButton'))).onPressed, isNull);
    expect(tester.widget<TextField>(find.byKey(const Key('messageField'))).readOnly, isTrue);

    repo.sendGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('typingIndicator')), findsNothing);
  });

  testWidgets('Offline: баннер, текст остаётся в поле, «Повторить» доставляет сообщение', (tester) async {
    repo.streamResults
      ..add([offline])
      ..add(['ответ после повтора']);
    await openChat(tester);

    await tester.enterText(find.byKey(const Key('messageField')), 'не потеряй меня');
    await tester.pump();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('failureBanner_offline')), findsOneWidget);
    expect(find.text('Нет подключения к интернету'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('messageField'))).controller!.text, 'не потеряй меня');

    await tester.tap(find.byKey(const Key('retryButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('failureBanner_offline')), findsNothing);
    expect(find.text('ответ после повтора'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('messageField'))).controller!.text, isEmpty);
  });

  testWidgets('Timeout: отдельный баннер', (tester) async {
    repo.streamResults.add([timeout]);
    await openChat(tester);
    await tester.enterText(find.byKey(const Key('messageField')), 'q');
    await tester.pump();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('failureBanner_timeout')), findsOneWidget);
  });

  testWidgets('Error: ошибка валидации без кнопки «Повторить»', (tester) async {
    repo.streamResults.add([validation]);
    await openChat(tester);
    await tester.enterText(find.byKey(const Key('messageField')), 'q');
    await tester.pump();
    await tester.tap(find.byKey(const Key('sendButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('failureBanner_validation')), findsOneWidget);
    expect(find.byKey(const Key('retryButton')), findsNothing);
    await tester.tap(find.byKey(const Key('dismissFailure')));
    await tester.pump();
    expect(find.byKey(const Key('failureBanner_validation')), findsNothing);
  });

  testWidgets('голосовой ввод подставляет распознанный текст в поле', (tester) async {
    await openChat(tester);
    await tester.tap(find.byKey(const Key('voiceInput')));
    await tester.pump();
    voice.say('расскажи про Dart');
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('messageField'))).controller!.text, 'расскажи про Dart');
  });

  testWidgets('голосовой ввод недоступен: понятное сообщение', (tester) async {
    voice.available = false;
    await openChat(tester);
    await tester.tap(find.byKey(const Key('voiceInput')));
    await tester.pump();
    expect(find.textContaining('Распознавание речи недоступно'), findsOneWidget);
  });

  testWidgets('выбор роли меняет заголовок', (tester) async {
    await openChat(tester);
    expect(find.textContaining('Консультант'), findsWidgets);
    await tester.tap(find.byKey(const Key('rolePicker')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Переводчик').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Переводчик'), findsWidgets);
  });

  testWidgets('История: список с датой, открытие старого диалога', (tester) async {
    repo.conversationList = [conv('conv_a', 'Про Flutter', role: 'teacher')];
    repo.detail = ConversationDetail(
      id: 'conv_a',
      role: 'teacher',
      messages: [
        ChatMessage(id: 'srv_1', fromUser: true, text: 'старый вопрос', time: DateTime(2026, 11, 27, 10, 30)),
        ChatMessage(id: 'srv_2', fromUser: false, text: 'старый ответ', time: DateTime(2026, 11, 27, 10, 31)),
      ],
    );
    await openChat(tester);

    await tester.tap(find.byKey(const Key('openHistory')));
    await tester.pumpAndSettle();
    expect(find.text('Про Flutter'), findsOneWidget);
    expect(find.textContaining('27.11.2026 10:30'), findsOneWidget);

    await tester.tap(find.byKey(const Key('conversation_conv_a')));
    await tester.pumpAndSettle();
    expect(find.text('старый вопрос'), findsOneWidget);
    expect(find.text('старый ответ'), findsOneWidget);
  });

  testWidgets('История: удаление с подтверждением, затем пустое состояние', (tester) async {
    repo.conversationList = [conv('conv_a', 'Удали меня')];
    await openChat(tester);
    await tester.tap(find.byKey(const Key('openHistory')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delete_conv_a')));
    await tester.pumpAndSettle();
    expect(find.text('Удалить диалог?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirmDelete')));
    await tester.pumpAndSettle();

    expect(find.text('Удали меня'), findsNothing);
    expect(find.byKey(const Key('emptyHistory')), findsOneWidget);
  });

  testWidgets('История: ошибка загрузки и повтор', (tester) async {
    repo.conversationsFailure = offline;
    await openChat(tester);
    await tester.tap(find.byKey(const Key('openHistory')));
    await tester.pumpAndSettle();
    expect(find.text('Нет подключения к интернету'), findsOneWidget);

    repo.conversationsFailure = null;
    repo.conversationList = [conv('conv_a', 'Вернулся')];
    await tester.tap(find.byKey(const Key('retryButton')));
    await tester.pumpAndSettle();
    expect(find.text('Вернулся'), findsOneWidget);
  });

  testWidgets('История: «Новый чат» возвращает пустой чат', (tester) async {
    repo.conversationList = [conv('conv_a', 'Старый')];
    await openChat(tester);
    await tester.tap(find.byKey(const Key('openHistory')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('newChatFab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('emptyChat')), findsOneWidget);
  });
}

