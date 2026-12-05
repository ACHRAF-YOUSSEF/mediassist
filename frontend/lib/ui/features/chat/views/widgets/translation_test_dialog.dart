import 'package:flutter/material.dart';

import '../../../../../data/repositories/consultation_repository.dart';
import '../../../../../data/services/api_service.dart';
import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/clinical_surfaces.dart';

class TranslationTestDialog extends StatefulWidget {
  final ConsultationRepository? consultationRepository;
  final ApiService? apiService;
  final LanguagePreset initialPreset;

  const TranslationTestDialog({
    super.key,
    this.consultationRepository,
    this.apiService,
    required this.initialPreset,
  }) : assert(
         consultationRepository != null || apiService != null,
         'Either consultationRepository or apiService must be provided.',
       );

  @override
  State<TranslationTestDialog> createState() => _TranslationTestDialogState();
}

class _TranslationTestDialogState extends State<TranslationTestDialog> {
  final _textController = TextEditingController();
  late final ConsultationRepository _repository;
  late LanguagePreset _preset;
  late String _mode;
  bool _loading = false;
  TranslateTestResult? _result;
  String? _error;

  static const _samples = [
    ('Derja (AR)', 'عندي سخانة ووجيعة في راسي من يومين'),
    ('Arabizi', '3andi wja3 fi kerchi w rdan tawa'),
    ('French', "J'ai mal à la gorge et de la fièvre depuis hier"),
  ];

  @override
  void initState() {
    super.initState();
    _repository =
        widget.consultationRepository ??
        ConsultationRepository(apiService: widget.apiService!);
    _preset = widget.initialPreset;
    _mode = _repository.translationMode;
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _runTest() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Enter a phrase to test translation.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _repository.translateTest(
        text: text,
        language: _preset.language,
        dialect: _preset.dialect,
        translationMode: _mode,
      );
      if (!mounted) return;
      setState(() => _result = result);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isRtl = containsArabic(_textController.text);

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const MediAssistBrandMark(size: 38, iconSize: 20),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Test Derja / Multilingual Translation',
                  style: textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Inspect how patient dialects translate to English and back',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Quick Sample Phrases',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              _buildSampleChips(context),
              const SizedBox(height: 14),
              _buildModeControls(),
              const SizedBox(height: 14),
              TextField(
                controller: _textController,
                maxLines: 3,
                textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Input text (Derja, Arabizi, MSA, French...)',
                  hintText: 'Type or tap a clinical sample above...',
                  prefixIcon: Icon(Icons.edit_note_rounded),
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _DialogErrorBanner(message: _error!),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                _TranslationResultBox(result: _result!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: _loading ? null : _runTest,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: _loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow_rounded),
          label: const Text('Run Translation Test'),
        ),
      ],
    );
  }

  Widget _buildSampleChips(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _samples.map((sample) {
        return ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: ActionChip(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: scheme.surfaceContainerHighest,
            side: BorderSide(color: tokens.subtleBorder),
            avatar: Icon(Icons.bolt_rounded, size: 16, color: scheme.primary),
            label: Text(
              sample.$1,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () {
              setState(() {
                _textController.text = sample.$2;
                _error = null;
              });
            },
          ),
        );
      }).toList(),
    );
  }

  Widget _buildModeControls() {
    final estimatedDialogWidth = MediaQuery.sizeOf(context).width - 96;
    final dropdown = _buildLanguageDropdown();
    final modeToggle = _buildModeSegmentedButton();
    if (estimatedDialogWidth < 440) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [dropdown, const SizedBox(height: 10), modeToggle],
      );
    }
    return Row(
      children: [
        Expanded(child: dropdown),
        const SizedBox(width: 12),
        modeToggle,
      ],
    );
  }

  Widget _buildLanguageDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _preset.id,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Language / Dialect',
        isDense: true,
        prefixIcon: Icon(Icons.language_rounded),
      ),
      items: LanguagePreset.presets
          .map(
            (p) => DropdownMenuItem<String>(
              value: p.id,
              child: Text(p.label, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (id) {
        if (id == null) return;
        setState(() => _preset = LanguagePreset.byId(id));
      },
    );
  }

  Widget _buildModeSegmentedButton() {
    return Semantics(
      container: true,
      label: 'Translation mode',
      child: SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: TranslationModes.dual, label: Text('Dual')),
          ButtonSegment(value: TranslationModes.single, label: Text('Single')),
        ],
        selected: {_mode},
        onSelectionChanged: (values) {
          setState(() => _mode = values.first);
        },
      ),
    );
  }
}

class _DialogErrorBanner extends StatelessWidget {
  final String message;

  const _DialogErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TranslationResultBox extends StatelessWidget {
  final TranslateTestResult result;

  const _TranslationResultBox({required this.result});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final hasRoundtrip =
        result.roundtripLocal != null && result.roundtripLocal!.isNotEmpty;
    final roundtripRtl = hasRoundtrip && containsArabic(result.roundtripLocal!);
    final detectedLabel =
        'Detected: ${result.language}${result.dialect != null ? '/${result.dialect}' : ''}';

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: tokens.sidebarBackground,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.subtleBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _MetadataBadge(
                  icon: Icons.translate_rounded,
                  label: detectedLabel,
                ),
                _MetadataBadge(
                  icon: Icons.tune_rounded,
                  label: 'Mode: ${result.translationMode}',
                ),
              ],
            ),
            const SizedBox(height: 12),
            _PipelineStageCard(
              stepNumber: '1',
              title: 'English Clinical Input (to MediAssist)',
              badgeBg: scheme.primaryContainer,
              badgeFg: scheme.onPrimaryContainer,
              text: result.textEn,
              isRtl: false,
            ),
            if (hasRoundtrip) ...[
              const _PipelineConnector(),
              _PipelineStageCard(
                stepNumber: '2',
                title: 'Localized Patient Reply (Round-trip)',
                badgeBg: tokens.successContainer,
                badgeFg: tokens.onSuccessContainer,
                text: result.roundtripLocal!,
                isRtl: roundtripRtl,
              ),
            ],
            if (result.warnings.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: scheme.onErrorContainer,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Warnings: ${result.warnings.join(', ')}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetadataBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetadataBadge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: 14, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSecondaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _PipelineConnector extends StatelessWidget {
  const _PipelineConnector();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);

    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 1.5, height: 6, color: tokens.subtleBorder),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.subtleBorder),
                ),
                child: Icon(
                  Icons.arrow_downward_rounded,
                  size: 14,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              Container(width: 1.5, height: 6, color: tokens.subtleBorder),
            ],
          ),
        ),
      ),
    );
  }
}

class _PipelineStageCard extends StatelessWidget {
  final String stepNumber;
  final String title;
  final Color badgeBg;
  final Color badgeFg;
  final String text;
  final bool isRtl;

  const _PipelineStageCard({
    required this.stepNumber,
    required this.title,
    required this.badgeBg,
    required this.badgeFg,
    required this.text,
    required this.isRtl,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.subtleBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  stepNumber,
                  style: textTheme.labelSmall?.copyWith(
                    color: badgeFg,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Directionality(
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            child: SelectionArea(
              child: Text(
                text,
                textAlign: isRtl ? TextAlign.right : TextAlign.left,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
