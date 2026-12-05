import 'package:flutter/foundation.dart';

import '../../domain/models/models.dart';
import '../services/api_service.dart';

class ConsultationRepository {
  final ApiService _apiService;

  ConsultationRepository({required this._apiService});

  String get translationMode => _apiService.translationMode;
  Listenable get listenable => _apiService;

  Future<void> setTranslationMode(String mode) =>
      _apiService.setTranslationMode(mode);

  Future<List<ConsultationSummary>> listConsultations() =>
      _apiService.listConsultations();

  Future<ConsultationDetail> getConsultation(String sessionId) =>
      _apiService.getConsultation(sessionId);

  Future<void> deleteConsultation(String sessionId) =>
      _apiService.deleteConsultation(sessionId);

  Stream<SseEvent> startConsultStream({
    required String message,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) {
    return _apiService.startConsultStream(
      message: message,
      language: language,
      dialect: dialect,
      translationMode: translationMode ?? _apiService.translationMode,
    );
  }

  Stream<SseEvent> sendMessageStream({
    required String sessionId,
    required String message,
    String? translationMode,
  }) {
    return _apiService.sendMessageStream(
      sessionId: sessionId,
      message: message,
      translationMode: translationMode ?? _apiService.translationMode,
    );
  }

  Future<TranslateTestResult> translateTest({
    required String text,
    String language = 'auto',
    String? dialect,
    String? translationMode,
  }) {
    return _apiService.translateTest(
      text: text,
      language: language,
      dialect: dialect,
      translationMode: translationMode ?? _apiService.translationMode,
    );
  }
}
