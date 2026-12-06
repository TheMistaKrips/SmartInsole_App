import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analysis.dart';
import 'csv_io.dart';
import 'live_engine.dart';
import 'models.dart';
import 'step_detector.dart';

enum AppThemeMode { auto, light, dark }

/// Глобальное состояние: настройки, сессии, Live-движок.
class AppState extends ChangeNotifier {
  AppState() : engine = LiveEngine(const DetectorParams());

  final LiveEngine engine;
  SharedPreferences? _prefs;

  bool ready = false;
  bool onboarded = false;
  AppThemeMode themeMode = AppThemeMode.auto;
  bool adaptive = true;
  double k = 0.8;
  double constThreshold = 60;
  int minRun = 4;
  bool demo = true;
  bool animations = true;
  bool haptics = true;

  final List<SessionData> sessions = [];

  /// Переключение вкладки главного экрана (выставляет HomeShell).
  void Function(int tab)? onTabRequest;

  DetectorParams get params =>
      DetectorParams(k: k, adaptive: adaptive, constThreshold: constThreshold, minRun: minRun);

  static const teamKeys = [
    'measurement_13_10_13_16_26',
    'measurement_13_10_13_17_06',
    'measurement_13_10_13_17_37',
    'measurement_13_10_13_18_07',
  ];

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final s = _prefs!.getString('settings');
      if (s != null) {
        final j = jsonDecode(s) as Map<String, dynamic>;
        themeMode = AppThemeMode.values[(j['theme'] ?? 0) as int];
        adaptive = j['adaptive'] ?? true;
        k = (j['k'] ?? .8).toDouble();
        constThreshold = (j['thr'] ?? 60).toDouble();
        minRun = j['minRun'] ?? 4;
        demo = j['demo'] ?? true;
        animations = j['anim'] ?? true;
        haptics = j['haptics'] ?? true;
      }
      onboarded = _prefs!.getBool('onboarded') ?? false;
    } catch (_) {}
    engine.params = params;
    await _loadTeam();
    await _loadStored();
    ready = true;
    notifyListeners();
    if (demo && onboarded) startDemo();
  }

  Future<void> _loadTeam() async {
    for (int i = 0; i < teamKeys.length; i++) {
      final key = teamKeys[i];
      try {
        final l = await rootBundle.loadString('assets/data/${key}_left.csv');
        final r = await rootBundle.loadString('assets/data/${key}_right.csv');
        final ls = await rootBundle.loadString('assets/data/${key}_left_steps.csv');
        final rs = await rootBundle.loadString('assets/data/${key}_right_steps.csv');
        final d = dateFromName(key) ?? DateTime(2026, 10, 13);
        final s = SessionData(
          id: 'team_$i',
          title: 'Запись команды ${i + 1}',
          date: d,
          source: SessionSource.team,
          left: parseRecordingCsv(l, Side.left),
          right: parseRecordingCsv(r, Side.right),
          labelsLeft: parseStepsCsv(ls),
          labelsRight: parseStepsCsv(rs),
        )..analyze(params);
        sessions.add(s);
        await Future<void>.delayed(Duration.zero);
      } catch (e) {
        debugPrint('team load $key: $e');
      }
    }
  }

  Future<void> _loadStored() async {
    final p = _prefs;
    if (p == null) return;
    final list = p.getStringList('sessions') ?? [];
    for (final raw in list) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final id = j['id'] as String;
        final l = p.getString('s_${id}_l');
        final r = p.getString('s_${id}_r');
        final ll = p.getString('s_${id}_ll');
        final rl = p.getString('s_${id}_rl');
        final s = SessionData(
          id: id,
          title: j['title'],
          date: DateTime.parse(j['date']),
          source: SessionSource.values[j['src']],
          left: l == null ? null : parseRecordingCsv(l, Side.left),
          right: r == null ? null : parseRecordingCsv(r, Side.right),
          labelsLeft: ll == null ? null : parseStepsCsv(ll),
          labelsRight: rl == null ? null : parseStepsCsv(rl),
        )..analyze(params);
        sessions.add(s);
      } catch (e) {
        debugPrint('stored load: $e');
      }
    }
  }

  Future<void> _saveIndex() async {
    final p = _prefs;
    if (p == null) return;
    final list = sessions
        .where((s) => s.source != SessionSource.team)
        .map((s) => jsonEncode({
              'id': s.id,
              'title': s.title,
              'date': s.date.toIso8601String(),
              'src': s.source.index,
            }))
        .toList();
    await p.setStringList('sessions', list);
  }

  Future<void> _saveSessionData(SessionData s, {String? lab, String? rab}) async {
    final p = _prefs;
    if (p == null) return;
    try {
      if (s.left != null) await p.setString('s_${s.id}_l', recordingToCsv(s.left!));
      if (s.right != null) await p.setString('s_${s.id}_r', recordingToCsv(s.right!));
      if (lab != null) await p.setString('s_${s.id}_ll', lab);
      if (rab != null) await p.setString('s_${s.id}_rl', rab);
    } catch (e) {
      debugPrint('save: $e (возможно, переполнено хранилище)');
    }
  }

  void _saveSettings() {
    _prefs?.setString(
        'settings',
        jsonEncode({
          'theme': themeMode.index,
          'adaptive': adaptive,
          'k': k,
          'thr': constThreshold,
          'minRun': minRun,
          'demo': demo,
          'anim': animations,
          'haptics': haptics,
        }));
  }

  // ---------- Настройки ----------
  void setTheme(AppThemeMode m) {
    themeMode = m;
    _saveSettings();
    notifyListeners();
  }

  void setDetector({bool? adaptive, double? k, double? constThreshold, int? minRun}) {
    if (adaptive != null) this.adaptive = adaptive;
    if (k != null) this.k = k;
    if (constThreshold != null) this.constThreshold = constThreshold;
    if (minRun != null) this.minRun = minRun;
    _saveSettings();
    engine.updateParams(params);
    notifyListeners();
  }

  /// Пересчитать шаги во всех сессиях с текущими настройками детектора.
  Future<void> reanalyze() async {
    for (final s in sessions) {
      s.analyze(params);
      await Future<void>.delayed(Duration.zero);
    }
    notifyListeners();
  }

  void setDemo(bool v) {
    demo = v;
    _saveSettings();
    if (v && engine.source == LiveSource.none) startDemo();
    if (!v && engine.source == LiveSource.demo) engine.stopAll(keepLinks: true);
    notifyListeners();
  }

  void setAnimations(bool v) {
    animations = v;
    _saveSettings();
    notifyListeners();
  }

  void setHaptics(bool v) {
    haptics = v;
    _saveSettings();
    notifyListeners();
  }

  void finishOnboarding({required bool withDemo}) {
    onboarded = true;
    _prefs?.setBool('onboarded', true);
    if (withDemo) {
      demo = true;
      _saveSettings();
      startDemo();
    }
    notifyListeners();
  }

  void startDemo() {
    final team = sessions.where((s) => s.source == SessionSource.team).toList();
    if (team.isEmpty) return;
    engine.startReplay(team.last, demo: true);
  }

  // ---------- Сессии ----------
  Future<List<SessionData>> importFiles(Map<String, String> files) async {
    final groups = groupImportFiles(files);
    final added = <SessionData>[];
    for (final g in groups.values) {
      final id = 'imp_${DateTime.now().microsecondsSinceEpoch}_${added.length}';
      final s = SessionData(
        id: id,
        title: _prettyName(g.key),
        date: dateFromName(g.key) ?? DateTime.now(),
        source: SessionSource.imported,
        left: g.leftCsv == null ? null : parseRecordingCsv(g.leftCsv!, Side.left),
        right: g.rightCsv == null ? null : parseRecordingCsv(g.rightCsv!, Side.right),
        labelsLeft: g.leftSteps == null ? null : parseStepsCsv(g.leftSteps!),
        labelsRight: g.rightSteps == null ? null : parseStepsCsv(g.rightSteps!),
      )..analyze(params);
      if ((s.left?.length ?? 0) + (s.right?.length ?? 0) < 20) continue;
      sessions.add(s);
      added.add(s);
      await _saveSessionData(s, lab: g.leftSteps, rab: g.rightSteps);
    }
    await _saveIndex();
    notifyListeners();
    return added;
  }

  Future<SessionData?> addRecorded(Map<Side, Recording> recs) async {
    if (recs.isEmpty) return null;
    final now = DateTime.now();
    final s = SessionData(
      id: 'rec_${now.microsecondsSinceEpoch}',
      title: 'Прогулка ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
      date: now,
      source: SessionSource.recorded,
      left: recs[Side.left],
      right: recs[Side.right],
    )..analyze(params);
    sessions.add(s);
    await _saveSessionData(s);
    await _saveIndex();
    notifyListeners();
    return s;
  }

  Future<void> deleteSession(SessionData s) async {
    sessions.remove(s);
    for (final suf in ['l', 'r', 'll', 'rl']) {
      await _prefs?.remove('s_${s.id}_$suf');
    }
    await _saveIndex();
    notifyListeners();
  }

  String _prettyName(String key) {
    final d = dateFromName(key);
    if (d != null) {
      return 'Запись ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    return key.length > 28 ? '${key.substring(0, 28)}…' : key;
  }

  List<SessionData> get sortedSessions => [...sessions]..sort((a, b) => b.date.compareTo(a.date));

  void haptic([bool strong = false]) {
    if (!haptics) return;
    if (strong) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }
}

/// Доступ к AppState из дерева виджетов.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) =>
      (context.getElementForInheritedWidgetOfExactType<AppScope>()!.widget as AppScope).notifier!;
}
