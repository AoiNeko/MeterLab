import 'package:flutter/material.dart';

import '../studio.dart';
import 'charts.dart';
import 'common.dart';

class Rules extends StatelessWidget {
  const Rules(this.studio, {super.key});
  final Studio studio;

  void apply(Plan next) => studio.seek(studio.frame.second, plan: next);

  @override
  Widget build(BuildContext context) {
    final frame = studio.frame;
    final plan = frame.plan;
    final limited = frame.capacity < plan.demand;
    final reference = frame.series.last['reference'] as int;
    final predicted = frame.series.last['electricity'] as int;
    final lost = reference - predicted;
    final active = plan.incident != 'normal';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 10,
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(
                      '支路与负载',
                      suffix: TextButton(
                        onPressed: studio.busy
                            ? null
                            : () => apply((
                                amps: 20,
                                demand: 2400,
                                start: 300,
                                end: 600,
                                incident: 'changeover',
                              )),
                        child: const Text('场景默认值'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    label(
                      '单相 220 V   ·   功率因数 0.90   ·   合同 5 kW',
                      color: muted,
                      size: 13,
                    ),
                    const SizedBox(height: 20),
                    Heading(
                      '支路电流',
                      size: 14,
                      suffix: label(
                        '上限 ${kw(frame.capacity)}',
                        size: 13,
                        color: primary,
                        tabular: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Choices<int>(
                      value: plan.amps,
                      items: const {10: '10 A', 20: '20 A'},
                      onChange: studio.busy
                          ? null
                          : (amps) => apply(plan.withValues(amps: amps)),
                    ),
                    const SizedBox(height: 22),
                    Heading(
                      '负载需求',
                      size: 14,
                      suffix: label(
                        kw(plan.demand),
                        color: limited ? orange : primary,
                        weight: FontWeight.w600,
                        tabular: true,
                      ),
                    ),
                    Slider(
                      key: const ValueKey('demand'),
                      min: 0,
                      max: 5000,
                      value: plan.demand.toDouble(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 17,
                      ),
                      semanticFormatterCallback: (value) => kw(value.round()),
                      onChanged: studio.busy
                          ? null
                          : (value) => apply(
                              plan.withValues(
                                demand: (value / 50).round() * 50,
                              ),
                            ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        label('0 kW', color: muted, size: 12),
                        if (limited)
                          label('超过支路上限，已限功率', color: orange, size: 12),
                        label('5 kW', color: muted, size: 12),
                      ],
                    ),
                    const SizedBox(height: 22),
                    const Divider(),
                    const SizedBox(height: 21),
                    label('故障场景', weight: FontWeight.w600, size: 15),
                    const SizedBox(height: 11),
                    Choices<String>(
                      value: plan.incident,
                      items: const {
                        'normal': '无中断',
                        'changeover': '换向断电',
                        'uplink_down': '上联中断',
                      },
                      onChange: studio.busy
                          ? null
                          : (event) => apply(plan.withValues(incident: event)),
                    ),
                    const SizedBox(height: 20),
                    Heading(
                      '事件区间',
                      size: 14,
                      suffix: label(
                        active
                            ? '${clockLabel(plan.start)} – ${clockLabel(plan.end)}'
                            : '未启用',
                        size: 13,
                        color: active ? primary : muted,
                        tabular: true,
                      ),
                    ),
                    RangeSlider(
                      key: const ValueKey('interval'),
                      values: RangeValues(
                        plan.start.toDouble(),
                        plan.end.toDouble(),
                      ),
                      min: 0,
                      max: 900,
                      semanticFormatterCallback: (value) =>
                          clockLabel(value.round()),
                      onChanged: !active || studio.busy
                          ? null
                          : (range) {
                              final start = (range.start / 15).round() * 15;
                              final end = (range.end / 15).round() * 15;
                              if (start < end)
                                apply(plan.withValues(start: start, end: end));
                            },
                    ),
                    label(
                      switch (plan.incident) {
                        'normal' => '全程正常供电。网关上联可达。',
                        'changeover' => '先断开负载，再合至 B 路。表计独立供电。',
                        _ => '网关无法转发请求。本地计量继续。',
                      },
                      color: muted,
                      size: 13,
                    ),
                  ],
                ),
              ),
            ),
            gap,
            Expanded(
              flex: 16,
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(
                      '场景结算预测',
                      caption: '预计结束时间 07:15:00',
                      suffix: Tag(
                        '15 分钟',
                        icon: Icons.schedule_rounded,
                        color: muted,
                      ),
                    ),
                    hgap,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _estimate('最终示数', predicted, ink)),
                        Expanded(
                          child: _estimate(
                            '本段用电',
                            predicted -
                                (frame.series.first['electricity'] as int),
                            primary,
                          ),
                        ),
                        Expanded(
                          child: _estimate(
                            '停电少用',
                            lost,
                            lost == 0 ? muted : orange,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 21),
                    const Divider(),
                    const SizedBox(height: 18),
                    Trend(studio, height: 184, showSlider: false),
                    hgap,
                    Note(
                      '修改在内存中预演。保存变更会新建运行记录并保留原记录。',
                      color: primary,
                      icon: Icons.history_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        hgap,
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Heading('独立计量规则', caption: '本场景未将水、气、热的阀门或循环泵接入换向支路。'),
              hgap,
              Rows(
                headers: const ['设备', '计量时段', '固定输入', '预计增量'],
                flex: const [17, 24, 39, 20],
                height: 45,
                data: [
                  for (final (meter, period, input) in const [
                    (Meter.water, '07:04 – 07:10', '600 L/h'),
                    (Meter.gas, '07:03 – 07:09', '300 L/h · 工况体积'),
                    (Meter.heat, '07:00 – 07:15', '300 L/h · 供回水温差 10 ℃'),
                  ])
                    [
                      Row(
                        children: [
                          Icon(meter.icon, size: 19, color: meter.color),
                          const SizedBox(width: 8),
                          label(meter.device, size: 13),
                        ],
                      ),
                      label(period, size: 13, tabular: true),
                      label(input, size: 13, color: muted),
                      label(
                        '+${meter.value(frame.series.last[meter.name] - frame.series.first[meter.name])} ${meter.unit}',
                        size: 13,
                        weight: FontWeight.w500,
                        tabular: true,
                      ),
                    ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _estimate(String title, int raw, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      label(title, color: muted, size: 13),
      const SizedBox(height: 6),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            label(
              Meter.electricity.value(raw),
              weight: FontWeight.w600,
              size: 22,
              color: color,
              tabular: true,
            ),
            const SizedBox(width: 5),
            label('kWh', size: 12, color: muted),
          ],
        ),
      ),
    ],
  );
}
