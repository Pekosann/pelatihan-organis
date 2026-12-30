// Typed songs on the tablet: one MusicXML file per song in Documents/MusicSheet/typed/,
// named after the title. sync_phone.bat copies them to phone_backup\typed\ on the PC.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'typed_song.dart';
import 'typed_xml.dart';

Directory typedDir = Directory('/storage/emulated/0/Documents/MusicSheet/typed');

class TypedFile {
  final File file;
  final TypedSong? song; // null = unreadable
  final DateTime changed;
  TypedFile(this.file, this.song, this.changed);
  String get title => song?.title.isNotEmpty ?? false ? song!.title : p.basenameWithoutExtension(file.path);
}

Future<List<TypedFile>> loadTyped() async {
  final out = <TypedFile>[];
  if (!await typedDir.exists()) return out;
  await for (final f in typedDir.list()) {
    if (f is! File || p.extension(f.path).toLowerCase() != '.musicxml') continue;
    TypedSong? song;
    try {
      song = readMusicXml(await f.readAsString()).song;
    } catch (_) {}
    out.add(TypedFile(f, song, await f.lastModified()));
  }
  out.sort((a, b) => b.changed.compareTo(a.changed));
  return out;
}

String safeName(String title) {
  var s = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAll(RegExp(r'^\.+|\.+$'), '').trim();
  if (s.length > 60) s = s.substring(0, 60).trim(); // Android: 255 bytes, 3 per Chinese character
  return s.isEmpty ? 'Untitled' : s;
}

/// Write [song]; [old] is the file it was in. A new title gives the file a new name, never the
/// name of another song. Returns the file it is in now.
Future<File> saveTyped(TypedSong song, File? old) async {
  await typedDir.create(recursive: true);
  final name = safeName(song.title);
  File file;
  final oldName = old == null ? null : p.basenameWithoutExtension(old.path).replaceFirst(RegExp(r' \(\d+\)$'), '');
  if (old != null && (oldName == name || p.basenameWithoutExtension(old.path) == name)) {
    file = old;
  } else {
    file = File(p.join(typedDir.path, '$name.musicxml'));
    for (var n = 2; await file.exists(); n++) {
      file = File(p.join(typedDir.path, '$name ($n).musicxml'));
    }
  }
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(writeMusicXml(song), flush: true);
  await tmp.rename(file.path);
  if (old != null && old.path != file.path && await old.exists()) await old.delete();
  return file;
}
