import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kernel.dart';
import '../studio.dart';
import 'common.dart';

class Protocols extends StatelessWidget {
  const Protocols(this.studio, {super.key});
  final Studio studio;
  @override
  Widget build(BuildContext context) {
    final mappings = studio.mappings;
    final current = mappings.firstWhere(
      (mapping) => mapping['plugin'] == studio.selectedPlugin,
    );
    final ready = current['runtime'] == 'builtin';
    final manifest = current['manifest'] as Json;
    final parameters = current['parameters'] as Json;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final (index, mapping) in mappings.indexed) ...[
              if (index != 0) gap,
              Expanded(
                child: Builder(
                  builder: (context) {
                    final selected = mapping == current;
                    final builtin = mapping['runtime'] == 'builtin';
                    return Panel(
                      padding: EdgeInsets.zero,
                      outline: selected ? primary : line,
                      tint: selected ? const Color(0xffeaf7f4) : Colors.white,
                      child: Press(
                        key: ValueKey<String>(mapping['plugin']),
                        onTap: () => studio.navigate(
                          Section.protocols,
                          plugin: mapping['plugin'],
                        ),
                        radius: 14,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    builtin
                                        ? Icons.extension_outlined
                                        : Icons.description_outlined,
                                    color: selected ? primary : muted,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: label(
                                      pluginLabel(mapping['plugin']),
                                      weight: FontWeight.w600,
                                      color: selected ? primary : ink,
                                      size: 15,
                                      lines: 1,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 11),
                              Row(
                                children: [
                                  label(
                                    'v${mapping['version']}',
                                    size: 12,
                                    color: muted,
                                  ),
                                  const Spacer(),
                                  Tag(
                                    builtin ? '可试读' : '配置模板',
                                    color: builtin ? primary : muted,
                                    dot: true,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
        hgap,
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
                      '协议绑定',
                      suffix: Tag('SDK v${manifest['api_major']}', color: blue),
                    ),
                    hgap,
                    const Divider(),
                    const SizedBox(height: 9),
                    Pair('插件标识', current['plugin'], width: 89),
                    Pair('组帧方式', current['profile'], width: 89),
                    Pair('通信资源', current['resource'] ?? '待指定', width: 89),
                    Pair('设备地址', current['address'] ?? '待分配', width: 89),
                    Pair('设备点位', current['point'], width: 89),
                    Pair('默认映射', current['locator'], width: 89),
                    if (ready) ...[
                      Pair(
                        '最大帧长',
                        '${manifest['max_frame_bytes']} B',
                        width: 89,
                      ),
                      const SizedBox(height: 10),
                      const Divider(),
                      hgap,
                      label('当前快照   /   EM-01', size: 13, color: muted),
                      const SizedBox(height: 5),
                      label(
                        '${Meter.electricity.value(studio.frame.raw(Meter.electricity))} kWh',
                        size: 24,
                        weight: FontWeight.w600,
                        tabular: true,
                      ),
                      const SizedBox(height: 9),
                      Tag(
                        studio.frame.online ? '网关上联正常' : '网关上联中断',
                        dot: true,
                        color: studio.frame.online ? primary : orange,
                      ),
                    ] else ...[
                      hgap,
                      const Note('待补齐厂商配置并通过互通验证后，才能发布映射。', color: orange),
                    ],
                  ],
                ),
              ),
            ),
            gap,
            Expanded(
              flex: 17,
              child: ready
                  ? _Probe(
                      studio,
                      parameters,
                      key: ValueKey<String>(current['id']),
                    )
                  : _Template(current),
            ),
          ],
        ),
        hgap,
        const Note(
          '当前只在内存中收发单帧。端点地址来自 SQLite 配置，程序未监听端口或连接真实设备。',
          color: muted,
        ),
      ],
    );
  }
}

class _Template extends StatelessWidget {
  const _Template(this.mapping);
  final Json mapping;
  @override
  Widget build(BuildContext context) {
    final dlms = mapping['plugin'] == 'dlms-cosem';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            '${pluginLabel(mapping['plugin'])} 配置模板',
            suffix: const Tag('未加载协议栈', color: orange),
          ),
          hgap,
          label(
            dlms
                ? '配置 COSEM 对象、逻辑名、属性、倍率和单位，并选择关联及访问权限。'
                : '选择 C12 版本、表布局、字段偏移、长度和字节序。表号仅作示例。',
            color: muted,
          ),
          hgap,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert(mapping['parameters']),
              style: type(
                14,
                color: Colors.white,
                height: 1.65,
              ).copyWith(fontFamily: 'Menlo', fontFamilyFallback: fontFallback),
            ),
          ),
          hgap,
          Pair('待补齐字段', (mapping['manifest']['requires'] as List).join('、')),
          Pair(
            '计划承载',
            dlms ? 'TCP / UDP Wrapper，串口 HDLC' : '按选定的 C12 版本与厂商资料确定',
          ),
        ],
      ),
    );
  }
}

class _Probe extends StatefulWidget {
  const _Probe(this.studio, this.parameters, {super.key});
  final Studio studio;
  final Json parameters;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  Studio get studio => widget.studio;
  bool get modbus => studio.selectedPlugin == 'modbus-tcp';
  bool routed = false;
  late bool highFirst;
  String? error;
  Json? reply;
  final payload = TextEditingController();
  final field = TextEditingController();
  final scale = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    final config = widget.parameters;
    field.text = (modbus ? config['offset'] : config['command']).toString();
    scale.text = (config['wh_per_count'] ?? 1).toString();
    highFirst = config['high_word_first'] ?? true;
    payload.text = modbus ? '00 01 00 00 00 06 11 03 00 00 00 02' : '21';
    reply = null;
    error = null;
  }

  @override
  void dispose() {
    payload.dispose();
    field.dispose();
    scale.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {
      reply = null;
      error = null;
    });
  }

  int _integer(String input, int min, int max, String name) {
    final number = int.tryParse(input);
    if (number == null || number < min || number > max)
      throw Failure('RANGE', '${name}需在 $min 至 $max 之间');
    return number;
  }

  Future<void> _read() async {
    _changed();
    try {
      final config = modbus
          ? <String, dynamic>{
              'offset': _integer(field.text, 0, 65534, '起始偏移'),
              'wh_per_count': _integer(scale.text, 1, 4294967295, '每计数电量'),
              'high_word_first': highFirst,
            }
          : <String, dynamic>{'command': _integer(field.text, 0, 255, '命令字')};
      final result = await studio.probe(payload.text, routed, config);
      if (mounted) setState(() => reply = result);
    } catch (problem) {
      if (mounted) setState(() => error = problem.toString());
    }
  }

  Widget number(TextEditingController controller, String name) => TextField(
    enabled: !studio.busy,
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(10),
    ],
    onChanged: (_) => _changed(),
    style: type(14, tabular: true),
    decoration: InputDecoration(labelText: name),
  );

  @override
  Widget build(BuildContext context) {
    final result = reply;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            '单帧试读',
            caption: modbus
                ? '03 功能码读取两个保持寄存器，合并为无符号 32 位值。'
                : '一个命令字返回四字节小端整数，单位为 Wh。',
            suffix: TextButton(
              onPressed: studio.busy ? null : () => setState(_reset),
              child: const Text('载入示例'),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: number(field, modbus ? '起始偏移（十进制）' : '命令字（十进制）')),
              gap,
              if (modbus) ...[
                Expanded(child: number(scale, 'Wh / 计数')),
                gap,
                Expanded(
                  child: DropdownButtonFormField<bool>(
                    key: ValueKey(highFirst),
                    initialValue: highFirst,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '寄存器顺序'),
                    style: type(14),
                    items: const [
                      DropdownMenuItem(value: true, child: Text('高字在前')),
                      DropdownMenuItem(value: false, child: Text('低字在前')),
                    ],
                    onChanged: studio.busy
                        ? null
                        : (value) {
                            highFirst = value!;
                            _changed();
                          },
                  ),
                ),
              ] else
                Expanded(child: label('默认 33 对应 0x21', color: muted, size: 13)),
            ],
          ),
          const SizedBox(height: 12),
          label('修改参数只影响本次试读。报文需与映射匹配。', size: 12, color: muted),
          const SizedBox(height: 22),
          TextField(
            key: const ValueKey('request'),
            controller: payload,
            minLines: 2,
            maxLines: 4,
            maxLength: 12288,
            enabled: !studio.busy,
            onChanged: (_) => _changed(),
            style: type(
              15,
              height: 1.7,
            ).copyWith(fontFamily: 'Menlo', fontFamilyFallback: fontFallback),
            decoration: const InputDecoration(
              labelText: '请求帧  ·  HEX',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Switch(
                value: routed,
                onChanged: studio.busy
                    ? null
                    : (value) {
                        routed = value;
                        _changed();
                      },
              ),
              const SizedBox(width: 8),
              label('经 GW-01 转发', size: 13),
              const Spacer(),
              FilledButton.icon(
                key: const ValueKey('probe'),
                onPressed: studio.locked ? null : _read,
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('试读报文'),
              ),
            ],
          ),
          hgap,
          const Divider(),
          hgap,
          Heading(
            '响应帧',
            size: 15,
            suffix: result == null
                ? null
                : Tag(
                    result['rejected'] ? '协议异常' : '读取成功',
                    color: result['rejected'] ? orange : primary,
                    dot: true,
                  ),
          ),
          const SizedBox(height: 11),
          if (error != null)
            Note(error!, color: coral)
          else if (result == null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(9),
              ),
              child: label('等待试读。此操作不会修改读数。', color: muted, size: 13),
            )
          else ...[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 9, 10),
              decoration: BoxDecoration(
                color: navy,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      result['response'],
                      style: type(15, color: mint, height: 1.6).copyWith(
                        fontFamily: 'Menlo',
                        fontFamilyFallback: fontFallback,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '复制响应帧',
                    onPressed: () => copyText(context, result['response']),
                    icon: const Icon(
                      Icons.copy_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            label(
              '${clockLabel(result['at_s'])}    /    ${result['via_gateway'] ? '经网关' : '本地'}    /    ${result['point']}    /    ${result['raw_mwh']} mWh',
              size: 12,
              color: muted,
              tabular: true,
            ),
          ],
        ],
      ),
    );
  }
}
