// Type tab: songs typed in the app (jianpu / Parnumation), saved as MusicXML in typed/.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../typed_page.dart';
import '../typed_song.dart';
import '../typed_store.dart';
import '../typed_xml.dart';
import 'theme_button.dart';
import 'type_editor.dart';

class TypeScreen extends StatefulWidget {
  const TypeScreen({super.key});

  @override
  State<TypeScreen> createState() => TypeScreenState();
}

class TypeScreenState extends State<TypeScreen> {
  List<TypedFile> _songs = [];

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final s = await loadTyped();
    if (mounted) setState(() => _songs = s);
  }

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _open(TypedSong song, File? file) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => TypeEditorScreen(song: song, file: file, onShare: shareTyped)));
    await reload();
  }

  /// Open a MusicXML file from somewhere else: a copy is made, the file itself is not changed.
  Future<void> _import() async {
    try {
      final picked = (await FilePicker.pickFiles(type: FileType.any)).firstOrNull;
      if (picked == null || !mounted) return;
      if (p.extension(picked.name).toLowerCase() == '.mxl') {
        throw const FormatException('.mxl is a packed file; export it as .musicxml first');
      }
      final r = readMusicXml(utf8.decode(await picked.readAsBytes()));
      if (r.song.title.isEmpty) r.song.title = p.basenameWithoutExtension(picked.name);
      final file = await saveTyped(r.song, null);
      if (!mounted) return;
      if (r.lost.isNotEmpty) _say('Left out: ${r.lost.join(', ')}');
      await _open(r.song, file);
    } on FormatException catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      if (mounted) _say('Could not open the file: $e');
    }
  }

  Future<void> _delete(TypedFile f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "${f.title}"?'),
        content: const Text('The typed song is removed from this tablet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await f.file.delete();
    await reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Type'), actions: [
          IconButton(
              tooltip: 'Open a MusicXML file', icon: const Icon(Icons.file_open_outlined), onPressed: _import),
          const ThemeModeButton(),
        ]),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _open(TypedSong(parnumation: _songs.firstOrNull?.song?.parnumation ?? false), null),
            icon: const Icon(Icons.add),
            label: const Text('New song')),
        body: _songs.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Type a song with numbers (jianpu or Parnumation),\nchords and lyrics.',
                      textAlign: TextAlign.center),
                ),
              )
            : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
                for (final f in _songs)
                  ListTile(
                    leading: const Icon(Icons.music_note),
                    title: Text(f.title),
                    subtitle: Text(f.song == null
                        ? 'This file can\'t be read'
                        : [
                            '1=${prettyKey(f.song!.key)}',
                            f.song!.parnumation ? 'Parnumation' : 'Jianpu',
                            lyricsText(f.song!, 1).replaceAll('\n', ' ').replaceAll('_', '').replaceAll('-', '').trim(),
                          ].where((s) => s.isNotEmpty).join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    onTap: f.song == null ? null : () => _open(f.song!, f.file),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) => v == 'delete' ? _delete(f) : shareTyped(context, f.song!, v),
                      itemBuilder: (_) => [
                        if (f.song != null) ...const [
                          PopupMenuItem(value: 'pdf', child: Text('Share as PDF')),
                          PopupMenuItem(value: 'xml', child: Text('Share as MusicXML')),
                        ],
                        const PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ),
              ]),
      );
}

/// Send a typed song to another app. (Sharing the PDF to "Music Sheet" itself puts it in the
/// Scan tab, from where it goes to the Library like any other sheet.)
Future<void> shareTyped(BuildContext context, TypedSong song, String kind) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share_typed'));
    if (dir.existsSync()) dir.deleteSync(recursive: true); // only the last shared song is kept
    dir.createSync(recursive: true);
    final File f;
    if (kind == 'pdf') {
      final doc = pw.Document(title: song.title);
      for (final img in await songPages(song)) {
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        final pic = pw.MemoryImage(png!.buffer.asUint8List());
        doc.addPage(pw.Page(
            pageFormat: const PdfPageFormat(pageW, pageH),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Image(pic, fit: pw.BoxFit.fill)));
      }
      f = File(p.join(dir.path, '${safeName(song.title)}.pdf'));
      await f.writeAsBytes(await doc.save(), flush: true);
    } else {
      f = File(p.join(dir.path, '${safeName(song.title)}.musicxml'));
      await f.writeAsString(writeMusicXml(song), flush: true);
    }
    await SharePlus.instance.share(ShareParams(
      files: [
        XFile(f.path, mimeType: kind == 'pdf' ? 'application/pdf' : 'application/vnd.recordare.musicxml+xml')
      ],
      subject: song.title,
    ));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not share the song: $e')));
  }
}
