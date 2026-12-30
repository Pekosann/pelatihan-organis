// How a library sheet's pages are shown in the in-app viewer: rotated, cropped, copied.
// Stored per PDF in Documents/MusicSheet/page_layout.json (backed up to the PC's
// phone_backup\ at every sync), so it applies in every list and in the Library viewer.
// The PDF itself is never changed.
//
//   {"church-mandarin/x.pdf": [{"p":1,"r":1,"c":[0,0,0.5,1]}, {"p":1,"r":1,"c":[0.5,0,1,1]}, ...]}
//
// p = page number (1-based), r = quarter turns clockwise, c = crop [left, top, right, bottom]
// as fractions of the ROTATED page. A sheet without an entry shows every page once, as is.
// Drawings stay keyed by page number in unrotated page coordinates, so two copies of one
// page (left half / right half) each show their part of the ink.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'storage.dart';

final _layoutFile = File('$rootPath/page_layout.json');

class SheetPage {
  final int page;
  final int turns; // 0..3, clockwise
  final Rect crop; // fractions of the rotated page
  const SheetPage(this.page, [this.turns = 0, this.crop = full]);

  static const full = Rect.fromLTRB(0, 0, 1, 1);
  bool get isPlain => turns == 0 && crop == full;

  SheetPage copyWith({int? turns, Rect? crop}) => SheetPage(page, turns ?? this.turns, crop ?? this.crop);

  /// Width / height as shown, for a page whose unrotated width / height is [aspect].
  double shownAspect(double aspect) {
    final a = turns.isOdd ? 1 / aspect : aspect;
    return a * crop.width / crop.height;
  }

  Map<String, dynamic> toJson() => {
        'p': page,
        if (turns != 0) 'r': turns,
        if (crop != full) 'c': [for (final v in [crop.left, crop.top, crop.right, crop.bottom]) _r(v)],
      };
  static double _r(double v) => (v * 10000).roundToDouble() / 10000;

  static SheetPage fromJson(Map<String, dynamic> j) {
    final c = j['c'];
    var crop = full;
    if (c is List && c.length == 4) {
      final v = [for (final x in c) ((x as num).toDouble()).clamp(0.0, 1.0)];
      if (v[2] - v[0] > 0.02 && v[3] - v[1] > 0.02) crop = Rect.fromLTRB(v[0], v[1], v[2], v[3]);
    }
    return SheetPage((j['p'] as num).toInt(), ((j['r'] as num?) ?? 0).toInt() % 4, crop);
  }
}

/// A crop rectangle after the page is turned a further quarter turn clockwise (+1) or
/// anticlockwise (-1), so the same part of the music stays selected.
Rect rotateCrop(Rect c, int delta) {
  if (delta % 4 == 1) return Rect.fromLTRB(1 - c.bottom, c.left, 1 - c.top, c.right);
  if (delta % 4 == 3) return Rect.fromLTRB(c.top, 1 - c.right, c.bottom, 1 - c.left);
  if (delta % 4 == 2) return Rect.fromLTRB(1 - c.right, 1 - c.bottom, 1 - c.left, 1 - c.top);
  return c;
}

class PageLayouts {
  final Map<String, List<SheetPage>> _byFile;
  PageLayouts._(this._byFile);

  /// The views of [file] (relative to library/) with [pageCount] pages. Views of pages that
  /// no longer exist (the PDF was replaced on the PC) are dropped; if nothing is left, the
  /// default (every page once) is used.
  List<SheetPage> viewsOf(String file, int pageCount) {
    final saved = [for (final v in _byFile[file] ?? const <SheetPage>[]) if (v.page >= 1 && v.page <= pageCount) v];
    if (saved.isNotEmpty) return saved;
    return [for (var p = 1; p <= pageCount; p++) SheetPage(p)];
  }

  bool hasLayout(String file) => _byFile.containsKey(file);

  void set(String file, List<SheetPage> views, int pageCount) {
    final plain = views.length == pageCount &&
        [for (var i = 0; i < views.length; i++) views[i].page == i + 1 && views[i].isPlain].every((b) => b);
    if (plain) {
      _byFile.remove(file);
    } else {
      _byFile[file] = List.of(views);
    }
  }

  static Future<PageLayouts> load() async {
    final m = <String, List<SheetPage>>{};
    try {
      if (await _layoutFile.exists()) {
        final j = jsonDecode(await _layoutFile.readAsString()) as Map<String, dynamic>;
        j.forEach((k, v) {
          if (v is List) {
            m[k] = [for (final x in v) SheetPage.fromJson(Map<String, dynamic>.from(x))];
          }
        });
      }
    } catch (_) {}
    return PageLayouts._(m);
  }

  Future<void> save() async {
    final tmp = File('${_layoutFile.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      for (final e in _byFile.entries) e.key: [for (final v in e.value) v.toJson()]
    }), flush: true);
    await tmp.rename(_layoutFile.path);
  }
}
