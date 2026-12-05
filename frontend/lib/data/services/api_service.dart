import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

Map<String, dynamic> _coerceStringMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map<Object?, Object?>) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return const <String, dynamic>{};
}

class _SseEventAccumulator {
  String? _currentEvent;
  final List<String> _dataBuffer = <String>[];

  void processLine(String line) {
    if (line.startsWith(':')) {
      return;
    }
    if (line.startsWith('event:')) {
      _currentEvent = line.substring(6).trim();
      return;
    }
    if (line.startsWith('data:')) {
      var value = line.substring(5);
      if (value.startsWith(' ')) {
        value = value.substring(1);
      }
      _dataBuffer.add(value);
    }
  }

  SseEvent? flush() {
    if (_dataBuffer.isEmpty) {
      _currentEvent = null;
      return null;
    }
    final rawData = _dataBuffer.join('\n').trim();
    final eventName = (_currentEvent == null || _currentEvent!.isEmpty)
        ? 'message'
        : _currentEvent!;
    _currentEvent = null;
    _dataBuffer.clear();

    if (rawData.isEmpty) {
      return null;
    }
    return SseEvent(eventName, _decodeSsePayload(rawData));
  }

  Map<String, dynamic> _decodeSsePayload(String rawData) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is Map<Object?, Object?>) {
        return _coerceStringMap(decoded);
      }
      return <String, dynamic>{'value': decoded};
    } on FormatException {
      return <String, dynamic>{'raw': rawData};
    }
  }
}

/// Parses an HTTP `text/event-stream` byte stream into [SseEvent] objects.
///
/// Handles arbitrary TCP chunk splits, multi-byte UTF-8 sequences, CRLF/LF line
/// endings, and multi-line `data:` fields cleanly.
Stream<SseEvent> parseSseStream(Stream<List<int>> byteStream) async* {
  final accumulator = _SseEventAccumulator();
  final lines = byteStream
      .transform(utf8.decoder)
      .transform(const LineSplitter());

  await for (final line in lines) {
    if (line.isEmpty) {
      final event = accumulator.flush();
      if (event != null) {
        yield event;
      }
      continue;
    }
    accumulator.processLine(line);
  }

  final trailing = accumulator.flush();
  if (trailing != null) {
    yield trailing;
  }
}

class ApiService extends ChangeNotifier {
  static const String defaultBaseUrl = 'http://localhost:8000';
  static const String _prefBaseUrl = 'mediassist_base_url';
  static const String _prefToken = 'mediassist_token';
  static const String _prefUser = 'mediassist_user';
  static const String _prefTranslationMode = 'mediassist_translation_mode';
  static const String _prefAutoTts = 'mediassist_auto_tts';

  final http.Client _client;

  String _baseUrl = defaultBaseUrl;
  String? _token;
  UserProfile? _user;
  String _translationMode = TranslationModes.dual;
  bool _autoTts = false;
  bool _initialized = false;

  ApiService({http.Client? client}) : _client = client ?? http.Client();

  String get baseUrl => _baseUrl;
  String? get token => _token;
  UserProfile? get user => _user;
  String get translationMode => _translationMode;
  bool get autoTts => _autoTts;
  bool get isAuthenticated => _token != null && _token!.isNotEmpty;
  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = _normalizeUrl(prefs.getString(_prefBaseUrl) ?? defaultBaseUrl);
    _token = prefs.getString(_prefToken);
    _user = _decodeStoredUser(prefs.getString(_prefUser));

    final savedMode = prefs.getString(_prefTranslationMode);
    if (TranslationModes.isValid(savedMode)) {
      _translationMode = savedMode!;
    }
    _autoTts = prefs.getBool(_prefAutoTts) ?? false;
    _initialized = true;
    notifyListeners();
  }

  UserProfile? _decodeStoredUser(String? rawUser) {
    if (rawUser == null || rawUser.isEmpty) return null;
    try {
      final decoded = jsonDecode(rawUser);
      if (decoded is Map<Object?, Object?>) {
        return UserProfile.fromJson(_coerceStringMap(decoded));
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  String _normalizeUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _headers({bool jsonBody = false, bool auth = true}) {
    final map = <String, String>{};
    if (jsonBody) {
      map['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (auth && _token != null && _token!.isNotEmpty) {
      map['Authorization'] = 'Bearer $_token';
    }
    return map;
  }

  Future<void> setBaseUrl(String url) async {
    _baseUrl = _normalizeUrl(url);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefBaseUrl, _baseUrl);
    notifyListeners();
  }

  Future<void> setTranslationMode(String mode) async {
    if (!TranslationModes.isValid(mode)) return;
    _translationMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefTranslationMode, mode);
    notifyListeners();
  }

  Future<void> setAutoTts(bool value) async {
    _autoTts = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoTts, value);
    notifyListeners();
  }

  Future<void> _saveAuth(String token, UserProfile user) async {
    _token = token;
    _user = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefToken, token);
    await prefs.setString(_prefUser, jsonEncode(user.toJson()));
    notifyListeners();
  }

  Future<void> logout() async {
    _token = null;
    _user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefToken);
    await prefs.remove(_prefUser);
    notifyListeners();
  }

  String _extractErrorFromBytes(Uint8List bytes, int statusCode) {
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<Object?, Object?>) {
        final detail = decoded['detail'] ?? decoded['error'];
        if (detail != null) {
          return detail.toString();
        }
      }
    } catch (_) {
      // Fall back to raw text or HTTP status.
    }
    return text.isNotEmpty ? text : 'HTTP $statusCode';
  }

  void _ensureSuccess(http.Response resp) {
    if (resp.statusCode >= 400) {
      throw ApiException(
        resp.statusCode,
        _extractErrorFromBytes(resp.bodyBytes, resp.statusCode),
      );
    }
  }

  Map<String, dynamic> _decodeJsonObject(http.Response resp) {
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is Map<Object?, Object?>) {
      return _coerceStringMap(decoded);
    }
    throw ApiException(resp.statusCode, 'Expected JSON object response');
  }

  Future<UserProfile> _authenticate(
    String path,
    Map<String, dynamic> body,
  ) async {
    final resp = await _client
        .post(
          _uri(path),
          headers: _headers(jsonBody: true, auth: false),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    _ensureSuccess(resp);
    final data = _decodeJsonObject(resp);
    final token = data['access_token'] as String;
    final user = UserProfile.fromJson(_coerceStringMap(data['user']));
    await _saveAuth(token, user);
    return user;
  }

  Future<HealthStatus> checkHealth() async {
    final resp = await _client
        .get(_uri('/health'))
        .timeout(const Duration(seconds: 8));
    _ensureSuccess(resp);
    return HealthStatus.fromJson(_decodeJsonObject(resp));
  }

  Future<UserProfile> register({
    required String username,
    required String password,
    String? email,
  }) async {
    final body = <String, dynamic>{
      'username': username.trim(),
      'password': password,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
    };
    return _authenticate('/v1/auth/register', body);
  }

  Future<UserProfile> login({
    required String username,
    required String password,
  }) async {
    return _authenticate('/v1/auth/login', <String, dynamic>{
      'username': username.trim(),
      'password': password,
    });
  }

  Future<UserProfile> fetchMe() async {
    final resp = await _client
        .get(_uri('/v1/auth/me'), headers: _headers())
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode == 401) {
      await logout();
    }
    _ensureSuccess(resp);
    final user = UserProfile.fromJson(_decodeJsonObject(resp));
    _user = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUser, jsonEncode(user.toJson()));
    notifyListeners();
    return user;
  }

  Future<List<ConsultationSummary>> listConsultations() async {
    final resp = await _client
        .get(_uri('/v1/consultations'), headers: _headers())
        .timeout(const Duration(seconds: 15));
    _ensureSuccess(resp);
    final data = _decodeJsonObject(resp);
    final rawList = data['consultations'] as List<Object?>? ?? const [];
    return rawList
        .map((e) => ConsultationSummary.fromJson(_coerceStringMap(e)))
        .toList();
  }

  Future<ConsultationDetail> getConsultation(String sessionId) async {
    final resp = await _client
        .get(_uri('/v1/consult/$sessionId'), headers: _headers())
        .timeout(const Duration(seconds: 15));
    _ensureSuccess(resp);
    return ConsultationDetail.fromJson(_decodeJsonObject(resp));
  }

  Future<void> deleteConsultation(String sessionId) async {
    final resp = await _client
        .delete(_uri('/v1/consult/$sessionId'), headers: _headers())
        .timeout(const Duration(seconds: 15));
    _ensureSuccess(resp);
  }

  Stream<SseEvent> startConsultStream({
    required String message,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) async* {
    final body = <String, dynamic>{
      'message': message,
      'language': language,
      if (dialect != null && dialect.isNotEmpty) 'dialect': dialect,
      'translation_mode': translationMode ?? _translationMode,
    };
    yield* _postSse('/v1/consult/stream', body);
  }

  Stream<SseEvent> sendMessageStream({
    required String sessionId,
    required String message,
    String? translationMode,
  }) async* {
    final body = <String, dynamic>{
      'message': message,
      'translation_mode': translationMode ?? _translationMode,
    };
    yield* _postSse('/v1/consult/$sessionId/messages/stream', body);
  }

  Stream<SseEvent> _postSse(String path, Map<String, dynamic> body) async* {
    final req = http.Request('POST', _uri(path))
      ..headers.addAll(_headers(jsonBody: true))
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode(body);

    final streamed = await _client.send(req);
    if (streamed.statusCode >= 400) {
      final bytes = await streamed.stream.toBytes();
      throw ApiException(
        streamed.statusCode,
        _extractErrorFromBytes(bytes, streamed.statusCode),
      );
    }

    yield* parseSseStream(streamed.stream);
  }

  Future<TranslateTestResult> translateTest({
    required String text,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) async {
    final body = <String, dynamic>{
      'text': text,
      'language': language,
      if (dialect != null && dialect.isNotEmpty) 'dialect': dialect,
      'translation_mode': translationMode ?? _translationMode,
    };
    final resp = await _client
        .post(
          _uri('/v1/translate/test'),
          headers: _headers(jsonBody: true),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 60));
    _ensureSuccess(resp);
    return TranslateTestResult.fromJson(_decodeJsonObject(resp));
  }

  Future<TtsResult> synthesizeSpeech({
    required String text,
    String language = 'auto',
    String? dialect,
    String? voice,
  }) async {
    final body = <String, dynamic>{
      'text': text,
      'language': language,
      if (dialect != null && dialect.isNotEmpty) 'dialect': dialect,
      if (voice != null && voice.isNotEmpty) 'voice': voice,
    };
    final resp = await _client
        .post(
          _uri('/v1/audio/tts'),
          headers: _headers(jsonBody: true),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    _ensureSuccess(resp);

    return TtsResult(
      audioBytes: resp.bodyBytes,
      voice: _headerLookup(resp.headers, 'x-tts-voice', 'default'),
      engine: _headerLookup(resp.headers, 'x-tts-engine', 'tts'),
    );
  }

  String _headerLookup(
    Map<String, String> headers,
    String key,
    String fallback,
  ) {
    final target = key.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target && entry.value.isNotEmpty) {
        return entry.value;
      }
    }
    return fallback;
  }

  Future<SttResult> transcribeAudio({
    required Uint8List bytes,
    required String filename,
    String language = 'auto',
    String? dialect,
  }) async {
    final req = http.MultipartRequest('POST', _uri('/v1/audio/stt'));
    req.headers.addAll(_headers(jsonBody: false));
    req.fields['language'] = language;
    if (dialect != null && dialect.isNotEmpty) {
      req.fields['dialect'] = dialect;
    }
    req.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: filename),
    );

    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 60));
    final resp = await http.Response.fromStream(streamed);
    _ensureSuccess(resp);
    return SttResult.fromJson(_decodeJsonObject(resp));
  }

  Future<Map<String, dynamic>> getVoices() async {
    final resp = await _client
        .get(_uri('/v1/audio/voices'))
        .timeout(const Duration(seconds: 10));
    _ensureSuccess(resp);
    return _decodeJsonObject(resp);
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}
