import 'package:flutter/material.dart';

import '../studio.dart';
import 'charts.dart';
import 'common.dart';

class Overview extends StatelessWidget {
  const Overview(this.studio, {super.key});
  final Studio studio;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          for (final meter in Meter.values) ...[
            if (meter != Meter.electricity) gap,
            Expanded(child: _MeterCard(studio, meter)),
          ],
        ],
      ),
      hgap,
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 20,
              child: Panel(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Trend(studio, height: 189),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.tune_rounded, color: muted, size: 17),
                        const SizedBox(width: 7),
                        Expanded(
                          child: label(
                            '${studio.frame.plan.amps} A 支路   ·   需求 ${kw(studio.frame.plan.demand)}   ·   上限 ${kw(studio.frame.capacity)}',
                            color: muted,
                            size: 13,
                          ),
                        ),
                        TextButton(
                          onPressed: () => studio.navigate(Section.rules),
                          child: const Text('调整规则'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            gap,
            Expanded(flex: 10, child: _Timeline(studio)),
          ],
        ),
      ),
      hgap,
      Panel(
        child: Column(
          children: [
            Heading(
              '设备快照',
              suffix: TextButton(
                onPressed: () => studio.navigate(Section.devices),
                child: const Text('全部设备  →'),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _Live(
                    studio,
                    'SW-01',
                    '换向开关',
                    studio.frame.switchLabel,
                    studio.frame.position == 'OFF' ? '负载支路已断电' : '负载支路有电',
                    Icons.alt_route_rounded,
                    studio.frame.position == 'OFF' ? orange : purple,
                  ),
                ),
                gap,
                Expanded(
                  child: _Live(
                    studio,
                    'EM-01',
                    '电能表',
                    kw(studio.frame.watts),
                    '表计独立供电',
                    Icons.bolt_rounded,
                    primary,
                  ),
                ),
                gap,
                Expanded(
                  child: _Live(
                    studio,
                    'GW-01',
                    '通信网关',
                    studio.frame.online ? '上联正常' : '上联中断',
                    '虚拟转发路径',
                    Icons.router_outlined,
                    studio.frame.online ? blue : coral,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

class _MeterCard extends StatelessWidget {
  const _MeterCard(this.studio, this.meter);
  final Studio studio;
  final Meter meter;

  @override
  Widget build(BuildContext context) {
    final frame = studio.frame;
    return Panel(
      padding: EdgeInsets.zero,
      child: Press(
        onTap: () => studio.navigate(Section.devices, deviceId: meter.device),
        radius: 14,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TileIcon(meter.icon, meter.color, size: 32),
                  const SizedBox(width: 10),
                  label(
                    '累计${meter.label}',
                    color: ink,
                    weight: FontWeight.w500,
                  ),
                  const Spacer(),
                  label(meter.device, color: muted, size: 12),
                ],
              ),
              const SizedBox(height: 11),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    label(
                      meter.value(frame.raw(meter)),
                      size: 29,
                      weight: FontWeight.w600,
                      tabular: true,
                    ),
                    const SizedBox(width: 7),
                    label(meter.unit, color: muted, size: 14),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  label(
                    '+${meter.value(frame.delta(meter))}',
                    color: meter.color,
                    size: 13,
                    weight: FontWeight.w600,
                    tabular: true,
                  ),
                  gap,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 95),
                        child: SizedBox(
                          width: double.infinity,
                          height: 26,
                          child: CustomPaint(
                            painter: CurvePainter(
                              frame,
                              meter: meter,
                              mini: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Live extends StatelessWidget {
  const _Live(
    this.studio,
    this.device,
    this.name,
    this.reading,
    this.state,
    this.icon,
    this.color,
  );
  final Studio studio;
  final String device;
  final String name;
  final String reading;
  final String state;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Press(
    onTap: () => studio.navigate(Section.devices, deviceId: device),
    background: const Color(0xfff6f9fb),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TileIcon(icon, color, size: 31),
              const SizedBox(width: 9),
              label(name, weight: FontWeight.w500),
              const SizedBox(width: 8),
              label(device, size: 12, color: muted),
              const Spacer(),
              const Icon(Icons.chevron_right, color: muted, size: 17),
            ],
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              label(
                reading,
                weight: FontWeight.w600,
                size: 18,
                color: color,
                tabular: true,
              ),
              label(state, size: 12, color: muted),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.studio);
  final Studio studio;
  @override
  Widget build(BuildContext context) {
    final events = studio.frame.events;
    final elapsed = events
        .where((event) => event['at_s'] <= studio.frame.second)
        .length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            '事件时间轴',
            suffix: Tag('已发生 $elapsed / ${events.length}', color: muted),
          ),
          const SizedBox(height: 12),
          for (final (index, event) in events.indexed)
            Builder(
              builder: (context) {
                final current = index == elapsed - 1;
                final past = index < elapsed;
                final tone = current
                    ? primary
                    : past
                    ? ink
                    : muted;
                return Press(
                  onTap: studio.busy ? null : () => studio.seek(event['at_s']),
                  background: current
                      ? const Color(0xffe9f6f3)
                      : Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: SizedBox(
                      height: 35,
                      child: Row(
                        children: [
                          Icon(
                            past
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked,
                            size: 14,
                            color: past ? primary : const Color(0xffbdcbd5),
                          ),
                          const SizedBox(width: 9),
                          label(
                            clockLabel(event['at_s']),
                            size: 12,
                            color: tone,
                            tabular: true,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: label(
                              event['title'],
                              size: 13,
                              color: tone,
                              weight: current
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              lines: 1,
                            ),
                          ),
                          label(
                            event['device'],
                            size: 11.5,
                            color: current ? primary : muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
