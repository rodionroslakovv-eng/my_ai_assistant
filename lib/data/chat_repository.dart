import 'chat_api.dart';
import 'models.dart';

/// Контракт для Presentation-слоя. Благодаря интерфейсу Cubit'ы тестируются
/// с поддельной реализацией, без сети.
abstract class ChatRepository {
  Future<ChatReply> send({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  });

  Stream<String> sendStream({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  });

  Future<List<ConversationSummary>> conversations();
  Future<ConversationDetail> conversation(String id);
  Future<void> deleteConversation(String id);
  Future<AdminStats> adminStats(String token);
}

class ChatRepositoryImpl implements ChatRepository {
  ChatRepositoryImpl(this._api);
  final ChatApi _api;

  @override
  Future<ChatReply> send({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) =>
      _api.sendMessage(
        message: message,
        conversationId: conversationId,
        role: role,
        image: image,
      );

  @override
  Stream<String> sendStream({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) =>
      _api.streamMessage(
        message: message,
        conversationId: conversationId,
        role: role,
        image: image,
      );

  @override
  Future<List<ConversationSummary>> conversations() => _api.conversations();

  @override
  Future<ConversationDetail> conversation(String id) => _api.conversation(id);

  @override
  Future<void> deleteConversation(String id) => _api.deleteConversation(id);

  @override
  Future<AdminStats> adminStats(String token) => _api.adminStats(token);
}
