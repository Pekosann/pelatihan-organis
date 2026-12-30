// Files on the phone, shared with the PC through sync_phone.bat (adb):
//   /sdcard/Documents/MusicSheet/outbox/<id>/song.pdf + song.json   -> PC
//   /sdcard/Documents/MusicSheet/library/...                          <- PC (sheets, lyrics/)
//   /sdcard/Documents/MusicSheet/catalog.json                         <- PC
//   /sdcard/Documents/MusicSheet/.work/                               scans in progress
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' show PdfDocument, pdfrxFlutterInitialize;
import 'package:permission_handler/permission_handler.dart';

import 'analysis.dart';
import 'models.dart';

const rootPath = '/storage/emulated/0/Documents/MusicSheet';
final rootDir = Directory(rootPath);
final outboxDir = Directory('$rootPath/outbox');
final libraryDir = Directory('$rootPath/library');
final workDir = Directory('$rootPath/.work');
final catalogFile = File('$rootPath/catalog.json');
final batchFile = File('$rootPath/.work/batch.json');

/// "All files access" is needed so the app can read what the PC pushes over USB.
Future<bool> hasStoragePermission() async =>
    await Permission.manageExternalStorage.isGranted || await Permission.storage.isGranted;

Future<bool> requestStoragePermission() async {
  if (await hasStoragePermission()) return true;
  final manage = await Permission.manageExternalStorage.request();
  if (manage.isGranted) return true;
  return (await Permission.storage.request()).isGranted; // Android 10 and older
}

Future<void> ensureDirs() async {
  for (final d in [outboxDir, libraryDir, workDir]) {
    await d.create(recursive: true);
  }
}

// ---------------------------------------------------------------- catalog from the PC

class CatalogSong {
  final String n, title, pinyin, lyrics;
  final List<String> files;
  final Map<String, String> fields;
  CatalogSong(this.n, this.title, this.pinyin, this.files, this.lyrics, this.fields);

  String get language => fields['Language'] ?? '';
  String get folder => files.isEmpty ? '' : files.first.split('/').first;
}

class Catalog {
  final List<CatalogSong> songs;
  final List<String> folders;
  final List<String> ignoreText;
  final String generated;
  Catalog(this.songs, this.folders, this.ignoreText, this.generated);

  static Catalog empty() => Catalog([], [
        'church-mandarin', 'church-english', 'church-indonesian', 'church-latin',
        'church-other', 'Pop', 'classic'
      ], defaultIgnoreText, '');
}

Future<Catalog> loadCatalog() async {
  try {
    if (!await catalogFile.exists()) return Catalog.empty();
    final j = jsonDecode(await catalogFile.readAsString()) as Map<String, dynamic>;
    final songs = (j['songs'] as List).map((s) {
      final m = Map<String, dynamic>.from(s);
      return CatalogSong(
        '${m['n']}',
        m['title'] ?? '',
        m['pinyin'] ?? '',
        List<String>.from(m['files'] ?? []),
        m['lyrics'] ?? '',
        Map<String, String>.from((m['fields'] ?? {}).map((k, v) => MapEntry('$k', '$v'))),
      );
    }).toList();
    final ignore = List<String>.from(j['ignore_text'] ?? defaultIgnoreText);
    return Catalog(songs, List<String>.from(j['folders'] ?? Catalog.empty().folders),
        ignore.isEmpty ? defaultIgnoreText : ignore, j['generated'] ?? '');
  } catch (_) {
    return Catalog.empty();
  }
}

File libraryFile(String relPath) => File(p.join(libraryDir.path, relPath));

// ---------------------------------------------------------------- batch (survives restarts)

Future<List<SongDraft>> loadBatch() async {
  try {
    if (!await batchFile.exists()) return [];
    final j = jsonDecode(await batchFile.readAsString()) as List;
    return j.map((s) => SongDraft.fromJson(Map<String, dynamic>.from(s)))
        .where((s) => s.pages.every((pg) => File(pg.imagePath).existsSync()))
        .toList();
  } catch (_) {
    return [];
  }
}

Future<void> saveBatch(List<SongDraft> songs) async {
  await workDir.create(recursive: true);
  final tmp = File('${batchFile.path}.tmp');
  await tmp.writeAsString(jsonEncode(songs.map((s) => s.toJson()).toList()));
  await tmp.rename(batchFile.path);
}

/// Copy a scanned image into .work so it survives until the song is saved.
/// Formats the PDF library can't read (HEIF/HEIC iPhone photos, AVIF...) are converted to JPEG
/// with Android's own decoder, which also applies the photo's rotation.
Future<String> keepImage(String src, String id) async {
  await workDir.create(recursive: true);
  final bytes = await File(src).readAsBytes();
  try {
    pw.MemoryImage(bytes); // throws "Unable to guess the image type" for unsupported formats
  } catch (_) {
    final dest = p.join(workDir.path, '$id.jpg');
    await File(dest).writeAsBytes(await _toJpeg(bytes), flush: true);
    return dest;
  }
  final ext = p.extension(src).isEmpty ? '.jpg' : p.extension(src);
  final dest = p.join(workDir.path, '$id$ext');
  await File(src).copy(dest);
  return dest;
}

Future<List<int>> _toJpeg(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes); // fails only if Android can't read it either
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  var pic = im.Image.fromBytes(
      width: img.width, height: img.height, bytes: rgba!.buffer, numChannels: 4, order: im.ChannelOrder.rgba);
  img.dispose();
  codec.dispose();
  const maxSide = 3000; // plenty for a sheet page, keeps the PDF small
  if (pic.width > maxSide || pic.height > maxSide) {
    pic = pic.width >= pic.height ? im.copyResize(pic, width: maxSide) : im.copyResize(pic, height: maxSide);
  }
  return im.encodeJpg(pic.convert(numChannels: 3), quality: 88);
}

/// Every page of a PDF (e.g. received on WhatsApp) as a JPEG in .work, like scanned pages.
/// The long side is rendered at 2400 px (about 200 dpi on A4: sharp, small files).
Future<List<String>> pdfToImages(String pdfPath, String Function() newId,
    {void Function(int done, int total)? progress}) async {
  await workDir.create(recursive: true);
  pdfrxFlutterInitialize();
  final doc = await PdfDocument.openFile(pdfPath);
  final out = <String>[];
  try {
    for (var i = 0; i < doc.pages.length; i++) {
      progress?.call(i, doc.pages.length);
      final pg = doc.pages[i];
      const longSide = 2400.0;
      final k = longSide / (pg.width > pg.height ? pg.width : pg.height);
      final w = (pg.width * k).round(), h = (pg.height * k).round();
      final img = await pg.render(
          width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xFFFFFFFF);
      if (img == null) continue;
      final jpg = await compute(_bgraToJpeg, (img.pixels, img.width, img.height));
      img.dispose();
      final dest = p.join(workDir.path, '${newId()}.jpg');
      await File(dest).writeAsBytes(jpg, flush: true);
      out.add(dest);
    }
  } finally {
    await doc.dispose();
  }
  return out;
}

Uint8List _bgraToJpeg((Uint8List, int, int) a) {
  final pic = im.Image.fromBytes(
      width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: im.ChannelOrder.bgra);
  return im.encodeJpg(pic.convert(numChannels: 3), quality: 88);
}

/// Rotate a scanned picture by [turns] quarter turns clockwise, then crop it to [crop]
/// (fractions of the rotated picture: left, top, right, bottom). Writes a new JPEG.
Future<String> editImage(String src, int turns, List<double> crop, String id) async {
  final bytes = await File(src).readAsBytes();
  final jpg = await compute(_editJpeg, (bytes, turns, crop));
  final dest = p.join(workDir.path, '$id.jpg');
  await File(dest).writeAsBytes(jpg, flush: true);
  return dest;
}

Uint8List _editJpeg((Uint8List, int, List<double>) a) {
  var pic = im.decodeImage(a.$1);
  if (pic == null) throw Exception('Could not read the picture');
  pic = im.bakeOrientation(pic);
  if (a.$2 % 4 != 0) pic = im.copyRotate(pic, angle: 90 * (a.$2 % 4));
  final c = a.$3;
  final x = (c[0] * pic.width).round(), y = (c[1] * pic.height).round();
  final w = ((c[2] - c[0]) * pic.width).round(), h = ((c[3] - c[1]) * pic.height).round();
  if (x > 0 || y > 0 || w < pic.width || h < pic.height) {
    pic = im.copyCrop(pic, x: x, y: y, width: w.clamp(1, pic.width - x), height: h.clamp(1, pic.height - y));
  }
  return im.encodeJpg(pic.numChannels == 3 ? pic : pic.convert(numChannels: 3), quality: 90);
}

// ---------------------------------------------------------------- outbox

/// One PDF page per image, A4 width (595 pt) like the PC sorter.
Future<List<int>> buildPdf(SongDraft song) async {
  final doc = pw.Document();
  for (final pg in song.pages) {
    final img = pw.MemoryImage(await File(pg.imagePath).readAsBytes());
    final w = (img.width ?? pg.width.toInt()).toDouble();
    final h = (img.height ?? pg.height.toInt()).toDouble();
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(595, 595 * h / w),
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Image(img, fit: pw.BoxFit.fill),
    ));
  }
  return doc.save();
}

/// Writes `outbox/<id>/song.pdf` then song.json (the PC only imports when both exist).
Future<void> saveToOutbox(SongDraft song) async {
  final dir = Directory(p.join(outboxDir.path, song.id));
  await dir.create(recursive: true);
  final pdf = File(p.join(dir.path, 'song.pdf.part'));
  await pdf.writeAsBytes(await buildPdf(song), flush: true);
  await pdf.rename(p.join(dir.path, 'song.pdf'));
  final meta = {
    'id': song.id,
    'created': DateTime.now().toIso8601String(),
    'title_original': song.titleOriginal.trim(),
    'title_english': song.titleEnglish.trim(),
    'language': song.language,
    'category': song.category,
    'folder': song.folder,
    'composer': song.composer.trim(),
    'arrangement': song.arrangement.trim(),
    'pages': song.pages.length,
    'lyrics': song.lyrics,
    'app_version': 1,
  };
  await File(p.join(dir.path, 'song.json')).writeAsString(jsonEncode(meta), flush: true);
  for (final pg in song.pages) {
    try {
      await File(pg.imagePath).delete();
    } catch (_) {}
  }
}

class OutboxSong {
  final String id, title;
  final int pages;
  OutboxSong(this.id, this.title, this.pages);
}

Future<List<OutboxSong>> listOutbox() async {
  final out = <OutboxSong>[];
  if (!await outboxDir.exists()) return out;
  await for (final d in outboxDir.list()) {
    final f = File(p.join(d.path, 'song.json'));
    if (d is Directory && await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString());
        final t = [j['title_original'], j['title_english']].where((x) => (x ?? '').toString().isNotEmpty).join(' / ');
        out.add(OutboxSong(p.basename(d.path), t, j['pages'] ?? 0));
      } catch (_) {}
    }
  }
  return out;
}
