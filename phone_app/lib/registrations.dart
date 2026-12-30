// Organ registrations (written down only; the combinations themselves are saved in Hauptwerk).
//
// - General registrations ("overall"): Documents/MusicSheet/registrations.json
//     {"general": [registration, ...]}
//   reusable by any song, e.g. "Fonds 8" = Hauptwerk combination 12 on Caen.
// - Registration marks: blue boxes on a song's page (stored with the sheet in sheet_marks.json,
//   so they show in every list). Each shows the number / label you type (e.g. the Hauptwerk
//   combination number), in a font size you choose, and holds the stops of that passage -
//   its own, or a link to a general registration.
// Only the marks of the organ chosen in the viewer menu are shown.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'setlists.dart';
import 'storage.dart';

final _genFile = File('$rootPath/registrations.json');

/// The organ being played: only its registration marks are shown (app_settings.json).
final currentOrgan = ValueNotifier<String>('caen');

class Registration {
  final String id;
  String organ;
  String name; // e.g. "Fonds 8", "Grand chœur"
  String number; // the combination number in Hauptwerk, or any short label
  List<String> stops; // "Division/Stop"
  String note;
  Registration(this.id, this.organ, {this.name = '', this.number = '', List<String>? stops, this.note = ''})
      : stops = stops ?? [];

  Registration copy() => Registration(id, organ, name: name, number: number, stops: List.of(stops), note: note);

  Map<String, dynamic> toJson() => {
        'id': id,
        'organ': organ,
        if (name.isNotEmpty) 'name': name,
        if (number.isNotEmpty) 'number': number,
        if (stops.isNotEmpty) 'stops': stops,
        if (note.isNotEmpty) 'note': note,
      };
  static Registration fromJson(Map<String, dynamic> j) => Registration(
        '${j['id'] ?? shortId()}',
        '${j['organ'] ?? 'caen'}',
        name: '${j['name'] ?? ''}',
        number: '${j['number'] ?? ''}',
        stops: [for (final s in (j['stops'] as List? ?? const [])) '$s'],
        note: '${j['note'] ?? ''}',
      );
}

/// A blue box on a page: [reg] holds its own registration; when [general] is set, the general
/// registration with that id is used instead (editing it changes every mark linked to it).
class RegMark {
  int page;
  Rect box; // fractions of the unrotated page, like ink
  double font; // label size as a fraction of the page width
  Registration reg;
  String general;
  RegMark(this.page, this.box, this.reg, {this.font = 0.03, this.general = ''});

  Map<String, dynamic> toJson() => {
        'p': page,
        'b': [for (final v in [box.left, box.top, box.right, box.bottom]) (v * 10000).roundToDouble() / 10000],
        'f': (font * 10000).roundToDouble() / 10000,
        'reg': reg.toJson(),
        if (general.isNotEmpty) 'g': general,
      };
  static RegMark? fromJson(Map<String, dynamic> j) {
    try {
      final b = [for (final v in j['b'] as List) (v as num).toDouble()];
      return RegMark((j['p'] as num).toInt(), Rect.fromLTRB(b[0], b[1], b[2], b[3]),
          Registration.fromJson(Map<String, dynamic>.from(j['reg'] as Map)),
          font: ((j['f'] as num?) ?? 0.03).toDouble().clamp(0.008, 0.2), general: '${j['g'] ?? ''}');
    } catch (_) {
      return null;
    }
  }
}

class GeneralRegs {
  final List<Registration> all;
  GeneralRegs(this.all);

  Registration? byId(String id) => id.isEmpty ? null : all.where((r) => r.id == id).firstOrNull;
  List<Registration> of(String organ) => all.where((r) => r.organ == organ).toList();

  static Future<GeneralRegs> load() async {
    try {
      if (await _genFile.exists()) {
        final j = jsonDecode(await _genFile.readAsString()) as Map<String, dynamic>;
        return GeneralRegs([
          for (final r in (j['general'] as List? ?? const []))
            if (r is Map) Registration.fromJson(Map<String, dynamic>.from(r))
        ]);
      }
    } catch (_) {}
    return GeneralRegs([]);
  }

  Future<void> save() async {
    final tmp = File('${_genFile.path}.tmp');
    await tmp.writeAsString(jsonEncode({'general': [for (final r in all) r.toJson()]}), flush: true);
    await tmp.rename(_genFile.path);
  }
}

/// What a mark shows: its general registration if linked (and still there), else its own.
Registration effectiveReg(RegMark m, GeneralRegs g) => g.byId(m.general) ?? m.reg;
