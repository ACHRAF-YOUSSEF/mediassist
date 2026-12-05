import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mediassist_app/data/repositories/auth_repository.dart';
import 'package:mediassist_app/data/repositories/consultation_repository.dart';
import 'package:mediassist_app/data/repositories/voice_repository.dart';
import 'package:mediassist_app/data/services/api_service.dart';
import 'package:mediassist_app/data/services/audio_service.dart';
import 'package:mediassist_app/domain/models/models.dart';
import 'package:mediassist_app/main.dart';
import 'package:mediassist_app/ui/core/theme/app_theme.dart';
import 'package:mediassist_app/ui/features/auth/view_models/auth_view_model.dart';
import 'package:mediassist_app/ui/features/auth/views/auth_screen.dart';
import 'package:mediassist_app/ui/features/chat/view_models/chat_view_model.dart';
import 'package:mediassist_app/ui/features/chat/views/chat_screen.dart';
import 'package:mediassist_app/ui/features/chat/views/widgets/final_diagnosis_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoOpHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw UnimplementedError('Network calls disabled in tests');
  }
}

class FakeApiService extends ApiService {
  FakeApiService() : super(client: _NoOpHttpClient());

  HealthStatus healthResponse = const HealthStatus(
    ok: true,
    lmstudioModels: ['mediassist', 'google/gemma-4-e2b'],
    diagModel: 'mediassist',
    translatorModel: 'google/gemma-4-e2b',
    diagLoaded: true,
    translatorLoaded: true,
    defaultTranslationMode: 'dual',
  );

  List<ConsultationSummary> consultationsResponse = const [];
  ConsultationDetail? consultationDetailResponse;
  Stream<SseEvent>? customStream;
  Stream<SseEvent>? Function(String sessionId, String message)?
  customFollowupStream;
  final List<String> sentMessages = <String>[];
  bool shouldFailHealth = false;
  bool shouldFailAuth = false;
  bool loggedOut = false;
  String? deletedSessionId;
  String? lastFollowupSessionId;
  UserProfile? _fakeUser = const UserProfile(id: 1, username: 'dr_achraf');
  bool _fakeAuthenticated = true;

  @override
  UserProfile? get user => _fakeUser;

  @override
  bool get isAuthenticated => _fakeAuthenticated;

  @override
  Future<HealthStatus> checkHealth() async {
    if (shouldFailHealth) {
      throw const ApiException(503, 'Service unavailable');
    }
    return healthResponse;
  }

  @override
  Future<UserProfile> login({
    required String username,
    required String password,
  }) async {
    if (shouldFailAuth) {
      throw const ApiException(401, 'Invalid credentials');
    }
    _fakeUser = UserProfile(id: 7, username: username.trim());
    _fakeAuthenticated = true;
    notifyListeners();
    return _fakeUser!;
  }

  @override
  Future<UserProfile> register({
    required String username,
    required String password,
    String? email,
  }) async {
    if (shouldFailAuth) {
      throw const ApiException(409, 'Username already exists');
    }
    _fakeUser = UserProfile(id: 8, username: username.trim(), email: email);
    _fakeAuthenticated = true;
    notifyListeners();
    return _fakeUser!;
  }

  @override
  Future<UserProfile> fetchMe() async {
    return _fakeUser!;
  }

  @override
  Future<void> logout() async {
    loggedOut = true;
    _fakeAuthenticated = false;
    _fakeUser = null;
    notifyListeners();
  }

  @override
  Future<List<ConsultationSummary>> listConsultations() async =>
      consultationsResponse;

  @override
  Future<ConsultationDetail> getConsultation(String sessionId) async {
    return consultationDetailResponse ??
        ConsultationDetail(
          sessionId: sessionId,
          language: 'ar',
          dialect: 'tn',
          translationMode: 'single',
          finished: false,
          transcript: const [
            ChatMessage(id: 'm1', role: 'user', text: 'عندي سخانة'),
            ChatMessage(id: 'm2', role: 'assistant', text: 'من وقتاش؟'),
          ],
          createdAt: 1000.0,
        );
  }

  @override
  Future<void> deleteConsultation(String sessionId) async {
    deletedSessionId = sessionId;
    consultationsResponse = consultationsResponse
        .where((c) => c.id != sessionId)
        .toList();
  }

  @override
  Future<TranslateTestResult> translateTest({
    required String text,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) async {
    return TranslateTestResult(
      language: language,
      dialect: dialect,
      translationMode: translationMode ?? this.translationMode,
      textEn: 'Translated: $text',
      roundtripLocal: text,
      warnings: const [],
    );
  }

  @override
  Future<TtsResult> synthesizeSpeech({
    required String text,
    String language = 'auto',
    String? dialect,
    String? voice,
  }) async {
    return TtsResult(
      audioBytes: Uint8List.fromList([1, 2, 3, 4]),
      voice: 'ar-TN-HediNeural',
      engine: 'edge-tts',
    );
  }

  @override
  Future<SttResult> transcribeAudio({
    required Uint8List bytes,
    required String filename,
    String language = 'auto',
    String? dialect,
  }) async {
    return const SttResult(
      text: 'عندي وجيعة في راسي',
      language: 'ar',
      dialect: 'tn',
      languageProbability: 0.95,
    );
  }

  @override
  Stream<SseEvent> startConsultStream({
    required String message,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) {
    sentMessages.add(message);
    if (customStream != null) {
      return customStream!;
    }
    return Stream.fromIterable([
      const SseEvent('session', {
        'session_id': 'sess_123',
        'language': 'ar',
        'dialect': 'tn',
        'translation_mode': 'dual',
      }),
      const SseEvent('stage', {'stage': 'translating_input'}),
      const SseEvent('input_translated', {
        'text_en': 'I have fever and headache for 2 days',
      }),
      const SseEvent('stage', {'stage': 'diagnosing'}),
      const SseEvent('token', {'delta': 'الأمراض الأكثر احتمال:\n'}),
      const SseEvent('done', {
        'session_id': 'sess_123',
        'status': 'final',
        'language': 'ar',
        'dialect': 'tn',
        'translation_mode': 'dual',
        'text':
            'الأمراض الأكثر احتمال:\n1. التهاب الجيوب الأنفية (Acute Sinusitis) — 72%',
        'text_en':
            '1. Acute Sinusitis (72%)\n2. Viral Upper Respiratory Infection (28%)',
        'diagnoses': [
          {
            'rank': 1,
            'name_en': 'Acute Sinusitis',
            'name_local': 'التهاب الجيوب الأنفية',
            'probability': 72.0,
          },
          {
            'rank': 2,
            'name_en': 'Viral Upper Respiratory Infection',
            'name_local': 'عدوى فيروسية في الجهاز التنفسي العلوي',
            'probability': 28.0,
          },
        ],
        'turn': 1,
        'warnings': ['sample_warning'],
      }),
    ]);
  }

  @override
  Stream<SseEvent> sendMessageStream({
    required String sessionId,
    required String message,
    String? translationMode,
  }) {
    lastFollowupSessionId = sessionId;
    sentMessages.add(message);
    if (customFollowupStream != null) {
      final stream = customFollowupStream!(sessionId, message);
      if (stream != null) return stream;
    }
    return Stream.fromIterable([
      const SseEvent('stage', {'stage': 'diagnosing'}),
      const SseEvent('done', {
        'session_id': 'sess_123',
        'status': 'question',
        'language': 'ar',
        'dialect': 'tn',
        'text': 'هل عندك كحة؟',
        'text_en': 'Do you have a cough?',
        'diagnoses': <Object?>[],
        'warnings': <Object?>[],
      }),
    ]);
  }
}

class FakeAudioService extends AudioService {
  Uint8List? lastPlayedBytes;
  bool fakeIsRecording = false;
  bool fakeIsPlaying = false;
  String? fakeActiveMessageId;
  String? fakeActiveVoiceLabel;
  bool stoppedPlayback = false;
  RecordedAudio? nextRecordedAudio = RecordedAudio(
    bytes: Uint8List.fromList([5, 6, 7]),
    filename: 'recording.wav',
  );

  @override
  bool get isRecording => fakeIsRecording;

  @override
  bool get isPlaying => fakeIsPlaying;

  @override
  String? get activeMessageId => fakeActiveMessageId;

  @override
  String? get activeVoiceLabel => fakeActiveVoiceLabel;

  @override
  Future<void> playMp3(
    Uint8List bytes, {
    String? messageId,
    String? voiceLabel,
  }) async {
    lastPlayedBytes = bytes;
    fakeIsPlaying = true;
    fakeActiveMessageId = messageId;
    fakeActiveVoiceLabel = voiceLabel;
    notifyListeners();
  }

  @override
  Future<void> stopPlayback() async {
    stoppedPlayback = true;
    fakeIsPlaying = false;
    fakeActiveMessageId = null;
    fakeActiveVoiceLabel = null;
    notifyListeners();
  }

  @override
  Future<bool> startRecording() async {
    fakeIsRecording = true;
    notifyListeners();
    return true;
  }

  @override
  Future<RecordedAudio?> stopRecording() async {
    fakeIsRecording = false;
    notifyListeners();
    return nextRecordedAudio;
  }

  @override
  Future<RecordedAudio?> pickAudioFile() async => nextRecordedAudio;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('parseSseStream parses multi-chunk UTF-8 SSE events accurately', () async {
    final ssePayload = [
      'event: session\n',
      'data: {"session_id":"abc123","language":"ar","dialect":"tn","translation_mode":"dual"}\n\n',
      'event: stage\r\n',
      'data: {"stage":"translating_input"}\r\n\r\n',
      'event: token\n',
      'data: {"delta":"عسلامة، كيفاش تحس؟"}\n\n',
      'event: done\n',
      'data: {"session_id":"abc123","status":"question","text":"عسلامة، كيفاش تحس؟","text_en":"Hello, how do you feel?","diagnoses":[],"turn":1,"warnings":[]}\n\n',
    ].join();

    final fullBytes = utf8.encode(ssePayload);
    final chunks = <List<int>>[];
    for (var i = 0; i < fullBytes.length; i += 7) {
      final end = (i + 7 > fullBytes.length) ? fullBytes.length : i + 7;
      chunks.add(fullBytes.sublist(i, end));
    }

    final events = await parseSseStream(Stream.fromIterable(chunks)).toList();

    expect(events, hasLength(4));
    expect(events[0].event, 'session');
    expect(events[0].data['session_id'], 'abc123');
    expect(events[0].data['dialect'], 'tn');

    expect(events[1].event, 'stage');
    expect(events[1].data['stage'], 'translating_input');

    expect(events[2].event, 'token');
    expect(events[2].data['delta'], 'عسلامة، كيفاش تحس؟');

    expect(events[3].event, 'done');
    expect(events[3].data['status'], 'question');
    expect(events[3].data['text_en'], 'Hello, how do you feel?');
  });

  group('Repositories unit tests', () {
    test(
      'AuthRepository delegates auth, baseUrl, health, and logout',
      () async {
        final api = FakeApiService();
        final repo = AuthRepository(apiService: api);
        await repo.init();

        expect(repo.baseUrl, ApiService.defaultBaseUrl);
        await repo.setBaseUrl('http://10.0.2.2:8000/');
        expect(repo.baseUrl, 'http://10.0.2.2:8000');

        final health = await repo.checkHealth();
        expect(health.ok, isTrue);

        final registered = await repo.register(
          username: 'new_doc',
          password: 'secret',
          email: 'doc@example.com',
        );
        expect(registered.username, 'new_doc');
        expect(repo.isAuthenticated, isTrue);

        final loggedIn = await repo.login(
          username: 'achraf',
          password: 'secret',
        );
        expect(loggedIn.username, 'achraf');
        expect((await repo.fetchMe()).username, 'achraf');

        await repo.logout();
        expect(api.loggedOut, isTrue);
        expect(repo.isAuthenticated, isFalse);
      },
    );

    test(
      'ConsultationRepository manages mode, history, streams, and translateTest',
      () async {
        final api = FakeApiService();
        api.consultationsResponse = const [
          ConsultationSummary(
            id: 's1',
            language: 'ar',
            dialect: 'tn',
            translationMode: 'dual',
            finished: true,
            turnCount: 3,
            preview: 'Fever and cough',
            createdAt: 100,
            updatedAt: 200,
          ),
        ];
        final repo = ConsultationRepository(apiService: api);
        await api.init();

        expect(repo.translationMode, TranslationModes.dual);
        await repo.setTranslationMode(TranslationModes.single);
        expect(repo.translationMode, TranslationModes.single);

        final list = await repo.listConsultations();
        expect(list, hasLength(1));
        expect(list.first.id, 's1');

        final detail = await repo.getConsultation('s1');
        expect(detail.sessionId, 's1');
        expect(detail.transcript, hasLength(2));

        final testResult = await repo.translateTest(
          text: '3andi s5ana',
          language: 'arabizi',
          dialect: 'tn',
        );
        expect(testResult.textEn, 'Translated: 3andi s5ana');
        expect(testResult.translationMode, TranslationModes.single);

        final startEvents = await repo
            .startConsultStream(message: 'hello')
            .toList();
        expect(startEvents.last.event, 'done');

        final followupEvents = await repo
            .sendMessageStream(sessionId: 's1', message: 'more info')
            .toList();
        expect(api.lastFollowupSessionId, 's1');
        expect(followupEvents.last.event, 'done');

        await repo.deleteConsultation('s1');
        expect(api.deletedSessionId, 's1');
        expect(await repo.listConsultations(), isEmpty);
      },
    );
  });

  group('ViewModels unit tests', () {
    test(
      'AuthViewModel validates fields, tests connection, and handles login/errors',
      () async {
        final api = FakeApiService();
        await api.init();
        final repo = AuthRepository(apiService: api);
        final vm = AuthViewModel(authRepository: repo);
        addTearDown(vm.dispose);

        expect(vm.isRegister, isFalse);
        expect(vm.validateUsername(''), isNotNull);
        expect(vm.validateUsername('ab'), isNull);
        expect(vm.validatePassword('12'), isNull);

        vm.setIsRegister(true);
        expect(vm.isRegister, isTrue);
        expect(
          vm.validateUsername('ab'),
          'Username must be at least 3 characters',
        );
        expect(
          vm.validatePassword('12'),
          'Password must be at least 4 characters',
        );

        vm.toggleObscurePassword();
        expect(vm.obscurePassword, isFalse);

        await vm.testConnection('http://127.0.0.1:8000/');
        expect(repo.baseUrl, 'http://127.0.0.1:8000');
        expect(vm.healthStatus?.ok, isTrue);
        expect(vm.connectionError, isNull);

        api.shouldFailHealth = true;
        await vm.testConnection('http://bad-host:8000');
        expect(vm.healthStatus, isNull);
        expect(vm.connectionError, contains('Service unavailable'));

        api.shouldFailAuth = true;
        final failed = await vm.submit(
          username: 'achraf',
          password: 'wrong',
          serverUrl: 'http://127.0.0.1:8000',
        );
        expect(failed, isFalse);
        expect(vm.errorMessage, 'Username already exists');

        api.shouldFailAuth = false;
        vm.setIsRegister(false);
        final succeeded = await vm.submit(
          username: 'achraf',
          password: 'secret',
          serverUrl: 'http://127.0.0.1:8000',
        );
        expect(succeeded, isTrue);
        expect(vm.errorMessage, isNull);
        expect(repo.user?.username, 'achraf');
      },
    );

    test(
      'ChatViewModel streams SSE, loads/deletes history, and handles TTS/STT',
      () async {
        final api = FakeApiService();
        api.consultationsResponse = const [
          ConsultationSummary(
            id: 'hist_1',
            language: 'ar',
            dialect: 'tn',
            translationMode: 'single',
            finished: false,
            turnCount: 2,
            preview: 'Previous consult',
            createdAt: 100,
            updatedAt: 200,
          ),
        ];
        final audio = FakeAudioService();
        await api.init();

        final vm = ChatViewModel(
          consultationRepository: ConsultationRepository(apiService: api),
          voiceRepository: VoiceRepository(
            apiService: api,
            audioService: audio,
          ),
          authRepository: AuthRepository(apiService: api),
        );
        addTearDown(vm.dispose);

        await vm.loadInitialData();
        expect(vm.healthStatus?.ok, isTrue);
        expect(vm.consultations, hasLength(1));

        // Load and delete consultation
        expect(await vm.loadConsultation('hist_1'), isNull);
        expect(vm.sessionId, 'hist_1');
        expect(vm.messages, hasLength(2));
        expect(vm.translationMode, TranslationModes.single);

        expect(await vm.deleteConsultation('hist_1'), isNull);
        expect(vm.sessionId, isNull);
        expect(vm.messages, isEmpty);

        // Quick consultation via SSE stream
        await vm.startQuickConsultation('ar_tn', 'عندي سخانة');
        expect(vm.sessionId, 'sess_123');
        expect(vm.consultationFinished, isTrue);
        expect(vm.messages, hasLength(2));
        expect(
          vm.messages.first.textEn,
          'I have fever and headache for 2 days',
        );
        expect(vm.messages.last.diagnoses, hasLength(2));

        // Toggle TTS on and off
        final assistantMsg = vm.messages.last;
        expect(await vm.toggleTts(assistantMsg), isNull);
        expect(audio.lastPlayedBytes, isNotNull);
        expect(vm.isPlaying, isTrue);
        expect(await vm.toggleTts(assistantMsg), isNull);
        expect(vm.isPlaying, isFalse);

        // Voice recording -> stop & transcribe
        final startRec = await vm.toggleRecording();
        expect(startRec.error, isNull);
        expect(vm.isRecording, isTrue);
        final stopRec = await vm.toggleRecording();
        expect(stopRec.error, isNull);
        expect(stopRec.text, 'عندي وجيعة في راسي');

        // Audio file upload STT
        final fileStt = await vm.uploadAudioFile();
        expect(fileStt.text, 'عندي وجيعة في راسي');

        // New consultation reset + logout
        vm.startNewConsultation();
        expect(vm.sessionId, isNull);
        expect(vm.messages, isEmpty);

        await vm.logout();
        expect(api.loggedOut, isTrue);
      },
    );
  });

  testWidgets('AuthScreen toggles Login/Register and checks Server URL', (
    WidgetTester tester,
  ) async {
    final api = FakeApiService();
    await api.init();

    await tester.pumpWidget(MaterialApp(home: AuthScreen(apiService: api)));
    await tester.pumpAndSettle();

    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byKey(const Key('auth_email_field')), findsNothing);
    final serverField = tester.widget<TextFormField>(
      find.byKey(const Key('server_url_field')),
    );
    expect(serverField.controller?.text, 'http://localhost:8000');

    // Switch to Register mode.
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('auth_email_field')), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);

    // Update Server URL and run Test Connection.
    await tester.enterText(
      find.byKey(const Key('server_url_field')),
      'http://127.0.0.1:8000',
    );
    await tester.tap(find.byKey(const Key('test_connection_button')));
    await tester.pumpAndSettle();

    expect(api.baseUrl, 'http://127.0.0.1:8000');
    expect(find.textContaining('Backend reachable'), findsOneWidget);
    expect(find.textContaining('Diag (mediassist)'), findsOneWidget);
  });

  testWidgets(
    'ChatScreen shows starter chips, handles RTL Arabic, [EN] toggle, and Final Diagnosis Card',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final api = FakeApiService();
      final audio = FakeAudioService();
      await api.init();

      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(apiService: api, audioService: audio),
        ),
      );
      await tester.pumpAndSettle();

      // Empty state starter chips are visible.
      expect(find.byKey(const Key('starter_chip_ar_tn')), findsOneWidget);
      expect(find.byKey(const Key('starter_chip_arabizi_tn')), findsOneWidget);
      expect(find.byKey(const Key('starter_chip_fr')), findsOneWidget);
      expect(find.byKey(const Key('starter_chip_en')), findsOneWidget);

      // Typing Arabic text switches composer TextField to RTL.
      final composerFinder = find.byKey(const Key('composer_text_field'));
      await tester.enterText(composerFinder, 'عندي سخانة ووجيعة في راسي');
      await tester.pump();
      final textField = tester.widget<TextField>(composerFinder);
      expect(textField.textDirection, TextDirection.rtl);

      // Clear and tap the Tunisian Derja starter chip to trigger SSE consultation.
      await tester.enterText(composerFinder, '');
      await tester.pump();
      await tester.tap(find.byKey(const Key('starter_chip_ar_tn')));
      await tester.pumpAndSettle();

      // Scroll up to verify the user message bubble has RTL Directionality.
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();

      // User message bubble has RTL Directionality.
      final userTextFinder = find.text('عندي سخانة ووجيعة في راسي من يومين');
      expect(userTextFinder, findsOneWidget);
      final userDir = tester.widget<Directionality>(
        find
            .ancestor(of: userTextFinder, matching: find.byType(Directionality))
            .first,
      );
      expect(userDir.textDirection, TextDirection.rtl);

      // Scroll back down to inspect Final Diagnosis Card and [EN] debug pill.
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();

      // Final Diagnosis Card renders ranked items, progress bars, and SAMU 190.
      expect(find.byType(FinalDiagnosisCard), findsOneWidget);
      expect(find.text('Most Likely Diagnosis'), findsOneWidget);
      expect(find.text('Top 3 Differential Diagnoses'), findsOneWidget);
      expect(find.text('التهاب الجيوب الأنفية'), findsAtLeastNWidgets(1));
      expect(find.text('Acute Sinusitis'), findsAtLeastNWidgets(1));
      expect(find.text('72%'), findsAtLeastNWidgets(1));
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(find.textContaining('SAMU 190'), findsOneWidget);

      // [EN] debug pill toggles English output & warnings.
      expect(find.textContaining('sample_warning'), findsNothing);
      await tester.tap(find.byKey(const Key('en_debug_pill_asst_2')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Acute Sinusitis (72%)'), findsOneWidget);
      expect(find.textContaining('sample_warning'), findsOneWidget);
    },
  );

  Future<void> expectMeetsAllAccessibilityGuidelines(
    WidgetTester tester,
  ) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  testWidgets(
    'AuthScreen meets accessibility guidelines in light and dark themes',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        final api = FakeApiService();
        await api.init();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.light,
            home: AuthScreen(apiService: api),
          ),
        );
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Trigger health status card + auth error banner in light and dark themes.
        await tester.tap(find.byKey(const Key('test_connection_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        api.shouldFailAuth = true;
        await tester.enterText(
          find.byKey(const Key('auth_username_field')),
          'doc',
        );
        await tester.enterText(
          find.byKey(const Key('auth_password_field')),
          'secret',
        );
        await tester.tap(find.byKey(const Key('auth_submit_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: AuthScreen(apiService: api),
          ),
        );
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'ChatScreen, MessageBubble, FinalDiagnosisCard, and Sidebar meet accessibility guidelines',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      try {
        final api = FakeApiService();
        api.consultationsResponse = const [
          ConsultationSummary(
            id: 'hist_a11y',
            language: 'ar',
            dialect: 'tn',
            translationMode: 'dual',
            finished: true,
            turnCount: 2,
            preview: 'عندي سخانة ووجيعة في راسي',
            createdAt: 100,
            updatedAt: 200,
          ),
        ];
        final audio = FakeAudioService();
        await api.init();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.light,
            home: ChatScreen(apiService: api, audioService: audio),
          ),
        );
        await tester.pumpAndSettle();

        // Empty state + sidebar + top status bar guidelines.
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Start consultation so MessageBubble + FinalDiagnosisCard render.
        await tester.tap(find.byKey(const Key('starter_chip_ar_tn')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Open [EN] debug box and check guidelines again.
        await tester.tap(find.byKey(const Key('en_debug_pill_asst_2')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Verify delete consultation confirmation dialog.
        await tester.tap(find.byIcon(Icons.delete_outline).first);
        await tester.pumpAndSettle();
        expect(find.text('Delete Consultation?'), findsOneWidget);
        await expectMeetsAllAccessibilityGuidelines(tester);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(api.deletedSessionId, isNull);

        await tester.tap(find.byIcon(Icons.delete_outline).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(api.deletedSessionId, 'hist_a11y');

        // Open TranslationTestDialog, run a test, and verify guidelines.
        await tester.tap(find.byKey(const Key('test_derja_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
        await tester.tap(find.text('Derja (AR)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Run Translation Test'));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Also check ChatScreen + FinalDiagnosisCard in dark theme.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: ChatScreen(
              key: const ValueKey('chat_dark'),
              apiService: api,
              audioService: audio,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
        await tester.tap(find.byKey(const Key('starter_chip_ar_tn')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'QuestionInteractionBar renders 0-10 pain slider, submits value, and passes accessibility in light and dark themes',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      try {
        final api = FakeApiService();
        final audio = FakeAudioService();
        await api.init();

        api.customStream = Stream.fromIterable([
          const SseEvent('session', {
            'session_id': 'sess_slider',
            'language': 'en',
            'translation_mode': 'dual',
          }),
          const SseEvent('done', {
            'session_id': 'sess_slider',
            'status': 'question',
            'language': 'en',
            'text': 'How intense is the pain on a scale of 0 to 10?',
            'text_en': 'How intense is the pain on a scale of 0 to 10?',
            'diagnoses': <Object?>[],
            'suggestions': ['Mild (2)', 'Severe (8)'],
            'ui_hint': {
              'kind': 'slider',
              'min_val': 0,
              'max_val': 10,
              'step': 1,
              'initial': 5,
              'label': 'Pain intensity',
              'min_label': '0 · No pain',
              'max_label': '10 · Worst pain',
            },
            'warnings': <Object?>[],
          }),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.light,
            home: ChatScreen(apiService: api, audioService: audio),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('starter_chip_en')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pain_slider')), findsOneWidget);
        expect(find.byKey(const Key('submit_slider_button')), findsOneWidget);
        expect(find.text('5/10 · Moderate'), findsOneWidget);
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Dark theme check with slider + suggestions visible.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: ChatScreen(
              key: const ValueKey('slider_dark'),
              apiService: api,
              audioService: audio,
            ),
          ),
        );
        await tester.pumpAndSettle();

        api.customStream = Stream.fromIterable([
          const SseEvent('session', {
            'session_id': 'sess_slider_dark',
            'language': 'en',
            'translation_mode': 'dual',
          }),
          const SseEvent('done', {
            'session_id': 'sess_slider_dark',
            'status': 'question',
            'language': 'en',
            'text': 'How intense is the pain?',
            'text_en': 'How intense is the pain?',
            'diagnoses': <Object?>[],
            'suggestions': ['Mild (2)', 'Severe (8)'],
            'ui_hint': {
              'kind': 'slider',
              'min_val': 0,
              'max_val': 10,
              'step': 1,
              'initial': 5,
              'label': 'Pain intensity',
            },
            'warnings': <Object?>[],
          }),
        ]);
        await tester.tap(find.byKey(const Key('starter_chip_en')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Update slider value and submit.
        final slider = tester.widget<Slider>(
          find.byKey(const Key('pain_slider')),
        );
        slider.onChanged!(8.0);
        await tester.pumpAndSettle();

        expect(find.text('8/10 · Severe'), findsOneWidget);
        expect(find.text('Send 8/10'), findsOneWidget);

        await tester.tap(find.byKey(const Key('submit_slider_button')));
        await tester.pumpAndSettle();

        expect(api.sentMessages.last, '8');
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'Tapping suggestion chip sends reply text and supports RTL Arabic chips',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final api = FakeApiService();
      final audio = FakeAudioService();
      await api.init();

      api.customStream = Stream.fromIterable([
        const SseEvent('session', {
          'session_id': 'sess_chip',
          'language': 'ar',
          'dialect': 'tn',
          'translation_mode': 'dual',
        }),
        const SseEvent('done', {
          'session_id': 'sess_chip',
          'status': 'question',
          'language': 'ar',
          'dialect': 'tn',
          'text': 'عندك كحة؟',
          'text_en': 'Do you have a cough?',
          'diagnoses': <Object?>[],
          'suggestions': ['إي، عندي كحة', 'لا'],
          'warnings': <Object?>[],
        }),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(apiService: api, audioService: audio),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('starter_chip_ar_tn')));
      await tester.pumpAndSettle();

      final chip0 = find.byKey(const Key('suggestion_chip_0'));
      expect(chip0, findsOneWidget);
      final chipDir = tester.widget<Directionality>(
        find.ancestor(of: chip0, matching: find.byType(Directionality)).first,
      );
      expect(chipDir.textDirection, TextDirection.rtl);

      await tester.tap(chip0);
      await tester.pumpAndSettle();

      expect(api.sentMessages.last, 'إي، عندي كحة');
    },
  );

  testWidgets(
    'FinalDiagnosisCard displays primary hero banner, top 3 differentials, report section, dialog, and passes accessibility in light and dark themes',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      try {
        final api = FakeApiService();
        final audio = FakeAudioService();
        await api.init();

        Stream<SseEvent> buildFinalStream() => Stream.fromIterable([
          const SseEvent('session', {
            'session_id': 'sess_report',
            'language': 'en',
            'translation_mode': 'dual',
          }),
          const SseEvent('done', {
            'session_id': 'sess_report',
            'status': 'final',
            'language': 'en',
            'text':
                '1. Migraine (65%)\n2. Tension Headache (25%)\n3. Sinusitis (10%)',
            'text_en':
                '1. Migraine (65%)\n2. Tension Headache (25%)\n3. Sinusitis (10%)',
            'primary_diagnosis': {
              'rank': 1,
              'name_en': 'Migraine',
              'name_local': 'Migraine',
              'probability': 65.0,
            },
            'diagnoses': [
              {
                'rank': 1,
                'name_en': 'Migraine',
                'name_local': 'Migraine',
                'probability': 65.0,
              },
              {
                'rank': 2,
                'name_en': 'Tension Headache',
                'name_local': 'Tension Headache',
                'probability': 25.0,
              },
              {
                'rank': 3,
                'name_en': 'Sinusitis',
                'name_local': 'Sinusitis',
                'probability': 10.0,
              },
            ],
            'report': {
              'report_id': 'RPT-2026-001',
              'generated_at': 1700000000.0,
              'patient_summary':
                  '30yo male with throbbing headache and photophobia.',
              'reported_symptoms': ['Headache', 'Photophobia'],
              'primary_diagnosis': {
                'rank': 1,
                'name_en': 'Migraine',
                'name_local': 'Migraine',
                'probability': 65.0,
              },
              'top_diagnoses': [
                {
                  'rank': 1,
                  'name_en': 'Migraine',
                  'name_local': 'Migraine',
                  'probability': 65.0,
                },
                {
                  'rank': 2,
                  'name_en': 'Tension Headache',
                  'name_local': 'Tension Headache',
                  'probability': 25.0,
                },
                {
                  'rank': 3,
                  'name_en': 'Sinusitis',
                  'name_local': 'Sinusitis',
                  'probability': 10.0,
                },
              ],
              'recommendations': [
                'Rest in a dark quiet room',
                'Consult a neurologist if headaches persist',
              ],
              'disclaimer': 'Clinical decision support only.',
              'markdown_text': '# Report RPT-2026-001\n\nPrimary: Migraine',
            },
            'suggestions': <Object?>[],
            'warnings': <Object?>[],
          }),
        ]);

        // Light theme
        api.customStream = buildFinalStream();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.light,
            home: ChatScreen(apiService: api, audioService: audio),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('starter_chip_en')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('primary_diagnosis_banner')),
          findsOneWidget,
        );
        expect(find.text('Most Likely Diagnosis'), findsOneWidget);
        expect(find.text('Top 3 Differential Diagnoses'), findsOneWidget);
        expect(find.text('Migraine'), findsAtLeastNWidgets(1));
        expect(find.text('Tension Headache'), findsOneWidget);
        expect(find.text('Sinusitis'), findsOneWidget);

        expect(find.byKey(const Key('final_report_section')), findsOneWidget);
        expect(find.text('RPT-2026-001'), findsOneWidget);
        expect(
          find.text('30yo male with throbbing headache and photophobia.'),
          findsOneWidget,
        );
        expect(find.text('Rest in a dark quiet room'), findsOneWidget);
        expect(
          find.text('Consult a neurologist if headaches persist'),
          findsOneWidget,
        );
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Open View Full Report dialog and check accessibility.
        await tester.tap(find.byKey(const Key('view_report_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('full_report_dialog')), findsOneWidget);
        expect(
          find.text('# Report RPT-2026-001\n\nPrimary: Migraine'),
          findsOneWidget,
        );
        await expectMeetsAllAccessibilityGuidelines(tester);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Copy Report button shows confirmation SnackBar.
        await tester.tap(find.byKey(const Key('copy_report_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          find.text('Clinical report copied to clipboard'),
          findsOneWidget,
        );
        await tester.pumpAndSettle();

        // Dark theme
        api.customStream = buildFinalStream();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: ChatScreen(
              key: const ValueKey('report_dark'),
              apiService: api,
              audioService: audio,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('starter_chip_en')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        await tester.tap(find.byKey(const Key('view_report_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
      } finally {
        handle.dispose();
      }
    },
  );

  test(
    'QuestionUiHint.inferFromText and ConsultationDetail.fromJson handle fallback hints and full report transcripts',
    () {
      final inferred = QuestionUiHint.inferFromText(
        text: 'قداش قوة الوجيعة؟',
        textEn: 'How intense is the pain?',
        language: 'ar',
        dialect: 'tn',
      );
      expect(inferred, isNotNull);
      expect(inferred!.kind, 'slider');
      expect(inferred.minVal, 0);
      expect(inferred.maxVal, 10);
      expect(inferred.initial, 5);

      expect(
        QuestionUiHint.inferFromText(
          text: 'هل عندك سخانة؟',
          textEn: 'Do you have a fever?',
        ),
        isNull,
      );

      final activeTranscript = ConsultationDetail.fromJson({
        'session_id': 's_open',
        'language': 'en',
        'translation_mode': 'dual',
        'finished': false,
        'created_at': 123.0,
        'transcript': [
          {'role': 'user', 'text': 'Chest pain'},
          {
            'role': 'assistant',
            'text': 'Rate your pain from 0 to 10.',
            'text_en': 'Rate your pain from 0 to 10.',
            'suggestions': ['2', '5', '8'],
          },
        ],
      });
      expect(activeTranscript.transcript.last.suggestions, ['2', '5', '8']);
      expect(activeTranscript.transcript.last.uiHint?.kind, 'slider');

      final finishedTranscript = ConsultationDetail.fromJson({
        'session_id': 's_done',
        'language': 'en',
        'translation_mode': 'dual',
        'finished': true,
        'created_at': 124.0,
        'transcript': [
          {
            'role': 'assistant',
            'text': '1. Gastritis (80%)',
            'primary_diagnosis': {
              'rank': 1,
              'name_en': 'Gastritis',
              'name_local': 'Gastritis',
              'probability': 80.0,
            },
            'diagnoses': [
              {
                'rank': 1,
                'name_en': 'Gastritis',
                'name_local': 'Gastritis',
                'probability': 80.0,
              },
            ],
            'report': {
              'report_id': 'RPT-HIST-1',
              'generated_at': 125.0,
              'patient_summary': 'Epigastric discomfort.',
              'reported_symptoms': ['Epigastric pain'],
              'primary_diagnosis': {
                'rank': 1,
                'name_en': 'Gastritis',
                'name_local': 'Gastritis',
                'probability': 80.0,
              },
              'top_diagnoses': <Object?>[],
              'recommendations': ['Follow up with GP'],
              'disclaimer': 'Decision support only.',
              'markdown_text': '# Gastritis Report',
            },
          },
        ],
      });
      final lastMsg = finishedTranscript.transcript.last;
      expect(lastMsg.isFinal, isTrue);
      expect(lastMsg.primaryDiagnosis?.nameEn, 'Gastritis');
      expect(lastMsg.report?.reportId, 'RPT-HIST-1');
    },
  );

  testWidgets(
    'Wide AuthScreen showcase and MediAssistApp theme cycle button pass accessibility',
    (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      try {
        final api = FakeApiService().._fakeAuthenticated = false;
        final audio = FakeAudioService();
        await api.init();

        await tester.pumpWidget(
          MediAssistApp(apiService: api, audioService: audio),
        );
        await tester.pumpAndSettle();

        // Wide split-screen hero showcase is rendered.
        expect(
          find.text('Clinical AI Triage & Multilingual Decision Support'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('theme_mode_button')), findsOneWidget);
        await expectMeetsAllAccessibilityGuidelines(tester);

        // Cycle theme: System -> Light -> Dark and verify accessibility on each.
        await tester.tap(find.byKey(const Key('theme_mode_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);

        await tester.tap(find.byKey(const Key('theme_mode_button')));
        await tester.pumpAndSettle();
        await expectMeetsAllAccessibilityGuidelines(tester);
      } finally {
        handle.dispose();
      }
    },
  );
}
