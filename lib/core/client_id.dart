import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Анонимный идентификатор устройства: по нему backend разделяет истории
/// разных пользователей. Создаётся один раз и хранится локально.
class ClientIdProvider {
  ClientIdProvider(this._prefs);

  static const _key = 'client_id';
  final SharedPreferences _prefs;

  String get() {
    final existing = _prefs.getString(_key);
    if (existing != null && existing.length >= 8) return existing;
    final rnd = Random.secure();
    final id = 'c${List.generate(24, (_) => rnd.nextInt(16).toRadixString(16)).join()}';
    _prefs.setString(_key, id);
    return id;
  }
}
