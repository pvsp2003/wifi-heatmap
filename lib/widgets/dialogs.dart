import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'floor_plan_painters.dart';

/// Yes/No dialog. Returns true if the user confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'OK',
  String cancelLabel = 'Cancel',
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surfaceHigh,
      icon: icon == null
          ? null
          : Icon(icon, color: destructive ? AppTheme.danger : AppTheme.accent),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: AppTheme.danger, foregroundColor: Colors.white)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks for a line of text (e.g. renaming a survey). null = cancelled.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String hint = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(title: title, initialValue: initialValue, hint: hint),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({required this.title, required this.initialValue, required this.hint});

  final String title;
  final String initialValue;
  final String hint;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  // The controller lives in State so it's disposed at the right time.
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    Navigator.pop(context, text.isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surfaceHigh,
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// Lets the user pick the size of a blank grid. null = cancelled.
Future<({int columns, int rows})?> showGridSizeDialog(BuildContext context) {
  return showDialog<({int columns, int rows})>(
    context: context,
    builder: (_) => const _GridSizeDialog(),
  );
}

class _GridSizeDialog extends StatefulWidget {
  const _GridSizeDialog();

  @override
  State<_GridSizeDialog> createState() => _GridSizeDialogState();
}

class _GridSizeDialogState extends State<_GridSizeDialog> {
  int _columns = 10;
  int _rows = 14;

  Widget _slider(String label, int value, ValueChanged<int> onChanged) {
    return Row(
      children: [
        SizedBox(width: 72, child: Text('$label: $value')),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 4,
            max: 30,
            divisions: 26,
            onChanged: (v) => setState(() => onChanged(v.round())),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surfaceHigh,
      title: const Text('Blank grid'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Tip: think of each square as roughly 1 meter. '
            'Match the grid to the shape of your space.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          // Live preview of the grid shape.
          SizedBox(
            height: 150,
            child: Center(
              child: AspectRatio(
                aspectRatio: _columns / _rows,
                child: CustomPaint(painter: GridPainter(columns: _columns, rows: _rows)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _slider('Wide', _columns, (v) => _columns = v),
          _slider('Long', _rows, (v) => _rows = v),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (columns: _columns, rows: _rows)),
          child: const Text('Create'),
        ),
      ],
    );
  }
}
