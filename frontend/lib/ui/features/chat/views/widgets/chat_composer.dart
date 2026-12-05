import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';

const double _composerMaxWidth = 860.0;

class ChatComposer extends StatelessWidget {
  final TextEditingController controller;
  final bool isRecording;
  final bool isTranscribing;
  final bool isStreaming;
  final bool consultationFinished;
  final VoidCallback onSend;
  final VoidCallback onToggleRecording;
  final VoidCallback onUploadAudio;
  final VoidCallback onStartNewConsultation;
  final VoidCallback onTextChanged;

  const ChatComposer({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.isTranscribing,
    required this.isStreaming,
    required this.consultationFinished,
    required this.onSend,
    required this.onToggleRecording,
    required this.onUploadAudio,
    required this.onStartNewConsultation,
    required this.onTextChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textIsArabic = containsArabic(controller.text);
    final disabled = isStreaming || consultationFinished;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _composerMaxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isRecording) _RecordingBanner(scheme: scheme),
              if (isTranscribing)
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: 'Transcribing audio',
                  excludeSemantics: true,
                  child: const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        semanticsLabel: 'Transcribing audio',
                      ),
                    ),
                  ),
                ),
              if (consultationFinished)
                _CompletedBanner(
                  onStartNewConsultation: onStartNewConsultation,
                ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: tokens.cardBackground,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: tokens.subtleBorder, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.24 : 0.06,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _MicButton(
                      scheme: scheme,
                      isRecording: isRecording,
                      disabled: disabled || isTranscribing,
                      onPressed: onToggleRecording,
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      key: const Key('upload_audio_button'),
                      tooltip: 'Upload audio file',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: disabled || isTranscribing || isRecording
                          ? null
                          : onUploadAudio,
                      icon: const Icon(Icons.audio_file_outlined),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ComposerTextField(
                        controller: controller,
                        disabled: disabled,
                        consultationFinished: consultationFinished,
                        textIsArabic: textIsArabic,
                        onSend: onSend,
                        onTextChanged: onTextChanged,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SendButton(
                      disabled: disabled || controller.text.trim().isEmpty,
                      isStreaming: isStreaming,
                      onSend: onSend,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordingBanner extends StatelessWidget {
  final ColorScheme scheme;

  const _RecordingBanner({required this.scheme});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.mic_rounded, size: 16, color: scheme.onErrorContainer),
              const SizedBox(width: 6),
              Text(
                'Recording audio... Tap mic to stop & transcribe',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompletedBanner extends StatelessWidget {
  final VoidCallback onStartNewConsultation;

  const _CompletedBanner({required this.onStartNewConsultation});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.subtleBorder),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'Consultation completed.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextButton.icon(
              onPressed: onStartNewConsultation,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Start New Consultation'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MicButton extends StatelessWidget {
  final ColorScheme scheme;
  final bool isRecording;
  final bool disabled;
  final VoidCallback onPressed;

  const _MicButton({
    required this.scheme,
    required this.isRecording,
    required this.disabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      key: const Key('mic_button'),
      tooltip: isRecording ? 'Stop recording' : 'Record voice (STT)',
      onPressed: disabled ? null : onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: isRecording ? scheme.error : null,
        foregroundColor: isRecording ? scheme.onError : null,
      ),
      icon: Icon(isRecording ? Icons.stop_rounded : Icons.mic_rounded),
    );
  }
}

class _ComposerTextField extends StatelessWidget {
  final TextEditingController controller;
  final bool disabled;
  final bool consultationFinished;
  final bool textIsArabic;
  final VoidCallback onSend;
  final VoidCallback onTextChanged;

  const _ComposerTextField({
    required this.controller,
    required this.disabled,
    required this.consultationFinished,
    required this.textIsArabic,
    required this.onSend,
    required this.onTextChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        final isEnter =
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter;
        if (event is KeyDownEvent &&
            isEnter &&
            !HardwareKeyboard.instance.isShiftPressed &&
            !disabled) {
          onSend();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        key: const Key('composer_text_field'),
        controller: controller,
        enabled: !disabled,
        minLines: 1,
        maxLines: 5,
        textDirection: textIsArabic ? TextDirection.rtl : TextDirection.ltr,
        textInputAction: TextInputAction.newline,
        onChanged: (_) => onTextChanged(),
        decoration: InputDecoration(
          hintText: consultationFinished
              ? 'Consultation finished — start a new one'
              : 'Describe symptoms in Derja, Arabizi, FR, or EN...',
          hintStyle: TextStyle(color: scheme.onSurfaceVariant),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 12,
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool disabled;
  final bool isStreaming;
  final VoidCallback onSend;

  const _SendButton({
    required this.disabled,
    required this.isStreaming,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final label = isStreaming ? 'Sending message' : 'Send message';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: !disabled,
        label: label,
        onTap: disabled ? null : onSend,
        excludeSemantics: true,
        child: FilledButton(
          key: const Key('send_button'),
          onPressed: disabled ? null : onSend,
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: isStreaming
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded),
        ),
      ),
    );
  }
}
