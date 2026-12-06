import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'models.dart';
import 'protocol.dart';

/// Найденное при поиске устройство.
class FoundInsole {
  FoundInsole(this.device);
  final BleDevice device;
  String get id => device.deviceId;
  String get name => (device.name?.isNotEmpty ?? false) ? device.name! : 'Без имени';
  int get rssi => device.rssi ?? -100;
  bool get looksLikeInsole =>
      name.toLowerCase().contains('insole') ||
      device.services.map((e) => e.toLowerCase()).contains(InsoleUuids.service);
}

/// Подключение к одной стельке.
class InsoleLink {
  InsoleLink(this.deviceId, this.name, {required this.onFrames, required this.onChanged});

  final String deviceId;
  final String name;
  final void Function(InsoleLink link, List<InsoleFrame> frames) onFrames;
  final VoidCallback onChanged;

  Side? side;
  MeasureMode? mode;
  BatteryInfo? battery;
  int? apiVersion;
  String? info;
  int mtu = 23;
  bool connected = false;
  final PacketParser parser = PacketParser();

  int packets = 0;
  int bytes = 0;
  int notifies = 0;

  StreamSubscription<Uint8List>? _dataSub;
  StreamSubscription<bool>? _connSub;
  Timer? _batteryTimer;

  int get channels => mode?.channels ?? parser.channels ?? (apiVersion == 2 ? 16 : 8);
  double get sampleRate => (mode?.sampleRate ?? (channels == 16 ? 250 : 200)).toDouble();
  int get frameSize => PacketParser.frameSize(channels);

  Future<Uint8List?> _read(String char) async {
    try {
      return await UniversalBle.read(deviceId, InsoleUuids.service, char, timeout: const Duration(seconds: 4));
    } catch (_) {
      return null;
    }
  }

  Future<void> connect() async {
    await UniversalBle.connect(deviceId, timeout: const Duration(seconds: 15));
    connected = true;
    _connSub = UniversalBle.connectionStream(deviceId).listen((c) {
      connected = c;
      onChanged();
    });
    await UniversalBle.discoverServices(deviceId);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        mtu = await UniversalBle.requestMtu(deviceId, 247);
      } catch (_) {}
    }
    final t = await _read(InsoleUuids.type);
    if (t != null && t.isNotEmpty) side = SideX.fromFirmware(t[0]);
    side ??= name.toLowerCase().contains('left') || name.endsWith('L') ? Side.left : null;

    final api = await _read(InsoleUuids.apiVersion);
    if (api != null && api.length == 1) {
      apiVersion = api[0];
    } else if (api != null && api.length >= 3) {
      // В версии PANDU-Z батарея ошибочно отдаётся по UUID версии API.
      battery = BatteryInfo.tryParse(api);
      apiVersion = 1;
    }
    final m = await _read(InsoleUuids.measureModes);
    if (m != null) mode = MeasureMode.tryParse(m);
    if (mode != null) parser.channels = mode!.channels;
    final s = await _read(InsoleUuids.string);
    if (s != null && s.isNotEmpty) {
      info = String.fromCharCodes(s.where((c) => c >= 32 && c < 127));
    }
    await refreshBattery();
    _batteryTimer = Timer.periodic(const Duration(seconds: 30), (_) => refreshBattery());

    _dataSub = UniversalBle.characteristicValueStream(deviceId, InsoleUuids.data).listen((value) {
      notifies++;
      bytes += value.length;
      final frames = parser.parse(value);
      packets += frames.length;
      if (frames.isNotEmpty) onFrames(this, frames);
    });
    await UniversalBle.subscribeNotifications(deviceId, InsoleUuids.service, InsoleUuids.data);
    onChanged();
  }

  Future<void> refreshBattery() async {
    final b = await _read(InsoleUuids.battery);
    final parsed = b == null ? null : BatteryInfo.tryParse(b);
    if (parsed != null) battery = parsed;
    onChanged();
  }

  Future<void> disconnect() async {
    _batteryTimer?.cancel();
    await _dataSub?.cancel();
    await _connSub?.cancel();
    try {
      await UniversalBle.disconnect(deviceId);
    } catch (_) {}
    connected = false;
    onChanged();
  }
}

/// Поиск стелек. На web открывает системный выбор устройства Chrome.
class InsoleScanner {
  final _found = <String, FoundInsole>{};
  StreamSubscription<BleDevice>? _sub;
  final ValueNotifier<List<FoundInsole>> results = ValueNotifier(const []);
  final ValueNotifier<bool> scanning = ValueNotifier(false);
  String? error;

  static bool get webBluetoothNeedsPicker => kIsWeb;

  Future<String?> checkAvailability() async {
    try {
      final st = await UniversalBle.getBluetoothAvailabilityState();
      switch (st) {
        case AvailabilityState.unsupported:
          return kIsWeb
              ? 'Браузер не поддерживает Web Bluetooth. Откройте приложение в Chrome (компьютер, Android) или в браузере Bluefy на iPhone.'
              : 'Bluetooth не поддерживается на этом устройстве.';
        case AvailabilityState.poweredOff:
          return 'Bluetooth выключен — включите его в настройках.';
        case AvailabilityState.unauthorized:
          return 'Нет разрешения на Bluetooth.';
        default:
          return null;
      }
    } catch (e) {
      return null;
    }
  }

  Future<void> start() async {
    error = null;
    _found.clear();
    results.value = const [];
    if (kIsWeb) {
      try {
        final d = await UniversalBle.requestDevice(
          scanFilter: ScanFilter(withNamePrefix: [InsoleUuids.deviceName]),
          platformConfig: PickerPlatformConfig(web: WebOptions(optionalServices: [InsoleUuids.service])),
        );
        _found[d.deviceId] = FoundInsole(d);
        results.value = _found.values.toList();
      } catch (e) {
        error = 'Устройство не выбрано';
      }
      return;
    }
    try {
      if (!await UniversalBle.hasPermissions()) {
        await UniversalBle.requestPermissions();
      }
    } catch (_) {}
    _sub ??= UniversalBle.scanStream.listen((d) {
      final f = FoundInsole(d);
      _found[d.deviceId] = f;
      final list = _found.values.toList()
        ..sort((a, b) {
          if (a.looksLikeInsole != b.looksLikeInsole) return a.looksLikeInsole ? -1 : 1;
          return b.rssi.compareTo(a.rssi);
        });
      results.value = list;
    });
    try {
      scanning.value = true;
      await UniversalBle.startScan();
    } catch (e) {
      scanning.value = false;
      error = 'Не удалось начать поиск: $e';
    }
  }

  Future<void> stop() async {
    scanning.value = false;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  void dispose() {
    _sub?.cancel();
    stop();
  }
}
