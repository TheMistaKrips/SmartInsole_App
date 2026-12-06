import 'dart:math' as math;
import 'dart:typed_data';

/// Сторона стельки. В прошивке: 1 = правая, 2 = левая.
enum Side { left, right }

extension SideX on Side {
  String get short => this == Side.left ? 'Л' : 'П';
  String get title => this == Side.left ? 'Левая' : 'Правая';
  static Side? fromFirmware(int v) => v == 1 ? Side.right : (v == 2 ? Side.left : null);
}

/// Названия 8 датчиков стельки (номер = индекс + 1).
const sensorNames = <String>[
  'Большой палец',
  'Плюсна внутр.',
  'Плюсна центр',
  'Плюсна наруж.',
  'Наружный край',
  'Свод',
  'Пятка внутр.',
  'Пятка наруж.',
];

/// Общий интерфейс к многоканальному ряду (запись из файла или кольцевой буфер Live).
abstract class SeriesView {
  int get length;
  int get channels;
  /// Время отсчёта в секундах.
  double t(int i);
  /// Значение канала ch в отсчёте i, мВ.
  double v(int ch, int i);

  double get tStart => length == 0 ? 0 : t(0);
  double get tEnd => length == 0 ? 0 : t(length - 1);

  /// Индекс первого отсчёта с временем >= time (бинарный поиск).
  int indexAt(double time) {
    int lo = 0, hi = length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (t(mid) < time) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  double get sampleRate {
    if (length < 2) return 200;
    final d = tEnd - tStart;
    return d <= 0 ? 200 : (length - 1) / d;
  }
}

/// Запись одной стельки: время в секундах от начала + каналы в мВ.
class Recording extends SeriesView {
  Recording(this.side, this.time, this.data);

  final Side side;
  final Float64List time;
  final List<Float32List> data;

  @override
  int get length => time.length;
  @override
  int get channels => data.length;
  @override
  double t(int i) => time[i];
  @override
  double v(int ch, int i) => data[ch][i];

  double get duration => length < 2 ? 0 : time[length - 1] - time[0];

  /// Копия произвольного SeriesView в неизменяемую запись (снимок Live-буфера).
  static Recording snapshot(Side side, SeriesView s) {
    final n = s.length;
    final t = Float64List(n);
    final d = List.generate(s.channels, (_) => Float32List(n));
    final t0 = n > 0 ? s.t(0) : 0.0;
    for (int i = 0; i < n; i++) {
      t[i] = s.t(i) - t0;
      for (int c = 0; c < s.channels; c++) {
        d[c][i] = s.v(c, i);
      }
    }
    return Recording(side, t, d);
  }
}

/// Растущий буфер для записи Live-сессии.
class GrowableRecording {
  GrowableRecording(this.side, this.channels);
  final Side side;
  final int channels;
  final List<double> time = [];
  final List<List<double>> data = [];

  void add(double t, List<double> values) {
    if (data.isEmpty) {
      for (int c = 0; c < channels; c++) {
        data.add([]);
      }
    }
    time.add(t);
    for (int c = 0; c < channels; c++) {
      data[c].add(c < values.length ? values[c] : 0);
    }
  }

  Recording build() {
    final t0 = time.isEmpty ? 0.0 : time.first;
    return Recording(
      side,
      Float64List.fromList(time.map((e) => e - t0).toList()),
      List.generate(channels, (c) => Float32List.fromList(c < data.length ? data[c] : const [])),
    );
  }
}

/// Кольцевой буфер Live-данных фиксированной ёмкости.
class RingSeries extends SeriesView {
  RingSeries(this.capacity, this.channels)
      : _t = Float64List(capacity),
        _d = List.generate(channels, (_) => Float32List(capacity));

  final int capacity;
  @override
  final int channels;
  final Float64List _t;
  final List<Float32List> _d;
  int _head = 0; // следующий индекс записи
  int _len = 0;

  @override
  int get length => _len;

  int _phys(int i) {
    final start = (_head - _len) % capacity;
    return (start + i) % capacity;
  }

  @override
  double t(int i) => _t[_phys(i)];
  @override
  double v(int ch, int i) => _d[ch][_phys(i)];

  void add(double time, List<double> values) {
    _t[_head] = time;
    for (int c = 0; c < channels; c++) {
      _d[c][_head] = c < values.length ? values[c] : 0;
    }
    _head = (_head + 1) % capacity;
    if (_len < capacity) _len++;
  }

  void clear() {
    _head = 0;
    _len = 0;
  }
}

/// Шаг (фаза опоры): начало и конец в секундах.
class StepEvent {
  const StepEvent(this.tOn, this.tOff, {this.peak = 0, this.id = 0});
  final double tOn;
  final double tOff;
  final double peak;
  final int id;
  double get stance => tOff - tOn;
}

double median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double stdev(List<double> xs) {
  if (xs.length < 2) return 0;
  final mu = xs.reduce((a, b) => a + b) / xs.length;
  final v = xs.map((x) => (x - mu) * (x - mu)).reduce((a, b) => a + b) / (xs.length - 1);
  return math.sqrt(v);
}
