import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/failure.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';

/// Фазы экрана чата. Из них и из списка сообщений выводятся состояния задания:
/// Loading, Success, Error, Empty (а также Offline/Timeout — по [FailureKind]).
enum ChatPhase { loadingHistory, idle, sending, failure }

/// Что повторять по кнопке «Повторить».
enum RetryAction { send, load }

/// Сообщение, которое ещё не доставлено. Хранится, пока отправка не удастся,
/// чтобы при временной ошибке сервера текст не потерялся.
class PendingMessage extends Equatable {
  const PendingMessage(this.text, {this.imageDataUrl, this.imageBytes});
  final String text;
  final String? imageDataUrl;
  final Uint8List? imageBytes;

  @override
  List<Object?> get props => [text, imageDataUrl];
}

class ChatState extends Equatable {
  const ChatState({
    required this.conversationId,
    required this.roleId,
    this.messages = const [],
    this.phase = ChatPhase.idle,
    this.failure,
    this.retryAction,
    this.pending,
    this.sentCount = 0,
    this.streaming = true,
  });

  final String conversationId;
  final String roleId;
  final List<ChatMessage> messages;
  final ChatPhase phase;
  final ChatFailure? failure;
  final RetryAction? retryAction;
  final PendingMessage? pending;

  /// Растёт после каждой успешной отправки: по нему UI очищает поле ввода.
  final int sentCount;

  /// Показывать ответ постепенно (SSE) или целиком.
  final bool streaming;

  bool get isEmpty => messages.isEmpty;
  bool get isSending => phase == ChatPhase.sending;
  bool get isLoadingHistory => phase == ChatPhase.loadingHistory;

  /// Индикатор «AI печатает…»: запрос идёт, а текста ответа ещё нет.
  bool get showTyping =>
      isSending && (messages.isEmpty || messages.last.fromUser || messages.last.text.isEmpty);

  ChatState copyWith({
    String? roleId,
    List<ChatMessage>? messages,
    ChatPhase? phase,
    ChatFailure? failure,
    RetryAction? retryAction,
    PendingMessage? pending,
    int? sentCount,
    bool? streaming,
    bool clearFailure = false,
    bool clearPending = false,
  }) =>
      ChatState(
        conversationId: conversationId,
        roleId: roleId ?? this.roleId,
        messages: messages ?? this.messages,
        phase: phase ?? this.phase,
        failure: clearFailure ? null : (failure ?? this.failure),
        retryAction: clearFailure ? null : (retryAction ?? this.retryAction),
        pending: clearPending ? null : (pending ?? this.pending),
        sentCount: sentCount ?? this.sentCount,
        streaming: streaming ?? this.streaming,
      );

  @override
  List<Object?> get props => [
        conversationId,
        roleId,
        messages,
        phase,
        failure,
        retryAction,
        pending,
        sentCount,
        streaming,
      ];
}

String newConversationId() =>
    'conv_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}_${Random().nextInt(1 << 20).toRadixString(36)}';

class ChatCubit extends Cubit<ChatState> {
  ChatCubit(
    this._repo, {
    String? conversationId,
    String roleId = 'consultant',
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        super(ChatState(conversationId: conversationId ?? newConversationId(), roleId: roleId));

  final ChatRepository _repo;
  final DateTime Function() _clock;
  StreamSubscription<String>? _sub;
  int _seq = 0;

  /// Увеличивается при смене диалога: поздние ответы от старого диалога игнорируются.
  int _epoch = 0;

  /// Открыть сохранённый диалог.
  Future<void> open(String conversationId) async {
    await _cancelStream();
    _epoch++;
    emit(ChatState(
      conversationId: conversationId,
      roleId: state.roleId,
      phase: ChatPhase.loadingHistory,
      streaming: state.streaming,
    ));
    await _load();
  }

  Future<void> _load() async {
    final epoch = _epoch;
    try {
      final detail = await _repo.conversation(state.conversationId);
      if (isClosed || epoch != _epoch) return;
      emit(state.copyWith(
        messages: detail.messages,
        roleId: detail.role,
        phase: ChatPhase.idle,
        clearFailure: true,
      ));
    } on ChatFailureException catch (e) {
      if (isClosed || epoch != _epoch) return;
      emit(state.copyWith(
        phase: ChatPhase.failure,
        failure: e.failure,
        retryAction: RetryAction.load,
      ));
    }
  }

  /// Начать новый пустой чат.
  Future<void> startNew() async {
    await _cancelStream();
    _epoch++;
    emit(ChatState(
      conversationId: newConversationId(),
      roleId: state.roleId,
      streaming: state.streaming,
    ));
  }

  void selectRole(String roleId) => emit(state.copyWith(roleId: roleId));

  void setStreaming(bool value) => emit(state.copyWith(streaming: value));

  /// Скрыть баннер ошибки (для ошибок, которые не лечатся повтором).
  void dismissFailure() {
    if (state.phase == ChatPhase.failure) {
      emit(state.copyWith(phase: ChatPhase.idle, clearFailure: true));
    }
  }

  Future<void> send(String text, {String? imageDataUrl, Uint8List? imageBytes}) async {
    final trimmed = text.trim();
    // Запрет повторной отправки, пока предыдущий запрос не завершён.
    if (trimmed.isEmpty || state.isSending || state.isLoadingHistory) return;
    await _dispatch(PendingMessage(trimmed, imageDataUrl: imageDataUrl, imageBytes: imageBytes));
  }

  /// «Повторить»: либо загрузка истории, либо отправка сохранённого сообщения.
  Future<void> retry() async {
    if (state.isSending || state.isLoadingHistory) return;
    if (state.retryAction == RetryAction.load) {
      emit(state.copyWith(phase: ChatPhase.loadingHistory, clearFailure: true));
      await _load();
    } else if (state.pending != null) {
      await _dispatch(state.pending!);
    }
  }

  Future<void> _dispatch(PendingMessage p) async {
    final base = state.messages;
    final epoch = _epoch;
    final userMsg = ChatMessage(
      id: 'local_${_seq++}',
      fromUser: true,
      text: p.text,
      time: _clock(),
      hasImage: p.imageDataUrl != null,
      imageBytes: p.imageBytes,
    );
    emit(state.copyWith(
      messages: [...base, userMsg],
      phase: ChatPhase.sending,
      pending: p,
      clearFailure: true,
    ));

    if (state.streaming) {
      await _dispatchStream(p, base, userMsg, epoch);
    } else {
      await _dispatchPlain(p, base, userMsg, epoch);
    }
  }

  Future<void> _dispatchPlain(
    PendingMessage p,
    List<ChatMessage> base,
    ChatMessage userMsg,
    int epoch,
  ) async {
    try {
      final r = await _repo.send(
        message: p.text,
        conversationId: state.conversationId,
        role: state.roleId,
        image: p.imageDataUrl,
      );
      if (isClosed || epoch != _epoch) return;
      final reply = ChatMessage(
        id: 'local_${_seq++}',
        fromUser: false,
        text: r.reply,
        time: _clock(),
      );
      _succeed([...base, userMsg, reply]);
    } on ChatFailureException catch (e) {
      if (isClosed || epoch != _epoch) return;
      _fail(base, e.failure, p);
    }
  }

  Future<void> _dispatchStream(
    PendingMessage p,
    List<ChatMessage> base,
    ChatMessage userMsg,
    int epoch,
  ) async {
    final placeholder = ChatMessage(
      id: 'local_${_seq++}',
      fromUser: false,
      text: '',
      time: _clock(),
      streaming: true,
    );
    final buffer = StringBuffer();
    final done = Completer<void>();

    emit(state.copyWith(messages: [...base, userMsg, placeholder]));

    _sub = _repo
        .sendStream(
          message: p.text,
          conversationId: state.conversationId,
          role: state.roleId,
          image: p.imageDataUrl,
        )
        .listen(
      (chunk) {
        if (isClosed || epoch != _epoch) return;
        buffer.write(chunk);
        emit(state.copyWith(
          messages: [...base, userMsg, placeholder.copyWith(text: buffer.toString())],
        ));
      },
      onError: (Object e) {
        if (!isClosed && epoch == _epoch) {
          final failure = e is ChatFailureException
              ? e.failure
              : const ChatFailure(FailureKind.unknown, 'Что-то пошло не так. Попробуйте ещё раз');
          // Частичный ответ не сохранён на сервере, поэтому убираем его из чата.
          _fail(base, failure, p);
        }
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!isClosed && epoch == _epoch) {
          _succeed([
            ...base,
            userMsg,
            placeholder.copyWith(text: buffer.toString(), streaming: false),
          ]);
        }
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    await done.future;
  }

  void _succeed(List<ChatMessage> messages) {
    emit(state.copyWith(
      messages: messages,
      phase: ChatPhase.idle,
      sentCount: state.sentCount + 1,
      clearFailure: true,
      clearPending: true,
    ));
  }

  void _fail(List<ChatMessage> base, ChatFailure failure, PendingMessage p) {
    emit(state.copyWith(
      messages: base,
      phase: ChatPhase.failure,
      failure: failure,
      retryAction: RetryAction.send,
      pending: p,
    ));
  }

  Future<void> _cancelStream() async {
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
  }

  @override
  Future<void> close() async {
    await _cancelStream();
    return super.close();
  }
}
