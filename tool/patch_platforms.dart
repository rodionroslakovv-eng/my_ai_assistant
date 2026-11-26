// Добавляет в сгенерированные `flutter create` платформенные файлы всё, что нужно приложению:
// разрешения Android (интернет, микрофон), доступ к http-серверу в разработке,
// строки-пояснения iOS для камеры, галереи, микрофона и распознавания речи.
//
// Запуск из корня проекта:  dart run tool/patch_platforms.dart
// Скрипт можно запускать повторно: уже добавленное он пропускает.
import 'dart:io';

void main() {
  _patchAndroid();
  _patchIos();
}

void _patchAndroid() {
  final file = File('android/app/src/main/AndroidManifest.xml');
  if (!file.existsSync()) {
    stderr.writeln('Нет ${file.path}. Сначала выполните: flutter create . --project-name my_ai_assistant');
    return;
  }
  var xml = file.readAsStringSync();

  const permissions = [
    '<uses-permission android:name="android.permission.INTERNET"/>',
    '<uses-permission android:name="android.permission.RECORD_AUDIO"/>',
  ];
  for (final p in permissions.reversed) {
    if (!xml.contains(p)) {
      xml = xml.replaceFirst('<application', '$p\n    <application');
    }
  }

  // http://10.0.2.2:3000 — открытый HTTP. Для продакшена включите HTTPS и уберите этот флаг.
  if (!xml.contains('usesCleartextTraffic')) {
    xml = xml.replaceFirst('<application', '<application android:usesCleartextTraffic="true"');
  }

  // Нужен для speech_to_text на Android 11+.
  if (!xml.contains('android.speech.RecognitionService')) {
    const queries = '''
    <queries>
        <intent>
            <action android:name="android.speech.RecognitionService"/>
        </intent>
    </queries>
''';
    xml = xml.replaceFirst('</manifest>', '$queries</manifest>');
  }
  file.writeAsStringSync(xml);
  stdout.writeln('AndroidManifest.xml обновлён');
}

void _patchIos() {
  final file = File('ios/Runner/Info.plist');
  if (!file.existsSync()) return;
  var plist = file.readAsStringSync();
  const keys = {
    'NSCameraUsageDescription': 'Камера нужна, чтобы задавать вопросы по фотографиям',
    'NSPhotoLibraryUsageDescription': 'Галерея нужна, чтобы выбрать фото для вопроса',
    'NSMicrophoneUsageDescription': 'Микрофон нужен для голосового ввода',
    'NSSpeechRecognitionUsageDescription': 'Распознавание речи нужно для голосового ввода',
  };
  keys.forEach((k, v) {
    if (!plist.contains(k)) {
      plist = plist.replaceFirst('</dict>', '\t<key>$k</key>\n\t<string>$v</string>\n</dict>');
    }
  });
  file.writeAsStringSync(plist);
  stdout.writeln('Info.plist обновлён');
}
