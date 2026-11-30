import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../models/survey.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/animations.dart';
import '../widgets/dialogs.dart';
import '../widgets/glass_card.dart';
import 'survey_screen.dart';

/// Lists saved heatmaps. Tap to open, swipe left to delete.
class SavedSurveysScreen extends StatefulWidget {
  const SavedSurveysScreen({super.key});

  @override
  State<SavedSurveysScreen> createState() => _SavedSurveysScreenState();
}

class _SavedSurveysScreenState extends State<SavedSurveysScreen> {
  List<Survey>? _surveys; // null while loading

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await StorageService.listSurveys();
    if (mounted) setState(() => _surveys = list);
  }

  Future<void> _open(Survey survey) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SurveyScreen(survey: survey)),
    );
    _load(); // pick up any changes made on the survey screen
  }

  @override
  Widget build(BuildContext context) {
    final surveys = _surveys;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: const Text('Saved heatmaps'),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: surveys == null
            ? const Center(child: CircularProgressIndicator())
            : surveys.isEmpty
                ? const _EmptyState()
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: surveys.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      final s = surveys[i];
                      return FadeSlideIn(
                        delay: Duration(milliseconds: 40 * (i < 10 ? i : 10)),
                        child: Dismissible(
                          key: ValueKey(s.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            decoration: BoxDecoration(
                              color: AppTheme.danger.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.delete_outline, color: AppTheme.danger),
                          ),
                          confirmDismiss: (_) => showConfirmDialog(
                            context,
                            title: 'Delete "${s.name}"?',
                            message: 'This heatmap and its floor plan will be removed.',
                            confirmLabel: 'Delete',
                            destructive: true,
                            icon: Icons.delete_outline,
                          ),
                          onDismissed: (_) {
                            setState(() => surveys.removeAt(i));
                            StorageService.deleteSurvey(s);
                          },
                          child: _SurveyTile(survey: s, onTap: () => _open(s)),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

class _SurveyTile extends StatelessWidget {
  const _SurveyTile({required this.survey, required this.onTap});

  final Survey survey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final avg = survey.averageRssi;
    final color = avg == null ? AppTheme.textMuted : HeatmapColors.forRssi(avg);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: GlassCard(
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  switch (survey.type) {
                    FloorPlanType.image => Icons.map_outlined,
                    FloorPlanType.grid => Icons.grid_4x4,
                    FloorPlanType.ar => Icons.view_in_ar,
                  },
                  color: AppTheme.accent,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(survey.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(
                      '${survey.points.length} samples · ${formatDate(survey.updatedAt)}',
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              // Average signal badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  avg == null ? '--' : 'avg ${avg.round()}',
                  style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, size: 64,
                color: AppTheme.accent.withValues(alpha: 0.5)),
            const SizedBox(height: 16),
            const Text('No heatmaps yet',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text(
              'Start a new survey from the home screen. Surveys are saved automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
