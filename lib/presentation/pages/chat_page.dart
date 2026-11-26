import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_config.dart';
import '../../core/di.dart';
import '../../core/theme.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';
import '../../services/voice_input.dart';
import '../cubit/chat_cubit.dart';
import '../widgets/failure_banner.dart';
import '../widgets/message_bubble.dart';
import '../widgets/state_views.dart';
import '../widgets/typing_indicator.dart';
import 'history_page.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => ChatCubit(getIt<ChatRepository>()),
      child: const _ChatView(),
    );
  }
}

class _ChatView extends StatefulWidget {
  const _ChatView();

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> {
  final _controller = TextEditingController();
  Uint8List? _imageBytes;
  String? _imageDataUrl;
  bool _listening = false;
  String _textBeforeVoice = '';

  @override
  void dispose() {
    if (_listening) getIt<VoiceInput>().stop();
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    context.read<ChatCubit>().send(
          _controller.text,
          imageDataUrl: _imageDataUrl,
          imageBytes: _imageBytes,
        );
  }

  /// Вызывается после успешной отправки: очищаем поле и вложение.
  void _clearComposer() {
    _controller.clear();
    setState(() {
      _imageBytes = null;
      _imageDataUrl = null;
    });
  }

  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Сделать фото'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 3 * 1024 * 1024) {
        _snack('Изображение слишком большое (максимум 3 МБ)');
        return;
      }
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _imageDataUrl = 'data:${_mimeOf(file.path)};base64,${base64Encode(bytes)}';
      });
    } catch (_) {
      _snack('Не удалось получить изображение');
    }
  }

  String _mimeOf(String path) {
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    if (p.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  Future<void> _toggleVoice() async {
    final voice = getIt<VoiceInput>();
    if (_listening) {
      await voice.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    _textBeforeVoice = _controller.text;
    final ok = await voice.start((text, isFinal) {
      if (!mounted) return;
      final prefix = _textBeforeVoice.isEmpty ? '' : '$_textBeforeVoice ';
      _controller.value = TextEditingValue(
        text: '$prefix$text',
        selection: TextSelection.collapsed(offset: prefix.length + text.length),
      );
      if (isFinal) setState(() => _listening = false);
    });
    if (!mounted) return;
    if (ok) {
      setState(() => _listening = true);
    } else {
      _snack('Распознавание речи недоступно. Проверьте разрешение на микрофон');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openHistory() async {
    final cubit = context.read<ChatCubit>();
    final result = await Navigator.of(context).push<HistoryResult>(
      MaterialPageRoute(
        builder: (_) => HistoryPage(
          currentConversationId: cubit.state.conversationId,
          onDeleted: (id) {
            if (id == cubit.state.conversationId) cubit.startNew();
          },
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result.conversationId == null) {
      await cubit.startNew();
    } else {
      await cubit.open(result.conversationId!);
    }
    if (mounted) _clearComposer();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ChatCubit, ChatState>(
      listenWhen: (p, c) => c.sentCount > p.sentCount,
      listener: (_, __) => _clearComposer(),
      child: Scaffold(
        appBar: AppBar(
          title: BlocBuilder<ChatCubit, ChatState>(
            buildWhen: (p, c) => p.roleId != c.roleId,
            builder: (context, state) {
              final role = roleById(state.roleId);
              return PopupMenuButton<String>(
                key: const Key('rolePicker'),
                tooltip: 'Роль помощника',
                onSelected: context.read<ChatCubit>().selectRole,
                itemBuilder: (_) => [
                  for (final r in kRoles)
                    CheckedPopupMenuItem<String>(
                      value: r.id,
                      checked: r.id == state.roleId,
                      child: Text('${r.icon}  ${r.title}'),
                    ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${role.icon} ${role.title}'),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              );
            },
          ),
          actions: [
            IconButton(
              key: const Key('newChat'),
              tooltip: 'Новый чат',
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: () async {
                await context.read<ChatCubit>().startNew();
                if (mounted) _clearComposer();
              },
            ),
            IconButton(
              key: const Key('openHistory'),
              tooltip: 'История чатов',
              icon: const Icon(Icons.history),
              onPressed: _openHistory,
            ),
            BlocBuilder<ChatCubit, ChatState>(
              buildWhen: (p, c) => p.streaming != c.streaming,
              builder: (context, state) => PopupMenuButton<bool>(
                tooltip: 'Настройки ответа',
                onSelected: context.read<ChatCubit>().setStreaming,
                itemBuilder: (_) => [
                  CheckedPopupMenuItem<bool>(
                    value: !state.streaming,
                    checked: state.streaming,
                    child: const Text('Потоковый ответ'),
                  ),
                ],
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            const Expanded(child: _MessagesArea()),
            const _FailureArea(),
            _composer(context),
          ],
        ),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        color: AppColors.panel2,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_imageBytes != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 8),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(_imageBytes!, height: 64, width: 64, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: -8,
                        right: -8,
                        child: InkWell(
                          key: const Key('removeImage'),
                          onTap: () => setState(() {
                            _imageBytes = null;
                            _imageDataUrl = null;
                          }),
                          child: const CircleAvatar(
                            radius: 10,
                            backgroundColor: AppColors.red,
                            child: Icon(Icons.close, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            BlocBuilder<ChatCubit, ChatState>(
              buildWhen: (p, c) => p.isSending != c.isSending || p.isLoadingHistory != c.isLoadingHistory,
              builder: (context, state) {
                final busy = state.isSending || state.isLoadingHistory;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      key: const Key('attachImage'),
                      tooltip: 'Прикрепить фото',
                      onPressed: busy ? null : _pickImage,
                      icon: const Icon(Icons.image_outlined),
                    ),
                    IconButton(
                      key: const Key('voiceInput'),
                      tooltip: _listening ? 'Остановить запись' : 'Голосовой ввод',
                      onPressed: busy ? null : _toggleVoice,
                      icon: Icon(
                        _listening ? Icons.stop_circle : Icons.mic_none,
                        color: _listening ? AppColors.red : null,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        key: const Key('messageField'),
                        controller: _controller,
                        readOnly: busy,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(AppConfig.maxMessageChars),
                        ],
                        decoration: const InputDecoration(hintText: 'Напишите сообщение…'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        final canSend = !busy && value.text.trim().isNotEmpty;
                        return IconButton.filled(
                          key: const Key('sendButton'),
                          tooltip: 'Отправить',
                          style: IconButton.styleFrom(backgroundColor: AppColors.blueDark),
                          onPressed: canSend ? _send : null,
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Список сообщений либо состояние Loading / Empty / Error для всего экрана.
class _MessagesArea extends StatelessWidget {
  const _MessagesArea();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        if (state.isLoadingHistory) {
          return const LoadingView(label: 'Загружаю историю…');
        }
        if (state.isEmpty && state.phase == ChatPhase.failure && state.retryAction == RetryAction.load) {
          return ErrorView(
            failure: state.failure!,
            onRetry: context.read<ChatCubit>().retry,
          );
        }
        if (state.isEmpty && !state.isSending) {
          final role = roleById(state.roleId);
          return MessageView(
            key: const Key('emptyChat'),
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Сообщений пока нет',
            subtitle: 'Роль: ${role.title}. Напишите первый вопрос, чтобы начать диалог',
          );
        }
        final typing = state.showTyping;
        final count = state.messages.length + (typing ? 1 : 0);
        return ListView.builder(
          key: const Key('messagesList'),
          reverse: true, // новые сообщения внизу, прокрутка истории — вверх
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          itemCount: count,
          itemBuilder: (context, index) {
            if (typing && index == 0) return const TypingIndicator();
            final i = state.messages.length - 1 - (typing ? index - 1 : index);
            return MessageBubble(
              key: ValueKey(state.messages[i].id),
              message: state.messages[i],
            );
          },
        );
      },
    );
  }
}

class _FailureArea extends StatelessWidget {
  const _FailureArea();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChatCubit, ChatState>(
      buildWhen: (p, c) => p.failure != c.failure || p.phase != c.phase || p.isEmpty != c.isEmpty,
      builder: (context, state) {
        final f = state.failure;
        if (f == null || state.phase != ChatPhase.failure) return const SizedBox.shrink();
        // Ошибка загрузки истории пустого чата показана на весь экран.
        if (state.retryAction == RetryAction.load && state.isEmpty) return const SizedBox.shrink();
        final cubit = context.read<ChatCubit>();
        return FailureBanner(
          failure: f,
          onRetry: f.retryable ? cubit.retry : null,
          onDismiss: cubit.dismissFailure,
        );
      },
    );
  }
}
