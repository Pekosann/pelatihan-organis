// Change a reading on the page: pick another reading of the character, or type one.
import 'package:material_ui/material_ui.dart';

import '../readings.dart';
import 'page_canvas.dart' show readingText;

/// What was chosen; an empty [reading] = remove it from the page.
class ReadingChoice {
  final String char, reading;
  ReadingChoice(this.char, this.reading);
}

class ReadingDialog extends StatefulWidget {
  final ReadingDict dict;
  final String char, reading;
  const ReadingDialog(this.dict, this.char, this.reading, {super.key});

  @override
  State<ReadingDialog> createState() => _ReadingDialogState();
}

class _ReadingDialogState extends State<ReadingDialog> {
  late String _char = widget.char;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _typed() {
    final t = _text.text.trim();
    if (t.isEmpty) return Navigator.pop(context);
    if (isHan(t) && widget.dict.all(t).isNotEmpty) {
      // the character itself was misread: show the right one's readings
      final all = widget.dict.all(t);
      if (all.length == 1) return Navigator.pop(context, ReadingChoice(t, all.first));
      setState(() => _char = t);
      _text.clear();
      return;
    }
    Navigator.pop(context, ReadingChoice(_char, numberedToPinyin(t)));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_char, style: const TextStyle(fontSize: 34)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final r in widget.dict.all(_char))
                ChoiceChip(
                  label: Text(readingText(r), style: const TextStyle(fontSize: 18)),
                  selected: _char == widget.char && r == widget.reading,
                  onSelected: (_) => Navigator.pop(context, ReadingChoice(_char, r)),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              autocorrect: false,
              onSubmitted: (_) => _typed(),
              decoration: const InputDecoration(
                labelText: 'Or type it',
                helperText: 'A reading (yue4 = yuè), or the right character if it was misread',
                helperMaxLines: 2,
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, ReadingChoice(_char, '')), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _typed, child: const Text('OK')),
        ],
      );
}

/// Type or change a text on the page. Returns the text, '' = remove it, null = cancelled.
class TextDialog extends StatefulWidget {
  final String text;
  const TextDialog(this.text, {super.key});

  @override
  State<TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<TextDialog> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.text.isEmpty ? 'Add text' : 'Change text'),
        content: TextField(controller: _text, autofocus: true, minLines: 1, maxLines: 4),
        actions: [
          if (widget.text.isNotEmpty)
            TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _text.text.trim()), child: const Text('OK')),
        ],
      );
}
