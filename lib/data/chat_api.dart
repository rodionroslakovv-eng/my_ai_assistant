import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../core/failure.dart';
import 'models.dart';

/// HTTP-клиент к собственному backend. Это единственное место, которое знает
/// про Dio, JSON-формат и коды ошибок сервера; наружу выходят только модели
/// и [ChatFailureException].
class ChatApi {
  ChatApi(this._dio);

  final Dio _dio;

  Map<String, dynamic> _chatBody(
    String message,
    String conversationId,
    String role,
    String? image,
  ) =>
      {
        'message': message,
        'conversationId': conversationId,
        'role': role,
        if (image != null) 'image': image,
      };

  Future<ChatReply> sendMessage({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) {
    return _guard(() async {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/chat',
        data: _chatBody(message, conversationId, role, image),
      );
      final d = res.data!;
      return ChatReply(d['reply'] as String, d['conversationId'] as String);
    });
  }

  /// Потоковый ответ: выдаёт куски текста по мере поступления (Server-Sent Events).
  Stream<String> streamMessage({
    required String message,
    required String conversationId,
    required String role,
    String? image,
  }) async* {
    final Response<ResponseBody> res;
    try {
      res = await _dio.post<ResponseBody>(
        '/api/chat/stream',
        data: _chatBody(message, conversationId, role, image),
        options: Options(
          responseType: ResponseType.stream,
          headers: {'accept': 'text/event-stream'},
        ),
      );
    } on DioException catch (e) {
      throw ChatFailureException(await failureFromDio(e));
    } catch (_) {
      throw const ChatFailureException(_unknown);
    }

    var finished = false;
    try {
      String? event;
      final lines = res.data!.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          final data = jsonDecode(line.substring(5).trim()) as Map<String, dynamic>;
          if (event == 'delta') {
            yield data['text'] as String;
          } else if (event == 'error') {
            final err = data['error'] as Map<String, dynamic>?;
            throw ChatFailureException(
              failureFromResponse(502, err),
            );
          } else if (event == 'done') {
            finished = true;
          }
        } else if (line.isEmpty) {
          event = null;
        }
      }
    } on ChatFailureException {
      rethrow;
    } on DioException catch (e) {
      throw ChatFailureException(await failureFromDio(e));
    } catch (_) {
      throw const ChatFailureException(_unknown);
    }
    if (!finished) {
      throw const ChatFailureException(
        ChatFailure(FailureKind.server, 'Соединение с сервером прервано'),
      );
    }
  }

  Future<List<ConversationSummary>> conversations() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/conversations');
        return [
          for (final j in (res.data!['conversations'] as List))
            ConversationSummary.fromJson(j as Map<String, dynamic>),
        ];
      });

  Future<ConversationDetail> conversation(String id) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/conversations/$id/messages');
        final d = res.data!;
        final conv = d['conversation'] as Map<String, dynamic>;
        return ConversationDetail(
          id: conv['id'] as String,
          role: conv['role'] as String,
          messages: [
            for (final m in (d['messages'] as List))
              ChatMessage.fromJson(m as Map<String, dynamic>),
          ],
        );
      });

  Future<void> deleteConversation(String id) =>
      _guard(() async => _dio.delete<void>('/api/conversations/$id'));

  Future<AdminStats> adminStats(String token) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/admin/stats',
          options: Options(headers: {'x-admin-token': token}),
        );
        return AdminStats.fromJson(res.data!['stats'] as Map<String, dynamic>);
      });

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on ChatFailureException {
      rethrow;
    } on DioException catch (e) {
      throw ChatFailureException(await failureFromDio(e));
    } catch (_) {
      throw const ChatFailureException(_unknown);
    }
  }
}

const ChatFailure _unknown =
    ChatFailure(FailureKind.unknown, 'Что-то пошло не так. Попробуйте ещё раз');

/// Превращает ошибку Dio в [ChatFailure] (таблица «ситуация → поведение»).
Future<ChatFailure> failureFromDio(DioException e) async {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return const ChatFailure(
        FailureKind.timeout,
        'Превышено время ожидания ответа. Попробуйте ещё раз',
      );
    case DioExceptionType.connectionError:
      return const ChatFailure(
        FailureKind.offline,
        'Нет подключения к интернету или сервер недоступен',
      );
    case DioExceptionType.badResponse:
      final body = await _errorBody(e.response?.data);
      return failureFromResponse(
        e.response?.statusCode ?? 500,
        body?['error'] as Map<String, dynamic>?,
        retryAfterHeader: e.response?.headers.value('retry-after'),
      );
    default:
      if (e.error is SocketException) {
        return const ChatFailure(
          FailureKind.offline,
          'Нет подключения к интернету или сервер недоступен',
        );
      }
      return _unknown;
  }
}

/// [error] — объект `error` из ответа backend: `{code, message, retryAfterSec}`.
ChatFailure failureFromResponse(
  int status,
  Map<String, dynamic>? error, {
  String? retryAfterHeader,
}) {
  final code = error?['code'] as String?;
  final serverMessage = error?['message'] as String?;
  final retryAfter = (error?['retryAfterSec'] as num?)?.toInt() ??
      int.tryParse(retryAfterHeader ?? '');

  if (code == 'TIMEOUT' || status == 504) {
    return ChatFailure(
      FailureKind.timeout,
      serverMessage ?? 'AI не ответил вовремя. Попробуйте ещё раз',
    );
  }
  if (status == 429) {
    return ChatFailure(
      FailureKind.rateLimited,
      'Слишком много запросов.${retryAfter != null ? ' Повторите через $retryAfter с' : ' Подождите немного'}',
      retryAfterSec: retryAfter,
    );
  }
  if (status == 403) {
    return ChatFailure(FailureKind.forbidden, serverMessage ?? 'Доступ запрещён');
  }
  if (status == 400 || status == 413) {
    return ChatFailure(FailureKind.validation, serverMessage ?? 'Некорректный запрос');
  }
  if (status >= 500) {
    return ChatFailure(
      FailureKind.server,
      serverMessage ?? 'Ошибка сервера. Попробуйте позже',
    );
  }
  return ChatFailure(FailureKind.unknown, serverMessage ?? _unknown.message);
}

Future<Map<String, dynamic>?> _errorBody(Object? data) async {
  try {
    if (data is Map<String, dynamic>) return data;
    if (data is String) return jsonDecode(data) as Map<String, dynamic>;
    if (data is ResponseBody) {
      final bytes = await data.stream.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    }
  } catch (_) {
    // Тело не JSON — используем общий текст по статусу.
  }
  return null;
}
