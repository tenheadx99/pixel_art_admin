import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Compact hand-rolled color picker: HSV sliders + hex field + before/after
/// preview. Returns the chosen color, or null on cancel. Alpha is fixed at
/// 0xFF — transparency in artworks is an empty cell, never a translucent
/// palette color.
class ColorPickerDialog extends StatefulWidget {
  final Color initial;

  const ColorPickerDialog({super.key, required this.initial});

  static Future<Color?> show(BuildContext context, {required Color initial}) {
    return showDialog<Color>(
      context: context,
      builder: (context) => ColorPickerDialog(initial: initial),
    );
  }

  @override
  State<ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;
  bool _hexValid = true;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial.withValues(alpha: 1));
    _hex = TextEditingController(text: _toHex(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  static String _toHex(Color c) {
    final argb = c.toARGB32();
    return (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  }

  void _setHsv(HSVColor hsv) {
    setState(() {
      _hsv = hsv;
      _hexValid = true;
      _hex.text = _toHex(hsv.toColor());
    });
  }

  void _onHexChanged(String raw) {
    final cleaned = raw.replaceAll('#', '').trim();
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(cleaned)) {
      setState(() => _hexValid = false);
      return;
    }
    final value = int.parse(cleaned, radix: 16);
    setState(() {
      _hsv = HSVColor.fromColor(Color(0xFF000000 | value));
      _hexValid = true;
    });
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double max,
    required ValueChanged<double> onChanged,
    required List<Color> gradient,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 16,
          child: Text(label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 14,
              trackShape: _GradientTrackShape(gradient),
              thumbShape:
                  const RoundSliderThumbShape(enabledThumbRadius: 10),
              overlayShape:
                  const RoundSliderOverlayShape(overlayRadius: 16),
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: value,
              min: 0,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final screen = MediaQuery.of(context).size;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Pick a color'),
      content: SizedBox(
        width: math.min(360, screen.width - 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Before / after comparison.
            Row(
              children: [
                Expanded(
                  child: _swatchLabel(context, 'Current', widget.initial),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward_rounded,
                      size: 18, color: scheme.onSurfaceVariant),
                ),
                Expanded(child: _swatchLabel(context, 'New', color)),
              ],
            ),
            const SizedBox(height: 16),
            _sliderRow(
              label: 'H',
              value: _hsv.hue,
              max: 360,
              onChanged: (v) => _setHsv(_hsv.withHue(v)),
              gradient: [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
              ],
            ),
            _sliderRow(
              label: 'S',
              value: _hsv.saturation,
              max: 1,
              onChanged: (v) => _setHsv(_hsv.withSaturation(v)),
              gradient: [
                _hsv.withSaturation(0).toColor(),
                _hsv.withSaturation(1).toColor(),
              ],
            ),
            _sliderRow(
              label: 'V',
              value: _hsv.value,
              max: 1,
              onChanged: (v) => _setHsv(_hsv.withValue(v)),
              gradient: [
                _hsv.withValue(0).toColor(),
                _hsv.withValue(1).toColor(),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _hex,
              decoration: InputDecoration(
                labelText: 'Hex',
                prefixText: '#',
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: _hexValid ? null : 'Use 6 hex digits (RRGGBB)',
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F#]')),
                LengthLimitingTextInputFormatter(7),
              ],
              onChanged: _onHexChanged,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _hexValid ? () => Navigator.pop(context, color) : null,
          child: const Text('Apply'),
        ),
      ],
    );
  }

  Widget _swatchLabel(BuildContext context, String label, Color color) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: scheme.outlineVariant),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

/// Rounded slider track painted with a gradient — the standard look for
/// hue/saturation/value channels.
class _GradientTrackShape extends SliderTrackShape {
  final List<Color> colors;

  const _GradientTrackShape(this.colors);

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 14;
    final left = offset.dx + 10;
    final top = offset.dy + (parentBox.size.height - trackHeight) / 2;
    return Rect.fromLTWH(
        left, top, parentBox.size.width - 20, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final paint = Paint()
      ..shader = LinearGradient(colors: colors)
          .createShader(rect);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(7)),
      paint,
    );
  }
}
