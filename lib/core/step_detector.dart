import 'dart:math' as math;

import 'models.dart';

/// Параметры детектора шага (те же, что в step-detector/detector.py).
class DetectorParams {
  const DetectorParams({
    this.fs = 203,
    this.k = 0.8,
    this.adaptive = true,
    this.constThreshold = 60,
    this.minRun = 4,
    this.baseTau = 3.0,
    this.envTau = 0.08,
    this.statTau = 3.0,
    this.hyst = 0.3,
    this.refrMin = 0.4,
    this.refrMax = 1.5,
    this.refrFrac = 0.7,
    this.refrInit = 0.6,
    this.warmup = 1.0,
    this.floorMult = 3.0,
    this.tol = 0.45,
    this.maxGap = 2.5,
  });

  final double fs, k, constThreshold;
  final bool adaptive;
  final int minRun;
  final double baseTau, envTau, statTau, hyst, refrMin, refrMax, refrFrac, refrInit, warmup, floorMult;
  final double tol, maxGap;

  DetectorParams copyWith({double? fs, double? k, bool? adaptive, double? constThreshold, int? minRun}) =>
      DetectorParams(
        fs: fs ?? this.fs,
        k: k ?? this.k,
        adaptive: adaptive ?? this.adaptive,
        constThreshold: constThreshold ?? this.constThreshold,
        minRun: minRun ?? this.minRun,
      );
}

/// Результат обработки одного отсчёта.
class DetectorOutput {
  DetectorOutput(this.event, this.env, this.thr);
  final (int, int)? event; // (индекс начала, индекс конца)
  final double env;
  final double thr;
}

/// Потоковый детектор шага: медиана 5 → базовая линия (только в покое) → активность Σ|x−base|
/// → огибающая EMA 80 мс → адаптивный порог μ + k·σ (не ниже шумового пола) → гистерезис
/// → адаптивный рефрактерный период по периоду ходьбы (автокорреляция огибающей).
class StepDetector {
  StepDetector(this.p, this.nCh)
      : _ab = _alpha(p.fs, p.baseTau),
        _ae = _alpha(p.fs, p.envTau),
        _as = _alpha(p.fs, p.statTau),
        _refrMin = (p.refrMin * p.fs).toInt(),
        _refrMax = (p.refrMax * p.fs).toInt(),
        _warm = (p.warmup * p.fs).toInt(),
        _ebufMax = (5 * p.fs / 8).toInt();

  static double _alpha(double fs, double tau) => 1 - math.exp(-1 / (fs * tau));

  final DetectorParams p;
  final int nCh;
  final double _ab, _ae, _as;
  final int _refrMin, _refrMax, _warm, _ebufMax;
  static const int _med = 5, _dec = 8;

  final List<List<double>> _buf = [];
  List<double>? _base;
  double env = 0;
  double? _mu;
  double _var = 0;
  double? _noise;
  int state = 0;
  int n = 0;
  int _lastOn = -1000000000;
  int _onAt = 0;
  final List<double> _ebuf = [];
  int? _period; // в децимированных отсчётах
  double thrOn = 0;

  /// Последняя медианная разность по каналам (для тепловой карты).
  List<double> lastDelta = const [];

  double get mu => _mu ?? 0;
  double? get periodSec => _period == null ? null : _period! * _dec / p.fs;

  int _refractory() {
    if (_period == null) return (p.refrInit * p.fs).toInt();
    return (p.refrFrac * _period! * _dec).toInt().clamp(_refrMin, _refrMax);
  }

  void _estimatePeriod() {
    final l = _ebuf.length;
    final mean = _ebuf.reduce((a, b) => a + b) / l;
    final e = _ebuf.map((x) => x - mean).toList();
    double var0 = 0;
    for (final x in e) {
      var0 += x * x;
    }
    var0 /= l;
    if (math.sqrt(var0) < 1e-6) return;
    final lo = (0.7 * p.fs / _dec).toInt(), hi = (2.0 * p.fs / _dec).toInt();
    if (hi >= l) return;
    double best = -1e9;
    int bestL = lo;
    for (int lag = lo; lag <= hi; lag++) {
      double s = 0;
      for (int i = 0; i < l - lag; i++) {
        s += e[i] * e[i + lag];
      }
      final ac = s / (l - lag) / (var0 + 1e-9);
      if (ac > best) {
        best = ac;
        bestL = lag;
      }
    }
    if (best > 0.2) _period = bestL;
  }

  DetectorOutput update(List<double> x) {
    _buf.add(List<double>.of(x));
    if (_buf.length > _med) _buf.removeAt(0);
    final xm = List<double>.filled(nCh, 0);
    final tmp = List<double>.filled(_buf.length, 0);
    for (int c = 0; c < nCh; c++) {
      for (int j = 0; j < _buf.length; j++) {
        tmp[j] = c < _buf[j].length ? _buf[j][c] : 0;
      }
      tmp.sort();
      final m = tmp.length ~/ 2;
      xm[c] = tmp.length.isOdd ? tmp[m] : (tmp[m - 1] + tmp[m]) / 2;
    }
    _base ??= List<double>.of(xm);
    final base = _base!;
    double act = 0;
    final d = List<double>.filled(nCh, 0);
    for (int c = 0; c < nCh; c++) {
      d[c] = xm[c] - base[c];
      if (state == 0) base[c] += _ab * d[c];
      act += d[c].abs();
    }
    lastDelta = d;
    env += _ae * (act - env);
    _mu ??= env;
    if (n % _dec == 0) {
      _ebuf.add(env);
      if (_ebuf.length > _ebufMax) _ebuf.removeAt(0);
      if (n % (_dec * 12) == 0 && _ebuf.length >= _ebufMax ~/ 2) _estimatePeriod();
    }
    final aS = math.max(_as, 1.0 / (n + 1));
    _mu = _mu! + aS * (env - _mu!);
    _var += aS * ((env - _mu!) * (env - _mu!) - _var);
    if (_noise == null) {
      _noise = env;
    } else if (env < _noise!) {
      _noise = math.min(_noise! + 0.02 / p.fs * _noise!, math.max(env, 1e-3));
    } else {
      _noise = _noise! + (env - _noise!) * 0.0005;
    }
    final double on = p.adaptive
        ? math.max(_mu! + p.k * math.sqrt(math.max(_var, 0)), p.floorMult * _noise!)
        : p.constThreshold;
    final double off = p.adaptive ? _mu! + p.hyst * (on - _mu!) : on * 0.6;
    thrOn = on;
    (int, int)? ev;
    if (n >= _warm) {
      if (state == 0 && env > on && n - _lastOn > _refractory()) {
        state = 1;
        _onAt = n;
        _lastOn = n;
      } else if (state == 1 && env < off) {
        state = 0;
        ev = (_onAt, n);
      }
    }
    n++;
    return DetectorOutput(ev, env, on);
  }

  /// Сбросить базовую линию («Обнулить датчики»).
  void resetBaseline() {
    _base = null;
    _buf.clear();
  }
}

/// Шагомер: засчитывает шаги только после серии из minRun ритмичных шагов.
class Pedometer {
  Pedometer(this.p, int nCh)
      : det = StepDetector(p, nCh),
        _maxGap = (p.maxGap * p.fs).toInt();

  final DetectorParams p;
  final StepDetector det;
  final int _maxGap;
  final List<(int, int)> _run = [];
  bool walking = false;

  /// Возвращает подтверждённые шаги (индексы отсчётов), env и порог.
  (List<(int, int)>, double, double) update(List<double> x) {
    final o = det.update(x);
    var out = const <(int, int)>[];
    final ev = o.event;
    if (ev != null) {
      final a = ev.$1;
      if (_run.isNotEmpty && a - _run.last.$1 > _maxGap) {
        _run.clear();
        walking = false;
      }
      if (_run.length >= 2) {
        final prev = _run[_run.length - 1].$1 - _run[_run.length - 2].$1;
        final cur = a - _run.last.$1;
        if ((cur - prev).abs() > p.tol * prev && !walking) {
          final last = _run.last;
          _run
            ..clear()
            ..add(last);
        }
      }
      _run.add(ev);
      if (walking) {
        out = [ev];
      } else if (_run.length >= p.minRun) {
        walking = true;
        out = List.of(_run);
      }
    }
    return (out, o.env, o.thr);
  }
}

/// Результат офлайн-обработки записи.
class DetectionResult {
  DetectionResult(this.steps, this.env, this.thr);
  final List<StepEvent> steps;
  final List<double> env;
  final List<double> thr;
}

DetectionResult detectSteps(Recording r, DetectorParams params) {
  final p = params.copyWith(fs: r.sampleRate);
  final ped = Pedometer(p, r.channels);
  final env = List<double>.filled(r.length, 0);
  final thr = List<double>.filled(r.length, 0);
  final steps = <StepEvent>[];
  final x = List<double>.filled(r.channels, 0);
  for (int i = 0; i < r.length; i++) {
    for (int c = 0; c < r.channels; c++) {
      x[c] = r.data[c][i];
    }
    final (evs, e, t) = ped.update(x);
    env[i] = e;
    thr[i] = t;
    for (final ev in evs) {
      double peak = 0;
      for (int j = ev.$1; j <= ev.$2 && j < i + 1; j++) {
        peak = math.max(peak, env[j]);
      }
      steps.add(StepEvent(r.time[ev.$1], r.time[math.min(ev.$2, r.length - 1)], peak: peak, id: steps.length + 1));
    }
  }
  return DetectionResult(steps, env, thr);
}
