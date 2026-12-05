import 'dart:typed_data';

/// Translation routing modes supported by the backend.
abstract final class TranslationModes {
  static const String dual = 'dual';
  static const String single = 'single';

  static bool isValid(String? value) => value == dual || value == single;
}

/// Chat message roles.
abstract final class ChatRoles {
  static const String user = 'user';
  static const String assistant = 'assistant';
}

/// Matches Arabic Unicode block characters to trigger RTL layout/directionality.
final RegExp _arabicCharRegex = RegExp(
  r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

final RegExp _rawDiagnosisLineRegex = RegExp(
  r'^\s*([1-3])\.\s*(.+?)\s*(?:\(\s*(\d+(?:\.\d+)?)\s*%\s*\))?\s*$',
);

final RegExp _renderedDiagnosisLineRegex = RegExp(
  r'^\s*([1-3])\.\s*(.+?)(?:\s*\(([^()]+)\))?(?:\s*[—-]\s*(\d+(?:\.\d+)?)\s*%)?\s*$',
);

final RegExp _percentOnlyRegex = RegExp(r'^(\d+(?:\.\d+)?)\s*%$');

bool containsArabic(String text) => _arabicCharRegex.hasMatch(text);

Map<String, dynamic> _asStringMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map<Object?, Object?>) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return const <String, dynamic>{};
}

List<String> _asStringList(Object? raw) {
  if (raw is! List<Object?>) return const <String>[];
  return raw.map((e) => e.toString()).toList();
}

/// Language / dialect preset selectable in the UI.
class LanguagePreset {
  final String id;
  final String label;
  final String language;
  final String? dialect;

  const LanguagePreset({
    required this.id,
    required this.label,
    required this.language,
    this.dialect,
  });

  static const List<LanguagePreset> presets = [
    LanguagePreset(id: 'auto', label: 'Auto', language: 'auto'),
    LanguagePreset(
      id: 'ar_tn',
      label: 'Tunisian Derja (تونسية)',
      language: 'ar',
      dialect: 'tn',
    ),
    LanguagePreset(
      id: 'ar_msa',
      label: 'Arabic MSA (فصحى)',
      language: 'ar',
      dialect: 'msa',
    ),
    LanguagePreset(
      id: 'arabizi_tn',
      label: 'Arabizi (3andi wja3...)',
      language: 'arabizi',
      dialect: 'tn',
    ),
    LanguagePreset(id: 'fr', label: 'French (Français)', language: 'fr'),
    LanguagePreset(id: 'en', label: 'English', language: 'en'),
  ];

  static LanguagePreset byId(String id) {
    return presets.firstWhere((p) => p.id == id, orElse: () => presets.first);
  }

  static LanguagePreset match(String? language, String? dialect) {
    if (language == null || language == 'auto') {
      return presets.first;
    }
    if (language == 'arabizi') {
      return byId('arabizi_tn');
    }
    if (language == 'ar') {
      return byId(dialect == 'tn' ? 'ar_tn' : 'ar_msa');
    }
    return presets.firstWhere(
      (p) => p.language == language,
      orElse: () => presets.first,
    );
  }
}

class UserProfile {
  final int id;
  final String username;
  final String? email;

  const UserProfile({required this.id, required this.username, this.email});

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] as num).toInt(),
      username: json['username'] as String,
      email: json['email'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'email': email,
  };
}

class DiagnosisItem {
  final int rank;
  final String nameEn;
  final String nameLocal;
  final double? probability;

  const DiagnosisItem({
    required this.rank,
    required this.nameEn,
    required this.nameLocal,
    this.probability,
  });

  factory DiagnosisItem.fromJson(Map<String, dynamic> json) {
    final probRaw = json['probability'];
    final fallbackName = (json['name_en'] ?? json['name'] ?? '') as String;
    return DiagnosisItem(
      rank: (json['rank'] as num).toInt(),
      nameEn: fallbackName,
      nameLocal: (json['name_local'] ?? fallbackName) as String,
      probability: probRaw is num ? probRaw.toDouble() : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'rank': rank,
    'name_en': nameEn,
    'name_local': nameLocal,
    'probability': probability,
  };
}

Map<int, DiagnosisItem> _parseEnglishDiagnoses(String? textEn) {
  final enMap = <int, DiagnosisItem>{};
  if (textEn == null || textEn.isEmpty) return enMap;

  for (final line in textEn.split('\n')) {
    final match = _rawDiagnosisLineRegex.firstMatch(line);
    if (match == null) continue;
    final rank = int.parse(match.group(1)!);
    final name = match.group(2)!.replaceAll('*', '').trim();
    final probGroup = match.group(3);
    final prob = probGroup != null ? double.tryParse(probGroup) : null;
    enMap[rank] = DiagnosisItem(
      rank: rank,
      nameEn: name,
      nameLocal: name,
      probability: prob,
    );
  }
  return enMap;
}

DiagnosisItem? _parseRenderedDiagnosisLine(
  String line,
  Map<int, DiagnosisItem> enMap,
) {
  final match = _renderedDiagnosisLineRegex.firstMatch(line);
  if (match == null) return null;

  final rank = int.parse(match.group(1)!);
  final localName = match.group(2)!.replaceAll('*', '').trim();
  final parenText = match.group(3)?.trim();
  final probGroup = match.group(4);
  var prob = probGroup != null ? double.tryParse(probGroup) : null;

  String? enNameFromParen;
  if (parenText != null) {
    final pctMatch = _percentOnlyRegex.firstMatch(parenText);
    if (pctMatch != null) {
      prob ??= double.tryParse(pctMatch.group(1)!);
    } else {
      enNameFromParen = parenText;
    }
  }

  final fromEn = enMap[rank];
  return DiagnosisItem(
    rank: rank,
    nameEn: fromEn?.nameEn ?? enNameFromParen ?? localName,
    nameLocal: localName,
    probability: prob ?? fromEn?.probability,
  );
}

/// Parses diagnosis items from raw English or rendered localized final text
/// (useful when loading saved consultation transcripts from GET /v1/consult/{sid}).
List<DiagnosisItem> parseDiagnosesFromText(String text, {String? textEn}) {
  final enMap = _parseEnglishDiagnoses(textEn);
  final items = <DiagnosisItem>[];

  for (final line in text.split('\n')) {
    final parsed = _parseRenderedDiagnosisLine(line, enMap);
    if (parsed != null) {
      items.add(parsed);
    }
  }

  if (items.isNotEmpty) {
    return items;
  }
  return enMap.values.toList()..sort((a, b) => a.rank.compareTo(b.rank));
}

/// UI interaction hint attached to a diagnostic follow-up question.
class QuestionUiHint {
  final String kind;
  final int minVal;
  final int maxVal;
  final int step;
  final int initial;
  final String? label;
  final String? minLabel;
  final String? maxLabel;

  const QuestionUiHint({
    this.kind = 'none',
    this.minVal = 0,
    this.maxVal = 10,
    this.step = 1,
    this.initial = 5,
    this.label,
    this.minLabel,
    this.maxLabel,
  });

  factory QuestionUiHint.fromJson(Map<String, dynamic> json) {
    final minVal = (json['min_val'] as num?)?.toInt() ?? 0;
    final rawMax = (json['max_val'] as num?)?.toInt() ?? 10;
    final maxVal = rawMax > minVal ? rawMax : minVal + 10;
    final rawStep = (json['step'] as num?)?.toInt() ?? 1;
    final step = rawStep > 0 ? rawStep : 1;
    final rawInitial =
        (json['initial'] as num?)?.toInt() ?? ((minVal + maxVal) ~/ 2);
    final initial = rawInitial.clamp(minVal, maxVal);

    return QuestionUiHint(
      kind: (json['kind'] ?? 'none').toString(),
      minVal: minVal,
      maxVal: maxVal,
      step: step,
      initial: initial,
      label: json['label'] as String?,
      minLabel: json['min_label'] as String?,
      maxLabel: json['max_label'] as String?,
    );
  }

  static const List<String> _sliderKeywords = [
    'how intense',
    'pain intensity',
    'pain level',
    '0 to 10',
    '0-10',
    'how precisely is the pain',
    'how fast did the pain',
    'rate your pain',
    'scale of 0',
    'from 0 to 10',
  ];

  /// Fallback inference for transcripts or partial responses without `ui_hint`.
  static QuestionUiHint? inferFromText({
    required String text,
    String? textEn,
    String language = 'auto',
    String? dialect,
  }) {
    final primary = (textEn != null && textEn.trim().isNotEmpty ? textEn : text)
        .toLowerCase();
    final rawLower = text.toLowerCase();

    final matchesSlider = _sliderKeywords.any(
      (kw) => primary.contains(kw) || rawLower.contains(kw),
    );
    if (!matchesSlider) {
      return null;
    }

    return const QuestionUiHint(
      kind: 'slider',
      minVal: 0,
      maxVal: 10,
      step: 1,
      initial: 5,
    );
  }
}

/// Structured final clinical diagnosis report returned by the backend.
class DiagnosisReportModel {
  final String reportId;
  final double generatedAt;
  final String patientSummary;
  final List<String> reportedSymptoms;
  final DiagnosisItem primaryDiagnosis;
  final List<DiagnosisItem> topDiagnoses;
  final List<String> recommendations;
  final String disclaimer;
  final String markdownText;

  const DiagnosisReportModel({
    required this.reportId,
    required this.generatedAt,
    required this.patientSummary,
    required this.reportedSymptoms,
    required this.primaryDiagnosis,
    required this.topDiagnoses,
    required this.recommendations,
    required this.disclaimer,
    required this.markdownText,
  });

  factory DiagnosisReportModel.fromJson(Map<String, dynamic> json) {
    final rawTop = json['top_diagnoses'] as List<Object?>? ?? const [];
    final topDiagnoses = rawTop
        .whereType<Map<Object?, Object?>>()
        .map((e) => DiagnosisItem.fromJson(_asStringMap(e)))
        .toList();

    final rawPrimary = _asStringMap(json['primary_diagnosis']);
    final primaryDiagnosis = rawPrimary.isNotEmpty
        ? DiagnosisItem.fromJson(rawPrimary)
        : (topDiagnoses.isNotEmpty
              ? topDiagnoses.first
              : const DiagnosisItem(
                  rank: 1,
                  nameEn: 'Unknown',
                  nameLocal: 'Unknown',
                ));

    return DiagnosisReportModel(
      reportId: (json['report_id'] ?? '').toString(),
      generatedAt: (json['generated_at'] as num?)?.toDouble() ?? 0.0,
      patientSummary: (json['patient_summary'] ?? '').toString(),
      reportedSymptoms: _asStringList(json['reported_symptoms']),
      primaryDiagnosis: primaryDiagnosis,
      topDiagnoses: topDiagnoses,
      recommendations: _asStringList(json['recommendations']),
      disclaimer: (json['disclaimer'] ?? '').toString(),
      markdownText: (json['markdown_text'] ?? '').toString(),
    );
  }
}

class ChatMessage {
  final String id;
  final String role;
  final String text;
  final String? textEn;
  final List<DiagnosisItem> diagnoses;
  final DiagnosisItem? primaryDiagnosis;
  final DiagnosisReportModel? report;
  final List<String> suggestions;
  final QuestionUiHint? uiHint;
  final List<String> warnings;
  final bool isFinal;
  final String? stageLabel;
  final bool isStreaming;

  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    this.textEn,
    this.diagnoses = const [],
    this.primaryDiagnosis,
    this.report,
    this.suggestions = const [],
    this.uiHint,
    this.warnings = const [],
    this.isFinal = false,
    this.stageLabel,
    this.isStreaming = false,
  });

  ChatMessage copyWith({
    String? id,
    String? role,
    String? text,
    String? textEn,
    List<DiagnosisItem>? diagnoses,
    DiagnosisItem? primaryDiagnosis,
    DiagnosisReportModel? report,
    List<String>? suggestions,
    QuestionUiHint? uiHint,
    List<String>? warnings,
    bool? isFinal,
    String? stageLabel,
    bool? isStreaming,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      text: text ?? this.text,
      textEn: textEn ?? this.textEn,
      diagnoses: diagnoses ?? this.diagnoses,
      primaryDiagnosis: primaryDiagnosis ?? this.primaryDiagnosis,
      report: report ?? this.report,
      suggestions: suggestions ?? this.suggestions,
      uiHint: uiHint ?? this.uiHint,
      warnings: warnings ?? this.warnings,
      isFinal: isFinal ?? this.isFinal,
      stageLabel: stageLabel,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }
}

class ConsultationSummary {
  final String id;
  final String language;
  final String? dialect;
  final String translationMode;
  final bool finished;
  final int turnCount;
  final String preview;
  final double createdAt;
  final double updatedAt;

  const ConsultationSummary({
    required this.id,
    required this.language,
    this.dialect,
    required this.translationMode,
    required this.finished,
    required this.turnCount,
    required this.preview,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ConsultationSummary.fromJson(Map<String, dynamic> json) {
    return ConsultationSummary(
      id: json['id'] as String,
      language: (json['language'] ?? 'auto') as String,
      dialect: json['dialect'] as String?,
      translationMode:
          (json['translation_mode'] ?? TranslationModes.dual) as String,
      finished: (json['finished'] as bool?) ?? false,
      turnCount: (json['turn_count'] as num?)?.toInt() ?? 0,
      preview: (json['preview'] ?? '') as String,
      createdAt: (json['created_at'] as num?)?.toDouble() ?? 0.0,
      updatedAt: (json['updated_at'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class ConsultationDetail {
  final String sessionId;
  final String language;
  final String? dialect;
  final String translationMode;
  final bool finished;
  final List<ChatMessage> transcript;
  final double createdAt;

  const ConsultationDetail({
    required this.sessionId,
    required this.language,
    this.dialect,
    required this.translationMode,
    required this.finished,
    required this.transcript,
    required this.createdAt,
  });

  factory ConsultationDetail.fromJson(Map<String, dynamic> json) {
    final rawTranscript = json['transcript'] as List<Object?>? ?? const [];
    final finished = (json['finished'] as bool?) ?? false;
    final sessionId = json['session_id'] as String;
    final language = (json['language'] ?? 'auto') as String;
    final dialect = json['dialect'] as String?;
    final messages = <ChatMessage>[];

    for (var i = 0; i < rawTranscript.length; i++) {
      final item = _asStringMap(rawTranscript[i]);
      final role = (item['role'] ?? ChatRoles.assistant) as String;
      final text = (item['text'] ?? '') as String;
      final textEn = item['text_en'] as String?;
      final isLastEntry = i == rawTranscript.length - 1;
      final isLastAssistant =
          finished && role == ChatRoles.assistant && isLastEntry;

      final rawDiagnoses = item['diagnoses'] as List<Object?>? ?? const [];
      final parsedJsonDiagnoses = rawDiagnoses
          .whereType<Map<Object?, Object?>>()
          .map((e) => DiagnosisItem.fromJson(_asStringMap(e)))
          .toList();
      final diagnoses = parsedJsonDiagnoses.isNotEmpty
          ? parsedJsonDiagnoses
          : (isLastAssistant
                ? parseDiagnosesFromText(text, textEn: textEn)
                : const <DiagnosisItem>[]);

      final rawPrimary = _asStringMap(item['primary_diagnosis']);
      final primaryDiagnosis = rawPrimary.isNotEmpty
          ? DiagnosisItem.fromJson(rawPrimary)
          : null;

      final rawReport = _asStringMap(item['report']);
      final report = rawReport.isNotEmpty
          ? DiagnosisReportModel.fromJson(rawReport)
          : null;

      final suggestions = _asStringList(
        item['suggestions'],
      ).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

      final rawUiHint = _asStringMap(item['ui_hint']);
      var uiHint = rawUiHint.isNotEmpty
          ? QuestionUiHint.fromJson(rawUiHint)
          : null;
      if (!finished &&
          isLastEntry &&
          role == ChatRoles.assistant &&
          uiHint == null) {
        uiHint = QuestionUiHint.inferFromText(
          text: text,
          textEn: textEn,
          language: language,
          dialect: dialect,
        );
      }

      final isFinal =
          isLastAssistant &&
          (diagnoses.isNotEmpty || primaryDiagnosis != null || report != null);

      messages.add(
        ChatMessage(
          id: 'hist_${sessionId}_$i',
          role: role,
          text: text,
          textEn: textEn,
          diagnoses: diagnoses,
          primaryDiagnosis: primaryDiagnosis,
          report: report,
          suggestions: suggestions,
          uiHint: uiHint,
          isFinal: isFinal,
        ),
      );
    }

    return ConsultationDetail(
      sessionId: sessionId,
      language: language,
      dialect: dialect,
      translationMode:
          (json['translation_mode'] ?? TranslationModes.dual) as String,
      finished: finished,
      transcript: messages,
      createdAt: (json['created_at'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class HealthStatus {
  final bool ok;
  final List<String> lmstudioModels;
  final String diagModel;
  final String translatorModel;
  final bool diagLoaded;
  final bool translatorLoaded;
  final String defaultTranslationMode;
  final String? error;

  const HealthStatus({
    required this.ok,
    required this.lmstudioModels,
    required this.diagModel,
    required this.translatorModel,
    required this.diagLoaded,
    required this.translatorLoaded,
    required this.defaultTranslationMode,
    this.error,
  });

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      ok: (json['ok'] as bool?) ?? false,
      lmstudioModels: _asStringList(json['lmstudio_models']),
      diagModel: (json['diag_model'] ?? 'mediassist') as String,
      translatorModel: (json['translator_model'] ?? '') as String,
      diagLoaded: (json['diag_loaded'] as bool?) ?? false,
      translatorLoaded: (json['translator_loaded'] as bool?) ?? false,
      defaultTranslationMode:
          (json['default_translation_mode'] ?? TranslationModes.dual) as String,
      error: json['error'] as String?,
    );
  }
}

class SseEvent {
  final String event;
  final Map<String, dynamic> data;

  const SseEvent(this.event, this.data);
}

class TranslateTestResult {
  final String language;
  final String? dialect;
  final String translationMode;
  final String textEn;
  final String? roundtripLocal;
  final List<String> warnings;

  const TranslateTestResult({
    required this.language,
    this.dialect,
    required this.translationMode,
    required this.textEn,
    this.roundtripLocal,
    required this.warnings,
  });

  factory TranslateTestResult.fromJson(Map<String, dynamic> json) {
    return TranslateTestResult(
      language: (json['language'] ?? 'auto') as String,
      dialect: json['dialect'] as String?,
      translationMode:
          (json['translation_mode'] ?? TranslationModes.dual) as String,
      textEn: (json['text_en'] ?? '') as String,
      roundtripLocal: json['roundtrip_local'] as String?,
      warnings: _asStringList(json['warnings']),
    );
  }
}

class SttResult {
  final String text;
  final String language;
  final String? dialect;
  final String? whisperLanguage;
  final double languageProbability;

  const SttResult({
    required this.text,
    required this.language,
    this.dialect,
    this.whisperLanguage,
    required this.languageProbability,
  });

  factory SttResult.fromJson(Map<String, dynamic> json) {
    return SttResult(
      text: (json['text'] ?? '') as String,
      language: (json['language'] ?? 'auto') as String,
      dialect: json['dialect'] as String?,
      whisperLanguage: json['whisper_language'] as String?,
      languageProbability:
          (json['language_probability'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class TtsResult {
  final Uint8List audioBytes;
  final String voice;
  final String engine;

  const TtsResult({
    required this.audioBytes,
    required this.voice,
    required this.engine,
  });
}
