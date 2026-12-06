import 'dart:typed_data';

/// UUID из прошивки стельки (ESP32-C6, NimBLE).
class InsoleUuids {
  static const service = '12345678-aaaa-aaaa-aaaa-1234567890ab';
  static const data = '87654321-aaaa-aaaa-aaaa-abcdefabcdef';
  static const type = 'abcdefab-1234-5678-90ab-abcdefabcdef';
  static const measureModes = 'abcdefab-1234-5678-90ab-abcdefabcdee';
  static const battery = 'abcdefab-1234-5678-90ab-abcdefabcded';
  static const string = 'abcdefab-1234-5678-90ab-abcdefabcddd';
  static const apiVersion = 'abcdefab-1234-5678-90ab-abcdefabcccc';
  static const deviceName = 'Insole';
}

/// Режим измерения (10 байт): min_mV, max_mV, ch_count, sample_rate, resolution, flags.
class MeasureMode {
  const MeasureMode({
    required this.minMv,
    required this.maxMv,
    required this.channels,
    required this.sampleRate,
    required this.resolution,
    required this.flags,
  });
  final int minMv, maxMv, channels, sampleRate, resolution, flags;

  /// Разбор с проверкой правдоподобности: у части прошивок тут мусор.
  static MeasureMode? tryParse(Uint8List b) {
    if (b.length < 10) return null;
    final bd = ByteData.sublistView(b);
    final m = MeasureMode(
      minMv: bd.getInt16(0, Endian.little),
      maxMv: bd.getInt16(2, Endian.little),
      channels: bd.getUint16(4, Endian.little),
      sampleRate: bd.getUint16(6, Endian.little),
      resolution: b[8],
      flags: b[9],
    );
    final ok = (m.channels == 8 || m.channels == 16) &&
        m.sampleRate >= 20 &&
        m.sampleRate <= 2000 &&
        m.resolution >= 8 &&
        m.resolution <= 16 &&
        m.minMv < m.maxMv;
    return ok ? m : null;
  }

  @override
  String toString() => '$channels кан · $sampleRate Гц · $minMv…$maxMv мВ · $resolution бит';
}

/// Батарея: uint16 LE мВ + uint8 процент.
class BatteryInfo {
  const BatteryInfo(this.mv, this.percent);
  final int mv;
  final int percent;
  static BatteryInfo? tryParse(Uint8List b) {
    if (b.length < 3) return null;
    final mv = b[0] | (b[1] << 8);
    final p = b[2];
    if (mv < 2500 || mv > 4500 || p > 100) return null;
    return BatteryInfo(mv, p);
  }
}

/// Один кадр: время в микросекундах от подключения и значения каналов в мВ.
class InsoleFrame {
  const InsoleFrame(this.timestampUs, this.values);
  final int timestampUs;
  final List<double> values;
}

/// Разбор уведомлений с данными.
/// Кадр = 5 байт метки времени (LE, мкс) + каналы по 12 бит, упакованные младшими битами вперёд,
/// значение = сырое − 2048.
class PacketParser {
  PacketParser({this.channels});

  /// Число каналов; если null — определяется по длине уведомления.
  int? channels;

  static int frameSize(int ch) => 5 + (ch * 12 + 7) ~/ 8;

  /// Угадать число каналов по длине уведомления (8 → 17 байт, 16 → 29 байт).
  static int? inferChannels(int len) {
    if (len <= 0) return null;
    if (len % frameSize(8) == 0) return 8;
    if (len % frameSize(16) == 0) return 16;
    return null;
  }

  List<InsoleFrame> parse(Uint8List bytes) {
    var ch = channels;
    if (ch == null || bytes.length % frameSize(ch) != 0) {
      final guess = inferChannels(bytes.length);
      if (guess == null) return const [];
      ch = guess;
      channels ??= guess;
    }
    final fs = frameSize(ch);
    final out = <InsoleFrame>[];
    for (int off = 0; off + fs <= bytes.length; off += fs) {
      out.add(decodeFrame(bytes, off, ch));
    }
    return out;
  }

  static InsoleFrame decodeFrame(Uint8List b, int off, int ch) {
    int ts = 0;
    for (int i = 4; i >= 0; i--) {
      ts = ts * 256 + b[off + i];
    }
    final values = List<double>.filled(ch, 0);
    int bitBuf = 0, bitCount = 0, p = off + 5;
    for (int c = 0; c < ch; c++) {
      while (bitCount < 12) {
        bitBuf |= b[p++] << bitCount;
        bitCount += 8;
      }
      values[c] = ((bitBuf & 0x0FFF) - 2048).toDouble();
      bitBuf >>= 12;
      bitCount -= 12;
    }
    return InsoleFrame(ts, values);
  }

  /// Упаковка кадра (для тестов и демо).
  static Uint8List encodeFrame(int ts, List<int> values) {
    final ch = values.length;
    final out = Uint8List(frameSize(ch));
    for (int i = 0; i < 5; i++) {
      out[i] = (ts >> (8 * i)) & 0xFF;
    }
    int bitBuf = 0, bitCount = 0, p = 5;
    for (final v0 in values) {
      final v = v0.clamp(-2048, 2047);
      bitBuf |= ((v + 2048) & 0x0FFF) << bitCount;
      bitCount += 12;
      while (bitCount >= 8) {
        out[p++] = bitBuf & 0xFF;
        bitBuf >>= 8;
        bitCount -= 8;
      }
    }
    if (bitCount > 0) out[p] = bitBuf & 0xFF;
    return out;
  }
}
