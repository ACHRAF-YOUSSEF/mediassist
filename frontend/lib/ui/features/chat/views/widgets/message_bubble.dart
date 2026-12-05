import 'package:flutter/material.dart';

import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/clinical_surfaces.dart';
import 'final_diagnosis_card.dart';

class MessageBubble extends StatefulWidget {
  final ChatMessage message;
  final bool isPlayingAudio;
  final String? activeVoiceLabel;
  final VoidCallback? onToggleTts;

  const MessageBubble({
    super.key,
    required this.message,
    this.isPlayingAudio = false,
    this.activeVoiceLabel,
    this.onToggleTts,
  });

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _showEnDebug = false;

  bool get _hasFinalCard {
    final msg = widget.message;
    return msg.isFinal &&
        (msg.diagnoses.isNotEmpty ||
            msg.primaryDiagnosis != null ||
            msg.report != null);
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message;
    final isUser = msg.role == ChatRoles.user;
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasDebugInfo =
        (msg.textEn != null && msg.textEn!.trim().isNotEmpty) ||
        msg.warnings.isNotEmpty;
    final maxWidth = isUser ? 640.0 : (_hasFinalCard ? 740.0 : 680.0);

    return Semantics(
      container: true,
      label: isUser ? 'Patient message' : 'MediAssist message',
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 7),
            padding: const EdgeInsets.all(16),
            decoration: _bubbleDecoration(scheme, tokens, isUser, isDark),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _RoleHeader(isUser: isUser),
                const SizedBox(height: 8),
                if (msg.isStreaming && msg.stageLabel != null)
                  _StreamingIndicator(
                    stageLabel: msg.stageLabel!,
                    hasText: msg.text.isNotEmpty,
                  ),
                _buildBody(context, scheme, isUser),
                if (hasDebugInfo || widget.onToggleTts != null) ...[
                  const SizedBox(height: 10),
                  _buildActions(context, scheme, tokens, hasDebugInfo),
                ],
                if (_showEnDebug && hasDebugInfo) ...[
                  const SizedBox(height: 10),
                  _DebugInfoBox(message: msg, tokens: tokens),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _bubbleDecoration(
    ColorScheme scheme,
    MediAssistColors tokens,
    bool isUser,
    bool isDark,
  ) {
    return BoxDecoration(
      color: isUser ? scheme.primaryContainer : tokens.cardBackground,
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(isUser ? 20 : 6),
        topRight: const Radius.circular(20),
        bottomLeft: const Radius.circular(20),
        bottomRight: Radius.circular(isUser ? 6 : 20),
      ),
      border: isUser ? null : Border.all(color: tokens.subtleBorder),
      boxShadow: [
        BoxShadow(
          color: isUser
              ? scheme.primary.withValues(alpha: isDark ? 0.18 : 0.08)
              : scheme.shadow.withValues(alpha: isDark ? 0.24 : 0.06),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, ColorScheme scheme, bool isUser) {
    final msg = widget.message;
    if (_hasFinalCard) {
      final effectiveDiagnoses = msg.diagnoses.isNotEmpty
          ? msg.diagnoses
          : (msg.report?.topDiagnoses ??
                (msg.primaryDiagnosis != null
                    ? [msg.primaryDiagnosis!]
                    : const <DiagnosisItem>[]));
      return FinalDiagnosisCard(
        diagnoses: effectiveDiagnoses,
        rawText: msg.text,
        primaryDiagnosis: msg.primaryDiagnosis,
        report: msg.report,
      );
    }
    if (msg.text.isEmpty) {
      return const SizedBox.shrink();
    }
    final isRtl = containsArabic(msg.text);
    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: SelectableText(
        msg.text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: isUser ? scheme.onPrimaryContainer : scheme.onSurface,
          height: 1.48,
        ),
      ),
    );
  }

  Widget _buildActions(
    BuildContext context,
    ColorScheme scheme,
    MediAssistColors tokens,
    bool hasDebugInfo,
  ) {
    final msg = widget.message;
    void toggleDebug() => setState(() => _showEnDebug = !_showEnDebug);

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasDebugInfo)
          Semantics(
            button: true,
            toggled: _showEnDebug,
            label: _showEnDebug
                ? 'Hide English translation and warnings'
                : 'Show English translation and warnings',
            onTap: toggleDebug,
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: ActionChip(
                key: Key('en_debug_pill_${msg.id}'),
                avatar: Icon(
                  _showEnDebug
                      ? Icons.visibility_off_outlined
                      : Icons.translate_rounded,
                  size: 16,
                  color: _showEnDebug
                      ? scheme.onPrimaryContainer
                      : scheme.primary,
                ),
                backgroundColor: _showEnDebug
                    ? scheme.primaryContainer
                    : tokens.canvasBackground,
                side: BorderSide(
                  color: _showEnDebug
                      ? scheme.primary.withValues(alpha: 0.45)
                      : tokens.subtleBorder,
                ),
                label: Text(
                  _showEnDebug ? '[EN] Hide' : '[EN]',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: _showEnDebug
                        ? scheme.onPrimaryContainer
                        : scheme.onSurface,
                  ),
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                onPressed: toggleDebug,
              ),
            ),
          ),
        if (widget.onToggleTts != null)
          Semantics(
            toggled: widget.isPlayingAudio,
            child: IconButton.filledTonal(
              key: Key('tts_button_${msg.id}'),
              tooltip: widget.isPlayingAudio ? 'Stop audio' : 'Listen (TTS)',
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: const Size(48, 48),
                backgroundColor: widget.isPlayingAudio
                    ? scheme.primaryContainer
                    : null,
                foregroundColor: widget.isPlayingAudio
                    ? scheme.onPrimaryContainer
                    : null,
              ),
              onPressed: widget.onToggleTts,
              icon: Icon(
                widget.isPlayingAudio
                    ? Icons.stop_circle_outlined
                    : Icons.volume_up_rounded,
                size: 19,
              ),
            ),
          ),
        if (widget.isPlayingAudio && widget.activeVoiceLabel != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  size: 15,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.activeVoiceLabel!,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RoleHeader extends StatelessWidget {
  final bool isUser;

  const _RoleHeader({required this.isUser});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (isUser) {
      return ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.person_outline_rounded,
              size: 15,
              color: scheme.onPrimaryContainer,
            ),
            const SizedBox(width: 5),
            Text(
              'You',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      );
    }

    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MediAssistBrandMark(size: 26, iconSize: 14),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'MediAssist AI',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.15,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StreamingIndicator extends StatelessWidget {
  final String stageLabel;
  final bool hasText;

  const _StreamingIndicator({required this.stageLabel, required this.hasText});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: EdgeInsets.only(bottom: hasText ? 10 : 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    stageLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DebugInfoBox extends StatelessWidget {
  final ChatMessage message;
  final MediAssistColors tokens;

  const _DebugInfoBox({required this.message, required this.tokens});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasTextEn =
        message.textEn != null && message.textEn!.trim().isNotEmpty;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.subtleBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.translate_rounded,
                  size: 15,
                  color: scheme.onSurface,
                ),
                const SizedBox(width: 6),
                Text(
                  'Clinical Translation Inspector',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            if (hasTextEn) ...[
              const SizedBox(height: 8),
              SelectableText(
                'EN: ${message.textEn!}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  height: 1.4,
                ),
              ),
            ],
            if (message.warnings.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: scheme.onErrorContainer,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Warnings: ${message.warnings.join(', ')}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
