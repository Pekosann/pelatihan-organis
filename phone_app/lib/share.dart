// Sending sheets to other apps (WhatsApp, Gmail, Drive...) through Android's share sheet.
//   - Library: the selected songs' PDFs are sent as separate files.
//   - Lists: all songs of the list are joined into ONE PDF named after the list.
// Drawings in a list are not included: the PDFs are sent as they are in the library.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import 'setlists.dart';
import 'storage.dart';

/// Send library files one by one. [relPaths] are relative to library/.
Future<void> shareFiles(BuildContext context, List<String> relPaths) async {
  final files = [for (final r in relPaths) libraryFile(r)];
  final present = [for (final f in files) if (f.existsSync()) f];
  if (present.isEmpty) {
    _snack(context, 'These sheets are not on the tablet yet. Run sync_phone.bat on the PC.');
    return;
  }
  if (present.length < files.length) {
    _snack(context, '${files.length - present.length} file(s) not on the tablet were left out.');
  }
  await SharePlus.instance.share(ShareParams(
    files: [for (final f in present) XFile(f.path, mimeType: 'application/pdf')],
    subject: present.length == 1 ? p.basenameWithoutExtension(present.first.path) : '${present.length} music sheets',
  ));
}

/// Join every song of [list] into one PDF and send it.
Future<void> shareListAsOnePdf(BuildContext context, SetList list) async {
  final files = [for (final it in list.items) it.pdf];
  final present = [for (final f in files) if (f.existsSync()) f];
  if (present.isEmpty) {
    _snack(context, 'The sheets of this list are not on the tablet yet. Run sync_phone.bat on the PC.');
    return;
  }
  final progress = ValueNotifier('Joining 0 of ${present.length}...');
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 20),
        Expanded(child: ValueListenableBuilder(valueListenable: progress, builder: (_, v, _) => Text(v))),
      ]),
    ),
  );
  File? out;
  Object? error;
  final sources = <PdfDocument>[];
  PdfDocument? joined;
  try {
    pdfrxFlutterInitialize();
    final pages = <PdfPage>[];
    for (var i = 0; i < present.length; i++) {
      progress.value = 'Joining ${i + 1} of ${present.length}...';
      final d = await PdfDocument.openFile(present[i].path);
      sources.add(d);
      pages.addAll(d.pages);
    }
    progress.value = 'Making the PDF...';
    joined = await PdfDocument.createNew(sourceName: list.name);
    joined.pages = pages;
    final bytes = await joined.encodePdf();
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
    if (dir.existsSync()) dir.deleteSync(recursive: true); // only the last shared list is kept
    dir.createSync(recursive: true);
    out = File(p.join(dir.path, '${_safeName(list.name)}.pdf'));
    await out.writeAsBytes(bytes, flush: true);
  } catch (e) {
    error = e;
  } finally {
    await joined?.dispose();
    for (final d in sources) {
      await d.dispose();
    }
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
  if (!context.mounted) return;
  if (out == null) {
    _snack(context, 'Could not join the PDFs: $error');
    return;
  }
  if (present.length < files.length) {
    _snack(context, '${files.length - present.length} song(s) not on the tablet were left out.');
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile(out.path, mimeType: 'application/pdf')],
    subject: list.name,
  ));
}

String _safeName(String s) {
  final n = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return n.isEmpty ? 'song list' : n;
}

void _snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
