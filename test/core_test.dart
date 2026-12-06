import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_insole/core/csv_io.dart';
import 'package:smart_insole/core/models.dart';
import 'package:smart_insole/core/protocol.dart';
import 'package:smart_insole/core/step_detector.dart';

void main() {
  test('кадр 8 каналов: упаковка и разбор совпадают', () {
    final vals = [-2048, -1, 0, 1, 2047, 123, -777, 5];
    final b = PacketParser.encodeFrame(0x0102030405, vals);
    expect(b.length, 17);
    final f = PacketParser.decodeFrame(b, 0, 8);
    expect(f.timestampUs, 0x0102030405);
    expect(f.values, vals.map((e) => e.toDouble()).toList());
  });

  test('уведомление из 4 кадров определяется как 8 каналов', () {
    final bytes = BytesBuilder();
    for (int i = 0; i < 4; i++) {
      bytes.add(PacketParser.encodeFrame(i * 5000, List.generate(8, (c) => c * 10 - i)));
    }
    final p = PacketParser();
    final frames = p.parse(bytes.toBytes());
    expect(p.channels, 8);
    expect(frames.length, 4);
    expect(frames[3].values[2], 17);
  });

  test('16 каналов (v2) — 29 байт', () {
    final vals = List.generate(16, (i) => i * 100 - 800);
    final b = PacketParser.encodeFrame(42, vals);
    expect(b.length, 29);
    expect(PacketParser().parse(b).single.values.last, 700);
  });

  test('детектор совпадает с Python-версией на записях команды', () {
    // Эталон: step-detector/detector.py detect_ped(), fs=203.
    const expected = {
      '16_26_left': 12, '16_26_right': 10, '17_06_left': 12, '17_06_right': 9,
      '17_37_left': 9, '17_37_right': 9, '18_07_left': 24, '18_07_right': 20,
    };
    expected.forEach((k, n) {
      final side = k.endsWith('left') ? Side.left : Side.right;
      final r = parseRecordingCsv(File('assets/data/measurement_13_10_13_$k.csv').readAsStringSync(), side);
      final ped = Pedometer(const DetectorParams(fs: 203), r.channels);
      int count = 0;
      final x = List<double>.filled(r.channels, 0);
      for (int i = 0; i < r.length; i++) {
        for (int c = 0; c < r.channels; c++) {
          x[c] = r.data[c][i];
        }
        count += ped.update(x).$1.length;
      }
      expect(count, n, reason: k);
    });
  });

  test('разметка шагов и группировка импортируемых файлов', () {
    final s = parseStepsCsv('step_id;t_on_s;t_off_s;peak_env;confirmed\n1;7.031;7.695;209.5;\n');
    expect(s.single.tOn, 7.031);
    final g = groupImportFiles({
      'walk_1_left.csv': '1;2;', 'walk_1_right.csv': '1;2;', 'walk_1_left_steps.csv': 'x',
    });
    expect(g.length, 1);
    expect(g.values.first.leftSteps, 'x');
    expect(dateFromName('measurement_13_10_13_16_26')!.month, 10);
  });
}
