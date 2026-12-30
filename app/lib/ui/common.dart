import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kernel.dart';
import '../studio.dart';

const ink = Color(0xff172d42);
const paper = Color(0xfff3f6f9);
const muted = Color(0xff607488);
const primary = Color(0xff00796e);
const navy = Color(0xff102739);
const line = Color(0xffdfe7ed);
const blue = Color(0xff2575c5);
const orange = Color(0xffb86813);
const coral = Color(0xffc24e4a);
const purple = Color(0xff7556b4);
const mint = Color(0xff52e0bd);
const gap = SizedBox(width: 14);
const hgap = SizedBox(height: 16);
const numerical = [FontFeature.tabularFigures()];
const fontFallback = [
  'PingFang SC',
  'Hiragino Sans GB',
  'Microsoft YaHei',
  'Arial Unicode MS',
];

TextStyle type(
  double size, {
  Color color = ink,
  FontWeight weight = FontWeight.w400,
  double? height,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'SF Pro Text',
  fontFamilyFallback: fontFallback,
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height ?? 1.38,
  fontFeatures: tabular ? numerical : null,
);

ThemeData studioTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: primary,
    primary: primary,
    surface: Colors.white,
    error: coral,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'SF Pro Text',
    fontFamilyFallback: fontFallback,
    useMaterial3: true,
    scaffoldBackgroundColor: paper,
    splashFactory: NoSplash.splashFactory,
    dividerColor: line,
    dividerTheme: const DividerThemeData(space: 1, thickness: 1, color: line),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: primary.withValues(alpha: .18),
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 4,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
      rangeThumbShape: RoundRangeSliderThumbShape(enabledThumbRadius: 7),
      inactiveTrackColor: line,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        minimumSize: const Size(60, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: type(14, weight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: const BorderSide(color: Color(0xffd2dce4)),
        foregroundColor: ink,
        backgroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        minimumSize: const Size(60, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: type(14, weight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        minimumSize: const Size(44, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: type(13, weight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      hintStyle: type(13, color: muted),
      labelStyle: type(14, color: muted),
      enabledBorder: OutlineInputBorder(
        borderRadius: shape.borderRadius.resolve(null),
        borderSide: const BorderSide(color: line),
      ),
      border: OutlineInputBorder(
        borderRadius: shape.borderRadius.resolve(null),
      ),
    ),
  );
}

extension MeterStyle on Meter {
  Color get color => switch (this) {
    Meter.electricity => primary,
    Meter.water => blue,
    Meter.gas => orange,
    Meter.heat => coral,
  };
  IconData get icon => switch (this) {
    Meter.electricity => Icons.bolt_rounded,
    Meter.water => Icons.water_drop_outlined,
    Meter.gas => Icons.local_fire_department_outlined,
    Meter.heat => Icons.thermostat_outlined,
  };
}

(Color, IconData) kindStyle(String kind) {
  for (final meter in Meter.values) {
    if (meter.name == kind) return (meter.color, meter.icon);
  }
  return switch (kind) {
    'gateway' => (blue, Icons.router_outlined),
    'changeover' => (purple, Icons.alt_route_rounded),
    _ => (muted, Icons.dns_outlined),
  };
}

Widget label(
  String value, {
  double size = 14,
  Color color = ink,
  FontWeight weight = FontWeight.w400,
  bool tabular = false,
  int? lines,
  TextAlign? align,
}) => Text(
  value,
  textAlign: align,
  maxLines: lines,
  overflow: lines == null ? null : TextOverflow.ellipsis,
  style: type(size, color: color, weight: weight, tabular: tabular),
);

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.tint = Colors.white,
    this.outline = line,
  });
  final EdgeInsetsGeometry padding;
  final Color tint;
  final Color outline;
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: outline),
      color: tint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class Heading extends StatelessWidget {
  const Heading(
    this.title, {
    super.key,
    this.caption,
    this.suffix,
    this.size = 17,
  });
  final String title;
  final String? caption;
  final Widget? suffix;
  final double size;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label(title, size: size, weight: FontWeight.w600),
            if (caption != null) ...[
              const SizedBox(height: 5),
              label(caption!, color: muted, size: 13),
            ],
          ],
        ),
      ),
      if (suffix != null) ...[gap, suffix!],
    ],
  );
}

class Tag extends StatelessWidget {
  const Tag(
    this.text, {
    super.key,
    this.color = primary,
    this.dot = false,
    this.icon,
  });
  final String text;
  final Color color;
  final bool dot;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: .085),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            CircleAvatar(backgroundColor: color, radius: 3.2),
            const SizedBox(width: 6),
          ],
          if (icon != null) ...[
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
          ],
          label(text, size: 12, weight: FontWeight.w500, color: color),
        ],
      ),
    ),
  );
}

class TileIcon extends StatelessWidget {
  const TileIcon(this.icon, this.color, {super.key, this.size = 36});
  final Color color;
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    height: size,
    width: size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: size * .58, color: color),
  );
}

class Note extends StatelessWidget {
  const Note(
    this.message, {
    super.key,
    this.color = blue,
    this.icon = Icons.info_outline_rounded,
  });
  final String message;
  final Color color;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Panel(
    tint: Color.alphaBlend(color.withValues(alpha: .06), Colors.white),
    outline: color.withValues(alpha: .15),
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(width: 9),
        Expanded(child: label(message, color: ink, size: 13)),
      ],
    ),
  );
}

class Pair extends StatelessWidget {
  const Pair(
    this.name,
    this.value, {
    super.key,
    this.width = 106,
    this.color = ink,
    this.pad = 9,
  });
  final String name;
  final String value;
  final double width;
  final double pad;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: pad),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: width,
          child: label(name, size: 13, color: muted),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: type(
              14,
              color: color,
              weight: FontWeight.w500,
              tabular: true,
            ),
          ),
        ),
      ],
    ),
  );
}

class Press extends StatelessWidget {
  const Press({
    super.key,
    required this.onTap,
    required this.child,
    this.radius = 8,
    this.background = Colors.transparent,
  });
  final VoidCallback? onTap;
  final Widget child;
  final Color background;
  final double radius;
  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: BorderRadius.circular(radius),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: child,
    ),
  );
}

class Choices<T> extends StatelessWidget {
  const Choices({
    super.key,
    required this.value,
    required this.items,
    required this.onChange,
  });
  final T value;
  final Map<T, String> items;
  final ValueChanged<T>? onChange;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(9),
      color: paper,
    ),
    padding: const EdgeInsets.all(4),
    child: Row(
      children: [
        for (final item in items.entries)
          Expanded(
            child: Press(
              onTap: onChange == null ? null : () => onChange!(item.key),
              background: item.key == value ? Colors.white : Colors.transparent,
              radius: 6,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                child: Center(
                  child: label(
                    item.value,
                    weight: FontWeight.w600,
                    size: 13,
                    color: item.key == value ? primary : muted,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Rows extends StatelessWidget {
  const Rows({
    super.key,
    required this.headers,
    required this.data,
    required this.flex,
    this.onTap,
    this.selectedIndex,
    this.height = 52,
  });
  final List<String> headers;
  final List<List<Widget>> data;
  final List<int> flex;
  final ValueChanged<int>? onTap;
  final int? selectedIndex;
  final double height;
  Widget row(List<Widget> cells, double cellHeight) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: cellHeight),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          for (final (index, cell) in cells.indexed)
            Expanded(
              flex: flex[index],
              child: Align(alignment: Alignment.centerLeft, child: cell),
            ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(6),
        ),
        child: row([
          for (final text in headers)
            label(text, color: muted, size: 12, weight: FontWeight.w500),
        ], 36),
      ),
      for (final (index, cells) in data.indexed) ...[
        Press(
          background: selectedIndex == index
              ? const Color(0xffe9f6f3)
              : Colors.transparent,
          onTap: onTap == null ? null : () => onTap!(index),
          child: row(cells, height),
        ),
        if (index + 1 < data.length) const Divider(),
      ],
    ],
  );
}

void toast(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? coral : navy,
      duration: Duration(seconds: error ? 6 : 3),
      behavior: SnackBarBehavior.floating,
      width: 460,
      showCloseIcon: true,
    ),
  );
}

Future<void> attempt(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (context.mounted && success != null) toast(context, success);
  } catch (error) {
    if (context.mounted) toast(context, error.toString(), error: true);
  }
}

Future<void> copyText(BuildContext context, String content) => attempt(
  context,
  () => Clipboard.setData(ClipboardData(text: content)),
  success: '已复制到剪贴板',
);

String pluginLabel(String id) => switch (id) {
  'modbus-tcp' => 'Modbus TCP',
  'private-demo' => '私有协议',
  'dlms-cosem' => 'DLMS / COSEM',
  'ansi-c12' => 'ANSI C12',
  _ => id,
};

String deviceValue(Studio studio, Json device) {
  for (final meter in Meter.values) {
    if (device['id'] == meter.device)
      return '${meter.value(studio.frame.raw(meter))} ${meter.unit}';
  }
  return switch (device['id']) {
    'SW-01' => studio.frame.switchLabel,
    'GW-01' => studio.frame.online ? '上联正常' : '上联中断',
    _ => '—',
  };
}
