// Drawings and jump buttons that belong to a sheet itself (not to one list): shown for that
// PDF in every list, in performance mode and in the Library viewer.
// Stored in Documents/MusicSheet/sheet_marks.json (backed up to the PC's phone_backup\ at
// every sync):
//
//   {"church-mandarin/x.pdf": {"ink": {"1": [stroke, ...]}, "jumps": [jump, ...], "regs": [mark, ...]}}
//
// Strokes and jumps use the same format as lists.json (fractions of the unrotated page).
// A list's drawings get here with "Save drawings to this song" (moved, not copied).
import 'dart:convert';
import 'dart:io';

import 'registrations.dart';
import 'setlists.dart';
import 'storage.dart';

final _marksFile = File('$rootPath/sheet_marks.json');

class SheetMarks {
  final Map<String, Map<int, List<Stroke>>> ink = {};
  final Map<String, List<Jump>> jumps = {};
  final Map<String, List<RegMark>> regs = {}; // organ registration marks (registrations.dart)

  List<Stroke> inkOf(String file, int page) => ink.putIfAbsent(file, () => {}).putIfAbsent(page, () => []);
  List<Stroke> peekInk(String file, int page) => ink[file]?[page] ?? const [];
  List<Jump> jumpsOf(String file) => jumps.putIfAbsent(file, () => []);
  List<RegMark> regsOf(String file) => regs.putIfAbsent(file, () => []);
  bool hasInk(String file) => ink[file]?.values.any((l) => l.isNotEmpty) ?? false;

  /// Moves every stroke of [item] (a list's drawings) onto the sheet itself.
  void takeInkFrom(SetItem item) {
    item.ink.forEach((page, strokes) => inkOf(item.file, page).addAll(strokes));
    item.ink.clear();
  }

  static Future<SheetMarks> load() async {
    final m = SheetMarks();
    try {
      if (!await _marksFile.exists()) return m;
      final j = jsonDecode(await _marksFile.readAsString()) as Map<String, dynamic>;
      j.forEach((file, v) {
        if (v is! Map) return;
        final raw = v['ink'];
        if (raw is Map) {
          raw.forEach((k, list) {
            final page = int.tryParse('$k');
            if (page != null && list is List) {
              m.inkOf(file, page).addAll([for (final s in list) Stroke.fromJson(Map<String, dynamic>.from(s))]);
            }
          });
        }
        final js = v['jumps'];
        if (js is List) {
          m.jumpsOf(file).addAll(
              [for (final x in js) if (x is Map) Jump.fromJson(Map<String, dynamic>.from(x))].whereType<Jump>());
        }
        final rs = v['regs'];
        if (rs is List) {
          m.regsOf(file).addAll(
              [for (final x in rs) if (x is Map) RegMark.fromJson(Map<String, dynamic>.from(x))].whereType<RegMark>());
        }
      });
    } catch (_) {}
    return m;
  }

  Future<void> save() async {
    final out = <String, dynamic>{};
    for (final file in {...ink.keys, ...jumps.keys, ...regs.keys}) {
      final pages = {
        for (final e in (ink[file] ?? const <int, List<Stroke>>{}).entries)
          if (e.value.isNotEmpty) '${e.key}': [for (final s in e.value) s.toJson()]
      };
      final js = jumps[file] ?? const <Jump>[];
      final rs = regs[file] ?? const <RegMark>[];
      if (pages.isEmpty && js.isEmpty && rs.isEmpty) continue;
      out[file] = {
        if (pages.isNotEmpty) 'ink': pages,
        if (js.isNotEmpty) 'jumps': [for (final x in js) x.toJson()],
        if (rs.isNotEmpty) 'regs': [for (final x in rs) x.toJson()],
      };
    }
    final tmp = File('${_marksFile.path}.tmp');
    await tmp.writeAsString(jsonEncode(out), flush: true);
    await tmp.rename(_marksFile.path);
  }
}
