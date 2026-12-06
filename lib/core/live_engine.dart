import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'analysis.dart';
import 'ble_service.dart';
import 'models.dart';
import 'protocol.dart';
import 'step_detector.dart';

enum LiveSource { none, demo, ble, replay }

/// Живое состояние одной стельки.
class FootLive {
  FootLive(this.side, this.channels, double fs, DetectorParams params)
      : ring = RingSeries(9000, channels),
        envRing = RingSeries(9000, 2),
        fs = fs,
        ped = Pedometer(params.copyWith(fs: fs), channels);

  final Side side;
  final int channels;
  final double fs;
  final RingSeries ring; // сырые каналы
  final RingSeries envRing; // огибающая и порог
  Pedometer ped;
  final List<StepEvent> steps = [];
  final List<double> heat = List<double>.filled(8, 0);
  final List<double> _heatEma = List<double>.filled(8, 0);
  double _heatNorm = 40;
  int _n = 0;
  final List<double> _times = [];
  double lastT = 0;
  double activity = 0;
  InsoleLink? link;
  int _ratePackets = 0;
  double rate = 0;
  double _rateT0 = -1;

  void reset(DetectorParams params) {
    ring.clear();
    envRing.clear();
    steps.clear();
    _times.clear();
    _n = 0;
    ped = Pedometer(params.copyWith(fs: fs), channels);
  }

  void push(double t, List<double> values) {
    if (_times.isNotEmpty && t < lastT - 1) {
      // Время пошло назад (новый цикл демо или переподключение) — начинаем заново.
      ring.clear();
      envRing.clear();
      _times.clear();
      _n = 0;
    }
    lastT = t;
    _times.add(t);
    if (_times.length > 9000) _times.removeRange(0, 3000);
    ring.add(t, values);
    final (evs, env, thr) = ped.update(values);
    envRing.add(t, [env, thr]);
    activity += 0.02 * (env - activity);
    final d = ped.det.lastDelta;
    double mx = 0;
    for (int c = 0; c < math.min(8, d.length); c++) {
      _heatEma[c] += 0.12 * (d[c].abs() - _heatEma[c]);
      if (_heatEma[c] > mx) mx = _heatEma[c];
    }
    _heatNorm = math.max(25, math.max(mx, _heatNorm * 0.998));
    for (int c = 0; c < 8; c++) {
      heat[c] = (math.sqrt(_heatEma[c] / _heatNorm) * 1.15).clamp(0.0, 1.0);
    }
    for (final ev in evs) {
      final back0 = _n - ev.$1, back1 = _n - ev.$2;
      final on = _timeBack(back0), off = _timeBack(back1);
      steps.add(StepEvent(on, off, id: steps.length + 1));
      if (steps.length > 400) steps.removeAt(0);
    }
    _n++;
    // Частота отсчётов
    _ratePackets++;
    if (_rateT0 < 0) _rateT0 = t;
    if (t - _rateT0 >= 1) {
      rate = _ratePackets / (t - _rateT0);
      _ratePackets = 0;
      _rateT0 = t;
    }
  }

  double _timeBack(int back) {
    final i = _times.length - 1 - back;
    if (i < 0) return _times.isEmpty ? 0 : _times.first;
    return _times[i];
  }

  /// Медианный интервал между шагами этой ноги за последние шаги.
  double strideRecent() {
    if (steps.length < 2) return 0;
    final xs = <double>[];
    for (int i = math.max(1, steps.length - 8); i < steps.length; i++) {
      final g = steps[i].tOn - steps[i - 1].tOn;
      if (g > 0.3 && g < 3) xs.add(g);
    }
    return median(xs);
  }

  double stanceRecent() {
    if (steps.isEmpty) return 0;
    return median(steps.skip(math.max(0, steps.length - 8)).map((e) => e.stance).toList());
  }

  /// Центр давления в координатах датчиков (индексы весов).
  List<double> get heatCopy => List.of(heat);
}

/// Live-движок: принимает кадры от BLE или демо, ведёт буферы, детектор шага и запись.
class LiveEngine extends ChangeNotifier {
  LiveEngine(this.params);

  DetectorParams params;
  LiveSource source = LiveSource.none;
  final Map<Side, FootLive> feet = {};
  final Map<Side, InsoleLink> links = {};
  String? status;

  /// Тикает ~30 раз в секунду, когда пришли новые данные (для перерисовки графиков).
  final ValueNotifier<int> frame = ValueNotifier(0);

  /// Тикает ~5 раз в секунду — для чисел (шаги, каденс, баланс), чтобы не перестраивать их 30 раз в секунду.
  final ValueNotifier<int> slow = ValueNotifier(0);
  bool _dirty = false;
  Timer? _uiTimer;

  // Запись
  bool recording = false;
  DateTime? recordStart;
  final Map<Side, GrowableRecording> _rec = {};

  // Демо / воспроизведение
  SessionData? _replay;
  Timer? _replayTimer;
  final Stopwatch _sw = Stopwatch();
  final Map<Side, int> _replayIdx = {};
  double _loopOffset = 0;
  String? replayTitle;

  FootLive? foot(Side s) => feet[s];
  int get totalSteps => feet.values.fold(0, (a, f) => a + f.steps.length);

  double get cadence {
    final strides = feet.values.map((f) => f.strideRecent()).where((e) => e > 0).toList();
    if (strides.isEmpty) return 0;
    return 120 / (strides.reduce((a, b) => a + b) / strides.length);
  }

  double get stance {
    final xs = feet.values.map((f) => f.stanceRecent()).where((e) => e > 0).toList();
    return xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;
  }

  /// Доля нагрузки на левую ногу 0..1.
  double get balanceLeft {
    final l = feet[Side.left]?.activity ?? 0, r = feet[Side.right]?.activity ?? 0;
    return l + r <= 0 ? .5 : l / (l + r);
  }

  bool get isActive => source != LiveSource.none;

  void _ensureUiTimer() {
    _uiTimer ??= Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (_dirty) {
        _dirty = false;
        frame.value++;
        if (frame.value % 6 == 0) slow.value++;
      }
    });
  }

  FootLive _footFor(Side s, int ch, double fs) {
    final f = feet[s];
    if (f != null && f.channels == ch && (f.fs - fs).abs() < 1) return f;
    return feet[s] = FootLive(s, ch, fs, params);
  }

  void _push(Side s, double t, List<double> v) {
    final f = feet[s];
    if (f == null) return;
    f.push(t, v);
    if (recording) {
      _rec.putIfAbsent(s, () => GrowableRecording(s, f.channels)).add(t, v);
    }
    _dirty = true;
  }

  void updateParams(DetectorParams p) {
    params = p;
    for (final f in feet.values) {
      f.reset(p);
    }
    notifyListeners();
  }

  void resetBaseline() {
    for (final f in feet.values) {
      f.ped.det.resetBaseline();
    }
  }

  // ---------- Демо / воспроизведение сессии ----------
  void startReplay(SessionData s, {bool demo = false}) {
    stopAll(keepLinks: true);
    _replay = s;
    replayTitle = s.title;
    source = demo ? LiveSource.demo : LiveSource.replay;
    feet.clear();
    for (final side in Side.values) {
      final r = s.rec(side);
      if (r == null) continue;
      _footFor(side, r.channels, r.sampleRate);
      _replayIdx[side] = 0;
    }
    _loopOffset = 0;
    _sw
      ..reset()
      ..start();
    _replayTimer = Timer.periodic(const Duration(milliseconds: 16), (_) => _replayTick());
    _ensureUiTimer();
    notifyListeners();
  }

  void _replayTick() {
    final s = _replay;
    if (s == null) return;
    final now = _sw.elapsedMicroseconds / 1e6;
    final dur = s.duration;
    if (dur <= 0) return;
    var local = now - _loopOffset;
    if (local > dur + 0.3) {
      // Зацикливаем, время продолжает расти
      _loopOffset += dur + 0.3;
      for (final k in _replayIdx.keys) {
        _replayIdx[k] = 0;
      }
      local = now - _loopOffset;
    }
    for (final side in _replayIdx.keys) {
      final r = s.rec(side)!;
      var i = _replayIdx[side]!;
      final vals = List<double>.filled(r.channels, 0);
      while (i < r.length && r.time[i] <= local) {
        for (int c = 0; c < r.channels; c++) {
          vals[c] = r.data[c][i];
        }
        _push(side, r.time[i] + _loopOffset, List.of(vals));
        i++;
      }
      _replayIdx[side] = i;
    }
  }

  // ---------- BLE ----------
  Future<InsoleLink> connectBle(FoundInsole d) async {
    if (source != LiveSource.ble) {
      stopAll(keepLinks: true);
      feet.clear();
    }
    source = LiveSource.ble;
    status = 'Подключение к ${d.name}…';
    notifyListeners();
    final link = InsoleLink(d.id, d.name, onFrames: _onFrames, onChanged: () {
      _dirty = true;
      notifyListeners();
    });
    try {
      await link.connect();
    } catch (e) {
      status = 'Ошибка подключения: $e';
      if (links.isEmpty) source = LiveSource.none;
      notifyListeners();
      rethrow;
    }
    var side = link.side;
    if (side == null || links.containsKey(side)) {
      side = links.containsKey(Side.right) ? Side.left : Side.right;
      link.side = side;
    }
    links[side] = link;
    final f = _footFor(side, link.channels, link.sampleRate);
    f.link = link;
    status = null;
    _ensureUiTimer();
    notifyListeners();
    return link;
  }

  void _onFrames(InsoleLink link, List<InsoleFrame> frames) {
    final side = link.side;
    if (side == null) return;
    var f = feet[side];
    final ch = frames.first.values.length;
    if (f == null || f.channels != ch) {
      f = _footFor(side, ch, link.sampleRate);
      f.link = link;
    }
    for (final fr in frames) {
      _push(side, fr.timestampUs / 1e6, fr.values);
    }
  }

  Future<void> disconnect(Side s) async {
    final l = links.remove(s);
    await l?.disconnect();
    feet.remove(s);
    if (links.isEmpty && source == LiveSource.ble) source = LiveSource.none;
    notifyListeners();
  }

  void stopAll({bool keepLinks = false}) {
    _replayTimer?.cancel();
    _replayTimer = null;
    _sw.stop();
    _replay = null;
    replayTitle = null;
    if (!keepLinks) {
      for (final l in links.values) {
        l.disconnect();
      }
      links.clear();
    }
    if (source != LiveSource.ble || !keepLinks) source = LiveSource.none;
    notifyListeners();
  }

  // ---------- Запись ----------
  void startRecording() {
    _rec.clear();
    recording = true;
    recordStart = DateTime.now();
    notifyListeners();
  }

  /// Остановить запись и вернуть пары записей (может быть пусто).
  Map<Side, Recording> stopRecording() {
    recording = false;
    final out = <Side, Recording>{};
    for (final e in _rec.entries) {
      if (e.value.time.length > 50) out[e.key] = e.value.build();
    }
    _rec.clear();
    notifyListeners();
    return out;
  }

  Duration get recordElapsed => recordStart == null ? Duration.zero : DateTime.now().difference(recordStart!);

  /// Снимок буфера ноги для детального просмотра.
  Recording? snapshot(Side s) {
    final f = feet[s];
    if (f == null || f.ring.length < 10) return null;
    return Recording.snapshot(s, f.ring);
  }

  @override
  void dispose() {
    _uiTimer?.cancel();
    stopAll();
    super.dispose();
  }
}
