import 'dart:async';

import 'package:my_ai_assistant/core/failure.dart';
import 'package:my_ai_assistant/data/chat_repository.dart';
import 'package:my_ai_assistant/data/models.dart';
import 'package:my_ai_assistant/services/voice_input.dart';

const offline = ChatFailure(FailureKind.offline, 'Нет подключения к интернету');
const timeout = ChatFailure(FailureKind.timeout, 'Превышено время ожидания');
const validation = ChatFailure(FailureKind.validation, 'Сообщение слишком длинное');
const serverError = ChatFailure(FailureKind.server, 'Ошибка сервера');

/// Подделка репозитория: поведение задаётся в тестах.
class FakeChatRepository implements ChatRepository {
  /// Очередь результатов для send(): ChatFailure → бросить, String → ответ.
  final List<Object> sendResults = [];
  final List<List<Object>> streamResults = [];
  final List<Map<String, Object?>> sendCalls = [];
  Completer<void>? sendGate;

  List<ConversationSummary> conversationList = [];
  ConversationDetail? detail;
  ChatFailure? conversationsFailure;
  ChatFailure? deleteFailure;
  AdminStats? stats;
  ChatFailure? statsFailure;

  @override
  Future<ChatReply> send({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) async {
    sendCalls.add({'message': message, 'conversationId': conversationId, 'role': role, 'image': image});
    if (sendGate != null) await sendGate!.future;
    final r = sendResults.removeAt(0);
    if (r is ChatFailure) throw ChatFailureException(r);
    return ChatReply(r as String, conversationId);
  }

  @override
  Stream<String> sendStream({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) async* {
    sendCalls.add({'message': message, 'conversationId': conversationId, 'role': role, 'image': image});
    if (sendGate != null) await sendGate!.future;
    for (final item in streamResults.removeAt(0)) {
      if (item is ChatFailure) throw ChatFailureException(item);
      yield item as String;
    }
  }

  @override
  Future<List<ConversationSummary>> conversations() async {
    if (conversationsFailure != null) throw ChatFailureException(conversationsFailure!);
    return conversationList;
  }

  @override
  Future<ConversationDetail> conversation(String id) async {
    if (conversationsFailure != null) throw ChatFailureException(conversationsFailure!);
    return detail!;
  }

  @override
  Future<void> deleteConversation(String id) async {
    if (deleteFailure != null) throw ChatFailureException(deleteFailure!);
    conversationList = conversationList.where((c) => c.id != id).toList();
  }

  @override
  Future<AdminStats> adminStats(String token) async {
    if (statsFailure != null) throw ChatFailureException(statsFailure!);
    return stats!;
  }
}

class FakeVoice implements VoiceInput {
  bool available = true;
  void Function(String, bool)? _cb;
  bool _on = false;

  @override
  bool get isListening => _on;

  @override
  Future<bool> start(void Function(String text, bool isFinal) onText) async {
    if (!available) return false;
    _cb = onText;
    _on = true;
    return true;
  }

  void say(String text, {bool isFinal = true}) {
    _cb?.call(text, isFinal);
    if (isFinal) _on = false;
  }

  @override
  Future<void> stop() async => _on = false;
}

ConversationSummary conv(String id, String title, {String role = 'consultant'}) => ConversationSummary(
      id: id,
      title: title,
      role: role,
      createdAt: DateTime(2026, 11, 27, 10, 30),
      updatedAt: DateTime(2026, 11, 27, 10, 35),
    );
