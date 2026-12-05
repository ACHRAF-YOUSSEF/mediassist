import 'package:flutter/material.dart';

import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';

/// Contextual quick-reply suggestions and 0–10 pain/scale slider bar displayed
/// above the chat composer when an active assistant question provides hints.
class QuestionInteractionBar extends StatelessWidget {
  final QuestionUiHint? uiHint;
  final List<String> suggestions;
  final double sliderValue;
  final bool isDisabled;
  final ValueChanged<double> onSliderChanged;
  final VoidCallback onSubmitSlider;
  final ValueChanged<String> onSelectSuggestion;

  const QuestionInteractionBar({
    super.key,
    required this.uiHint,
    required this.suggestions,
    required this.sliderValue,
    required this.isDisabled,
    required this.onSliderChanged,
    required this.onSubmitSlider,
    required this.onSelectSuggestion,
  });

  @override
  Widget build(BuildContext context) {
    final hint = uiHint;
    final showSlider = hint != null && hint.kind == 'slider';
    if (!showSlider && suggestions.isEmpty) {
      return const SizedBox.shrink();
    }

    final tokens = AppTheme.colorsOf(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      color: tokens.sidebarBackground,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showSlider)
                _PainSliderPanel(
                  hint: hint,
                  sliderValue: sliderValue,
                  isDisabled: isDisabled,
                  onSliderChanged: onSliderChanged,
                  onSubmitSlider: onSubmitSlider,
                ),
              if (showSlider && suggestions.isNotEmpty)
                const SizedBox(height: 10),
              if (suggestions.isNotEmpty)
                _SuggestionChipsRow(
                  suggestions: suggestions,
                  isDisabled: isDisabled,
                  onSelectSuggestion: onSelectSuggestion,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PainSliderPanel extends StatelessWidget {
  final QuestionUiHint hint;
  final double sliderValue;
  final bool isDisabled;
  final ValueChanged<double> onSliderChanged;
  final VoidCallback onSubmitSlider;

  const _PainSliderPanel({
    required this.hint,
    required this.sliderValue,
    required this.isDisabled,
    required this.onSliderChanged,
    required this.onSubmitSlider,
  });

  static const List<Color> _segmentPalette = [
    Color(0xFF10B981), // 0: emerald
    Color(0xFF10B981), // 1: emerald
    Color(0xFF0D9488), // 2: teal
    Color(0xFF14B8A6), // 3: teal
    Color(0xFFEAB308), // 4: warm gold
    Color(0xFFF59E0B), // 5: amber
    Color(0xFFF97316), // 6: orange
    Color(0xFFEA580C), // 7: deep orange
    Color(0xFFEF4444), // 8: coral red
    Color(0xFFDC2626), // 9: red
    Color(0xFFB91C1C), // 10: crimson
  ];

  ({String label, Color bg, Color fg}) _severityStyle(
    ColorScheme scheme,
    int value,
  ) {
    if (value <= 0) {
      return (
        label: 'None',
        bg: scheme.surfaceContainerHighest,
        fg: scheme.onSurface,
      );
    }
    if (value <= 3) {
      return (
        label: 'Mild',
        bg: scheme.primaryContainer,
        fg: scheme.onPrimaryContainer,
      );
    }
    if (value <= 6) {
      return (
        label: 'Moderate',
        bg: scheme.tertiaryContainer,
        fg: scheme.onTertiaryContainer,
      );
    }
    return (
      label: 'Severe',
      bg: scheme.errorContainer,
      fg: scheme.onErrorContainer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final minVal = hint.minVal;
    final maxVal = hint.maxVal > minVal ? hint.maxVal : minVal + 10;
    final step = hint.step > 0 ? hint.step : 1;
    final divisions = ((maxVal - minVal) / step).round().clamp(1, 100);
    final clamped = sliderValue.clamp(minVal.toDouble(), maxVal.toDouble());
    final rounded = clamped.round();
    final severity = _severityStyle(scheme, rounded);
    final normalizedRatio = (rounded - minVal) / (maxVal - minVal);

    final labelText = hint.label?.trim().isNotEmpty == true
        ? hint.label!.trim()
        : 'Scale ($minVal–$maxVal)';
    final minCaption = hint.minLabel?.trim().isNotEmpty == true
        ? hint.minLabel!.trim()
        : '$minVal · None';
    final maxCaption = hint.maxLabel?.trim().isNotEmpty == true
        ? hint.maxLabel!.trim()
        : '$maxVal · Severe';

    final submitButton = FilledButton.icon(
      key: const Key('submit_slider_button'),
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: isDisabled ? null : onSubmitSlider,
      icon: const Icon(Icons.send_rounded, size: 18),
      label: Text('Send $rounded/$maxVal'),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.subtleBorder),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: isDark ? 0.24 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: severity.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.speed_rounded,
                    size: 18,
                    color: severity.fg,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Directionality(
                  textDirection: containsArabic(labelText)
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: Text(
                    labelText,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                container: true,
                label: 'Selected rating $rounded of $maxVal, ${severity.label}',
                excludeSemantics: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: severity.bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$rounded/$maxVal · ${severity.label}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: severity.fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  for (var i = 0; i < _segmentPalette.length; i++) ...[
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: (i / 10.0) <= normalizedRatio + 1e-6 ? 9 : 6,
                        decoration: BoxDecoration(
                          color: (i / 10.0) <= normalizedRatio + 1e-6
                              ? _segmentPalette[i]
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    if (i < _segmentPalette.length - 1)
                      const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Semantics(
            label: '$labelText ($minVal to $maxVal)',
            value: '$rounded out of $maxVal, ${severity.label}',
            child: Slider(
              key: const Key('pain_slider'),
              value: clamped.toDouble(),
              min: minVal.toDouble(),
              max: maxVal.toDouble(),
              divisions: divisions,
              label: '$rounded/$maxVal',
              semanticFormatterCallback: (v) => '${v.round()} out of $maxVal',
              onChanged: isDisabled ? null : onSliderChanged,
            ),
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final captions = Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Directionality(
                      textDirection: containsArabic(minCaption)
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: Text(
                        minCaption,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Directionality(
                      textDirection: containsArabic(maxCaption)
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: Text(
                        maxCaption,
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: captions,
                    ),
                    const SizedBox(height: 10),
                    submitButton,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: captions,
                    ),
                  ),
                  const SizedBox(width: 14),
                  submitButton,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SuggestionChipsRow extends StatelessWidget {
  final List<String> suggestions;
  final bool isDisabled;
  final ValueChanged<String> onSelectSuggestion;

  const _SuggestionChipsRow({
    required this.suggestions,
    required this.isDisabled,
    required this.onSelectSuggestion,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < suggestions.length; i++)
          _buildChip(context, i, suggestions[i]),
      ],
    );
  }

  Widget _buildChip(BuildContext context, int index, String suggestion) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isRtl = containsArabic(suggestion);

    return Semantics(
      button: true,
      enabled: !isDisabled,
      label: 'Suggested reply: $suggestion',
      onTap: isDisabled ? null : () => onSelectSuggestion(suggestion),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: ActionChip(
            key: Key('suggestion_chip_$index'),
            avatar: Icon(
              Icons.reply_rounded,
              size: 16,
              color: isDisabled ? scheme.onSurfaceVariant : scheme.primary,
            ),
            backgroundColor: tokens.cardBackground,
            side: BorderSide(color: tokens.subtleBorder),
            elevation: 1,
            pressElevation: 2,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            label: Text(
              suggestion,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            onPressed: isDisabled ? null : () => onSelectSuggestion(suggestion),
          ),
        ),
      ),
    );
  }
}
