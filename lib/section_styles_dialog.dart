import 'package:flutter/material.dart';

import 'theme.dart';

const _swatches = [
  Color(0xFF78AFC0),
  Color(0xFF5B8DEF),
  Color(0xFF8E6CD9),
  Color(0xFFD96CA8),
  Color(0xFFE0675A),
  Color(0xFFE59A3C),
  Color(0xFFD9C24A),
  Color(0xFF6DBE6A),
  Color(0xFF8A94A6),
];

/// Lets the user pick fill and border for chorus and bridge blocks.
Future<void> showSectionStylesDialog(
  BuildContext context,
  SectionStyles initial,
  ValueChanged<SectionStyles> onSave,
) async {
  final result = await showDialog<SectionStyles>(
    context: context,
    builder: (context) => _SectionStylesDialog(initial),
  );
  if (result != null) onSave(result);
}

class _SectionStylesDialog extends StatefulWidget {
  const _SectionStylesDialog(this.initial);
  final SectionStyles initial;

  @override
  State<_SectionStylesDialog> createState() => _SectionStylesDialogState();
}

class _SectionStylesDialogState extends State<_SectionStylesDialog> {
  late var _styles = widget.initial;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      title: const Text('Chorus & bridge style'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _section(
                'Chorus',
                _styles.chorus,
                palette.chorusFrame,
                (style) => _styles = _styles.copyWith(chorus: style),
              ),
              const SizedBox(height: 20),
              _section(
                'Bridge',
                _styles.bridge,
                palette.muted,
                (style) => _styles = _styles.copyWith(bridge: style),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _styles = const SectionStyles()),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _styles),
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _section(
    String name,
    SectionStyle style,
    Color themeColor,
    ValueChanged<SectionStyle> update,
  ) {
    final color = style.resolve(themeColor);
    void change(SectionStyle next) => setState(() => update(next));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: style.fill),
            borderRadius: BorderRadius.circular(7),
            border: style.border > 0
                ? Border.all(color: color, width: style.border)
                : null,
          ),
          child: Text(
            name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _swatch(
              themeColor,
              style.color == null,
              'Theme color',
              () => change(style.copyWith(themeColor: true)),
              auto: true,
            ),
            for (final swatch in _swatches)
              _swatch(
                swatch,
                style.color?.toARGB32() == swatch.toARGB32(),
                'Color',
                () => change(style.copyWith(color: swatch)),
              ),
          ],
        ),
        _slider(
          'Fill',
          style.fill,
          0,
          .4,
          '${(style.fill * 100).round()}%',
          (value) => change(style.copyWith(fill: value)),
        ),
        _slider(
          'Border',
          style.border,
          0,
          4,
          style.border == 0 ? 'None' : style.border.toStringAsFixed(1),
          (value) =>
              change(style.copyWith(border: (value * 2).roundToDouble() / 2)),
        ),
      ],
    );
  }

  Widget _swatch(
    Color color,
    bool selected,
    String label,
    VoidCallback onTap, {
    bool auto = false,
  }) => Tooltip(
    message: label,
    child: InkResponse(
      onTap: onTap,
      radius: 18,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? context.palette.foreground : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: auto
            ? Icon(
                Icons.auto_awesome,
                size: 15,
                color: context.palette.background,
              )
            : null,
      ),
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    String display,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(width: 56, child: Text(label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
      SizedBox(width: 44, child: Text(display, textAlign: TextAlign.end)),
    ],
  );
}
