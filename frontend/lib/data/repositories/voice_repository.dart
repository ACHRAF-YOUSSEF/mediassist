import 'package:flutter/foundation.dart';

import '../../domain/models/models.dart';
import '../services/api_service.dart';
import '../services/audio_service.dart';

class VoiceRepository {
  final ApiService _apiService;
  final AudioService _audioService;
  final Listenable _listenable;

  VoiceRepository({
    required ApiService apiService,
    required AudioService audioService,
  }) : _apiService = apiService,
       _audioService = audioService,
       _listenable = Listenable.merge([apiService, audioService]);

  bool get autoTts => _apiService.autoTts;
  bool get isRecording => _audioService.isRecording;
  bool get isPlaying => _audioService.isPlaying;
  String? get activePlayingMessageId => _audioService.activeMessageId;
  String? get activeVoiceLabel => _audioService.activeVoiceLabel;
  String? get lastError => _audioService.lastError;
  Listenable get listenable => _listenable;

  Future<void> setAutoTts(bool value) => _apiService.setAutoTts(value);

  Future<void> playText({
    required String text,
    required String messageId,
    String language = 'auto',
    String? dialect,
  }) async {
    final tts = await _apiService.synthesizeSpeech(
      text: text,
      language: language,
      dialect: dialect,
    );
    await _audioService.playMp3(
      tts.audioBytes,
      messageId: messageId,
      voiceLabel: tts.voice,
    );
  }

  Future<void> stopPlayback() => _audioService.stopPlayback();

  Future<bool> startRecording() => _audioService.startRecording();

  Future<SttResult?> stopAndTranscribe({
    String language = 'auto',
    String? dialect,
  }) async {
    final recorded = await _audioService.stopRecording();
    if (recorded == null) return null;
    return _apiService.transcribeAudio(
      bytes: recorded.bytes,
      filename: recorded.filename,
      language: language,
      dialect: dialect,
    );
  }

  Future<SttResult?> pickAndTranscribeFile({
    String language = 'auto',
    String? dialect,
  }) async {
    final picked = await _audioService.pickAudioFile();
    if (picked == null) return null;
    return _apiService.transcribeAudio(
      bytes: picked.bytes,
      filename: picked.filename,
      language: language,
      dialect: dialect,
    );
  }
}
