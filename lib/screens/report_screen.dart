import 'package:flutter/material.dart';

import '../analysis/coverage_report.dart';
import '../analysis/router_locator.dart';
import '../heatmap/heatmap_colors.dart';
import '../models/survey.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';

/// Coverage report: how much of the space is in each signal band, key
/// numbers, where the router probably is, and what to do about weak spots.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.survey});

  final Survey survey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: const Text('Coverage report'),
      ),
      // The analysis runs in the background; show a spinner meanwhile.
      body: FutureBuilder<CoverageReport?>(
        future: CoverageReport.buildAsync(survey),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final report = snapshot.data;
          return report == null
          ? const Center(child: Text('Record some points first.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _Headline(report: report, survey: survey),
                const SizedBox(height: 12),
                _BandBreakdown(report: report),
                const SizedBox(height: 12),
                _Stats(report: report),
                if (report.router != null) ...[
                  const SizedBox(height: 12),
                  _RouterCard(estimate: report.router!),
                ],
                const SizedBox(height: 20),
                const Text('SUGGESTIONS', style: AppTheme.labelStyle),
                const SizedBox(height: 8),
                for (final tip in report.tips) _TipRow(tip: tip),
              ],
            );
        },
      ),
    );
  }
}

/// The single most important number, big.
class _Headline extends StatelessWidget {
  const _Headline({required this.report, required this.survey});

  final CoverageReport report;
  final Survey survey;

  @override
  Widget build(BuildContext context) {
    final pct = (report.usableShare * 100).round();
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('GOOD SIGNAL OR BETTER', style: AppTheme.labelStyle),
          const SizedBox(height: 6),
          Text('$pct%',
              style: const TextStyle(
                  fontSize: 48, fontWeight: FontWeight.w300, height: 1.05)),
          const SizedBox(height: 4),
          Text(
            'of the measured area is at -67 dBm or stronger, enough for HD video calls. '
            'Based on ${report.sampleCount} readings in "${survey.name}".',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// One horizontal bar split into the five bands, plus a labeled legend.
class _BandBreakdown extends StatelessWidget {
  const _BandBreakdown({required this.report});

  final CoverageReport report;

  @override
  Widget build(BuildContext context) {
    final tiers = SignalTier.values;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('AREA BY SIGNAL BAND', style: AppTheme.labelStyle),
          const SizedBox(height: 12),
          // The stacked bar. 2px gaps between segments keep them distinct.
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 14,
              child: Row(
                children: [
                  for (final t in tiers)
                    if (report.share[t]! > 0)
                      Expanded(
                        flex: (report.share[t]! * 1000).round().clamp(1, 1000).toInt(),
                        child: Container(
                          margin: EdgeInsets.only(right: t == _lastNonZero(report) ? 0 : 2),
                          color: HeatmapColors.forRssi(t.representativeDbm),
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Legend with values (text in normal ink; the swatch carries color).
          for (final t in tiers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: HeatmapColors.forRssi(t.representativeDbm),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(width: 88, child: Text(t.label)),
                  Expanded(
                    child: Text(t.range,
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  ),
                  Text('${(report.share[t]! * 100).round()}%',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static SignalTier _lastNonZero(CoverageReport r) =>
      SignalTier.values.lastWhere((t) => r.share[t]! > 0, orElse: () => SignalTier.dead);
}

class _Stats extends StatelessWidget {
  const _Stats({required this.report});

  final CoverageReport report;

  @override
  Widget build(BuildContext context) {
    final area = report.areaSquareMeters;
    return Row(
      children: [
        _StatTile(label: 'AVERAGE', value: '${report.averageRssi.round()}', unit: 'dBm'),
        const SizedBox(width: 8),
        _StatTile(label: 'BEST', value: '${report.bestRssi}', unit: 'dBm'),
        const SizedBox(width: 8),
        _StatTile(label: 'WORST', value: '${report.worstRssi}', unit: 'dBm'),
        if (area != null) ...[
          const SizedBox(width: 8),
          _StatTile(label: 'AREA', value: area.toStringAsFixed(0), unit: 'm²'),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, required this.unit});

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTheme.labelStyle),
            const SizedBox(height: 6),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w400)),
            Text(unit, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _RouterCard extends StatelessWidget {
  const _RouterCard({required this.estimate});

  final RouterEstimate estimate;

  @override
  Widget build(BuildContext context) {
    final where = CoverageReport.describeRegion(estimate.x, estimate.y);
    final confidence = switch (estimate.confidence) {
      EstimateConfidence.high => 'High confidence',
      EstimateConfidence.medium => 'Medium confidence',
      EstimateConfidence.low => 'Low confidence — rough guess',
    };
    final err = estimate.rmsErrorDb;
    return GlassCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.router_outlined, color: AppTheme.accent2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ESTIMATED ROUTER LOCATION', style: AppTheme.labelStyle),
                const SizedBox(height: 4),
                Text('Toward the $where',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  '$confidence${err.isNaN ? '' : ' · model fits within ±${err.toStringAsFixed(1)} dB'}. '
                  'Shown as the orange marker on the map. Worked out from how the '
                  'signal fades with distance, so walls can shift it a bit.',
                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TipRow extends StatelessWidget {
  const _TipRow({required this.tip});

  final CoverageTip tip;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (tip.kind) {
      TipKind.good => (Icons.check_circle_outline, 'Good'),
      TipKind.fix => (Icons.build_outlined, 'Fix'),
      TipKind.info => (Icons.info_outline, 'Note'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: AppTheme.textMuted, semanticLabel: label),
            const SizedBox(width: 12),
            Expanded(child: Text(tip.text, style: const TextStyle(height: 1.35))),
          ],
        ),
      ),
    );
  }
}
