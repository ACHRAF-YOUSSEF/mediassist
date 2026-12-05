import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/consultation_repository.dart';
import '../../../../data/repositories/voice_repository.dart';
import '../../../../domain/models/models.dart';

typedef QuickStartChip = ({String label, String text, String presetId});

class _SseRunState {
  final String userMsgId;
  final String assistantMsgId;
  final StringBuffer streamedBuffer = StringBuffer();
  String? rawDiagnosisEn;
  bool completed = false;

  _SseRunState({required this.userMsgId, required this.assistantMsgId});
}

class ChatViewModel extends ChangeNotifier {
  static const List<QuickStartChip> quickStartChips = [
    (
      label: '🇹🇳 Derja (AR)',
      text: 'عندي سخانة ووجيعة في راسي من يومين',
      presetId: 'ar_tn',
    ),
    (
      label: '🇹🇳 Arabizi',
      text: '3andi s5ana w rassi yoja3ni barcha men youmin',
      presetId: 'arabizi_tn',
    ),
    (
      label: '🇫🇷 Français',
      text: "J'ai de la fièvre et mal à la tête depuis 2 jours",
      presetId: 'fr',
    ),
    (
      label: '🇬🇧 English',
      text: 'I am a 30yo male with fever and headache for 2 days',
      presetId: 'en',
    ),
  ];

  final ConsultationRepository _consultationRepository;
  final VoiceRepository _voiceRepository;
  final AuthRepository _authRepository;

  LanguagePreset _selectedPreset = LanguagePreset.presets.first;
  String? _sessionId;
  String? _detectedLanguage;
  String? _detectedDialect;
  bool _consultationFinished = false;

  final List<ChatMessage> _messages = <ChatMessage>[];
  List<ConsultationSummary> _consultations = const [];
  bool _loadingHistory = false;
  bool _isStreaming = false;
  bool _isTranscribing = false;
  double _sliderValue = 5.0;
  HealthStatus? _healthStatus;
  String? _healthError;

  StreamSubscription<SseEvent>? _sseSub;
  int _msgSeq = 0;
  bool _disposed = false;

  ChatViewModel({
    required this._consultationRepository,
    required this._voiceRepository,
    required this._authRepository,
  }) {
    _voiceRepository.listenable.addListener(_onDependencyChanged);
    _consultationRepository.listenable.addListener(_onDependencyChanged);
    _authRepository.authListenable.addListener(_onDependencyChanged);
  }

  ConsultationRepository get consultationRepository => _consultationRepository;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  List<ConsultationSummary> get consultations =>
      List.unmodifiable(_consultations);
  LanguagePreset get selectedPreset => _selectedPreset;
  String? get sessionId => _sessionId;
  String? get detectedLanguage => _detectedLanguage;
  String? get detectedDialect => _detectedDialect;
  bool get consultationFinished => _consultationFinished;
  bool get loadingHistory => _loadingHistory;
  bool get isStreaming => _isStreaming;
  bool get isTranscribing => _isTranscribing;
  double get sliderValue => _sliderValue;
  HealthStatus? get healthStatus => _healthStatus;
  String? get healthError => _healthError;

  List<String> get activeSuggestions {
    if (_isStreaming || _consultationFinished || _messages.isEmpty) {
      return const [];
    }
    final last = _messages.last;
    if (last.role != ChatRoles.assistant) {
      return const [];
    }
    return last.suggestions;
  }

  QuestionUiHint? get activeUiHint {
    if (_isStreaming || _consultationFinished || _messages.isEmpty) {
      return null;
    }
    final last = _messages.last;
    if (last.role != ChatRoles.assistant) {
      return null;
    }
    return last.uiHint;
  }

  void setSliderValue(double v) {
    final hint = activeUiHint;
    final min = (hint?.minVal ?? 0).toDouble();
    final max = (hint?.maxVal ?? 10).toDouble();
    final clamped = v.clamp(min, max).toDouble();
    if (_sliderValue == clamped) return;
    _sliderValue = clamped;
    _safeNotify();
  }

  Future<void> submitSliderValue() =>
      sendMessage(_sliderValue.round().toString());

  String get username => _authRepository.user?.username ?? 'User';
  String get baseUrl => _authRepository.baseUrl;
  String get translationMode => _consultationRepository.translationMode;
  bool get autoTts => _voiceRepository.autoTts;
  bool get isRecording => _voiceRepository.isRecording;
  bool get isPlaying => _voiceRepository.isPlaying;
  String? get activePlayingMessageId => _voiceRepository.activePlayingMessageId;
  String? get activeVoiceLabel => _voiceRepository.activeVoiceLabel;

  String get activeLanguageBadgeText {
    final code = _detectedLanguage ?? _selectedPreset.language;
    final dialect = _detectedDialect ?? _selectedPreset.dialect;
    if (dialect != null && dialect.isNotEmpty) {
      return '$code / $dialect'.toUpperCase();
    }
    return code.toUpperCase();
  }

  void _onDependencyChanged() {
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  String _nextId(String prefix) => '${prefix}_${++_msgSeq}';

  Future<void> loadInitialData() async {
    await Future.wait([refreshHealth(), refreshConsultations()]);
  }

  Future<void> refreshHealth() async {
    try {
      final status = await _authRepository.checkHealth();
      _healthStatus = status;
      _healthError = status.error;
    } catch (e) {
      _healthStatus = null;
      _healthError = e.toString();
    }
    _safeNotify();
  }

  Future<void> refreshConsultations() async {
    _loadingHistory = true;
    _safeNotify();
    try {
      _consultations = await _consultationRepository.listConsultations();
    } catch (_) {
      // Keep current list on transient failure.
    } finally {
      _loadingHistory = false;
      _safeNotify();
    }
  }

  void selectPresetById(String id) {
    if (_isStreaming) return;
    _selectedPreset = LanguagePreset.byId(id);
    _safeNotify();
  }

  Future<void> setTranslationMode(String mode) =>
      _consultationRepository.setTranslationMode(mode);

  Future<void> setAutoTts(bool value) => _voiceRepository.setAutoTts(value);

  void startNewConsultation() {
    unawaited(_sseSub?.cancel());
    _sseSub = null;
    unawaited(_voiceRepository.stopPlayback());
    _sessionId = null;
    _detectedLanguage = null;
    _detectedDialect = null;
    _consultationFinished = false;
    _isStreaming = false;
    _sliderValue = 5.0;
    _messages.clear();
    _safeNotify();
  }

  Future<String?> loadConsultation(String sid) async {
    await _sseSub?.cancel();
    _sseSub = null;
    await _voiceRepository.stopPlayback();
    try {
      final detail = await _consultationRepository.getConsultation(sid);
      _sessionId = detail.sessionId;
      _detectedLanguage = detail.language;
      _detectedDialect = detail.dialect;
      _selectedPreset = LanguagePreset.match(detail.language, detail.dialect);
      _consultationFinished = detail.finished;
      _isStreaming = false;
      _messages
        ..clear()
        ..addAll(detail.transcript);
      final hint = activeUiHint;
      _sliderValue = hint != null && hint.kind == 'slider'
          ? hint.initial.toDouble()
          : 5.0;
      _safeNotify();
      await _consultationRepository.setTranslationMode(detail.translationMode);
      return null;
    } catch (e) {
      return 'Could not load consultation: $e';
    }
  }

  Future<String?> deleteConsultation(String sid) async {
    try {
      await _consultationRepository.deleteConsultation(sid);
      _consultations = _consultations.where((c) => c.id != sid).toList();
      if (_sessionId == sid) {
        _sessionId = null;
        _messages.clear();
        _consultationFinished = false;
        _sliderValue = 5.0;
      }
      _safeNotify();
      return null;
    } catch (e) {
      return 'Delete failed: $e';
    }
  }

  Future<void> startQuickConsultation(String presetId, String text) async {
    selectPresetById(presetId);
    await sendMessage(text);
  }

  Future<void> sendMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _isStreaming || _consultationFinished) return;

    final userMsgId = _nextId('user');
    final assistantMsgId = _nextId('asst');
    final runState = _SseRunState(
      userMsgId: userMsgId,
      assistantMsgId: assistantMsgId,
    );

    _isStreaming = true;
    _messages.add(ChatMessage(id: userMsgId, role: ChatRoles.user, text: text));
    _messages.add(
      ChatMessage(
        id: assistantMsgId,
        role: ChatRoles.assistant,
        text: '',
        stageLabel: 'Connecting...',
        isStreaming: true,
      ),
    );
    _safeNotify();

    final stream = _openConsultStream(text);
    final completer = Completer<void>();

    await _sseSub?.cancel();
    _sseSub = stream.listen(
      (evt) => _handleSseEvent(evt, runState),
      onError: (Object error) {
        _handleStreamFailure(runState, error);
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (!runState.completed && !_disposed) {
          _finalizeUnexpectedEnd(runState);
        }
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    await completer.future;
    _sseSub = null;
  }

  Stream<SseEvent> _openConsultStream(String text) {
    if (_sessionId == null) {
      return _consultationRepository.startConsultStream(
        message: text,
        language: _selectedPreset.language,
        dialect: _selectedPreset.dialect,
        translationMode: _consultationRepository.translationMode,
      );
    }
    return _consultationRepository.sendMessageStream(
      sessionId: _sessionId!,
      message: text,
      translationMode: _consultationRepository.translationMode,
    );
  }

  void _handleSseEvent(SseEvent evt, _SseRunState state) {
    if (_disposed) return;
    switch (evt.event) {
      case 'session':
        _sessionId = evt.data['session_id'] as String? ?? _sessionId;
        _detectedLanguage =
            evt.data['language'] as String? ?? _detectedLanguage;
        _detectedDialect = evt.data['dialect'] as String? ?? _detectedDialect;
        _safeNotify();
      case 'stage':
        final stage = (evt.data['stage'] ?? '') as String;
        _updateMessage(
          state.assistantMsgId,
          (m) => m.copyWith(stageLabel: _stageText(stage)),
        );
      case 'input_translated':
        final textEn = evt.data['text_en'] as String?;
        if (textEn != null) {
          _updateMessage(state.userMsgId, (m) => m.copyWith(textEn: textEn));
        }
      case 'diagnosis_raw':
        state.rawDiagnosisEn = evt.data['text_en'] as String?;
        if (state.rawDiagnosisEn != null) {
          _updateMessage(
            state.assistantMsgId,
            (m) => m.copyWith(
              textEn: state.rawDiagnosisEn,
              stageLabel: m.stageLabel,
            ),
          );
        }
      case 'token':
        final delta = (evt.data['delta'] ?? '') as String;
        state.streamedBuffer.write(delta);
        _updateMessage(
          state.assistantMsgId,
          (m) => m.copyWith(
            text: state.streamedBuffer.toString(),
            stageLabel: m.stageLabel,
          ),
        );
      case 'done':
        _handleDoneEvent(evt, state);
      case 'error':
        _handleErrorEvent(evt, state);
    }
  }

  void _handleDoneEvent(SseEvent evt, _SseRunState state) {
    state.completed = true;
    final status = (evt.data['status'] ?? 'question') as String;
    final finalText =
        (evt.data['text'] ?? state.streamedBuffer.toString()) as String;
    final finalTextEn =
        (evt.data['text_en'] ?? state.rawDiagnosisEn) as String?;
    final rawDiags = evt.data['diagnoses'] as List<Object?>? ?? const [];
    final diagnoses = rawDiags
        .whereType<Map<Object?, Object?>>()
        .map(
          (d) => DiagnosisItem.fromJson(
            d.map((k, v) => MapEntry(k.toString(), v)),
          ),
        )
        .toList();

    final rawPrimary = evt.data['primary_diagnosis'];
    DiagnosisItem? primaryDiagnosis;
    if (rawPrimary is Map<Object?, Object?>) {
      primaryDiagnosis = DiagnosisItem.fromJson(
        rawPrimary.map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    final rawReport = evt.data['report'];
    DiagnosisReportModel? report;
    if (rawReport is Map<Object?, Object?>) {
      report = DiagnosisReportModel.fromJson(
        rawReport.map((k, v) => MapEntry(k.toString(), v)),
      );
    }

    final suggestions = (evt.data['suggestions'] as List<Object?>? ?? const [])
        .map((s) => s.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final warnings = (evt.data['warnings'] as List<Object?>? ?? const [])
        .map((w) => w.toString())
        .toList();

    final isFinal =
        status == 'final' ||
        diagnoses.isNotEmpty ||
        primaryDiagnosis != null ||
        report != null;
    _sessionId = evt.data['session_id'] as String? ?? _sessionId;
    _detectedLanguage = evt.data['language'] as String? ?? _detectedLanguage;
    _detectedDialect = evt.data['dialect'] as String? ?? _detectedDialect;

    final rawUiHint = evt.data['ui_hint'];
    QuestionUiHint? uiHint;
    if (rawUiHint is Map<Object?, Object?>) {
      uiHint = QuestionUiHint.fromJson(
        rawUiHint.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    if (!isFinal && uiHint == null) {
      uiHint = QuestionUiHint.inferFromText(
        text: finalText,
        textEn: finalTextEn,
        language: _detectedLanguage ?? _selectedPreset.language,
        dialect: _detectedDialect ?? _selectedPreset.dialect,
      );
    }
    if (uiHint != null && uiHint.kind == 'slider') {
      _sliderValue = uiHint.initial.toDouble();
    }

    _consultationFinished = isFinal;
    _isStreaming = false;

    _updateMessage(
      state.assistantMsgId,
      (m) => m.copyWith(
        text: finalText,
        textEn: finalTextEn,
        diagnoses: diagnoses,
        primaryDiagnosis: primaryDiagnosis,
        report: report,
        suggestions: suggestions,
        uiHint: uiHint,
        warnings: warnings,
        isFinal: isFinal,
        stageLabel: null,
        isStreaming: false,
      ),
    );
    unawaited(refreshConsultations());

    if (_voiceRepository.autoTts && finalText.trim().isNotEmpty) {
      final finalized = _messages.firstWhere(
        (m) => m.id == state.assistantMsgId,
      );
      unawaited(playTtsForMessage(finalized));
    }
  }

  void _handleErrorEvent(SseEvent evt, _SseRunState state) {
    state.completed = true;
    final detail = (evt.data['detail'] ?? 'Consultation stream failed')
        .toString();
    _isStreaming = false;
    _updateMessage(
      state.assistantMsgId,
      (m) => m.copyWith(
        text: 'Error: $detail',
        warnings: [detail],
        stageLabel: null,
        isStreaming: false,
      ),
    );
  }

  void _handleStreamFailure(_SseRunState state, Object error) {
    if (_disposed) return;
    _isStreaming = false;
    _updateMessage(
      state.assistantMsgId,
      (m) => m.copyWith(
        text: 'Connection error: $error',
        warnings: [error.toString()],
        stageLabel: null,
        isStreaming: false,
      ),
    );
  }

  void _finalizeUnexpectedEnd(_SseRunState state) {
    _isStreaming = false;
    _updateMessage(
      state.assistantMsgId,
      (m) => m.copyWith(
        text: m.text.isEmpty ? 'Stream ended unexpectedly.' : m.text,
        stageLabel: null,
        isStreaming: false,
      ),
    );
  }

  String _stageText(String stage) {
    switch (stage) {
      case 'translating_input':
        final isDerja =
            _selectedPreset.dialect == 'tn' ||
            _detectedDialect == 'tn' ||
            _selectedPreset.language == 'arabizi';
        return isDerja
            ? 'Translating Tunisian Derja...'
            : 'Translating input...';
      case 'diagnosing':
        return 'MediAssist analyzing...';
      case 'translating_reply':
        return 'Translating reply...';
      default:
        return stage;
    }
  }

  void _updateMessage(
    String id,
    ChatMessage Function(ChatMessage current) transform,
  ) {
    final idx = _messages.indexWhere((m) => m.id == id);
    if (idx == -1) return;
    _messages[idx] = transform(_messages[idx]);
    _safeNotify();
  }

  Future<String?> toggleTts(ChatMessage message) async {
    if (_voiceRepository.isPlaying &&
        _voiceRepository.activePlayingMessageId == message.id) {
      await _voiceRepository.stopPlayback();
      return null;
    }
    return playTtsForMessage(message);
  }

  Future<String?> playTtsForMessage(ChatMessage message) async {
    try {
      await _voiceRepository.playText(
        text: message.text,
        messageId: message.id,
        language: _detectedLanguage ?? _selectedPreset.language,
        dialect: _detectedDialect ?? _selectedPreset.dialect,
      );
      return _voiceRepository.lastError;
    } catch (e) {
      return 'TTS failed: $e';
    }
  }

  Future<({String? text, String? error})> toggleRecording() async {
    if (_voiceRepository.isRecording) {
      return _runTranscription(
        () => _voiceRepository.stopAndTranscribe(
          language: _selectedPreset.language,
          dialect: _selectedPreset.dialect,
        ),
      );
    }

    final started = await _voiceRepository.startRecording();
    if (!started) {
      return (text: null, error: _voiceRepository.lastError);
    }
    return (text: null, error: null);
  }

  Future<({String? text, String? error})> uploadAudioFile() async {
    return _runTranscription(
      () => _voiceRepository.pickAndTranscribeFile(
        language: _selectedPreset.language,
        dialect: _selectedPreset.dialect,
      ),
    );
  }

  Future<({String? text, String? error})> _runTranscription(
    Future<SttResult?> Function() action,
  ) async {
    _isTranscribing = true;
    _safeNotify();
    try {
      final stt = await action();
      if (stt == null) {
        return (text: null, error: _voiceRepository.lastError);
      }
      final trimmed = stt.text.trim();
      if (trimmed.isEmpty) {
        return (text: null, error: 'No speech detected in audio.');
      }
      _detectedLanguage = stt.language;
      _detectedDialect = stt.dialect;
      _safeNotify();
      return (text: trimmed, error: null);
    } catch (e) {
      return (text: null, error: 'STT failed: $e');
    } finally {
      _isTranscribing = false;
      _safeNotify();
    }
  }

  Future<void> logout() async {
    await _voiceRepository.stopPlayback();
    await _authRepository.logout();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sseSub?.cancel());
    _voiceRepository.listenable.removeListener(_onDependencyChanged);
    _consultationRepository.listenable.removeListener(_onDependencyChanged);
    _authRepository.authListenable.removeListener(_onDependencyChanged);
    super.dispose();
  }
}
