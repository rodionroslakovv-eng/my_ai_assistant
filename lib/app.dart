import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'presentation/pages/welcome_page.dart';

class MyAiAssistantApp extends StatelessWidget {
  const MyAiAssistantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Мой AI-помощник',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const WelcomePage(),
    );
  }
}
