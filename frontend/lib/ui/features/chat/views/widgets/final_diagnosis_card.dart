import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';

class FinalDiagnosisCard extends StatelessWidget {
  final List<DiagnosisItem> diagnoses;
  final String rawText;
  final DiagnosisItem? primaryDiagnosis;
  final DiagnosisReportModel? report;

  const FinalDiagnosisCard({
    super.key,
    required this.diagnoses,
    required this.rawText,
    this.primaryDiagnosis,
    this.report,
  });

  DiagnosisReportModel _resolveReport(
    DiagnosisItem? primary,
    List<DiagnosisItem> topThree,
  ) {
    if (report != null) {
      return report!;
    }
    final fallbackPrimary =
        primary ??
        (topThree.isNotEmpty
            ? topThree.first
            : const DiagnosisItem(
                rank: 1,
                nameEn: 'Clinical Assessment',
                nameLocal: 'Clinical Assessment',
              ));
    final md = _buildFallbackMarkdown(fallbackPrimary, topThree);
    return DiagnosisReportModel(
      reportId: '',
      generatedAt: 0,
      patientSummary: 'Clinical differential summary based on consultation.',
      reportedSymptoms: const [],
      primaryDiagnosis: fallbackPrimary,
      topDiagnoses: topThree,
      recommendations: const [
        'Discuss these differential findings with a qualified physician.',
        'Seek urgent care if symptoms worsen or red-flag signs develop.',
      ],
      disclaimer: _EmergencyDisclaimer.disclaimerText,
      markdownText: md,
    );
  }

  String _buildFallbackMarkdown(
    DiagnosisItem primary,
    List<DiagnosisItem> topThree,
  ) {
    final buf = StringBuffer()
      ..writeln('# MediAssist Clinical Consultation Report')
      ..writeln()
      ..writeln('## Most Likely Diagnosis')
      ..writeln('- **${primary.nameLocal}** (${primary.nameEn})')
      ..writeln()
      ..writeln('## Top 3 Differential Diagnoses');
    for (final item in topThree) {
      final prob = item.probability != null
          ? ' — ${_formatProbability(item.probability!)}'
          : '';
      buf.writeln('${item.rank}. ${item.nameLocal} (${item.nameEn})$prob');
    }
    if (rawText.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## Consultation Output')
        ..writeln(rawText.trim());
    }
    buf
      ..writeln()
      ..writeln('## Disclaimer')
      ..writeln(_EmergencyDisclaimer.disclaimerText);
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final primary =
        primaryDiagnosis ?? (diagnoses.isNotEmpty ? diagnoses.first : null);
    final topThree = diagnoses.take(3).toList();
    final effectiveReport = _resolveReport(primary, topThree);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: tokens.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tokens.subtleBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (primary != null) ...[
              _PrimaryDiagnosisBanner(primary: primary),
              const SizedBox(height: 16),
            ],
            if (topThree.isNotEmpty) ...[
              _buildDifferentialHeader(context, scheme),
              const SizedBox(height: 10),
              ...topThree.map((d) => _DiagnosisRow(item: d)),
              const SizedBox(height: 6),
            ],
            _FinalReportSection(report: effectiveReport),
            const SizedBox(height: 12),
            _EmergencyDisclaimer(scheme: scheme),
          ],
        ),
      ),
    );
  }

  Widget _buildDifferentialHeader(BuildContext context, ColorScheme scheme) {
    return Row(
      children: [
        Icon(Icons.analytics_outlined, color: scheme.primary, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Top 3 Differential Diagnoses',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _formatProbability(double prob) {
  final decimals = prob % 1 == 0 ? 0 : 1;
  return '${prob.toStringAsFixed(decimals)}%';
}

class _PrimaryDiagnosisBanner extends StatelessWidget {
  final DiagnosisItem primary;

  const _PrimaryDiagnosisBanner({required this.primary});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final prob = primary.probability;
    final probLabel = prob != null ? _formatProbability(prob) : null;
    final localRtl = containsArabic(primary.nameLocal);
    final showSeparateEn =
        primary.nameEn.trim().isNotEmpty &&
        primary.nameEn.trim().toLowerCase() !=
            primary.nameLocal.trim().toLowerCase();

    final semanticBuffer = StringBuffer(
      'Most Likely Diagnosis: ${primary.nameLocal}',
    );
    if (showSeparateEn) {
      semanticBuffer.write(' (${primary.nameEn})');
    }
    if (probLabel != null) {
      semanticBuffer.write(', $probLabel confidence');
    }

    return Semantics(
      container: true,
      label: semanticBuffer.toString(),
      excludeSemantics: true,
      child: Container(
        key: const Key('primary_diagnosis_banner'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: tokens.heroGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: tokens.heroGradientStart.withValues(
                alpha: isDark ? 0.38 : 0.24,
              ),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.verified_user_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Most Likely Diagnosis',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.25,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Directionality(
                        textDirection: localRtl
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: Text(
                          primary.nameLocal,
                          textAlign: localRtl
                              ? TextAlign.right
                              : TextAlign.left,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.25,
                              ),
                        ),
                      ),
                      if (showSeparateEn) ...[
                        const SizedBox(height: 4),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            primary.nameEn,
                            textAlign: TextAlign.left,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (prob != null && probLabel != null) ...[
                  const SizedBox(width: 14),
                  _ConfidenceGauge(
                    probability: prob,
                    probLabel: probLabel,
                    accentColor: tokens.accentGlow,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfidenceGauge extends StatelessWidget {
  final double probability;
  final String probLabel;
  final Color accentColor;

  const _ConfidenceGauge({
    required this.probability,
    required this.probLabel,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final progress = (probability.clamp(0.0, 100.0)) / 100.0;
    return SizedBox(
      width: 58,
      height: 58,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(58, 58),
            painter: _ConfidenceRingPainter(
              progress: progress,
              trackColor: Colors.white.withValues(alpha: 0.24),
              progressColor: accentColor,
            ),
          ),
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: const BoxDecoration(
              color: Color(0xFF042F2E),
              shape: BoxShape.circle,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                probLabel,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfidenceRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;

  const _ConfidenceRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 5.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(strokeWidth / 2);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, trackPaint);

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      arcRect,
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ConfidenceRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

class _DiagnosisRow extends StatelessWidget {
  final DiagnosisItem item;

  const _DiagnosisRow({required this.item});

  String _semanticLabel(bool showSeparateEn, String? probLabel) {
    final buffer = StringBuffer('Rank ${item.rank}: ${item.nameLocal}');
    if (showSeparateEn) {
      buffer.write(' (${item.nameEn})');
    }
    if (probLabel != null) {
      buffer.write(', $probLabel probability');
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final prob = item.probability;
    final progress = prob != null ? (prob.clamp(0.0, 100.0) / 100.0) : null;
    final probLabel = prob != null ? _formatProbability(prob) : null;
    final localRtl = containsArabic(item.nameLocal);
    final showSeparateEn =
        item.nameEn.trim().isNotEmpty &&
        item.nameEn.trim().toLowerCase() != item.nameLocal.trim().toLowerCase();
    final isPrimaryRank = item.rank == 1;

    return Semantics(
      container: true,
      label: _semanticLabel(showSeparateEn, probLabel),
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tokens.canvasBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.subtleBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isPrimaryRank
                          ? scheme.primaryContainer
                          : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${item.rank}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: isPrimaryRank
                            ? scheme.onPrimaryContainer
                            : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Directionality(
                        textDirection: localRtl
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: Text(
                          item.nameLocal,
                          textAlign: localRtl
                              ? TextAlign.right
                              : TextAlign.left,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                        ),
                      ),
                      if (showSeparateEn) ...[
                        const SizedBox(height: 2),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            item.nameEn,
                            textAlign: TextAlign.left,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (probLabel != null) ...[
                  const SizedBox(width: 8),
                  _ProbabilityBadge(probLabel: probLabel),
                ],
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: scheme.surfaceContainerHighest,
                  color: isPrimaryRank ? scheme.primary : scheme.secondary,
                  semanticsLabel: '${item.nameLocal} probability',
                  semanticsValue: probLabel,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProbabilityBadge extends StatelessWidget {
  final String probLabel;

  const _ProbabilityBadge({required this.probLabel});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        probLabel,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

class _FinalReportSection extends StatelessWidget {
  final DiagnosisReportModel report;

  const _FinalReportSection({required this.report});

  void _copyReport(BuildContext context) {
    final text = report.markdownText.trim().isNotEmpty
        ? report.markdownText
        : report.patientSummary;
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Clinical report copied to clipboard')),
    );
  }

  Future<void> _openFullReportDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _FullReportDialog(
        report: report,
        onCopy: () => _copyReport(dialogContext),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final summaryRtl = containsArabic(report.patientSummary);

    final viewButton = OutlinedButton.icon(
      key: const Key('view_report_button'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: () {
        _openFullReportDialog(context);
      },
      icon: const Icon(Icons.article_outlined, size: 18),
      label: const Text('View Full Report'),
    );

    final copyButton = FilledButton.tonalIcon(
      key: const Key('copy_report_button'),
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: () {
        _copyReport(context);
      },
      icon: const Icon(Icons.copy_rounded, size: 18),
      label: const Text('Copy Report'),
    );

    return Container(
      key: const Key('final_report_section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.subtleBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.assignment_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Clinical Consultation Report',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (report.reportId.trim().isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    report.reportId,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (report.patientSummary.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Directionality(
                textDirection: summaryRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Text(
                  report.patientSummary,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
          if (report.reportedSymptoms.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Reported Findings',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: report.reportedSymptoms.map((symptom) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: tokens.subtleBorder),
                  ),
                  child: Directionality(
                    textDirection: containsArabic(symptom)
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Text(
                      symptom,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (report.recommendations.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Clinical Recommendations',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            ...report.recommendations.map(
              (rec) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Directionality(
                        textDirection: containsArabic(rec)
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: Text(
                          rec,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurface, height: 1.35),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 380) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [viewButton, const SizedBox(height: 8), copyButton],
                );
              }
              return Row(
                children: [
                  Expanded(child: viewButton),
                  const SizedBox(width: 10),
                  Expanded(child: copyButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FullReportDialog extends StatelessWidget {
  final DiagnosisReportModel report;
  final VoidCallback onCopy;

  const _FullReportDialog({required this.report, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final hasMarkdown = report.markdownText.trim().isNotEmpty;

    return AlertDialog(
      key: const Key('full_report_dialog'),
      title: Row(
        children: [
          Icon(Icons.assignment_outlined, color: scheme.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Clinical Consultation Report'),
                if (report.reportId.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'ID: ${report.reportId}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (report.patientSummary.trim().isNotEmpty) ...[
                Text(
                  'Patient Summary',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectionArea(
                    child: Text(
                      report.patientSummary,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text(
                'Primary Diagnosis',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${report.primaryDiagnosis.nameLocal} (${report.primaryDiagnosis.nameEn})',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              if (report.topDiagnoses.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Differential Diagnoses',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                ...report.topDiagnoses.map((d) {
                  final prob = d.probability != null
                      ? ' — ${_formatProbability(d.probability!)}'
                      : '';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '${d.rank}. ${d.nameLocal} (${d.nameEn})$prob',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  );
                }),
              ],
              if (report.reportedSymptoms.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Reported Findings',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                ...report.reportedSymptoms.map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '• $s',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                ),
              ],
              if (report.recommendations.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Recommendations',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                ...report.recommendations.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '• $r',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                ),
              ],
              if (hasMarkdown) ...[
                const SizedBox(height: 16),
                Text(
                  'Full Markdown Report',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.subtleBorder),
                  ),
                  child: SelectionArea(
                    child: Text(
                      report.markdownText,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: scheme.onSurface,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              ],
              if (report.disclaimer.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  report.disclaimer,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: const Text('Copy Report'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _EmergencyDisclaimer extends StatelessWidget {
  final ColorScheme scheme;

  static const String disclaimerText =
      'This is clinical decision support, not a medical diagnosis. Please consult a doctor. In an emergency, call SAMU 190 (Tunisia) or your local emergency number.';

  const _EmergencyDisclaimer({required this.scheme});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Important medical notice: $disclaimerText',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.emergency_rounded,
              color: scheme.onErrorContainer,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                disclaimerText,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
