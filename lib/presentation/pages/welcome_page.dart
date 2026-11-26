import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'chat_page.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  static const _features = [
    (Icons.bolt_rounded, 'Ответы в реальном времени'),
    (Icons.history_rounded, 'История диалогов сохраняется'),
    (Icons.theater_comedy_outlined, 'Роли: преподаватель, программист, переводчик…'),
    (Icons.image_outlined, 'Вопросы по фотографиям и голосовой ввод'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Container(
                width: 104,
                height: 104,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [AppColors.blue, AppColors.green],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(Icons.smart_toy_rounded, size: 56, color: Colors.white),
              ),
              const SizedBox(height: 24),
              Text(
                'Мой AI-помощник',
                key: const Key('appTitle'),
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Задавайте вопросы искусственному интеллекту и продолжайте разговоры в любой момент',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 28),
              for (final f in _features)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(f.$1, color: AppColors.blue),
                      const SizedBox(width: 14),
                      Expanded(child: Text(f.$2)),
                    ],
                  ),
                ),
              const Spacer(flex: 3),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('startChat'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: AppColors.blueDark,
                  ),
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(builder: (_) => const ChatPage()),
                  ),
                  child: const Text('Начать общение', style: TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
