import 'dart:async';

import 'package:flutter/foundation.dart';
import 'kernel.dart';

enum Section { overview, devices, specs, protocols, rules, backups }

enum Meter {
  electricity('电量', 'EM-01', 'kWh', 3),
  water('水量', 'WM-01', 'm³', 3),
  gas('气量', 'GM-01', 'm³', 3),
  heat('热量', 'HM-01', 'kWh', 3);

  const Meter(this.label, this.device, this.unit, this.minimumDigits);
  final String label;
  final String device;
  final String unit;
  final int minimumDigits;

  String value(int raw) {
    final exact = (raw / 1000000).toStringAsFixed(6);
    return exact.substring(0, exact.length - 6 + minimumDigits) +
        exact
            .substring(exact.length - 6 + minimumDigits)
            .replaceFirst(RegExp(r'0+$'), '');
  }
}

String clockLabel(int seconds, {bool short = false}) {
  final minute = (seconds ~/ 60).toString().padLeft(2, '0');
  final second = (seconds % 60).toString().padLeft(2, '0');
  return short ? '07:$minute' : '07:$minute:$second';
}

String kw(int watts) => '${(watts / 1000).toStringAsFixed(2)} kW';

typedef Plan = ({int amps, int demand, int start, int end, String incident});

Plan parsePlan(Json data) => (
  amps: data['amps'] as int,
  demand: data['demand_w'] as int,
  start: data['from_s'] as int,
  end: data['to_s'] as int,
  incident: data['incident'] as String,
);

extension PlanTools on Plan {
  Json get json => {
    'amps': amps,
    'demand_w': demand,
    'from_s': start,
    'to_s': end,
    'incident': incident,
  };
  Plan withValues({
    int? amps,
    int? demand,
    int? start,
    int? end,
    String? incident,
  }) => (
    amps: amps ?? this.amps,
    demand: demand ?? this.demand,
    start: start ?? this.start,
    end: end ?? this.end,
    incident: incident ?? this.incident,
  );
  String get eventName => switch (incident) {
    'changeover' => '换向断电',
    'uplink_down' => '上联中断',
    _ => '无中断',
  };
}

class Frame {
  Frame(Json raw)
    : snapshot = raw['snapshot'] as Json,
      series = (raw['series'] as List).cast<Json>(),
      events = (raw['events'] as List).cast<Json>();

  final Json snapshot;
  final List<Json> series;
  final List<Json> events;
  Json get cursor => snapshot['cursor'];
  int get second => cursor['elapsed_s'];
  Plan get plan => parsePlan(cursor['plan']);
  bool get online => snapshot['online'];
  String get position => snapshot['position'];
  int get watts => snapshot['power_w'];
  int get capacity => snapshot['capacity_w'];
  int raw(Meter meter) => snapshot[meter.name]['raw'];
  int delta(Meter meter) => raw(meter) - (series.first[meter.name] as int);
  String get switchLabel => position == 'OFF' ? '已断开' : '$position 路合闸';
}

class Studio extends ChangeNotifier {
  Studio(this.gateway);
  final Gateway gateway;
  Section section = Section.overview;
  String selectedDevice = 'EM-01';
  String selectedSpec = 'E1@1';
  String selectedPlugin = 'modbus-tcp';
  int rate = 5;
  int revision = 0;
  int run = 0;
  bool busy = false;
  bool _disposed = false;
  int _generation = 0;
  int _requests = 0;
  Timer? _timer;
  String? warning;
  late Frame frame;
  late Frame stored;
  late Json catalog;
  late List<Json> backups;
  Json? lastProbe;

  List<Json> get devices => (catalog['devices'] as List).cast<Json>();
  List<Json> get specs => (catalog['specs'] as List).cast<Json>();
  List<Json> get mappings => (catalog['mappings'] as List).cast<Json>();
  List<Json> get links => (catalog['links'] as List).cast<Json>();
  Json spec(String id) => specs.firstWhere((item) => item['id'] == id);
  Json device(String id) => devices.firstWhere((item) => item['id'] == id);
  bool get dirty => stored.second != frame.second || stored.plan != frame.plan;
  bool get playing => _timer?.isActive ?? false;
  bool get computing => _requests > 0;
  bool get locked => busy || computing;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load(String dir) async {
    _apply(await gateway.send({'op': 'open_workspace', 'dir': dir}));
  }

  void _apply(Json data) {
    revision = data['revision'];
    run = data['run_id'];
    catalog = data['catalog'];
    backups = (data['backups'] as List).cast<Json>();
    stored = Frame(data['preview']);
    frame = stored;
    lastProbe = null;
    _generation++;
    _changed();
  }

  void navigate(
    Section next, {
    String? deviceId,
    String? specId,
    String? plugin,
  }) {
    if (next != Section.overview && next != Section.devices)
      pause(notify: false);
    section = next;
    if (deviceId != null) selectedDevice = deviceId;
    if (specId != null) selectedSpec = specId;
    if (plugin != null) selectedPlugin = plugin;
    _changed();
  }

  void pause({bool notify = true}) {
    _timer?.cancel();
    _timer = null;
    if (notify) _changed();
  }

  void play() {
    if (busy || playing) return;
    final stopwatch = Stopwatch()..start();
    final start = frame.second == 900 ? 0 : frame.second;
    if (start == 0) seek(0, manual: false);
    _timer = Timer.periodic(const Duration(milliseconds: 125), (_) {
      if (computing || busy) return;
      final second = (start + stopwatch.elapsedMilliseconds * rate ~/ 1000)
          .clamp(0, 900);
      if (second != frame.second) seek(second, manual: false);
      if (second == 900) pause();
    });
    _changed();
  }

  void changeRate(int value) {
    final resume = playing;
    pause(notify: false);
    rate = value;
    if (resume) play();
    _changed();
  }

  Future<void> seek(int second, {Plan? plan, bool manual = true}) async {
    if (busy) return;
    if (manual) pause(notify: false);
    final generation = ++_generation;
    final cursor = {
      'plan': (plan ?? frame.plan).json,
      'elapsed_s': second.clamp(0, 900),
    };
    _requests++;
    _changed();
    try {
      final data = await gateway.send({'op': 'preview', 'cursor': cursor});
      if (generation == _generation) {
        frame = Frame(data);
        lastProbe = null;
        warning = null;
      }
    } catch (error) {
      if (generation == _generation) {
        warning = error.toString();
        pause(notify: false);
      }
    } finally {
      _requests--;
      _changed();
    }
  }

  void undo() {
    if (busy) return;
    pause(notify: false);
    _generation++;
    frame = stored;
    lastProbe = null;
    warning = null;
    _changed();
  }

  Future<T> exclusive<T>(Future<T> Function() task) async {
    if (locked) throw const Failure('BUSY', '请等待当前操作完成');
    pause(notify: false);
    busy = true;
    _changed();
    try {
      return await task();
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> _commit() async {
    _apply(
      await gateway.send({
        'op': 'save_checkpoint',
        'cursor': frame.cursor,
      }, revision: revision),
    );
  }

  Future<void> save() => exclusive(_commit);

  Future<void> refreshBackups() => exclusive(() async {
    final data = await gateway.send({'op': 'get_workspace'});
    backups = (data['backups'] as List).cast<Json>();
  });

  Future<String> exportBackup() => exclusive(() async {
    if (dirty) await _commit();
    final info = await gateway.send({
      'op': 'export_workspace',
    }, revision: revision);
    final data = await gateway.send({'op': 'get_workspace'});
    backups = (data['backups'] as List).cast<Json>();
    return info['name'] as String;
  });

  Future<Json> inspect(String name) =>
      exclusive(() => gateway.send({'op': 'inspect_backup', 'name': name}));

  Future<void> restore(String name, String hash) => exclusive(() async {
    final data = await gateway.send({
      'op': 'restore_workspace',
      'name': name,
      'sha256': hash,
    }, revision: revision);
    _apply(data);
  });

  Future<Json> probe(String payload, bool gatewayRoute, Json? parameters) =>
      exclusive(() async {
        lastProbe = null;
        final reply = await gateway.send({
          'op': 'probe',
          'input': {
            'cursor': frame.cursor,
            'plugin': selectedPlugin,
            'frame_hex': payload,
            'via_gateway': gatewayRoute,
            if (parameters != null) 'parameters': parameters,
          },
        });
        lastProbe = reply;
        return reply;
      });

  @override
  void dispose() {
    _disposed = true;
    pause(notify: false);
    unawaited(gateway.close());
    super.dispose();
  }
}
