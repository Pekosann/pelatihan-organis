import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

/// "Are you sure?" before a swipe-left delete. True = delete.
Future<bool> confirmDelete(BuildContext context, String title, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ==
    true;

void openImage(BuildContext context, String path) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(),
      body: InteractiveViewer(maxScale: 5, child: Center(child: Image.file(File(path)))),
    ),
  ));
}

Future<void> openPdf(BuildContext context, File f) async {
  if (!await f.exists()) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This sheet is not on the phone yet - run sync_phone.bat on the PC.')));
    }
    return;
  }
  final r = await OpenFilex.open(f.path, type: 'application/pdf');
  if (r.type != ResultType.done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open: ${r.message}')));
  }
}

class LyricsScreen extends StatelessWidget {
  final String title;
  final File file;
  const LyricsScreen({super.key, required this.title, required this.file});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<String>(
        future: file.readAsString(),
        builder: (c, snap) => snap.hasData
            ? SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(snap.data!, style: const TextStyle(fontSize: 18, height: 1.5)),
              )
            : Center(child: snap.hasError ? Text('Could not read: ${snap.error}') : const CircularProgressIndicator()),
      ),
    );
  }
}
