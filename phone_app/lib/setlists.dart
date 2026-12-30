// Song lists ("setlists"): ordered PDFs from the library, viewed one after another.
// Stored in Documents/MusicSheet/lists.json (survives an app uninstall; sync_phone.bat
// leaves it alone).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:uuid/uuid.dart';

import 'performance.dart';
import 'registrations.dart';
import 'storage.dart';

final listsFile = File('$rootPath/lists.json');

/// One pen / highlighter stroke. Points are normalised to the page (0..1), width is a
/// fraction of the page width, so ink stays in place at any zoom or screen size.
class Stroke {
  final int color;
  final double width;
  final bool highlighter;
  final List<Offset> points;

  /// A pinyin / zhuyin reading instead of a line: [points] = its middle, [width] = its font
  /// size. Always stored as pinyin (or what was typed) and shown as [readingStyle] says.
  final String? reading;
  final String char; // the character it belongs to

  /// Typed text instead of a line (same [points] and [width] as a reading).
  final String? text;
  final int turns; // the page was turned this much when it was written (keeps it upright)
  Stroke(this.color, this.width, this.highlighter, this.points, {this.reading, this.char = '', this.text, this.turns = 0});

  /// Written words (a reading or typed text): can be moved and changed.
  bool get isLabel => (reading != null || text != null) && points.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'c': color,
        'w': width,
        if (highlighter) 'h': true,
        if (reading != null) 'py': reading,
        if (char.isNotEmpty) 'ch': char,
        if (text != null) 'tx': text,
        if (turns != 0) 'r': turns,
        'p': [for (final o in points) ...[_r(o.dx), _r(o.dy)]],
      };
  static double _r(double v) => (v * 10000).roundToDouble() / 10000;
  static Stroke fromJson(Map<String, dynamic> j) {
    final p = (j['p'] as List).map((v) => (v as num).toDouble()).toList();
    return Stroke((j['c'] as num).toInt(), (j['w'] as num).toDouble(), j['h'] == true,
        [for (var i = 0; i + 1 < p.length; i += 2) Offset(p[i], p[i + 1])],
        reading: j['py'] as String?, char: '${j['ch'] ?? ''}', text: j['tx'] as String?, turns: ((j['r'] as num?) ?? 0).toInt() % 4);
  }
}

/// A jump button: a box on a page (fractions of the unrotated page, like ink) that jumps to
/// [toPage] of the song [toItem] (a SetItem id; '' = the same song) when tapped.
class Jump {
  int page;
  Rect box;
  String toItem;
  int toPage;
  Jump(this.page, this.box, this.toItem, this.toPage);

  Map<String, dynamic> toJson() => {
        'p': page,
        'b': [for (final v in [box.left, box.top, box.right, box.bottom]) Stroke._r(v)],
        if (toItem.isNotEmpty) 'to': toItem,
        'tp': toPage,
      };
  static Jump? fromJson(Map<String, dynamic> j) {
    try {
      final b = [for (final v in j['b'] as List) (v as num).toDouble()];
      return Jump((j['p'] as num).toInt(), Rect.fromLTRB(b[0], b[1], b[2], b[3]), '${j['to'] ?? ''}',
          (j['tp'] as num).toInt());
    } catch (_) {
      return null;
    }
  }
}

String shortId() => const Uuid().v4().substring(0, 8);

class SetItem {
  /// Stable id inside the list (performance screens and jumps point to it).
  final String id;

  /// Path relative to library/, e.g. "church-mandarin/聖言成了血肉.pdf".
  final String file;
  final String title;

  /// Drawings for this song in this list: page number (1-based) -> strokes.
  final Map<int, List<Stroke>> ink;

  /// Jump buttons for this song in this list only (song-wide ones are in sheet_marks.json).
  final List<Jump> jumps;
  SetItem(this.file, this.title, [Map<int, List<Stroke>>? ink, String? id, List<Jump>? jumps])
      : ink = ink ?? {},
        id = id ?? shortId(),
        jumps = jumps ?? [];

  File get pdf => libraryFile(file);
  String get fileName => file.split('/').last;
  bool get hasInk => ink.values.any((l) => l.isNotEmpty);

  Map<String, dynamic> toJson() => {
        'id': id,
        'file': file,
        'title': title,
        if (jumps.isNotEmpty) 'jumps': [for (final j in jumps) j.toJson()],
        if (hasInk)
          'ink': {
            for (final e in ink.entries)
              if (e.value.isNotEmpty) '${e.key}': [for (final s in e.value) s.toJson()]
          },
      };
  static SetItem fromJson(Map<String, dynamic> j) {
    final ink = <int, List<Stroke>>{};
    final raw = j['ink'];
    if (raw is Map) {
      raw.forEach((k, v) {
        final page = int.tryParse('$k');
        if (page != null && v is List) {
          ink[page] = [for (final s in v) Stroke.fromJson(Map<String, dynamic>.from(s))];
        }
      });
    }
    final id = j['id'] is String && (j['id'] as String).isNotEmpty ? j['id'] as String : null;
    final jumps = [
      for (final x in (j['jumps'] as List? ?? const []))
        if (x is Map) Jump.fromJson(Map<String, dynamic>.from(x))
    ].whereType<Jump>().toList();
    return SetItem('${j['file'] ?? ''}', '${j['title'] ?? ''}', ink, id, jumps);
  }
}

class SetList {
  final String id;
  String name;
  final List<SetItem> items;
  bool starred; // shown at the top of the Lists tab

  /// Saved performance screens ("hari H" layout); used by the viewer when [perfOn].
  Performance? perf;
  bool perfOn;
  SetList(this.id, this.name, this.items, {this.starred = false, this.perf, this.perfOn = false});

  SetItem? itemById(String id) => items.where((i) => i.id == id).firstOrNull;

  static SetList create(String name) => SetList(const Uuid().v4(), name, []);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (starred) 'starred': true,
        'items': [for (final i in items) i.toJson()],
        if (perf != null && perf!.screens.isNotEmpty) 'perf': perf!.toJson(),
        if (perfOn) 'perf_on': true,
      };
  static SetList fromJson(Map<String, dynamic> j) => SetList(
        '${j['id']}',
        '${j['name'] ?? ''}',
        [for (final i in (j['items'] as List? ?? [])) SetItem.fromJson(Map<String, dynamic>.from(i))],
        starred: j['starred'] == true,
        perf: j['perf'] is Map ? Performance.fromJson(Map<String, dynamic>.from(j['perf'])) : null,
        perfOn: j['perf_on'] == true,
      );
}

Future<List<SetList>> loadLists() async {
  try {
    if (!await listsFile.exists()) return [];
    final j = jsonDecode(await listsFile.readAsString());
    return [for (final l in (j['lists'] as List)) SetList.fromJson(Map<String, dynamic>.from(l))];
  } catch (_) {
    return [];
  }
}

Future<void> saveLists(List<SetList> lists) async {
  final tmp = File('${listsFile.path}.tmp');
  await tmp.writeAsString(
      jsonEncode({'lists': [for (final l in lists) l.toJson()]}),
      flush: true);
  await tmp.rename(listsFile.path);
}

// ---------------------------------------------------------------- viewer preferences

/// light / dark / sepia: how sheets are shown in the viewer (dark also darkens the app).
final colorMode = ValueNotifier<String>('light');
final twoPages = ValueNotifier<bool>(false);

/// pinyin / zhuyin: how the readings on the pages are shown.
final readingStyle = ValueNotifier<String>('pinyin');
final _prefsFile = File('$rootPath/app_settings.json');

Future<void> loadPrefs() async {
  try {
    if (!await _prefsFile.exists()) return;
    final j = jsonDecode(await _prefsFile.readAsString()) as Map<String, dynamic>;
    final m = '${j['color_mode'] ?? 'light'}';
    colorMode.value = const ['light', 'dark', 'sepia'].contains(m) ? m : 'light';
    twoPages.value = j['two_pages'] == true;
    readingStyle.value = j['reading_style'] == 'zhuyin' ? 'zhuyin' : 'pinyin';
    final o = '${j['organ'] ?? 'caen'}';
    currentOrgan.value = const ['caen', 'friesach', 'moseley'].contains(o) ? o : 'caen';
  } catch (_) {}
}

Future<void> savePrefs() async {
  try {
    await _prefsFile.writeAsString(jsonEncode({
      'color_mode': colorMode.value,
      'two_pages': twoPages.value,
      'organ': currentOrgan.value,
      'reading_style': readingStyle.value,
    }));
  } catch (_) {}
}
