import 'package:equatable/equatable.dart';

/// Виды ошибок, которые различает интерфейс.
enum FailureKind {
  /// Нет интернета / сервер недоступен.
  offline,

  /// Превышено время ожидания.
  timeout,

  /// Запрос отклонён из-за неверных данных (400/413).
  validation,

  /// Слишком много запросов (429).
  rateLimited,

  /// Нет доступа (403), например неверный токен администратора.
  forbidden,

  /// Ошибка сервера или AI (5xx).
  server,

  /// Всё остальное.
  unknown,
}

class ChatFailure extends Equatable {
  const ChatFailure(this.kind, this.message, {this.retryAfterSec});

  final FailureKind kind;

  /// Текст, безопасный для показа пользователю.
  final String message;
  final int? retryAfterSec;

  /// Есть смысл предлагать «Повторить» с теми же данными.
  bool get retryable =>
      kind == FailureKind.offline ||
      kind == FailureKind.timeout ||
      kind == FailureKind.server ||
      kind == FailureKind.rateLimited;

  @override
  List<Object?> get props => [kind, message, retryAfterSec];
}

/// Единственное исключение, которое выходит из слоя data.
class ChatFailureException implements Exception {
  const ChatFailureException(this.failure);
  final ChatFailure failure;

  @override
  String toString() => 'ChatFailureException(${failure.kind}: ${failure.message})';
}
