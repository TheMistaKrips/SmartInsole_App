import 'dart:math' as math;

import 'models.dart';
import 'step_detector.dart';

enum SessionSource { team, imported, recorded }

/// Статистика одной стельки.
class FootStats {
  FootStats({
    required this.steps,
    required this.activity,
    required this.sensorShare,
    required this.sensorPeak,
    required this.sensorP2p,
    required this.norm,
    required this.chMean,
  });
  final int steps;
  final double activity; // средняя |x − среднее| по всем каналам
  final List<double> sensorShare; // доля каждого датчика, 0..1
  final List<double> sensorPeak; // пик |x − среднее|, мВ
  final List<double> sensorP2p; // размах, мВ
  final double norm; // нормировка для тепловой карты
  final List<double> chMean;
}

class SessionStats {
  SessionStats({
    required this.stepsLeft,
    required this.stepsRight,
    required this.labeled,
    required this.duration,
    required this.cadence,
    required this.strideInterval,
    required this.stance,
    required this.variability,
    required this.loadLeft,
  });
  final int stepsLeft, stepsRight;
  final int? labeled;
  final double duration, cadence, strideInterval, stance, variability, loadLeft;
  int get steps => stepsLeft + stepsRight;

  Map<String, dynamic> toJson() => {
        'l': stepsLeft,
        'r': stepsRight,
        'lab': labeled,
        'dur': duration,
        'cad': cadence,
        'int': strideInterval,
        'st': stance,
        'var': variability,
        'load': loadLeft,
      };
  static SessionStats fromJson(Map<String, dynamic> j) => SessionStats(
        stepsLeft: j['l'] ?? 0,
        stepsRight: j['r'] ?? 0,
        labeled: j['lab'],
        duration: (j['dur'] ?? 0).toDouble(),
        cadence: (j['cad'] ?? 0).toDouble(),
        strideInterval: (j['int'] ?? 0).toDouble(),
        stance: (j['st'] ?? 0).toDouble(),
        variability: (j['var'] ?? 0).toDouble(),
        loadLeft: (j['load'] ?? .5).toDouble(),
      );
}

/// Сессия: пара записей (левая/правая), разметка, результаты детектора и статистика.
class SessionData {
  SessionData({
    required this.id,
    required this.title,
    required this.date,
    required this.source,
    this.left,
    this.right,
    this.labelsLeft,
    this.labelsRight,
  });

  final String id;
  String title;
  final DateTime date;
  final SessionSource source;
  final Recording? left, right;
  final List<StepEvent>? labelsLeft, labelsRight;

  DetectionResult? detLeft, detRight;
  FootStats? footLeft, footRight;
  late SessionStats stats;

  Recording? rec(Side s) => s == Side.left ? left : right;
  DetectionResult? det(Side s) => s == Side.left ? detLeft : detRight;
  FootStats? foot(Side s) => s == Side.left ? footLeft : footRight;
  List<StepEvent>? labels(Side s) => s == Side.left ? labelsLeft : labelsRight;
  List<StepEvent> steps(Side s) => det(s)?.steps ?? const [];

  double get duration => math.max(left?.duration ?? 0, right?.duration ?? 0);

  void analyze(DetectorParams params) {
    if (left != null) {
      detLeft = detectSteps(left!, params);
      footLeft = footStats(left!, detLeft!.steps.length);
    }
    if (right != null) {
      detRight = detectSteps(right!, params);
      footRight = footStats(right!, detRight!.steps.length);
    }
    final all = [...steps(Side.left), ...steps(Side.right)]..sort((a, b) => a.tOn.compareTo(b.tOn));
    final gaps = <double>[];
    for (int i = 1; i < all.length; i++) {
      final g = all[i].tOn - all[i - 1].tOn;
      if (g > 0.15 && g < 2.5) gaps.add(g);
    }
    final stride = <double>[];
    for (final s in Side.values) {
      final st = steps(s);
      for (int i = 1; i < st.length; i++) {
        final g = st[i].tOn - st[i - 1].tOn;
        if (g > 0.3 && g < 3) stride.add(g);
      }
    }
    final stances = all.map((e) => e.stance).toList();
    final aL = footLeft?.activity ?? 0, aR = footRight?.activity ?? 0;
    final medStride = median(stride);
    double cad = 0;
    if (gaps.isNotEmpty) {
      cad = 60 / median(gaps);
    } else if (medStride > 0) {
      cad = 120 / medStride;
    }
    // Если записана только одна нога, каденс считается по ней (×2).
    if ((left == null) != (right == null) && medStride > 0) cad = 120 / medStride;
    final lab = (labelsLeft == null && labelsRight == null)
        ? null
        : (labelsLeft?.length ?? 0) + (labelsRight?.length ?? 0);
    stats = SessionStats(
      stepsLeft: steps(Side.left).length,
      stepsRight: steps(Side.right).length,
      labeled: lab,
      duration: duration,
      cadence: cad,
      strideInterval: medStride,
      stance: median(stances),
      variability: medStride > 0 ? stdev(stride) / medStride : 0,
      loadLeft: aL + aR > 0 ? aL / (aL + aR) : .5,
    );
  }
}

FootStats footStats(Recording r, int steps) {
  final n = r.length;
  final ch = math.min(r.channels, 8);
  final mean = List<double>.filled(r.channels, 0);
  final act = List<double>.filled(ch, 0);
  final peak = List<double>.filled(ch, 0);
  final p2p = List<double>.filled(ch, 0);
  double norm = 1;
  if (n > 0) {
    for (int c = 0; c < r.channels; c++) {
      double s = 0;
      for (int i = 0; i < n; i++) {
        s += r.data[c][i];
      }
      mean[c] = s / n;
    }
    final allAbs = <double>[];
    for (int c = 0; c < ch; c++) {
      double s = 0, mn = 1e9, mx = -1e9;
      for (int i = 0; i < n; i++) {
        final x = r.data[c][i];
        final a = (x - mean[c]).abs();
        s += a;
        if (a > peak[c]) peak[c] = a;
        if (x < mn) mn = x;
        if (x > mx) mx = x;
        if (i % 4 == 0) allAbs.add(a);
      }
      act[c] = s / n;
      p2p[c] = mx - mn;
    }
    allAbs.sort();
    norm = allAbs.isEmpty ? 1 : math.max(allAbs[(allAbs.length * 0.985).floor().clamp(0, allAbs.length - 1)], 5);
  }
  final tot = act.fold<double>(0, (a, b) => a + b);
  return FootStats(
    steps: steps,
    activity: ch == 0 ? 0 : tot / ch,
    sensorShare: act.map((a) => tot > 0 ? a / tot : 0.0).toList(),
    sensorPeak: peak,
    sensorP2p: p2p,
    norm: norm,
    chMean: mean,
  );
}

/// Тепловая карта в момент времени t: средняя |x − среднее| в окне ±60 мс, нормированная.
List<double> heatAt(Recording r, FootStats f, double t, {double halfWin = 0.06}) {
  final out = List<double>.filled(8, 0);
  if (r.length == 0) return out;
  final i0 = r.indexAt(t - halfWin), i1 = math.min(r.indexAt(t + halfWin), r.length - 1);
  if (i1 < i0) return out;
  for (int c = 0; c < math.min(8, r.channels); c++) {
    double s = 0;
    for (int i = i0; i <= i1; i++) {
      s += (r.data[c][i] - f.chMean[c]).abs();
    }
    out[c] = (math.sqrt(s / (i1 - i0 + 1) / f.norm) * 1.25).clamp(0.0, 1.0);
  }
  return out;
}

/// Огибающая активности для мини-карты (сумма |x − среднее| по каналам, децимированная).
List<double> overviewEnvelope(Recording r, int bins) {
  final out = List<double>.filled(bins, 0);
  if (r.length == 0 || bins == 0) return out;
  final means = List<double>.generate(r.channels, (c) {
    double s = 0;
    for (int i = 0; i < r.length; i++) {
      s += r.data[c][i];
    }
    return s / r.length;
  });
  for (int b = 0; b < bins; b++) {
    final i0 = b * r.length ~/ bins, i1 = math.max(i0 + 1, (b + 1) * r.length ~/ bins);
    double mx = 0;
    for (int i = i0; i < i1 && i < r.length; i++) {
      double s = 0;
      for (int c = 0; c < r.channels; c++) {
        s += (r.data[c][i] - means[c]).abs();
      }
      if (s > mx) mx = s;
    }
    out[b] = mx;
  }
  final m = out.reduce(math.max);
  return m > 0 ? out.map((e) => e / m).toList() : out;
}
