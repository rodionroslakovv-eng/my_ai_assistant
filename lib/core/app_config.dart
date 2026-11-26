/// Настройки сборки. Адрес backend задаётся при запуске:
/// `flutter run --dart-define=API_BASE_URL=http://192.168.1.10:3000`
///
/// Ключа OpenAI в приложении нет и быть не должно — он хранится только на сервере.
class AppConfig {
  const AppConfig._();

  /// 10.0.2.2 — адрес компьютера из Android-эмулятора.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );

  static const Duration connectTimeout = Duration(seconds: 10);

  /// Должен быть больше серверного таймаута OpenAI (30 с), иначе клиент
  /// сдастся раньше, чем сервер вернёт понятную ошибку.
  static const Duration receiveTimeout = Duration(seconds: 60);

  static const int maxMessageChars = 4000;
}
