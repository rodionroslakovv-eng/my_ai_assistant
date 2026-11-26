import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/failure.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';

enum AdminStatus { initial, loading, loaded, error }

class AdminState extends Equatable {
  const AdminState({this.status = AdminStatus.initial, this.stats, this.failure});

  final AdminStatus status;
  final AdminStats? stats;
  final ChatFailure? failure;

  @override
  List<Object?> get props => [status, stats, failure];
}

/// Панель администратора. Токен вводится вручную и нигде не сохраняется.
class AdminCubit extends Cubit<AdminState> {
  AdminCubit(this._repo) : super(const AdminState());

  final ChatRepository _repo;

  Future<void> load(String token) async {
    if (token.trim().isEmpty) {
      emit(const AdminState(
        status: AdminStatus.error,
        failure: ChatFailure(FailureKind.validation, 'Введите токен администратора'),
      ));
      return;
    }
    emit(const AdminState(status: AdminStatus.loading));
    try {
      final stats = await _repo.adminStats(token.trim());
      if (isClosed) return;
      emit(AdminState(status: AdminStatus.loaded, stats: stats));
    } on ChatFailureException catch (e) {
      if (isClosed) return;
      emit(AdminState(status: AdminStatus.error, failure: e.failure));
    }
  }
}
