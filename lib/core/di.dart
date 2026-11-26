import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/chat_api.dart';
import '../data/chat_repository.dart';
import '../services/voice_input.dart';
import 'app_config.dart';
import 'client_id.dart';

final GetIt getIt = GetIt.instance;

/// Регистрация зависимостей. Параметры нужны тестам, чтобы подставить подделки.
Future<void> configureDependencies({
  SharedPreferences? preferences,
  ChatRepository? repository,
  VoiceInput? voice,
}) async {
  final prefs = preferences ?? await SharedPreferences.getInstance();
  getIt.registerSingleton<SharedPreferences>(prefs);
  getIt.registerSingleton<ClientIdProvider>(ClientIdProvider(prefs));

  getIt.registerLazySingleton<Dio>(() {
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: AppConfig.connectTimeout,
        receiveTimeout: AppConfig.receiveTimeout,
        headers: {'content-type': 'application/json'},
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers['x-client-id'] = getIt<ClientIdProvider>().get();
          handler.next(options);
        },
      ),
    );
    return dio;
  });

  getIt.registerLazySingleton<ChatRepository>(
    () => repository ?? ChatRepositoryImpl(ChatApi(getIt<Dio>())),
  );
  getIt.registerLazySingleton<VoiceInput>(() => voice ?? SpeechVoiceInput());
}

Future<void> resetDependencies() => getIt.reset();
