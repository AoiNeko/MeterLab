import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'kernel.dart';
import 'studio.dart';
import 'ui/backups.dart';
import 'ui/common.dart';
import 'ui/devices.dart';
import 'ui/overview.dart';
import 'ui/protocols.dart';
import 'ui/rules.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StudioApp());
}

class StudioApp extends StatelessWidget {
  const StudioApp({super.key, this.studio});
  final Studio? studio;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'MeterLab · 多能源设备模拟器',
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: studioTheme(),
    home: studio == null ? const _Bootstrap() : StudioShell(studio!),
  );
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  Studio? studio;
  String? error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() => error = null);
    Studio? pending;
    try {
      pending = Studio(await Kernel.connect());
      final folder = Platform.isMacOS
          ? await Backups.channel.invokeMethod<String>('workspace')
          : null;
      await pending.load(folder ?? Kernel.defaultHome);
      if (!mounted) {
        pending.dispose();
        return;
      }
      setState(() => studio = pending);
    } catch (problem) {
      pending?.dispose();
      if (mounted) setState(() => error = problem.toString());
    }
  }

  @override
  void dispose() {
    studio?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => studio == null
      ? Scaffold(
          body: Center(
            child: SizedBox(
              width: 470,
              child: Panel(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Heading('MeterLab', caption: '多能源设备模拟器'),
                    hgap,
                    if (error == null) ...[
                      const LinearProgressIndicator(),
                      hgap,
                      label('正在打开本地工作区…'),
                    ] else ...[
                      SelectableText(error!, style: type(14, color: coral)),
                      hgap,
                      OutlinedButton(
                        onPressed: _connect,
                        child: const Text('重新连接'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        )
      : StudioShell(studio!);
}

extension _Page on Section {
  (String, IconData) get entry => switch (this) {
    Section.overview => ('运行总览', Icons.space_dashboard_outlined),
    Section.devices => ('设备拓扑', Icons.account_tree_outlined),
    Section.specs => ('规格库', Icons.inventory_2_outlined),
    Section.protocols => ('通信与插件', Icons.cable_rounded),
    Section.rules => ('仿真规则', Icons.tune_rounded),
    Section.backups => ('备份与恢复', Icons.backup_outlined),
  };
}

class StudioShell extends StatefulWidget {
  const StudioShell(this.studio, {super.key});
  final Studio studio;
  @override
  State<StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<StudioShell> {
  late final AppLifecycleListener lifecycle;
  Studio get studio => widget.studio;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onExitRequested: _exit);
  }

  Future<AppExitResponse> _exit() async {
    studio.pause();
    if (studio.locked) {
      toast(context, '请等待本次操作完成后再退出');
      return AppExitResponse.cancel;
    }
    if (!studio.dirty) return AppExitResponse.exit;
    final decision = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('保存当前仿真进度？'),
        content: Text('离开前可以将 ${clockLabel(studio.frame.second)} 的读数和规则保存到本机。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('放弃修改'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('保存并退出'),
          ),
        ],
      ),
    );
    if (decision == null) return AppExitResponse.cancel;
    if (decision == 'save') {
      try {
        await studio.save();
      } catch (problem) {
        if (mounted) toast(context, problem.toString(), error: true);
        return AppExitResponse.cancel;
      }
    }
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  Widget _page() => switch (studio.section) {
    Section.overview => Overview(studio),
    Section.devices => Devices(studio),
    Section.specs => Specifications(studio),
    Section.protocols => Protocols(studio),
    Section.rules => Rules(studio),
    Section.backups => Backups(studio),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: studio,
      builder: (context, child) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1280;
          final padding = wide ? 28.0 : 18.0;
          final body = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Navigation(studio, wide: wide),
              Expanded(
                child: Column(
                  children: [
                    _Bar(studio, padding: padding),
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey(studio.section),
                        primary: false,
                        padding: EdgeInsets.fromLTRB(padding, 21, padding, 30),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1620),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    label(
                                      studio.section.entry.$1,
                                      size: 24,
                                      weight: FontWeight.w600,
                                    ),
                                    gap,
                                    Tag(
                                      studio.playing ? '仿真中' : '已暂停',
                                      dot: true,
                                      color: studio.playing ? primary : muted,
                                    ),
                                    const Spacer(),
                                    if (studio.dirty)
                                      TextButton(
                                        onPressed: studio.busy
                                            ? null
                                            : studio.undo,
                                        child: const Text('撤销未保存的修改'),
                                      )
                                    else
                                      label(
                                        '已保存  ·  R${studio.revision}',
                                        size: 13,
                                        color: muted,
                                        tabular: true,
                                      ),
                                    gap,
                                    FilledButton.icon(
                                      key: const ValueKey('save'),
                                      onPressed: studio.locked || !studio.dirty
                                          ? null
                                          : () => attempt(
                                              context,
                                              studio.save,
                                              success: '进度与规则已写入本地 SQLite',
                                            ),
                                      icon: const Icon(
                                        Icons.save_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('保存进度'),
                                    ),
                                  ],
                                ),
                                hgap,
                                if (studio.warning != null) ...[
                                  Note(studio.warning!, color: coral),
                                  hgap,
                                ],
                                _page(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          if (constraints.maxWidth >= 1090) return body;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: 1090, child: body),
          );
        },
      ),
    ),
  );
}

class _Navigation extends StatelessWidget {
  const _Navigation(this.studio, {required this.wide});
  final Studio studio;
  final bool wide;
  @override
  Widget build(BuildContext context) => Container(
    color: navy,
    width: wide ? 202 : 170,
    padding: EdgeInsets.fromLTRB(wide ? 17 : 12, 24, wide ? 17 : 12, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 7),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: mint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.monitor_heart_outlined,
                  color: navy,
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              label(
                'MeterLab',
                color: Colors.white,
                weight: FontWeight.w700,
                size: wide ? 21 : 18,
              ),
            ],
          ),
        ),
        const SizedBox(height: 36),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final section in Section.values) ...[
                  if (section == Section.overview || section == Section.specs)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        14,
                        section == Section.overview ? 0 : 24,
                        0,
                        11,
                      ),
                      child: label(
                        section == Section.overview ? '仿真工作台' : '配置与数据',
                        size: 12,
                        color: const Color(0xff8ba8bb),
                      ),
                    ),
                  Builder(
                    builder: (context) {
                      final active = section == studio.section;
                      final color = active ? mint : const Color(0xffc8d6e0);
                      return Press(
                        key: ValueKey(section.name),
                        onTap: () => studio.navigate(section),
                        background: active
                            ? const Color(0xff164548)
                            : Colors.transparent,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Icon(section.entry.$2, color: color, size: 20),
                              gap,
                              label(
                                section.entry.$1,
                                color: color,
                                weight: active
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                size: 14.5,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ),
        const Divider(color: Color(0xff264256)),
        const SizedBox(height: 19),
        Padding(
          padding: const EdgeInsets.only(left: 9),
          child: Row(
            children: [
              const CircleAvatar(radius: 4, backgroundColor: mint),
              const SizedBox(width: 10),
              label('本地引擎已连接', color: const Color(0xffcce5e5), size: 13),
            ],
          ),
        ),
        const SizedBox(height: 7),
        Padding(
          padding: const EdgeInsets.only(left: 27),
          child: label(
            'Rust   /   SQLite',
            size: 12,
            color: const Color(0xff8eafc4),
          ),
        ),
      ],
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.studio, {required this.padding});
  final Studio studio;
  final double padding;
  @override
  Widget build(BuildContext context) {
    final playable =
        studio.section == Section.overview || studio.section == Section.devices;
    return Container(
      height: 74,
      padding: EdgeInsets.symmetric(horizontal: padding),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          const TileIcon(Icons.home_work_outlined, primary, size: 38),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              label('住宅早高峰', size: 16, weight: FontWeight.w600),
              label(
                'S-01   /   15 分钟   /   运行 #${studio.run}',
                size: 12,
                color: muted,
              ),
            ],
          ),
          const Spacer(),
          if (!playable) ...[
            TextButton(
              onPressed: () => studio.navigate(Section.overview),
              child: const Text('返回总览调整时间'),
            ),
            gap,
          ],
          const Icon(Icons.schedule_rounded, size: 19, color: primary),
          const SizedBox(width: 8),
          label(
            clockLabel(studio.frame.second),
            size: 20,
            weight: FontWeight.w600,
            tabular: true,
          ),
          if (playable) ...[
            const SizedBox(width: 21),
            const SizedBox(
              height: 26,
              child: VerticalDivider(width: 1, color: line),
            ),
            const SizedBox(width: 15),
            DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: studio.rate,
                borderRadius: BorderRadius.circular(9),
                isDense: true,
                style: type(14, weight: FontWeight.w600),
                items: [
                  for (final rate in [1, 5, 15, 30, 60])
                    DropdownMenuItem(value: rate, child: Text('$rate×')),
                ],
                onChanged: (rate) {
                  if (rate != null) studio.changeRate(rate);
                },
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              tooltip: '回到起点',
              onPressed: studio.busy ? null : () => studio.seek(0),
              icon: const Icon(Icons.replay_rounded, size: 21, color: ink),
            ),
            IconButton(
              tooltip: '前进 30 秒',
              onPressed: studio.busy
                  ? null
                  : () => studio.seek(studio.frame.second + 30),
              icon: const Icon(Icons.skip_next_rounded, size: 22, color: ink),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              key: const ValueKey('play'),
              onPressed: studio.busy
                  ? null
                  : studio.playing
                  ? studio.pause
                  : studio.play,
              icon: Icon(
                studio.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 20,
              ),
              label: Text(
                studio.playing
                    ? '暂停'
                    : studio.frame.second == 900
                    ? '重放'
                    : '运行',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
