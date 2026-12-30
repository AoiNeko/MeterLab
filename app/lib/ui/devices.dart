import 'package:flutter/material.dart';

import '../kernel.dart';
import '../studio.dart';
import 'common.dart';
import 'spec_art.dart';

class Devices extends StatelessWidget {
  const Devices(this.studio, {super.key});
  final Studio studio;

  Widget _node(Json device) {
    final (color, icon) = kindStyle(studio.spec(device['spec'])['kind']);
    return Press(
      onTap: () => studio.navigate(Section.devices, deviceId: device['id']),
      background: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            TileIcon(icon, color, size: 34),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(
                    device['name'],
                    weight: FontWeight.w600,
                    lines: 1,
                    size: 13,
                  ),
                  label(device['id'], size: 12, color: muted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _link(Json link) {
    final supply = link['plane'] == 'supply';
    final interrupted = supply
        ? studio.frame.position == 'OFF'
        : !studio.frame.online;
    final color = interrupted ? orange : primary;
    return Panel(
      tint: const Color(0xfff6f9fb),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              label(supply ? '负载供电' : '通信转发', weight: FontWeight.w600),
              const Spacer(),
              Tag(
                supply
                    ? studio.frame.switchLabel
                    : interrupted
                    ? '上联中断'
                    : '上联正常',
                dot: true,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(flex: 10, child: _node(studio.device(link['parent']))),
              Expanded(
                flex: 7,
                child: Column(
                  children: [
                    label(link['port'], color: muted, size: 11, lines: 1),
                    Row(
                      children: [
                        Expanded(child: Divider(color: color, thickness: 1.5)),
                        Icon(
                          supply
                              ? interrupted
                                    ? Icons.power_off_rounded
                                    : Icons.bolt_rounded
                              : Icons.swap_horiz_rounded,
                          color: color,
                          size: 22,
                        ),
                        Expanded(child: Divider(color: color, thickness: 1.5)),
                        Icon(Icons.arrow_right_rounded, size: 15, color: color),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(flex: 10, child: _node(studio.device(link['child']))),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = studio.device(studio.selectedDevice);
    final spec = studio.spec(active['spec']);
    final devices = studio.devices;
    final (color, icon) = kindStyle(spec['kind']);
    final related = studio.links.where(
      (link) => link['child'] == active['id'] || link['parent'] == active['id'],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(
            children: [
              const Heading('连接关系', caption: '切换负载支路只影响用电量。上联中断只影响经过网关的试读。'),
              hgap,
              Row(
                children: [
                  for (final (index, link) in studio.links.indexed) ...[
                    if (index > 0) gap,
                    Expanded(child: _link(link)),
                  ],
                ],
              ),
            ],
          ),
        ),
        hgap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 16,
              child: Panel(
                child: Column(
                  children: [
                    Heading(
                      '场景设备',
                      suffix: Tag('${devices.length} 台', color: muted),
                    ),
                    hgap,
                    Rows(
                      headers: const ['设备', '编号', '规格版本', '当前值'],
                      flex: const [30, 16, 20, 27],
                      height: 57,
                      selectedIndex: devices.indexWhere(
                        (item) => item['id'] == active['id'],
                      ),
                      onTap: (index) => studio.navigate(
                        Section.devices,
                        deviceId: devices[index]['id'],
                      ),
                      data: [
                        for (final device in devices)
                          [
                            Row(
                              children: [
                                Icon(
                                  kindStyle(
                                    studio.spec(device['spec'])['kind'],
                                  ).$2,
                                  size: 18,
                                  color: kindStyle(
                                    studio.spec(device['spec'])['kind'],
                                  ).$1,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: label(
                                    device['name'],
                                    size: 13,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                            label(device['id'], color: muted, size: 13),
                            label(device['spec'], size: 13),
                            label(
                              deviceValue(studio, device),
                              size: 13,
                              tabular: true,
                              weight: FontWeight.w500,
                            ),
                          ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            gap,
            Expanded(
              flex: 9,
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TileIcon(icon, color, size: 39),
                        gap,
                        Expanded(
                          child: Heading(active['name'], caption: active['id']),
                        ),
                      ],
                    ),
                    hgap,
                    const Divider(),
                    const SizedBox(height: 8),
                    Pair('设备序列号', active['serial'], width: 89),
                    Pair('绑定规格', active['spec'], width: 89),
                    Pair('固件版本', spec['firmware'], width: 89),
                    Pair(
                      '当前状态',
                      deviceValue(studio, active),
                      color: color,
                      width: 89,
                    ),
                    const SizedBox(height: 8),
                    const Divider(),
                    hgap,
                    label('关联路径', size: 14, weight: FontWeight.w600),
                    const SizedBox(height: 6),
                    if (related.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: label('本地独立计量，无关联支路。', color: muted, size: 13),
                      ),
                    for (final link in related)
                      Pair(
                        link['plane'] == 'supply' ? '负载供电' : '通信转发',
                        '${link['parent']} → ${link['child']}',
                        width: 89,
                        pad: 6,
                      ),
                    hgap,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => studio.navigate(
                            Section.specs,
                            specId: active['spec'],
                          ),
                          child: const Text('查看规格'),
                        ),
                        if (['EM-01', 'GW-01'].contains(active['id']))
                          FilledButton(
                            onPressed: () => studio.navigate(
                              Section.protocols,
                              plugin: 'modbus-tcp',
                            ),
                            child: const Text('报文试读'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class Specifications extends StatefulWidget {
  const Specifications(this.studio, {super.key});
  final Studio studio;
  @override
  State<Specifications> createState() => _SpecificationsState();
}

class _SpecificationsState extends State<Specifications> {
  String query = '';
  Studio get studio => widget.studio;

  @override
  Widget build(BuildContext context) {
    final shown = studio.specs.where(
      (spec) =>
          '${spec['label']} ${spec['model']} ${spec['vendor']} ${spec['provider']} ${spec['firmware']}'
              .toLowerCase()
              .contains(query),
    );
    final active = studio.spec(studio.selectedSpec);
    final points = (active['points'] as List).cast<Json>();
    final (color, icon) = kindStyle(active['kind']);
    final ratings = active['ratings'] as Json;
    final instances = studio.devices.where(
      (device) => device['spec'] == active['id'],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 258,
          child: Panel(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading(
                  '已发布规格',
                  suffix: Tag('${studio.specs.length} 个', color: muted),
                ),
                hgap,
                TextField(
                  onChanged: (text) =>
                      setState(() => query = text.trim().toLowerCase()),
                  style: type(14),
                  decoration: const InputDecoration(
                    hintText: '名称、型号或固件',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 10),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: label('没有匹配的规格', color: muted),
                  ),
                for (final spec in shown)
                  Builder(
                    builder: (context) {
                      final selected = active == spec;
                      final (shade, symbol) = kindStyle(spec['kind']);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Press(
                          onTap: () => studio.navigate(
                            Section.specs,
                            specId: spec['id'],
                          ),
                          background: selected
                              ? const Color(0xffe7f5f2)
                              : Colors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                TileIcon(symbol, shade, size: 36),
                                gap,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      label(
                                        '${spec['label']}  ·  ${spec['model']}',
                                        weight: FontWeight.w600,
                                        color: selected ? primary : ink,
                                      ),
                                      const SizedBox(height: 3),
                                      label(
                                        spec['firmware'],
                                        color: muted,
                                        size: 12,
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: primary,
                                    size: 18,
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
          ),
        ),
        gap,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TileIcon(icon, color),
                        gap,
                        Expanded(
                          child: Heading(
                            '${active['label']}  ·  ${active['model']}',
                            caption:
                                '${active['vendor']}   /   ${active['provider']}',
                          ),
                        ),
                        Tag(
                          active['id'],
                          color: primary,
                          icon: Icons.verified_outlined,
                        ),
                      ],
                    ),
                    hgap,
                    const Divider(),
                    hgap,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 190,
                          child: Column(
                            children: [
                              SpecArt(active['kind'], color),
                              const SizedBox(height: 8),
                              label(
                                '外观示意  ·  实物照片 ${active['photos']} 张',
                                size: 12,
                                color: muted,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 26),
                        Expanded(
                          child: Column(
                            children: [
                              Pair('硬件版本', active['hardware'], pad: 7),
                              Pair('固件版本', active['firmware'], pad: 7),
                              for (final item in ratings.entries)
                                Pair(item.key, item.value.toString(), pad: 7),
                            ],
                          ),
                        ),
                      ],
                    ),
                    hgap,
                    const Divider(),
                    const SizedBox(height: 11),
                    Row(
                      children: [
                        label('已部署实例', size: 13, color: muted),
                        gap,
                        if (instances.isEmpty)
                          label('未部署到当前场景', color: muted, size: 13)
                        else
                          for (final device in instances)
                            TextButton(
                              onPressed: () => studio.navigate(
                                Section.devices,
                                deviceId: device['id'],
                              ),
                              child: Text('${device['id']}  →'),
                            ),
                      ],
                    ),
                  ],
                ),
              ),
              hgap,
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(
                      '点位模型',
                      suffix: Tag('${points.length} 个点位', color: muted),
                    ),
                    hgap,
                    Rows(
                      headers: const ['业务键', '名称', '类型', '原始单位', '权限'],
                      flex: const [34, 23, 16, 15, 12],
                      data: [
                        for (final point in points)
                          [
                            SelectableText(
                              point['key'],
                              style: type(13, weight: FontWeight.w500),
                            ),
                            label(point['label'], size: 13),
                            label(point['kind'], size: 13, color: muted),
                            label(point['unit'], size: 13),
                            Tag(
                              point['access'] == 'r' ? '只读' : '动作',
                              color: point['access'] == 'r' ? primary : orange,
                            ),
                          ],
                      ],
                    ),
                  ],
                ),
              ),
              hgap,
              const Note(
                '场景绑定已发布版本。新增型号、照片上传和版本发布流程见详细设计，当前原型可浏览规格及其引用关系。',
                color: muted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
