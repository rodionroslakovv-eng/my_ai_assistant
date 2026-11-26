import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_ai_assistant/core/failure.dart';
import 'package:my_ai_assistant/data/chat_api.dart';
import 'package:my_ai_assistant/data/models.dart';

DioException _err(DioExceptionType type, {int? status, Object? data, Map<String, List<String>>? headers}) {
  final req = RequestOptions(path: '/api/chat');
  return DioException(
    requestOptions: req,
    type: type,
    response: status == null
        ? null
        : Response<Object?>(
            requestOptions: req,
            statusCode: status,
            data: data,
            headers: Headers.fromMap(headers ?? {}),
          ),
  );
}

void main() {
  group('Таблица «ситуация → ошибка»', () {
    test('нет сети → offline', () async {
      final f = await failureFromDio(_err(DioExceptionType.connectionError));
      expect(f.kind, FailureKind.offline);
    });

    for (final t in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      test('$t → timeout', () async {
        expect((await failureFromDio(_err(t))).kind, FailureKind.timeout);
      });
    }

    test('504 от сервера → timeout', () async {
      final f = await failureFromDio(_err(DioExceptionType.badResponse,
          status: 504, data: {'success': false, 'error': {'code': 'TIMEOUT', 'message': 'AI не ответил вовремя'}}));
      expect(f.kind, FailureKind.timeout);
      expect(f.message, 'AI не ответил вовремя');
    });

    test('400 → validation с текстом сервера', () async {
      final f = await failureFromDio(_err(DioExceptionType.badResponse,
          status: 400, data: {'error': {'code': 'EMPTY_MESSAGE', 'message': 'Сообщение не может быть пустым'}}));
      expect(f.kind, FailureKind.validation);
      expect(f.message, 'Сообщение не может быть пустым');
      expect(f.retryable, isFalse);
    });

    test('429 → rateLimited с retryAfter', () async {
      final f = await failureFromDio(_err(DioExceptionType.badResponse,
          status: 429, data: {'error': {'code': 'RATE_LIMITED', 'message': 'x', 'retryAfterSec': 12}}));
      expect(f.kind, FailureKind.rateLimited);
      expect(f.retryAfterSec, 12);
      expect(f.message, contains('12'));
    });

    test('429 без тела: берётся заголовок Retry-After', () async {
      final f = await failureFromDio(_err(DioExceptionType.badResponse, status: 429, headers: {'retry-after': ['7']}));
      expect(f.retryAfterSec, 7);
    });

    test('403 → forbidden', () async {
      final f = await failureFromDio(_err(DioExceptionType.badResponse, status: 403, data: {'error': {'message': 'Доступ запрещён'}}));
      expect(f.kind, FailureKind.forbidden);
    });

    test('502/503/500 → server, детали не показываются если тела нет', () async {
      for (final s in [500, 502, 503]) {
        final f = await failureFromDio(_err(DioExceptionType.badResponse, status: s, data: 'не json'));
        expect(f.kind, FailureKind.server);
        expect(f.message, isNot(contains('не json')));
      }
    });

    test('неизвестное → unknown', () async {
      final f = await failureFromDio(_err(DioExceptionType.unknown));
      expect(f.kind, FailureKind.unknown);
    });
  });

  group('Модели', () {
    test('ChatMessage.fromJson', () {
      final m = ChatMessage.fromJson({
        'id': 5,
        'sender': 'assistant',
        'content': 'привет',
        'hasImage': false,
        'createdAt': 1790000000000,
      });
      expect(m.fromUser, isFalse);
      expect(m.text, 'привет');
      expect(m.time, DateTime.fromMillisecondsSinceEpoch(1790000000000));
    });

    test('AdminStats.fromJson', () {
      final s = AdminStats.fromJson({
        'requests': 4, 'ok': 2, 'errors': 2, 'avgLatencyMs': 120, 'promptTokens': 2000,
        'completionTokens': 1000, 'costUsd': 0.0009, 'users': 2, 'conversations': 3, 'messages': 8,
        'topUsers': [
          {'clientId': 'a', 'requests': 3, 'costUsd': 0.0007, 'lastSeen': 1},
        ],
        'errorsByCode': [
          {'code': 'UPSTREAM_ERROR', 'count': 2},
        ],
      });
      expect(s.costUsd, 0.0009);
      expect(s.topUsers.single.requests, 3);
      expect(s.errorsByCode, {'UPSTREAM_ERROR': 2});
    });

    test('роли клиента совпадают с серверными id', () {
      expect(kRoles.map((r) => r.id).toSet(), {'consultant', 'teacher', 'programmer', 'translator', 'cyber'});
      expect(roleById('нет такой').id, 'consultant');
    });
  });
}
