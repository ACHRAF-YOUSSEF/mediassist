import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import 'audio_io_stub.dart' if (dart.library.io) 'audio_io_native.dart';

class RecordedAudio {
  final Uint8List bytes;
  final String filename;

  const RecordedAudio({required this.bytes, required this.filename});
}

class AudioService extends ChangeNotifier {
  AudioPlayer? _player;
  AudioRecorder? _recorder;
  StreamSubscription<PlayerState>? _playerSub;

  bool _isPlaying = false;
  String? _activeMessageId;
  String? _activeVoiceLabel;
  bool _isRecording = false;
  String? _lastError;
  bool _disposed = false;

  bool get isPlaying => _isPlaying;
  String? get activeMessageId => _activeMessageId;
  String? get activeVoiceLabel => _activeVoiceLabel;
  bool get isRecording => _isRecording;
  String? get lastError => _lastError;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _clearPlaybackState({String? error}) {
    _isPlaying = false;
    _activeMessageId = null;
    _activeVoiceLabel = null;
    if (error != null) {
      _lastError = error;
    }
    _safeNotify();
  }

  AudioPlayer? _ensurePlayer() {
    if (_player != null) return _player;
    try {
      final player = AudioPlayer();
      _playerSub = player.onPlayerStateChanged.listen(_onPlayerStateChanged);
      _player = player;
      return _player;
    } catch (e) {
      _lastError = 'Audio playback unavailable: $e';
      _safeNotify();
      return null;
    }
  }

  void _onPlayerStateChanged(PlayerState state) {
    if (_disposed) return;
    final ended =
        state == PlayerState.completed ||
        state == PlayerState.stopped ||
        state == PlayerState.disposed;
    if (ended && (_isPlaying || _activeMessageId != null)) {
      _clearPlaybackState();
    }
  }

  AudioRecorder? _ensureRecorder() {
    if (_recorder != null) return _recorder;
    try {
      _recorder = AudioRecorder();
      return _recorder;
    } catch (e) {
      _lastError = 'Audio recording unavailable: $e';
      _safeNotify();
      return null;
    }
  }

  Future<void> playMp3(
    Uint8List bytes, {
    String? messageId,
    String? voiceLabel,
  }) async {
    _lastError = null;
    final player = _ensurePlayer();
    if (player == null) return;

    try {
      await player.stop();
      _isPlaying = true;
      _activeMessageId = messageId;
      _activeVoiceLabel = voiceLabel;
      _safeNotify();

      await player.play(BytesSource(bytes, mimeType: 'audio/mpeg'));
    } catch (e) {
      _clearPlaybackState(error: 'Playback failed: $e');
    }
  }

  Future<void> stopPlayback() async {
    try {
      await _player?.stop();
    } catch (_) {
      // Ignore stop errors if backend wasn't initialized.
    } finally {
      _clearPlaybackState();
    }
  }

  Future<bool> startRecording() async {
    _lastError = null;
    final recorder = _ensureRecorder();
    if (recorder == null) return false;

    try {
      if (!await recorder.hasPermission()) {
        _lastError = 'Microphone permission denied.';
        _safeNotify();
        return false;
      }

      final started = await _startPlatformRecording(recorder);
      if (!started) return false;

      _isRecording = true;
      _safeNotify();
      return true;
    } catch (e) {
      _isRecording = false;
      _lastError = 'Failed to start recording: $e';
      _safeNotify();
      return false;
    }
  }

  Future<AudioEncoder> _pickWebEncoder(AudioRecorder recorder) async {
    for (final candidate in const [
      AudioEncoder.opus,
      AudioEncoder.aacLc,
      AudioEncoder.wav,
    ]) {
      try {
        if (await recorder.isEncoderSupported(candidate)) {
          return candidate;
        }
      } catch (_) {
        // Ignore capability probe error and try next encoder.
      }
    }
    return AudioEncoder.wav;
  }

  String _filenameForContentType(String? contentType) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('wav') || ct.contains('wave')) return 'recording.wav';
    if (ct.contains('mp4') || ct.contains('aac') || ct.contains('m4a')) {
      return 'recording.m4a';
    }
    if (ct.contains('ogg') || ct.contains('opus') && !ct.contains('webm')) {
      return 'recording.ogg';
    }
    if (ct.contains('mpeg') || ct.contains('mp3')) return 'recording.mp3';
    return 'recording.webm';
  }

  Future<bool> _startPlatformRecording(AudioRecorder recorder) async {
    if (kIsWeb) {
      final encoder = await _pickWebEncoder(recorder);
      await recorder.start(
        RecordConfig(encoder: encoder, sampleRate: 16000, numChannels: 1),
        path: '',
      );
      return true;
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = await buildTempAudioPath('mediassist_rec_$ts.wav');
    if (path == null) {
      _lastError = 'Temporary directory unavailable for recording.';
      _safeNotify();
      return false;
    }
    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
    return true;
  }

  Future<RecordedAudio?> stopRecording() async {
    final recorder = _recorder;
    if (recorder == null || !_isRecording) {
      _isRecording = false;
      _safeNotify();
      return null;
    }

    try {
      final outputPath = await recorder.stop();
      _isRecording = false;
      _safeNotify();

      if (outputPath == null || outputPath.isEmpty) {
        _lastError = 'Recording produced no audio output.';
        _safeNotify();
        return null;
      }
      return await _readRecordedOutput(outputPath);
    } catch (e) {
      _isRecording = false;
      _lastError = 'Failed to stop recording: $e';
      _safeNotify();
      return null;
    }
  }

  Future<RecordedAudio?> _readRecordedOutput(String outputPath) async {
    if (kIsWeb) {
      final resp = await http.get(Uri.parse(outputPath));
      if (resp.statusCode >= 400 || resp.bodyBytes.isEmpty) {
        _lastError = 'Failed to read recorded browser audio.';
        _safeNotify();
        return null;
      }
      final filename = _filenameForContentType(resp.headers['content-type']);
      return RecordedAudio(bytes: resp.bodyBytes, filename: filename);
    }

    final bytes = await readAndDeleteFile(outputPath);
    if (bytes == null || bytes.isEmpty) {
      _lastError = 'Recorded audio file was empty.';
      _safeNotify();
      return null;
    }
    return RecordedAudio(bytes: bytes, filename: 'recording.wav');
  }

  Future<RecordedAudio?> pickAudioFile() async {
    _lastError = null;
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select audio recording',
        type: FileType.custom,
        allowedExtensions: const ['wav', 'mp3', 'ogg', 'm4a', 'webm'],
      );
      if (picked == null) return null;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        _lastError = 'Selected audio file is empty.';
        _safeNotify();
        return null;
      }
      return RecordedAudio(bytes: bytes, filename: picked.name);
    } catch (e) {
      _lastError = 'Could not pick audio file: $e';
      _safeNotify();
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_playerSub?.cancel());
    try {
      unawaited(_player?.dispose());
    } catch (_) {}
    try {
      unawaited(_recorder?.dispose());
    } catch (_) {}
    super.dispose();
  }
}
