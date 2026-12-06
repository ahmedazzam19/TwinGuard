import 'package:flutter/material.dart';

import 'academic_record.dart';
import 'app_chrome.dart';
import 'attendance_forecast.dart';
import 'attendance_history.dart';
import 'attendance_settings.dart';
import 'cms_data_store.dart';
import 'gpa_predictor.dart';
import 'snapshot_store.dart';
import 'update_anamoly.dart';

// ---- design tokens (UI only) -------------------------------------------------
class _C {
  static const bg = Color(0xFFF5F4FB);
  static const ink = Color(0xFF14112B);
  static const inkSoft = Color(0xFF2E2470);
  static const sub = Color(0xFF6B6A85);
  static const line = Color(0xFFE8E6F4);
  static const chip = Color(0xFFEFEDFB);
  static const primary = Color(0xFF6D5EF5);
  static const lime = Color(0xFFC6F432);
  static const green = Color(0xFF0E9F6E);
  static const amber = Color(0xFFD97706);
  static const red = Color(0xFFE5484D);
}

class _AiData {
  const _AiData(this.snaps, this.record);
  final List<AttendanceSnapshot> snaps;
  final AcademicRecord? record;
}

/// Shows the three ML features: attendance forecast, GPA prediction and
/// unusual-update detection. Reads only what is saved on the phone.
class AiInsightsScreen extends StatefulWidget {
  const AiInsightsScreen({super.key});

  @override
  State<AiInsightsScreen> createState() => _AiInsightsScreenState();
}

class _AiInsightsScreenState extends State<AiInsightsScreen> {
  late Future<_AiData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_AiData> _load() async {
    final snaps = await SnapshotStore().loadAll();
    final record = await CmsDataStore().loadRecord();
    return _AiData(snaps, record);
  }

  Future<void> _reload() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _C.bg,
      body: Stack(
        children: [
          const Positioned.fill(child: AppBackdrop()),
          SafeArea(
            bottom: false,
            child: FutureBuilder<_AiData>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError || snap.data == null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load saved data: ${snap.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final data = snap.data!;
                return ValueListenableBuilder<int>(
                  valueListenable: AttendanceSettings.threshold,
                  builder: (context, threshold, _) => _content(data, threshold),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(_AiData d, int threshold) {
    final forecasts = forecastAll(d.snaps, threshold: threshold);
    final fBack = backtestForecast(d.snaps);
    final gpa = d.record == null ? null : predictNextGpa(d.record!);
    final gBack = d.record == null ? null : backtestGpa(d.record!);
    final report = detectUpdateAnomalies(d.snaps);

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        children: [
          const Text(
            'AI Insights',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
              color: _C.ink,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Predictions learned from your own saved data. '
            'Nothing leaves your phone.',
            style: TextStyle(color: _C.sub, fontSize: 13, height: 1.3),
          ),
          const SizedBox(height: 18),
          _title(Icons.trending_down_rounded, 'Attendance forecast'),
          _forecastPanel(forecasts, fBack, threshold),
          const SizedBox(height: 22),
          _title(
            Icons.school_rounded,
            gpa?.forCurrentSemester == true
                ? 'Current-semester GPA'
                : 'Next-semester GPA',
          ),
          _gpaPanel(gpa, gBack),
          const SizedBox(height: 22),
          _title(Icons.search_rounded, 'Unusual updates'),
          _anomalyPanel(report),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Pieces
  // -------------------------------------------------------------------------

  Widget _title(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10, left: 4),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: _C.lime,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 16, color: _C.ink),
        ),
        const SizedBox(width: 9),
        Text(
          text,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: _C.ink,
            letterSpacing: -0.3,
          ),
        ),
      ],
    ),
  );

  Widget _panel(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: _C.line),
      boxShadow: [
        BoxShadow(
          color: _C.ink.withValues(alpha: 0.06),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _note(String text) => Text(
    text,
    style: const TextStyle(color: _C.sub, fontSize: 12.5, height: 1.35),
  );

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Color _riskColor(ForecastRisk r) => switch (r) {
    ForecastRisk.high => _C.red,
    ForecastRisk.moderate => _C.amber,
    ForecastRisk.low => _C.green,
  };

  String _riskLabel(ForecastRisk r) => switch (r) {
    ForecastRisk.high => 'High risk',
    ForecastRisk.moderate => 'Watch',
    ForecastRisk.low => 'Safe',
  };

  String _confLabel(ForecastConfidence c) => switch (c) {
    ForecastConfidence.low => 'low confidence',
    ForecastConfidence.medium => 'medium confidence',
    ForecastConfidence.good => 'good confidence',
  };

  // ---- Feature 1 ----------------------------------------------------------

  Widget _forecastPanel(
    List<CourseForecast> list,
    ForecastBacktest bt,
    int threshold,
  ) {
    if (list.isEmpty) {
      return _panel([
        _note(
          'No attendance history yet. Sign in on a few different days and '
          'the forecast appears here.',
        ),
      ]);
    }
    return _panel([
      _note(
        'Estimated chance of finishing each course under $threshold%, '
        'riskiest first.',
      ),
      const SizedBox(height: 10),
      for (final f in list) _forecastTile(f),
      if (bt.samples > 0) ...[
        const Divider(height: 22, color: _C.line),
        _note(
          'Backtest on your history (${bt.samples} predictions): average error '
          '${bt.modelMae.toStringAsFixed(1)} points vs '
          '${bt.baselineMae.toStringAsFixed(1)} for "stays the same".',
        ),
      ],
    ]);
  }

  Widget _forecastTile(CourseForecast f) {
    final color = _riskColor(f.risk);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.course,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: _C.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(f.probBelowThreshold * 100).round()}% chance of '
                  'finishing under ${f.threshold}% · worst case '
                  '${f.worstCasePercent.round()}%',
                  style: const TextStyle(color: _C.sub, fontSize: 12.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Now ${f.currentPercent.round()}% · after ${f.hoursAhead} '
                  'more hrs${f.hoursAheadIsAssumed ? ' (assumed)' : ''} · '
                  '${_confLabel(f.confidence)}',
                  style: const TextStyle(color: _C.sub, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${f.expectedPercent.round()}%',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: 24,
                  letterSpacing: -1,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 5),
              _chip(_riskLabel(f.risk), color),
            ],
          ),
        ],
      ),
    );
  }

  // ---- Feature 2 ----------------------------------------------------------

  Widget _gpaPanel(GpaForecast? g, GpaBacktest? bt) {
    if (g == null) {
      return _panel([
        _note(
          'No results loaded yet. Sign in once so your academic record is '
          'saved, then the prediction appears here.',
        ),
      ]);
    }
    final trend = g.trendPerSemester;
    return _panel([
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            g.predictedGpa.toStringAsFixed(2),
            style: const TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w900,
              color: _C.primary,
              letterSpacing: -1.5,
              height: 1.0,
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'likely GPA (${g.lowGpa.toStringAsFixed(2)} to '
              '${g.highGpa.toStringAsFixed(2)})',
              style: const TextStyle(color: _C.sub, fontSize: 12.5),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _chip('CGPA now ${g.cgpaNow.toStringAsFixed(2)}', _C.inkSoft),
          _chip(
            g.forCurrentSemester
                ? 'Final CGPA ${g.cgpaMid.toStringAsFixed(2)}'
                : 'CGPA after ${g.cgpaMid.toStringAsFixed(2)}',
            _C.green,
          ),
          if (trend != null)
            _chip(
              'Trend ${trend >= 0 ? '+' : ''}${trend.toStringAsFixed(2)} '
              'per semester',
              trend >= 0 ? _C.green : _C.red,
            ),
          _chip('${g.semestersUsed} semesters used', _C.sub),
        ],
      ),
      const SizedBox(height: 10),
      _note(_gpaScopeText(g)),
      const Divider(height: 24, color: _C.line),
      const Text(
        'Chance of reaching a CGPA target by the end of this prediction',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 13.5,
          color: _C.ink,
        ),
      ),
      const SizedBox(height: 8),
      for (final t in const [2.5, 3.0, 3.5]) _targetRow(g, t),
      if (bt != null && bt.samples > 0) ...[
        const Divider(height: 22, color: _C.line),
        _note(
          'Backtest (${bt.samples} semesters): average error '
          '${bt.modelMae.toStringAsFixed(2)} GPA points vs '
          '${bt.baselineMae.toStringAsFixed(2)} for "same as last semester".',
        ),
      ],
    ]);
  }

  String _gpaScopeText(GpaForecast g) {
    final credits = g.semesterCredits.toStringAsFixed(0);
    if (g.forCurrentSemester) {
      return 'Predicts the semester you are in now, using its $credits '
          'credit hours.';
    }
    final extra = g.creditsAssumed ? ', assuming $credits credit hours' : '';
    return 'Predicts the semester after your last graded one$extra.';
  }

  Widget _targetRow(GpaForecast g, double target) {
    final p = g.probabilityOfReaching(target);
    final color = p >= 0.7
        ? _C.green
        : p >= 0.3
        ? _C.amber
        : _C.red;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Text(
              'CGPA ${target.toStringAsFixed(1)}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: _C.ink,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: p.clamp(0.0, 1.0).toDouble(),
                minHeight: 9,
                color: color,
                backgroundColor: color.withValues(alpha: 0.12),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 38,
            child: Text(
              '${(p * 100).round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Feature 3 ----------------------------------------------------------

  Widget _anomalyPanel(AnomalyReport r) {
    if (r.isEmpty) {
      return _panel([
        _note(
          'Nothing unusual detected. Each course needs at least '
          '$kMinUpdatesForAnomaly saved updates before it can be judged.',
        ),
      ]);
    }
    final shown = r.anomalies.take(6).toList();
    final flaggedTeachers = r.teachers.where((t) => t.burstCount > 0).take(3);
    return _panel([
      for (final a in shown) _anomalyTile(a),
      if (flaggedTeachers.isNotEmpty) ...[
        const Divider(height: 22, color: _C.line),
        const Text(
          'Teachers who mark in batches',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            color: _C.ink,
          ),
        ),
        const SizedBox(height: 6),
        for (final t in flaggedTeachers)
          _note(
            '${t.teacher}: ${t.burstCount} of ${t.updates} updates were '
            'late-marking bursts.',
          ),
      ],
    ]);
  }

  Widget _anomalyTile(UpdateAnomaly a) {
    final burst = a.kind == AnomalyKind.lateMarkingBurst;
    final color = burst ? _C.amber : _C.red;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              burst ? Icons.schedule_send_rounded : Icons.warning_amber_rounded,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  burst ? 'Late-marking burst' : 'Absence spike',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  a.message,
                  style: const TextStyle(
                    color: _C.ink,
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${a.detectedAt.day}/${a.detectedAt.month}/'
                  '${a.detectedAt.year}',
                  style: const TextStyle(color: _C.sub, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
