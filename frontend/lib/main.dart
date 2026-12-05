import 'dart:async';

import 'package:flutter/material.dart';

import 'data/repositories/auth_repository.dart';
import 'data/repositories/consultation_repository.dart';
import 'data/repositories/voice_repository.dart';
import 'data/services/api_service.dart';
import 'data/services/audio_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/core/widgets/clinical_surfaces.dart';
import 'ui/features/auth/views/auth_screen.dart';
import 'ui/features/chat/views/chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MediAssistApp());
}

class MediAssistApp extends StatefulWidget {
  final ApiService? apiService;
  final AudioService? audioService;
  final AuthRepository? authRepository;
  final ConsultationRepository? consultationRepository;
  final VoiceRepository? voiceRepository;
  final ThemeMode initialThemeMode;

  const MediAssistApp({
    super.key,
    this.apiService,
    this.audioService,
    this.authRepository,
    this.consultationRepository,
    this.voiceRepository,
    this.initialThemeMode = ThemeMode.system,
  });

  @override
  State<MediAssistApp> createState() => _MediAssistAppState();
}

class _MediAssistAppState extends State<MediAssistApp> {
  late final ApiService _apiService;
  late final AudioService _audioService;
  late final AuthRepository _authRepository;
  late final ConsultationRepository _consultationRepository;
  late final VoiceRepository _voiceRepository;
  late final ThemeModeController _themeModeController;
  late final bool _ownsApi;
  late final bool _ownsAudio;
  bool _bootstrapping = true;
  bool _isAuthenticated = false;

  @override
  void initState() {
    super.initState();
    _ownsApi = widget.apiService == null;
    _ownsAudio = widget.audioService == null;
    _apiService = widget.apiService ?? ApiService();
    _audioService = widget.audioService ?? AudioService();
    _authRepository =
        widget.authRepository ?? AuthRepository(apiService: _apiService);
    _consultationRepository =
        widget.consultationRepository ??
        ConsultationRepository(apiService: _apiService);
    _voiceRepository =
        widget.voiceRepository ??
        VoiceRepository(apiService: _apiService, audioService: _audioService);
    _themeModeController = ThemeModeController(widget.initialThemeMode);
    _isAuthenticated = _authRepository.isAuthenticated;
    _authRepository.authListenable.addListener(_onAuthChanged);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await _authRepository.init();
    if (_authRepository.isAuthenticated) {
      try {
        await _authRepository.fetchMe();
      } catch (_) {
        // 401 automatically clears the stored token inside fetchMe();
        // transient network errors keep cached user so user can retry or logout.
      }
    }
    if (mounted) {
      setState(() {
        _isAuthenticated = _authRepository.isAuthenticated;
        _bootstrapping = false;
      });
    }
  }

  void _onAuthChanged() {
    final authed = _authRepository.isAuthenticated;
    if (mounted && authed != _isAuthenticated) {
      setState(() => _isAuthenticated = authed);
    }
  }

  @override
  void dispose() {
    _authRepository.authListenable.removeListener(_onAuthChanged);
    _themeModeController.dispose();
    if (_ownsApi) _apiService.dispose();
    if (_ownsAudio) _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ThemeModeScope(
      controller: _themeModeController,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _themeModeController,
        builder: (context, themeMode, _) => MaterialApp(
          title: 'MediAssist',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: _bootstrapping
                ? const _SplashScreen()
                : (_isAuthenticated
                      ? ChatScreen(
                          consultationRepository: _consultationRepository,
                          voiceRepository: _voiceRepository,
                          authRepository: _authRepository,
                        )
                      : AuthScreen(authRepository: _authRepository)),
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: ClinicalAmbientBackdrop(
        child: Center(
          child: MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MediAssistBrandMark(size: 68, iconSize: 34),
                const SizedBox(height: 20),
                const ExcludeSemantics(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Initializing MediAssist...',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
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
