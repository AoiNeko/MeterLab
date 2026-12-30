import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kernel.dart';
import '../studio.dart';
import 'common.dart';

String _time(int millis) => DateTime.fromMillisecondsSinceEpoch(
  millis,
).toLocal().toString().substring(0, 19);
String _bytes(int bytes) => bytes < 1048576
    ? '${(bytes / 1024).toStringAsFixed(1)} KiB'
    : '${(bytes / 1048576).toStringAsFixed(2)} MiB';

class Backups extends StatelessWidget {
  const Backups(this.studio, {super.key});
  final Studio studio;
  static const channel = MethodChannel('com.meterlab.studio/archives');
  String get folder => studio.catalog['backup_dir'];

  Future<void> _review(BuildContext context, String name) async {
    final info = await studio.inspect(name);
    if (!context.mounted) return;
    final meta = info['manifest'] as Json;
    final snapshot = info['current']['snapshot'] as Json;
    final hash = meta['sha256'] as String;
    final dirty = studio.dirty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Heading('恢复前检查', suffix: Tag('校验通过', dot: true)),
        content: SizedBox(
          width: 525,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Pair('备份文件', name),
                Pair('保存时间', _time(meta['created_ms'])),
                Pair(
                  '备份内容',
                  '${meta['projects']} 个项目   /   ${meta['devices']} 台设备   /   ${meta['assets']} 项资源',
                ),
                Pair(
                  '备份版本',
                  'R${meta['revision']}   /   schema ${meta['schema']}   /   ${meta['engine']}',
                ),
                Pair(
                  '恢复至',
                  '${clockLabel(snapshot['cursor']['elapsed_s'])}   ·   ${Meter.electricity.value(snapshot['electricity']['raw'])} kWh',
                ),
                Pair('插件清单', (meta['plugins'] as List).join('、')),
                Pair('SHA-256', hash),
                hgap,
                Note(
                  dirty
                      ? '当前有未保存的修改。请先回到工作区保存或撤销，再进行恢复。'
                      : '恢复将切换到新库并保持暂停。原库留在本机。请只恢复可信来源的备份。',
                  color: orange,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('restore'),
            onPressed: dirty ? null : () => Navigator.pop(context, true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await studio.restore(name, hash);
    if (context.mounted) toast(context, '已切换至恢复后的工作区，目前处于暂停状态');
  }

  Future<void> _import(BuildContext context) async {
    final name = await channel.invokeMethod<String>('copyIn', {
      'folder': folder,
    });
    if (name == null) return;
    await studio.refreshBackups();
    if (context.mounted) await _review(context, name);
  }

  Future<void> _saveAs(BuildContext context, String name) async {
    final saved = await channel.invokeMethod<String>('copyOut', {
      'folder': folder,
      'name': name,
    });
    if (saved != null && context.mounted) toast(context, '已另存为 $saved');
  }

  @override
  Widget build(BuildContext context) {
    final files = studio.backups;
    final disabled = studio.locked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(
                '工作区快照',
                caption: '保存所有项目、规格、资源、运行记录和待执行事件。',
                suffix: Row(
                  children: [
                    if (Platform.isMacOS) ...[
                      OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => attempt(context, () => _import(context)),
                        icon: const Icon(Icons.file_open_outlined, size: 17),
                        label: const Text('导入文件'),
                      ),
                      gap,
                    ],
                    FilledButton.icon(
                      key: const ValueKey('export'),
                      onPressed: disabled
                          ? null
                          : () => attempt(context, () async {
                              final name = await studio.exportBackup();
                              if (context.mounted) toast(context, '已生成 $name');
                            }),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(studio.dirty ? '保存并备份' : '创建备份'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 21),
              Row(
                children: [
                  for (final (title, value, icon) in [
                    ('当前版本', 'R${studio.revision}', Icons.layers_outlined),
                    (
                      '本地设备',
                      '${studio.devices.length} 台',
                      Icons.devices_other_outlined,
                    ),
                    (
                      '已保存进度',
                      clockLabel(studio.stored.second),
                      Icons.schedule_rounded,
                    ),
                    ('本地归档', '${files.length} 个', Icons.folder_copy_outlined),
                  ])
                    Expanded(
                      child: Row(
                        children: [
                          TileIcon(icon, primary, size: 40),
                          gap,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                label(title, color: muted, size: 12),
                                label(
                                  value,
                                  size: 18,
                                  weight: FontWeight.w600,
                                  tabular: true,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 21),
              const Divider(),
              const SizedBox(height: 13),
              Row(
                children: [
                  const Icon(
                    Icons.folder_open_outlined,
                    size: 18,
                    color: muted,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Tooltip(
                      message: folder,
                      child: label('本机工作区  /  backups', size: 13, color: muted),
                    ),
                  ),
                  IconButton(
                    tooltip: '复制归档目录',
                    onPressed: () => copyText(context, folder),
                    icon: const Icon(
                      Icons.copy_outlined,
                      size: 17,
                      color: muted,
                    ),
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
                '本地归档',
                caption: '恢复前将检查数据库版本、文件摘要、完整性及检查点。',
                suffix: TextButton.icon(
                  onPressed: disabled
                      ? null
                      : () => attempt(
                          context,
                          studio.refreshBackups,
                          success: '归档列表已更新',
                        ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('刷新'),
                ),
              ),
              hgap,
              if (files.isEmpty)
                SizedBox(
                  height: 183,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const TileIcon(
                          Icons.inventory_2_outlined,
                          muted,
                          size: 48,
                        ),
                        hgap,
                        label('还没有备份文件', weight: FontWeight.w500),
                        const SizedBox(height: 5),
                        label(
                          '点击“创建备份”，或将 .emsim 文件放入归档目录后刷新。',
                          color: muted,
                          size: 13,
                        ),
                      ],
                    ),
                  ),
                )
              else
                Rows(
                  headers: const ['文件名', '本机修改时间', '大小', '操作'],
                  flex: const [35, 25, 12, 28],
                  height: 61,
                  data: [
                    for (final file in files)
                      [
                        Row(
                          children: [
                            const Icon(
                              Icons.insert_drive_file_outlined,
                              color: primary,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Tooltip(
                                message: file['name'],
                                child: label(
                                  file['name'],
                                  size: 13,
                                  weight: FontWeight.w500,
                                  lines: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                        label(
                          _time(file['modified_ms']),
                          size: 13,
                          color: muted,
                          tabular: true,
                        ),
                        label(
                          _bytes(file['bytes']),
                          size: 13,
                          color: muted,
                          tabular: true,
                        ),
                        Wrap(
                          children: [
                            if (Platform.isMacOS)
                              TextButton(
                                onPressed: disabled
                                    ? null
                                    : () => attempt(
                                        context,
                                        () => _saveAs(context, file['name']),
                                      ),
                                child: const Text('另存为'),
                              ),
                            TextButton(
                              onPressed: disabled
                                  ? null
                                  : () => attempt(
                                      context,
                                      () => _review(context, file['name']),
                                    ),
                              child: const Text('校验并恢复'),
                            ),
                          ],
                        ),
                      ],
                  ],
                ),
            ],
          ),
        ),
        hgap,
        const Note(
          '备份是未加密的 .emsim 文件，仅用于可信环境。凭据、系统驱动和活动连接不随包迁移。',
          color: orange,
          icon: Icons.lock_outline_rounded,
        ),
      ],
    );
  }
}
