import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../domain/models/models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/clinical_surfaces.dart';

class ChatSidebar extends StatelessWidget {
  final LanguagePreset selectedPreset;
  final String translationMode;
  final bool autoTts;
  final bool isStreaming;
  final bool loadingHistory;
  final List<ConsultationSummary> consultations;
  final String? activeSessionId;
  final String username;
  final String baseUrl;
  final VoidCallback onNewConsultation;
  final ValueChanged<String> onSelectPreset;
  final ValueChanged<String> onChangeTranslationMode;
  final ValueChanged<bool> onToggleAutoTts;
  final VoidCallback onOpenTranslationTest;
  final VoidCallback onRefreshConsultations;
  final ValueChanged<String> onLoadConsultation;
  final ValueChanged<String> onDeleteConsultation;
  final VoidCallback onLogout;

  const ChatSidebar({
    super.key,
    required this.selectedPreset,
    required this.translationMode,
    required this.autoTts,
    required this.isStreaming,
    required this.loadingHistory,
    required this.consultations,
    required this.activeSessionId,
    required this.username,
    required this.baseUrl,
    required this.onNewConsultation,
    required this.onSelectPreset,
    required this.onChangeTranslationMode,
    required this.onToggleAutoTts,
    required this.onOpenTranslationTest,
    required this.onRefreshConsultations,
    required this.onLoadConsultation,
    required this.onDeleteConsultation,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SidebarHeader(onNewConsultation: onNewConsultation),
        _SidebarControls(
          selectedPreset: selectedPreset,
          translationMode: translationMode,
          autoTts: autoTts,
          isStreaming: isStreaming,
          onSelectPreset: onSelectPreset,
          onChangeTranslationMode: onChangeTranslationMode,
          onToggleAutoTts: onToggleAutoTts,
          onOpenTranslationTest: onOpenTranslationTest,
        ),
        const SizedBox(height: 10),
        const Divider(height: 1),
        _HistorySectionHeader(onRefresh: onRefreshConsultations),
        Expanded(
          child: _ConsultationHistoryList(
            loadingHistory: loadingHistory,
            consultations: consultations,
            activeSessionId: activeSessionId,
            onLoadConsultation: onLoadConsultation,
            onDeleteConsultation: onDeleteConsultation,
          ),
        ),
        _UserFooter(username: username, baseUrl: baseUrl, onLogout: onLogout),
      ],
    );
  }
}

class _SidebarHeader extends StatelessWidget {
  final VoidCallback onNewConsultation;

  const _SidebarHeader({required this.onNewConsultation});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const MediAssistBrandMark(size: 42, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MediAssist',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      'AI Triage Studio',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('new_consultation_button'),
            onPressed: onNewConsultation,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('New Consultation'),
          ),
        ],
      ),
    );
  }
}

class _SidebarControls extends StatelessWidget {
  final LanguagePreset selectedPreset;
  final String translationMode;
  final bool autoTts;
  final bool isStreaming;
  final ValueChanged<String> onSelectPreset;
  final ValueChanged<String> onChangeTranslationMode;
  final ValueChanged<bool> onToggleAutoTts;
  final VoidCallback onOpenTranslationTest;

  const _SidebarControls({
    required this.selectedPreset,
    required this.translationMode,
    required this.autoTts,
    required this.isStreaming,
    required this.onSelectPreset,
    required this.onChangeTranslationMode,
    required this.onToggleAutoTts,
    required this.onOpenTranslationTest,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Material(
        color: tokens.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.subtleBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('language_dropdown'),
                initialValue: selectedPreset.id,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Language / Dialect',
                  isDense: true,
                ),
                items: LanguagePreset.presets
                    .map(
                      (p) => DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(p.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: isStreaming
                    ? null
                    : (id) {
                        if (id != null) onSelectPreset(id);
                      },
              ),
              const SizedBox(height: 12),
              Text(
                'Translation Mode',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Semantics(
                container: true,
                label: 'Translation mode',
                child: SegmentedButton<String>(
                  key: const Key('translation_mode_toggle'),
                  style: const ButtonStyle(
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: TranslationModes.dual,
                      label: Text(
                        'Dual Model',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment(
                      value: TranslationModes.single,
                      label: Text(
                        'Single Model',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: {translationMode},
                  onSelectionChanged: (values) =>
                      onChangeTranslationMode(values.first),
                ),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                key: const Key('auto_tts_switch'),
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.record_voice_over_outlined,
                  color: scheme.primary,
                  size: 20,
                ),
                title: Text(
                  'Auto-TTS Replies',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                value: autoTts,
                onChanged: onToggleAutoTts,
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                key: const Key('test_derja_button'),
                onPressed: onOpenTranslationTest,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.translate_rounded, size: 18),
                label: const Text('Test Derja Translation'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistorySectionHeader extends StatelessWidget {
  final VoidCallback onRefresh;

  const _HistorySectionHeader({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Saved Consultations',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh history',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

class _ConsultationHistoryList extends StatelessWidget {
  final bool loadingHistory;
  final List<ConsultationSummary> consultations;
  final String? activeSessionId;
  final ValueChanged<String> onLoadConsultation;
  final ValueChanged<String> onDeleteConsultation;

  const _ConsultationHistoryList({
    required this.loadingHistory,
    required this.consultations,
    required this.activeSessionId,
    required this.onLoadConsultation,
    required this.onDeleteConsultation,
  });

  Future<void> _confirmDelete(
    BuildContext context,
    ConsultationSummary item,
    String displayTitle,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Consultation?'),
        content: Text('Delete "$displayTitle"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onDeleteConsultation(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (loadingHistory && consultations.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (consultations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No saved consultations yet.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: consultations.length,
      itemBuilder: (context, index) {
        final item = consultations[index];
        final selected = item.id == activeSessionId;
        final fallbackId = item.id.length >= 6
            ? item.id.substring(0, 6)
            : item.id;
        final displayTitle = item.preview.isEmpty
            ? 'Consultation $fallbackId'
            : item.preview;
        final presetLabel = LanguagePreset.match(
          item.language,
          item.dialect,
        ).label;

        return _ConsultationHistoryCard(
          item: item,
          selected: selected,
          displayTitle: displayTitle,
          presetLabel: presetLabel,
          onTap: () => onLoadConsultation(item.id),
          onDelete: () =>
              unawaited(_confirmDelete(context, item, displayTitle)),
        );
      },
    );
  }
}

class _ConsultationHistoryCard extends StatelessWidget {
  final ConsultationSummary item;
  final bool selected;
  final String displayTitle;
  final String presetLabel;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ConsultationHistoryCard({
    required this.item,
    required this.selected,
    required this.displayTitle,
    required this.presetLabel,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final bgColor = selected ? scheme.primaryContainer : tokens.cardBackground;
    final borderColor = selected ? scheme.primary : tokens.subtleBorder;
    final titleColor = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    final subtitleColor = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    final leadingColor = selected
        ? scheme.onPrimaryContainer
        : (item.finished ? scheme.primary : scheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
          leading: Icon(
            item.finished
                ? Icons.assignment_turned_in_outlined
                : Icons.chat_bubble_outline_rounded,
            size: 19,
            color: leadingColor,
            semanticLabel: item.finished ? 'Completed' : 'In progress',
          ),
          title: Directionality(
            textDirection: containsArabic(displayTitle)
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: Text(
              displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: titleColor,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
          subtitle: Text(
            '$presetLabel • ${item.turnCount} turns',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: subtitleColor),
          ),
          trailing: IconButton(
            tooltip: 'Delete $displayTitle',
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: subtitleColor,
            ),
            icon: const Icon(Icons.delete_outline, size: 19),
            onPressed: onDelete,
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _UserFooter extends StatelessWidget {
  final String username;
  final String baseUrl;
  final VoidCallback onLogout;

  const _UserFooter({
    required this.username,
    required this.baseUrl,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final initial = username.isNotEmpty ? username[0].toUpperCase() : 'U';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Material(
        color: tokens.cardBackground,
        elevation: 1,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.32 : 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.subtleBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
          leading: ExcludeSemantics(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: tokens.heroGradient,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          title: Text(
            username,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          subtitle: Text(
            baseUrl,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          trailing: IconButton(
            key: const Key('logout_button'),
            tooltip: 'Logout',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.logout_rounded),
            onPressed: onLogout,
          ),
        ),
      ),
    );
  }
}
