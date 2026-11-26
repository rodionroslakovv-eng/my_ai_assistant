import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/failure.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';

enum HistoryStatus { loading, loaded, empty, error }

class HistoryState extends Equatable {
  const HistoryState({
    this.status = HistoryStatus.loading,
    this.items = const [],
    this.failure,
  });

  final HistoryStatus status;
  final List<ConversationSummary> items;
  final ChatFailure? failure;

  @override
  List<Object?> get props => [status, items, failure];
}

class HistoryCubit extends Cubit<HistoryState> {
  HistoryCubit(this._repo) : super(const HistoryState());

  final ChatRepository _repo;

  Future<void> load() async {
    emit(const HistoryState());
    try {
      final items = await _repo.conversations();
      if (isClosed) return;
      emit(HistoryState(
        status: items.isEmpty ? HistoryStatus.empty : HistoryStatus.loaded,
        items: items,
      ));
    } on ChatFailureException catch (e) {
      if (isClosed) return;
      emit(HistoryState(status: HistoryStatus.error, failure: e.failure));
    }
  }

  /// Удаляет диалог на сервере и из списка. Возвращает ошибку, если не вышло.
  Future<ChatFailure?> delete(String id) async {
    try {
      await _repo.deleteConversation(id);
    } on ChatFailureException catch (e) {
      return e.failure;
    }
    if (isClosed) return null;
    final items = state.items.where((c) => c.id != id).toList();
    emit(HistoryState(
      status: items.isEmpty ? HistoryStatus.empty : HistoryStatus.loaded,
      items: items,
    ));
    return null;
  }
}
