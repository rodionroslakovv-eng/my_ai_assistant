import 'dart:typed_data';

import 'package:equatable/equatable.dart';

class AiRole extends Equatable {
  const AiRole(this.id, this.title, this.icon);
  final String id;
  final String title;
  final String icon;

  @override
  List<Object?> get props => [id];
}

/// Роли совпадают с backend/src/roles.js (id должны быть одинаковыми).
const List<AiRole> kRoles = [
  AiRole('consultant', 'Консультант', '💬'),
  AiRole('teacher', 'Преподаватель', '🎓'),
  AiRole('programmer', 'Программист', '💻'),
  AiRole('translator', 'Переводчик', '🌐'),
  AiRole('cyber', 'Кибер-наставник', '🛡️'),
];

AiRole roleById(String id) =>
    kRoles.firstWhere((r) => r.id == id, orElse: () => kRoles.first);

class ChatMessage extends Equatable {
  const ChatMessage({
    required this.id,
    required this.fromUser,
    required this.text,
    required this.time,
    this.hasImage = false,
    this.imageBytes,
    this.streaming = false,
  });

  final String id;
  final bool fromUser;
  final String text;
  final DateTime time;
  final bool hasImage;

  /// Превью доступно только в текущей сессии: backend сам картинку не хранит.
  final Uint8List? imageBytes;
  final bool streaming;

  ChatMessage copyWith({String? text, bool? streaming}) => ChatMessage(
        id: id,
        fromUser: fromUser,
        text: text ?? this.text,
        time: time,
        hasImage: hasImage,
        imageBytes: imageBytes,
        streaming: streaming ?? this.streaming,
      );

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: 'srv_${j['id']}',
        fromUser: j['sender'] == 'user',
        text: j['content'] as String,
        time: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
        hasImage: j['hasImage'] == true,
      );

  @override
  List<Object?> get props => [id, fromUser, text, time, hasImage, streaming];
}

class ChatReply extends Equatable {
  const ChatReply(this.reply, this.conversationId);
  final String reply;
  final String conversationId;

  @override
  List<Object?> get props => [reply, conversationId];
}

class ConversationSummary extends Equatable {
  const ConversationSummary({
    required this.id,
    required this.title,
    required this.role,
    required this.createdAt,
    required this.updatedAt,
    this.lastMessage,
  });

  final String id;
  final String title;
  final String role;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? lastMessage;

  factory ConversationSummary.fromJson(Map<String, dynamic> j) => ConversationSummary(
        id: j['id'] as String,
        title: j['title'] as String,
        role: j['role'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(j['updatedAt'] as int),
        lastMessage: j['lastMessage'] as String?,
      );

  @override
  List<Object?> get props => [id, title, role, createdAt, updatedAt, lastMessage];
}

class ConversationDetail extends Equatable {
  const ConversationDetail({required this.id, required this.role, required this.messages});
  final String id;
  final String role;
  final List<ChatMessage> messages;

  @override
  List<Object?> get props => [id, role, messages];
}

class UserStat extends Equatable {
  const UserStat(this.clientId, this.requests, this.costUsd);
  final String clientId;
  final int requests;
  final double costUsd;

  @override
  List<Object?> get props => [clientId, requests, costUsd];
}

class AdminStats extends Equatable {
  const AdminStats({
    required this.requests,
    required this.ok,
    required this.errors,
    required this.avgLatencyMs,
    required this.promptTokens,
    required this.completionTokens,
    required this.costUsd,
    required this.users,
    required this.conversations,
    required this.messages,
    required this.topUsers,
    required this.errorsByCode,
  });

  final int requests;
  final int ok;
  final int errors;
  final int avgLatencyMs;
  final int promptTokens;
  final int completionTokens;
  final double costUsd;
  final int users;
  final int conversations;
  final int messages;
  final List<UserStat> topUsers;
  final Map<String, int> errorsByCode;

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
        requests: (j['requests'] as num).toInt(),
        ok: (j['ok'] as num).toInt(),
        errors: (j['errors'] as num).toInt(),
        avgLatencyMs: (j['avgLatencyMs'] as num).toInt(),
        promptTokens: (j['promptTokens'] as num).toInt(),
        completionTokens: (j['completionTokens'] as num).toInt(),
        costUsd: (j['costUsd'] as num).toDouble(),
        users: (j['users'] as num).toInt(),
        conversations: (j['conversations'] as num).toInt(),
        messages: (j['messages'] as num).toInt(),
        topUsers: [
          for (final u in (j['topUsers'] as List))
            UserStat(
              (u as Map<String, dynamic>)['clientId'] as String,
              (u['requests'] as num).toInt(),
              (u['costUsd'] as num).toDouble(),
            ),
        ],
        errorsByCode: {
          for (final e in (j['errorsByCode'] as List))
            (e as Map<String, dynamic>)['code'] as String: (e['count'] as num).toInt(),
        },
      );

  @override
  List<Object?> get props => [requests, ok, errors, costUsd, users, topUsers];
}
