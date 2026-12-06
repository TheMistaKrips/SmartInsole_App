import 'dart:typed_data';

import 'models.dart';

/// Формат записей команды: `t_us;c1;...;c8;` (точка с запятой, хвостовая `;`).
Recording parseRecordingCsv(String text, Side side) {
  final times = <double>[];
  final cols = <List<double>>[];
  double? t0;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'[;,\t]')).where((e) => e.trim().isNotEmpty).toList();
    if (parts.length < 2) continue;
    final t = double.tryParse(parts[0]);
    if (t == null) continue; // заголовок
    final vals = <double>[];
    for (int i = 1; i < parts.length; i++) {
      vals.add(double.tryParse(parts[i].trim()) ?? 0);
    }
    if (cols.isEmpty) {
      for (int c = 0; c < vals.length; c++) {
        cols.add(<double>[]);
      }
    }
    t0 ??= t;
    times.add((t - t0) / 1e6);
    for (int c = 0; c < cols.length; c++) {
      cols[c].add(c < vals.length ? vals[c] : 0);
    }
  }
  return Recording(
    side,
    Float64List.fromList(times),
    cols.map((c) => Float32List.fromList(c)).toList(),
  );
}

/// Разметка шагов: `step_id;t_on_s;t_off_s;peak_env;confirmed`.
List<StepEvent> parseStepsCsv(String text) {
  final out = <StepEvent>[];
  for (final raw in text.split('\n')) {
    final p = raw.trim().split(';');
    if (p.length < 3) continue;
    final on = double.tryParse(p[1]);
    final off = double.tryParse(p[2]);
    if (on == null || off == null) continue;
    out.add(StepEvent(on, off,
        id: int.tryParse(p[0]) ?? out.length + 1,
        peak: p.length > 3 ? double.tryParse(p[3]) ?? 0 : 0));
  }
  return out;
}

String recordingToCsv(Recording r) {
  final sb = StringBuffer();
  for (int i = 0; i < r.length; i++) {
    sb.write((r.time[i] * 1e6).round());
    sb.write(';');
    for (int c = 0; c < r.channels; c++) {
      sb.write(r.data[c][i].round());
      sb.write(';');
    }
    sb.write('\n');
  }
  return sb.toString();
}

String stepsToCsv(List<StepEvent> steps) {
  final sb = StringBuffer('step_id;t_on_s;t_off_s;peak_env;confirmed\n');
  for (int i = 0; i < steps.length; i++) {
    final s = steps[i];
    sb.writeln('${i + 1};${s.tOn.toStringAsFixed(3)};${s.tOff.toStringAsFixed(3)};${s.peak.toStringAsFixed(1)};1');
  }
  return sb.toString();
}

/// Файлы, выбранные пользователем: сопоставляем левую/правую стельку и разметку по имени.
class ImportGroup {
  ImportGroup(this.key);
  final String key;
  String? leftCsv, rightCsv, leftSteps, rightSteps;
  bool get hasData => leftCsv != null || rightCsv != null;
}

Map<String, ImportGroup> groupImportFiles(Map<String, String> files) {
  final groups = <String, ImportGroup>{};
  for (final e in files.entries) {
    var name = e.key.toLowerCase().replaceAll('.csv', '');
    final isSteps = name.endsWith('_steps');
    if (isSteps) name = name.substring(0, name.length - 6);
    Side? side;
    if (name.endsWith('_left') || name.endsWith('_l')) {
      side = Side.left;
    } else if (name.endsWith('_right') || name.endsWith('_r')) {
      side = Side.right;
    }
    final key = side == null ? name : name.substring(0, name.lastIndexOf('_'));
    final g = groups.putIfAbsent(key, () => ImportGroup(key));
    final s = side ?? (g.rightCsv == null ? Side.right : Side.left);
    if (isSteps) {
      if (s == Side.left) {
        g.leftSteps = e.value;
      } else {
        g.rightSteps = e.value;
      }
    } else {
      if (s == Side.left) {
        g.leftCsv = e.value;
      } else {
        g.rightCsv = e.value;
      }
    }
  }
  groups.removeWhere((_, g) => !g.hasData);
  return groups;
}

/// Время из имени `measurement_13_10_13_16_26` → 13.10, 13:16:26.
DateTime? dateFromName(String key, {int year = 2026}) {
  final m = RegExp(r'(\d{1,2})_(\d{1,2})_(\d{1,2})_(\d{1,2})_(\d{1,2})').firstMatch(key);
  if (m == null) return null;
  final g = List.generate(5, (i) => int.parse(m.group(i + 1)!));
  if (g[1] < 1 || g[1] > 12 || g[0] < 1 || g[0] > 31) return null;
  return DateTime(year, g[1], g[0], g[2], g[3], g[4]);
}
