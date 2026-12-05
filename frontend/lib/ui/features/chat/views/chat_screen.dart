import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/consultation_repository.dart';
import '../../../../data/repositories/voice_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../../data/services/audio_service.dart';
import '../../../../domain/models/models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/clinical_surfaces.dart';
import '../view_models/chat_view_model.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_sidebar.dart';
import 'widgets/message_bubble.dart';
import 'widgets/question_interaction_bar.dart';
import 'widgets/translation_test_dialog.dart';

const double _wideWorkspaceBreakpoint = 860.0;
const double _sidebarWidth = 312.0;
const double _contentMaxWidth = 860.0;

class ChatScreen extends StatefulWidget {
  final ChatViewModel? viewModel;
  final ConsultationRepository? consultationRepository;
  final VoiceRepository? voiceRepository;
  final AuthRepository? authRepository;
  final ApiService? apiService;
  final AudioService? audioService;

  const ChatScreen({
    super.key,
    this.viewModel,
    this.consultationRepository,
    this.voiceRepository,
    this.authRepository,
    this.apiService,
    this.audioService,
  }) : assert(
         viewModel != null ||
             (consultationRepository != null &&
                 voiceRepository != null &&
                 authRepository != null) ||
             (apiService != null && audioService != null),
         'Provide viewModel, all repositories, or both apiService and audioService.',
       );

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _composerController = TextEditingController();
  final _scrollController = ScrollController();

  late final ChatViewModel _viewModel;
  late final bool _ownsViewModel;
  int _lastMsgCount = 0;
  int _lastTailLength = 0;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? _createDefaultViewModel();
    _viewModel.addListener(_onViewModelChanged);
    unawaited(_viewModel.loadInitialData());
  }

  ChatViewModel _createDefaultViewModel() {
    if (widget.consultationRepository != null &&
        widget.voiceRepository != null &&
        widget.authRepository != null) {
      return ChatViewModel(
        consultationRepository: widget.consultationRepository!,
        voiceRepository: widget.voiceRepository!,
        authRepository: widget.authRepository!,
      );
    }
    final api = widget.apiService!;
    final audio = widget.audioService!;
    return ChatViewModel(
      consultationRepository: ConsultationRepository(apiService: api),
      voiceRepository: VoiceRepository(apiService: api, audioService: audio),
      authRepository: AuthRepository(apiService: api),
    );
  }

  void _onViewModelChanged() {
    final msgs = _viewModel.messages;
    final tailLen = msgs.isEmpty ? 0 : msgs.last.text.length;
    if (msgs.length != _lastMsgCount || tailLen != _lastTailLength) {
      _lastMsgCount = msgs.length;
      _lastTailLength = tailLen;
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    if (_ownsViewModel) {
      _viewModel.dispose();
    }
    _composerController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendFromComposer() async {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    _composerController.clear();
    await _viewModel.sendMessage(text);
  }

  Future<void> _handleLoadConsultation(
    String sid, {
    required bool closeDrawer,
  }) async {
    if (closeDrawer && mounted) {
      Navigator.of(context).pop();
    }
    final error = await _viewModel.loadConsultation(sid);
    if (error != null) {
      _showSnack(error, isError: true);
    }
  }

  Future<void> _handleDeleteConsultation(String sid) async {
    final error = await _viewModel.deleteConsultation(sid);
    if (error != null) {
      _showSnack(error, isError: true);
    }
  }

  Future<void> _handleToggleTts(ChatMessage message) async {
    final error = await _viewModel.toggleTts(message);
    if (error != null) {
      _showSnack(error, isError: true);
    }
  }

  Future<void> _handleTranscription(
    Future<({String? text, String? error})> Function() action,
  ) async {
    final result = await action();
    if (!mounted) return;
    if (result.error != null) {
      _showSnack(result.error!, isError: true);
      return;
    }
    final transcript = result.text;
    if (transcript == null) return;

    final current = _composerController.text.trim();
    _composerController.text = current.isEmpty
        ? transcript
        : '$current $transcript';
    _composerController.selection = TextSelection.collapsed(
      offset: _composerController.text.length,
    );
    setState(() {});
  }

  Future<void> _openTranslationTestDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => TranslationTestDialog(
        consultationRepository: _viewModel.consultationRepository,
        initialPreset: _viewModel.selectedPreset,
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      unawaited(
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: isError ? TextStyle(color: scheme.onError) : null,
        ),
        backgroundColor: isError ? scheme.error : null,
      ),
    );
  }

  Widget _buildSidebar({required bool closeDrawerOnSelect}) {
    return ChatSidebar(
      selectedPreset: _viewModel.selectedPreset,
      translationMode: _viewModel.translationMode,
      autoTts: _viewModel.autoTts,
      isStreaming: _viewModel.isStreaming,
      loadingHistory: _viewModel.loadingHistory,
      consultations: _viewModel.consultations,
      activeSessionId: _viewModel.sessionId,
      username: _viewModel.username,
      baseUrl: _viewModel.baseUrl,
      onNewConsultation: () {
        _viewModel.startNewConsultation();
        if (closeDrawerOnSelect) Navigator.of(context).pop();
      },
      onSelectPreset: _viewModel.selectPresetById,
      onChangeTranslationMode: (mode) {
        unawaited(_viewModel.setTranslationMode(mode));
      },
      onToggleAutoTts: (value) {
        unawaited(_viewModel.setAutoTts(value));
      },
      onOpenTranslationTest: () {
        unawaited(_openTranslationTestDialog());
      },
      onRefreshConsultations: () {
        unawaited(_viewModel.refreshConsultations());
      },
      onLoadConsultation: (sid) {
        unawaited(
          _handleLoadConsultation(sid, closeDrawer: closeDrawerOnSelect),
        );
      },
      onDeleteConsultation: (sid) {
        unawaited(_handleDeleteConsultation(sid));
      },
      onLogout: () {
        unawaited(_viewModel.logout());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= _wideWorkspaceBreakpoint;
            return Scaffold(
              appBar: isWide ? null : _buildCompactAppBar(),
              drawer: isWide
                  ? null
                  : Drawer(
                      backgroundColor: tokens.sidebarBackground,
                      child: SafeArea(
                        child: _buildSidebar(closeDrawerOnSelect: true),
                      ),
                    ),
              body: Row(
                children: [
                  if (isWide) ...[
                    FocusTraversalGroup(
                      child: SizedBox(
                        width: _sidebarWidth,
                        child: Material(
                          color: tokens.sidebarBackground,
                          child: SafeArea(
                            child: _buildSidebar(closeDrawerOnSelect: false),
                          ),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                  ],
                  Expanded(
                    child: FocusTraversalGroup(
                      child: ClinicalAmbientBackdrop(
                        child: SafeArea(
                          child: _buildMainWorkspace(showThemeToggle: isWide),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  PreferredSizeWidget _buildCompactAppBar() {
    return AppBar(
      title: const Row(
        children: [
          MediAssistBrandMark(size: 34, iconSize: 18),
          SizedBox(width: 10),
          Flexible(child: Text('MediAssist', overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        const ThemeModeCycleButton(),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'New Consultation',
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _viewModel.startNewConsultation,
          icon: const Icon(Icons.add_comment_outlined),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildMainWorkspace({required bool showThemeToggle}) {
    final showInteractionBar =
        !_viewModel.isStreaming &&
        (_viewModel.activeUiHint?.kind == 'slider' ||
            _viewModel.activeSuggestions.isNotEmpty);

    return Column(
      children: [
        _TopStatusBar(
          languageBadge: _viewModel.activeLanguageBadgeText,
          translationMode: _viewModel.translationMode,
          consultationFinished: _viewModel.consultationFinished,
          healthStatus: _viewModel.healthStatus,
          healthError: _viewModel.healthError,
          showThemeToggle: showThemeToggle,
          onRefreshHealth: () {
            unawaited(_viewModel.refreshHealth());
          },
        ),
        Expanded(child: _buildChatBody()),
        if (showInteractionBar) ...[
          const Divider(height: 1),
          QuestionInteractionBar(
            uiHint: _viewModel.activeUiHint,
            suggestions: _viewModel.activeSuggestions,
            sliderValue: _viewModel.sliderValue,
            isDisabled:
                _viewModel.isStreaming || _viewModel.consultationFinished,
            onSliderChanged: _viewModel.setSliderValue,
            onSubmitSlider: () {
              unawaited(_viewModel.submitSliderValue());
            },
            onSelectSuggestion: (suggestion) {
              unawaited(_viewModel.sendMessage(suggestion));
            },
          ),
        ],
        ChatComposer(
          controller: _composerController,
          isRecording: _viewModel.isRecording,
          isTranscribing: _viewModel.isTranscribing,
          isStreaming: _viewModel.isStreaming,
          consultationFinished: _viewModel.consultationFinished,
          onSend: () {
            unawaited(_sendFromComposer());
          },
          onToggleRecording: () {
            unawaited(_handleTranscription(_viewModel.toggleRecording));
          },
          onUploadAudio: () {
            unawaited(_handleTranscription(_viewModel.uploadAudioFile));
          },
          onStartNewConsultation: _viewModel.startNewConsultation,
          onTextChanged: () => setState(() {}),
        ),
      ],
    );
  }

  Widget _buildChatBody() {
    final messages = _viewModel.messages;
    if (messages.isEmpty) {
      return _EmptyChatState(
        isStreaming: _viewModel.isStreaming,
        onSelectChip: (presetId, text) {
          unawaited(_viewModel.startQuickConsultation(presetId, text));
        },
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final msg = messages[index];
        final isPlayingThis =
            _viewModel.isPlaying && _viewModel.activePlayingMessageId == msg.id;
        final canPlayTts =
            msg.role == ChatRoles.assistant &&
            !msg.isStreaming &&
            msg.text.isNotEmpty;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _contentMaxWidth),
            child: MessageBubble(
              key: ValueKey(msg.id),
              message: msg,
              isPlayingAudio: isPlayingThis,
              activeVoiceLabel: isPlayingThis
                  ? _viewModel.activeVoiceLabel
                  : null,
              onToggleTts: canPlayTts
                  ? () {
                      unawaited(_handleToggleTts(msg));
                    }
                  : null,
            ),
          ),
        );
      },
    );
  }
}

class _TopStatusBar extends StatelessWidget {
  final String languageBadge;
  final String translationMode;
  final bool consultationFinished;
  final HealthStatus? healthStatus;
  final String? healthError;
  final bool showThemeToggle;
  final VoidCallback onRefreshHealth;

  const _TopStatusBar({
    required this.languageBadge,
    required this.translationMode,
    required this.consultationFinished,
    required this.healthStatus,
    required this.healthError,
    required this.showThemeToggle,
    required this.onRefreshHealth,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final healthOk = healthStatus?.ok ?? false;
    final healthColors = _resolveHealthColors(scheme, healthOk);
    final healthLabel = _resolveHealthLabel(healthOk);
    final modeLabel = translationMode == TranslationModes.dual
        ? 'Dual Model'
        : 'Single Model';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        border: Border(bottom: BorderSide(color: tokens.subtleBorder)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _StatusPill(
                icon: Icons.language_rounded,
                label: languageBadge,
                semanticLabel: 'Active language: $languageBadge',
                backgroundColor: scheme.surfaceContainerHighest,
                foregroundColor: scheme.onSurface,
                borderColor: tokens.subtleBorder,
              ),
              _StatusPill(
                icon: Icons.swap_horiz_rounded,
                label: modeLabel,
                semanticLabel: 'Translation mode: $modeLabel',
                backgroundColor: scheme.surfaceContainerHighest,
                foregroundColor: scheme.onSurface,
                borderColor: tokens.subtleBorder,
              ),
              if (consultationFinished)
                _StatusPill(
                  icon: Icons.verified_outlined,
                  label: 'Completed',
                  semanticLabel: 'Consultation status: Completed',
                  backgroundColor: tokens.successContainer,
                  foregroundColor: tokens.onSuccessContainer,
                  borderColor: tokens.onSuccessContainer.withValues(
                    alpha: 0.25,
                  ),
                ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _HealthPill(
                backgroundColor: healthColors.bg,
                foregroundColor: healthColors.fg,
                label: healthLabel,
                onTap: onRefreshHealth,
              ),
              if (showThemeToggle) ...[
                const SizedBox(width: 8),
                const ThemeModeCycleButton(),
              ],
            ],
          ),
        ],
      ),
    );
  }

  ({Color bg, Color fg}) _resolveHealthColors(
    ColorScheme scheme,
    bool healthOk,
  ) {
    if (healthStatus != null) {
      return healthOk
          ? (bg: scheme.primaryContainer, fg: scheme.onPrimaryContainer)
          : (bg: scheme.tertiaryContainer, fg: scheme.onTertiaryContainer);
    }
    return healthError != null
        ? (bg: scheme.errorContainer, fg: scheme.onErrorContainer)
        : (bg: scheme.surfaceContainerHighest, fg: scheme.onSurface);
  }

  String _resolveHealthLabel(bool healthOk) {
    if (healthStatus != null) {
      return healthOk
          ? 'Models Ready'
          : 'Diag: ${healthStatus!.diagLoaded ? "OK" : "Off"}';
    }
    return healthError != null ? 'Offline' : 'Checking...';
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String semanticLabel;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: foregroundColor),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthPill extends StatelessWidget {
  final Color backgroundColor;
  final Color foregroundColor;
  final String label;
  final VoidCallback onTap;

  const _HealthPill({
    required this.backgroundColor,
    required this.foregroundColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semanticMessage = 'Server status: $label. Tap to refresh.';
    return Tooltip(
      message: semanticMessage,
      child: Semantics(
        button: true,
        label: semanticMessage,
        onTap: onTap,
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: foregroundColor.withValues(alpha: 0.28),
                  ),
                  color: backgroundColor,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: foregroundColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: foregroundColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyChatState extends StatelessWidget {
  final bool isStreaming;
  final void Function(String presetId, String text) onSelectChip;

  const _EmptyChatState({
    required this.isStreaming,
    required this.onSelectChip,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MediAssistBrandMark(size: 72, iconSize: 36),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: scheme.onSecondaryContainer.withValues(alpha: 0.16),
                  ),
                ),
                child: Text(
                  'Tunisian Derja • Arabizi • Français • English • Voice AI',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.15,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  'Start a Multilingual Clinical Consultation',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: Text(
                  'Describe your age, sex, and main symptoms in Tunisian Derja, Arabizi, Arabic MSA, French, or English. Try a quick-start example below:',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _BentoStarterGrid(
                isStreaming: isStreaming,
                onSelectChip: onSelectChip,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BentoStarterGrid extends StatelessWidget {
  final bool isStreaming;
  final void Function(String presetId, String text) onSelectChip;

  const _BentoStarterGrid({
    required this.isStreaming,
    required this.onSelectChip,
  });

  @override
  Widget build(BuildContext context) {
    const chips = ChatViewModel.quickStartChips;
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= 560;
        if (!twoColumns) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < chips.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _QuickStartBentoCard(
                  chip: chips[i],
                  isStreaming: isStreaming,
                  onTap: () => onSelectChip(chips[i].presetId, chips[i].text),
                ),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < chips.length; i += 2) {
          final first = chips[i];
          final second = i + 1 < chips.length ? chips[i + 1] : null;
          if (i > 0) {
            rows.add(const SizedBox(height: 12));
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _QuickStartBentoCard(
                      chip: first,
                      isStreaming: isStreaming,
                      onTap: () => onSelectChip(first.presetId, first.text),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: second == null
                        ? const SizedBox.shrink()
                        : _QuickStartBentoCard(
                            chip: second,
                            isStreaming: isStreaming,
                            onTap: () =>
                                onSelectChip(second.presetId, second.text),
                          ),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(children: rows);
      },
    );
  }
}

class _QuickStartBentoCard extends StatelessWidget {
  final QuickStartChip chip;
  final bool isStreaming;
  final VoidCallback onTap;

  const _QuickStartBentoCard({
    required this.chip,
    required this.isStreaming,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isRtl = containsArabic(chip.text);

    return Semantics(
      button: true,
      enabled: !isStreaming,
      label: 'Quick-start example: ${chip.text}',
      hint: 'Starts a consultation with this text',
      onTap: isStreaming ? null : onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 84),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.subtleBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: Key('starter_chip_${chip.presetId}'),
              onTap: isStreaming ? null : onTap,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              chip.label,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.north_east_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Directionality(
                      textDirection: isRtl
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: Text(
                        chip.text,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
