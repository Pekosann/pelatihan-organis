// Typed songs <-> MusicXML (.musicxml), so they open in MuseScore and other programs too.
// Measures are exactly the typed bars. The <time> of a measure is worked out from what is in it
// and hidden (print-object="no"): programs need it, but the typist never has to choose one.
// Pure Dart (tested in rule_tests/test/typed_xml_test.dart).
import 'package:xml/xml.dart';

import 'typed_song.dart';

const _types = ['quarter', 'eighth', '16th', '32nd'];

/// How a length is typed: one beat + holds, longest first.
List<int> _levelsOf(int ticks) {
  final out = <int>[];
  for (var l = 0; l < 4; l++) {
    while (ticks >= quarter >> l) {
      out.add(l);
      ticks -= quarter >> l;
    }
  }
  return out;
}

/// MusicXML type + dots of a length, if one written note can show it.
(String, int)? _typeOf(int ticks) => const {
      96: ('whole', 0), 144: ('whole', 1), 48: ('half', 0), 72: ('half', 1), //
      24: ('quarter', 0), 36: ('quarter', 1), 12: ('eighth', 0), 18: ('eighth', 1),
      6: ('16th', 0), 9: ('16th', 1), 3: ('32nd', 0),
    }[ticks];

// ---------------------------------------------------------------- chords

const _kinds = [
  ('maj13', 'major-13th'), ('maj9', 'major-ninth'), ('maj7', 'major-seventh'), ('maj', 'major'), //
  ('m7b5', 'half-diminished'), ('mmaj7', 'major-minor'), ('m11', 'minor-11th'), ('m9', 'minor-ninth'),
  ('m7', 'minor-seventh'), ('m6', 'minor-sixth'), ('m', 'minor'), ('dim7', 'diminished-seventh'),
  ('dim', 'diminished'), ('aug7', 'augmented-seventh'), ('aug', 'augmented'), ('+', 'augmented'),
  ('7sus4', 'suspended-fourth'), ('sus4', 'suspended-fourth'), ('sus2', 'suspended-second'),
  ('sus', 'suspended-fourth'), ('13', 'dominant-13th'), ('11', 'dominant-11th'), ('9', 'dominant-ninth'),
  ('7', 'dominant'), ('6', 'major-sixth'), ('5', 'power'),
];
final _chord = RegExp(r'^([A-Ga-g])([#b]?)([^/]*)(?:/([A-Ga-g])([#b]?))?$');

/// Is this a chord name we understand (C, F#m7, Bb/D...)?
bool isChord(String s) => _chord.hasMatch(s);

void _harmony(XmlBuilder x, String chord, int offset) {
  if (chord.endsWith('/')) chord = chord.substring(0, chord.length - 1); // bass not chosen yet
  final m = _chord.firstMatch(chord);
  if (m == null) return;
  final quality = m[3]!;
  var kind = quality.isEmpty || quality.startsWith('add') ? 'major' : 'other';
  var rest = quality;
  for (final (t, k) in _kinds) {
    if (quality.startsWith(t)) {
      kind = k;
      rest = quality.substring(t.length);
      break;
    }
  }
  int alter(String? a) => a == '#' ? 1 : a == 'b' ? -1 : 0;
  x.element('harmony', nest: () {
    x.element('root', nest: () {
      x.element('root-step', nest: m[1]!.toUpperCase());
      if (alter(m[2]) != 0) x.element('root-alter', nest: '${alter(m[2])}');
    });
    x.element('kind', attributes: {'text': quality}, nest: kind);
    if (m[4] != null) {
      x.element('bass', nest: () {
        x.element('bass-step', nest: m[4]!.toUpperCase());
        if (alter(m[5]) != 0) x.element('bass-alter', nest: '${alter(m[5])}');
      });
    }
    final add = RegExp(r'add(\d+)').firstMatch(rest);
    if (add != null) {
      x.element('degree', nest: () {
        x.element('degree-value', nest: add[1]!);
        x.element('degree-alter', nest: '0');
        x.element('degree-type', nest: 'add');
      });
    }
    if (offset != 0) x.element('offset', nest: '$offset');
  });
}

String _readChord(XmlElement h) {
  String name(String part) {
    final step = _text(h, [part, '$part-step']);
    final a = num.tryParse(_text(h, [part, '$part-alter']) ?? '')?.round() ?? 0;
    return step == null ? '' : '$step${a > 0 ? '#' : a < 0 ? 'b' : ''}';
  }

  final root = name('root');
  if (root.isEmpty) return '';
  final kind = h.getElement('kind');
  var q = kind?.getAttribute('text');
  if (q == null) {
    q = '';
    for (final (t, k) in _kinds) {
      if (k == kind?.innerText.trim() && k != 'major') {
        q = t;
        break;
      }
    }
  }
  final bass = name('bass');
  final c = '$root$q${bass.isEmpty ? '' : '/$bass'}'.replaceAll(' ', '');
  return isChord(c) ? c : root;
}

String? _text(XmlElement e, List<String> path) {
  XmlElement? at = e;
  for (final p in path) {
    at = at?.getElement(p);
  }
  return at?.innerText.trim();
}

// ---------------------------------------------------------------- writing

class _Measure {
  Bar? left, right;
  int leftAt = 0; // the left bar comes before events[leftAt] (after a "Reff:" for example)
  final events = <int>[];
}

List<_Measure> _measures(List<Ev> ev) {
  final out = <_Measure>[];
  var cur = _Measure();
  var content = false; // cur has notes, texts or new lines
  for (var i = 0; i < ev.length; i++) {
    final e = ev[i];
    if (e.kind != Kind.bar) {
      cur.events.add(i);
      content = content || e.timed;
      continue;
    }
    if (content && e.bar != Bar.open) {
      cur.right = e.bar;
      out.add(cur);
      cur = _Measure();
    } else if (content) {
      out.add(cur); // "|:" straight after a note: no bar on the left side
      cur = _Measure()..left = Bar.open;
    } else if (cur.left == Bar.open && e.bar != Bar.open && out.isNotEmpty && out.last.right == null) {
      cur.left = null; // bars left side by side when the notes between them were deleted
      out.last.right = e.bar;
    } else {
      cur
        ..left = e.bar
        ..leftAt = cur.events.length;
    }
    content = false;
  }
  if (cur.events.isNotEmpty || cur.left != null || out.isEmpty) out.add(cur);
  return out;
}

String writeMusicXml(TypedSong song) {
  final ev = song.events;
  final x = XmlBuilder();
  x.processing('xml', 'version="1.0" encoding="UTF-8"');
  x.doctype('score-partwise',
      publicId: '-//Recordare//DTD MusicXML 4.0 Partwise//EN',
      systemId: 'http://www.musicxml.org/dtds/partwise.dtd');

  // slurs: first note of a joined run -> last note of it
  final slurStart = <int>{}, slurStop = <int>{};
  int? open, prev;
  for (var i = 0; i <= ev.length; i++) {
    if (i < ev.length && !(ev[i].kind == Kind.note || ev[i].kind == Kind.rest)) continue;
    final isNote = i < ev.length && ev[i].kind == Kind.note;
    if (open != null && (!isNote || !ev[i].join)) {
      final stop = isNote ? i : prev!;
      if (stop != open) {
        slurStart.add(open);
        slurStop.add(stop);
      }
      open = null;
    } else if (open == null && isNote && ev[i].join) {
      open = i;
    }
    if (isNote) prev = i;
  }
  final triplets = tripletGroups(ev);
  final tripletEnds = triplets.values.toSet();

  // does the note at i go on after index j (is the next timed event a hold)?
  bool heldAfter(int j) {
    for (var k = j + 1; k < ev.length; k++) {
      if (ev[k].timed) return ev[k].kind == Kind.hold;
    }
    return false;
  }

  void barline(String where, Bar? b) {
    if (where == 'left' && b == null) return;
    if (where == 'right' && b == Bar.single) return;
    x.element('barline', attributes: {'location': where}, nest: () {
      x.element('bar-style',
          nest: switch (b) {
            null => 'none',
            Bar.single => 'regular',
            Bar.double => 'light-light',
            Bar.end => 'light-heavy',
            Bar.open => 'heavy-light',
            Bar.close => 'light-heavy',
          });
      if (b == Bar.open) x.element('repeat', attributes: {'direction': 'forward'});
      if (b == Bar.close) x.element('repeat', attributes: {'direction': 'backward'});
    });
  }

  void field(String name, String value) {
    if (value.isNotEmpty) x.element('miscellaneous-field', attributes: {'name': name}, nest: value);
  }

  x.element('score-partwise', attributes: {'version': '4.0'}, nest: () {
    x.element('work', nest: () => x.element('work-title', nest: song.title));
    x.element('identification', nest: () {
      if (song.composer.isNotEmpty) {
        x.element('creator', attributes: {'type': 'composer'}, nest: song.composer);
      }
      x.element('encoding', nest: () => x.element('software', nest: 'Music Sheet'));
      x.element('miscellaneous', nest: () {
        field('music-sheet-style', song.parnumation ? 'parnumation' : 'jianpu');
        field('music-sheet-line-group', '${song.beatGroup}');
        field('music-sheet-time-text', song.time);
        for (final e in song.spareLyrics.entries) {
          field('music-sheet-spare-lyrics-${e.key}', e.value);
        }
      });
    });
    x.element('part-list', nest: () {
      x.element('score-part', attributes: {'id': 'P1'}, nest: () => x.element('part-name', nest: 'Melody'));
    });
    x.element('part', attributes: {'id': 'P1'}, nest: () {
      final measures = _measures(ev);
      final full = measures.length > 1 ? _length(ev, measures[1]) : 0;
      final hyphen = <int, bool>{}; // verse -> the syllable before ended in "-"
      int? noteAt; // the note that holds belong to
      String? lastTime;
      for (var m = 0; m < measures.length; m++) {
        final ms = measures[m];
        final length = _length(ev, ms);
        final pickup = m == 0 && length > 0 && length < full;
        x.element('measure', attributes: {'number': '${m + 1}', if (pickup) 'implicit': 'yes'}, nest: () {
          final time = _timeOf(length, song.beatGroup);
          final newTime = time != null && '$time' != lastTime;
          if (m == 0 || newTime) {
            x.element('attributes', nest: () {
              if (m == 0) {
                x.element('divisions', nest: '$quarter');
                x.element('key', nest: () => x.element('fifths', nest: '${keyFifths[song.key] ?? 0}'));
              }
              if (newTime) {
                lastTime = '$time';
                x.element('time', attributes: {'print-object': 'no'}, nest: () {
                  x.element('beats', nest: '${time.$1}');
                  x.element('beat-type', nest: '${time.$2}');
                });
              }
              if (m == 0) {
                x.element('clef', nest: () {
                  x.element('sign', nest: 'G');
                  x.element('line', nest: '2');
                });
              }
            });
          }
          for (var n = 0; n < ms.events.length;) {
            if (n == ms.leftAt) barline('left', ms.left);
            final i = ms.events[n];
            final e = ev[i];
            if (e.kind == Kind.lineBreak) {
              x.element('print', attributes: {'new-system': 'yes'});
              n++;
              continue;
            }
            if (e.kind == Kind.text) {
              x.element('direction', attributes: {'placement': 'above'}, nest: () {
                x.element('direction-type',
                    nest: () => x.element('words', attributes: {'xml:space': 'preserve'}, nest: e.text));
              });
              n++;
              continue;
            }
            // As many of the note + its holds as one written note can show.
            var count = 1;
            if (e.kind != Kind.rest && !e.triplet) {
              final levels = [e.level];
              var sum = e.ticks;
              for (var k = n + 1; k < ms.events.length; k++) {
                final h = ev[ms.events[k]];
                if (h.kind != Kind.hold || h.triplet) break;
                levels.add(h.level);
                sum += h.ticks;
                if (_typeOf(sum) != null && _levelsOf(sum).join() == levels.join()) count = k - n + 1;
              }
            }
            var ticks = 0;
            for (var k = 0; k < count; k++) {
              final c = ev[ms.events[n + k]].chord;
              if (c.isNotEmpty) _harmony(x, c, ticks);
              ticks += ev[ms.events[n + k]].ticks;
            }
            if (e.kind == Kind.note) noteAt = i;
            final head = e.kind == Kind.rest ? null : noteAt;
            final last = ms.events[n + count - 1];
            final (type, dots) = e.triplet ? (_types[e.level], 0) : _typeOf(ticks)!;
            x.element('note', nest: () {
              final tieStop = e.kind == Kind.hold && head != null;
              final tieStart = head != null && heldAfter(last);
              if (head == null) {
                x.element('rest');
              } else {
                final p = pitchOf(ev[head], song.key);
                x.element('pitch', nest: () {
                  x.element('step', nest: p.step);
                  if (p.alter != 0) x.element('alter', nest: '${p.alter}');
                  x.element('octave', nest: '${p.octave}');
                });
              }
              x.element('duration', nest: '$ticks');
              if (tieStop) x.element('tie', attributes: {'type': 'stop'});
              if (tieStart) x.element('tie', attributes: {'type': 'start'});
              x.element('voice', nest: '1');
              x.element('type', nest: type);
              for (var d = 0; d < dots; d++) {
                x.element('dot');
              }
              if (e.triplet) {
                x.element('time-modification', nest: () {
                  x.element('actual-notes', nest: '3');
                  x.element('normal-notes', nest: '2');
                });
              }
              final s1 = e.kind == Kind.note && slurStart.contains(i);
              final s2 = e.kind == Kind.note && slurStop.contains(i);
              final t1 = triplets.containsKey(i), t2 = tripletEnds.contains(i);
              if (tieStop || tieStart || s1 || s2 || t1 || t2) {
                x.element('notations', nest: () {
                  if (tieStop) x.element('tied', attributes: {'type': 'stop'});
                  if (tieStart) x.element('tied', attributes: {'type': 'start'});
                  if (s2) x.element('slur', attributes: {'type': 'stop', 'number': '1'});
                  if (s1) x.element('slur', attributes: {'type': 'start', 'number': '1'});
                  if (t2) x.element('tuplet', attributes: {'type': 'stop'});
                  if (t1) x.element('tuplet', attributes: {'type': 'start', 'bracket': 'yes'});
                });
              }
              if (e.kind == Kind.note) {
                for (final v in e.lyrics.keys.toList()..sort()) {
                  final t = e.lyrics[v]!;
                  if (t.isEmpty) continue;
                  final goesOn = t.length > 1 && t.endsWith('-');
                  final before = hyphen[v] ?? false;
                  hyphen[v] = goesOn;
                  x.element('lyric', attributes: {'number': '$v'}, nest: () {
                    x.element('syllabic',
                        nest: goesOn ? (before ? 'middle' : 'begin') : (before ? 'end' : 'single'));
                    x.element('text', nest: goesOn ? t.substring(0, t.length - 1) : t);
                  });
                }
              }
            });
            n += count;
          }
          if (ms.leftAt >= ms.events.length) barline('left', ms.left);
          barline('right', ms.right);
        });
      }
    });
  });
  return x.buildDocument().toXmlString(pretty: true, indent: '  ', preserveWhitespace: (n) => n is XmlElement && !n.childElements.iterator.moveNext());
}

int _length(List<Ev> ev, _Measure m) => m.events.fold(0, (s, i) => s + ev[i].ticks);

(int, int)? _timeOf(int ticks, int group) {
  if (ticks == 0) return null;
  if (group == 36 && ticks % 36 == 0) return (ticks ~/ 12, 8);
  for (final (unit, type) in const [(24, 4), (12, 8), (6, 16), (3, 32)]) {
    if (ticks % unit == 0) return (ticks ~/ unit, type);
  }
  return null; // an unfinished triplet
}

// ---------------------------------------------------------------- reading

class ReadSong {
  final TypedSong song;
  final Set<String> lost; // what the file has but the app can't show
  ReadSong(this.song, this.lost);
}

/// Read a MusicXML file: ours exactly as typed; from other programs the first voice of the
/// first part. Throws [FormatException] if it isn't MusicXML.
ReadSong readMusicXml(String text) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on XmlException catch (e) {
    throw FormatException('Not a MusicXML file (${e.message})');
  }
  final root = doc.rootElement;
  if (root.name.local != 'score-partwise') throw const FormatException('Not a MusicXML score');
  final lost = <String>{};
  final song = TypedSong(
    title: _text(root, ['work', 'work-title']) ?? _text(root, ['movement-title']) ?? '',
    composer: root.findAllElements('creator')
            .where((c) => c.getAttribute('type') == 'composer')
            .map((c) => c.innerText.trim())
            .firstOrNull ??
        '',
  );
  var ours = false;
  for (final f in root.findAllElements('miscellaneous-field')) {
    final name = f.getAttribute('name') ?? '', v = f.innerText;
    if (name == 'music-sheet-style') {
      ours = true;
      song.parnumation = v.trim() == 'parnumation';
    } else if (name == 'music-sheet-line-group') {
      final g = int.tryParse(v.trim());
      if (g != null && g > 0) song.beatGroup = g;
    } else if (name == 'music-sheet-time-text') {
      song.time = v.trim();
    } else if (name.startsWith('music-sheet-spare-lyrics-')) {
      final n = int.tryParse(name.split('-').last);
      if (n != null) song.spareLyrics[n] = v;
    } else if (name.startsWith('not-angka-')) {
      song.parnumation = true; // made with the Not Angka editor
    }
  }
  final parts = root.findElements('part').toList();
  if (parts.isEmpty) throw const FormatException('The score has no notes');
  if (parts.length > 1) lost.add('other parts');

  final ev = song.events;
  var divisions = 1;
  var keyRead = false;
  String? voice;
  var inSlur = false;
  Ev? lastNote;

  void bar(Bar b) => ev.add(Ev.barLine(b));

  final measures = parts.first.findElements('measure').toList();
  for (var m = 0; m < measures.length; m++) {
    Bar? right = Bar.single;
    final starts = <(int, Ev)>[]; // tick -> event, to put the chords on
    final chords = <(int, String)>[];
    num now = 0; // in divisions
    num filled = 0; // how far our voice has got
    int ticks(num d) => (d * quarter / divisions).round();

    for (final e in measures[m].childElements) {
      switch (e.name.local) {
        case 'attributes':
          divisions = int.tryParse(_text(e, ['divisions']) ?? '') ?? divisions;
          final f = int.tryParse(_text(e, ['key', 'fifths']) ?? '');
          if (f != null) {
            if (!keyRead) {
              song.key = keyOfFifths(f);
            } else if (keyOfFifths(f) != song.key) {
              lost.add('key changes (all notes are written in 1=${song.key})');
            }
            keyRead = true;
          }
          final t = e.getElement('time');
          if (!ours && t != null && song.time.isEmpty) {
            song.time = '${_text(t, ['beats']) ?? ''}/${_text(t, ['beat-type']) ?? ''}';
            if (song.time.length < 3) song.time = '';
            if (RegExp(r'^(6|9|12)/8$').hasMatch(song.time)) song.beatGroup = 36;
          }
        case 'print':
          if (e.getAttribute('new-system') == 'yes' || e.getAttribute('new-page') == 'yes') {
            if (ev.isNotEmpty || ours) ev.add(Ev.lineBreak());
          }
        case 'direction':
          for (final w in e.findAllElements('words')) {
            if (w.innerText.trim().isNotEmpty) ev.add(Ev.text(w.innerText.trim()));
          }
        case 'harmony':
          final c = _readChord(e);
          final off = num.tryParse(_text(e, ['offset']) ?? '') ?? 0;
          if (c.isNotEmpty) chords.add((ticks(now + off), c));
        case 'barline':
          final repeat = e.getElement('repeat')?.getAttribute('direction');
          final style = _text(e, ['bar-style']);
          if (e.getElement('ending') != null) lost.add('1st / 2nd endings');
          final b = repeat == 'forward'
              ? Bar.open
              : repeat == 'backward'
                  ? Bar.close
                  : switch (style) {
                      'light-light' => Bar.double,
                      'light-heavy' => Bar.end,
                      'none' => null,
                      _ => Bar.single,
                    };
          if (e.getAttribute('location') == 'left') {
            if (b == Bar.open && ev.isNotEmpty && ev.last.kind == Kind.bar && ev.last.bar == Bar.single && !ours) {
              ev.last.bar = Bar.open; // other programs always end the measure before it
            } else if (b != null) {
              bar(b);
            }
          } else {
            right = b;
          }
        case 'backup':
          now -= num.tryParse(_text(e, ['duration']) ?? '') ?? 0;
        case 'forward':
          now += num.tryParse(_text(e, ['duration']) ?? '') ?? 0;
        case 'note':
          if (e.getElement('grace') != null) {
            lost.add('grace notes');
            continue;
          }
          if (e.getElement('chord') != null) {
            lost.add('notes under another note');
            continue;
          }
          final d = num.tryParse(_text(e, ['duration']) ?? '') ?? 0;
          final at = now;
          now += d;
          final v = _text(e, ['voice']) ?? '1';
          voice ??= v;
          final staff = _text(e, ['staff']) ?? '1';
          if (v != voice || staff != '1') {
            lost.add('other voices');
            continue;
          }
          if (at > filled) {
            for (final l in _levelsOf(ticks(at - filled))) {
              ev.add(Ev.rest(level: l));
            }
          }
          filled = now;
          final mod = e.getElement('time-modification');
          final actual = _text(e, ['time-modification', 'actual-notes']);
          final normal = _text(e, ['time-modification', 'normal-notes']);
          var triplet = false;
          var levels = _levelsOf(ticks(d));
          if (mod != null) {
            if ((actual == '3' && normal == '2') || (actual == '6' && normal == '4')) {
              triplet = true;
              levels = _levelsOf(ticks(d * 3 / 2));
            } else {
              lost.add('groups of $actual');
            }
          }
          if (levels.isEmpty) {
            if (d > 0) lost.add('notes shorter than a 32nd');
            levels = [3];
          }
          final tieStop = e.findElements('tie').any((t) => t.getAttribute('type') == 'stop');
          var tick = ticks(at);
          Ev make(Ev x) {
            x.triplet = triplet;
            ev.add(x);
            starts.add((tick, x));
            tick += x.ticks;
            return x;
          }

          final pitch = e.getElement('pitch');
          if (pitch == null) {
            if (e.getElement('unpitched') != null) lost.add('drum notes');
            for (final l in levels) {
              make(Ev.rest(level: l));
            }
            lastNote = null;
            continue;
          }
          final n = noteOf((
            step: _text(pitch, ['step']) ?? 'C',
            alter: num.tryParse(_text(pitch, ['alter']) ?? '')?.round() ?? 0,
            octave: int.tryParse(_text(pitch, ['octave']) ?? '') ?? 4,
          ), song.key);
          var from = 0;
          final p = lastNote;
          if (!(tieStop && p != null && p.degree == n.degree && p.octave == n.octave && p.alter == n.alter)) {
            n.level = levels.first;
            from = 1;
            final slurs = e.findAllElements('slur').map((s) => s.getAttribute('type')).toList();
            if (slurs.contains('stop')) inSlur = false;
            if (slurs.contains('start')) inSlur = true;
            n.join = inSlur;
            for (final l in e.findElements('lyric')) {
              final verse = int.tryParse(l.getAttribute('number') ?? '1') ?? 1;
              final t = l.findElements('text').map((t) => t.innerText.trim()).join('‿');
              final syl = _text(l, ['syllabic']);
              if (t.isNotEmpty) n.lyrics[verse] = syl == 'begin' || syl == 'middle' ? '$t-' : t;
            }
            lastNote = make(n);
          } else if (e.findAllElements('slur').any((s) => s.getAttribute('type') == 'stop')) {
            // a slur of another program that ends on a held note
            inSlur = false;
            p.join = false;
          }
          for (final l in levels.skip(from)) {
            make(Ev.hold(level: l));
          }
      }
    }
    for (final (t, c) in chords) {
      Ev? on;
      for (final (s, e) in starts) {
        if (s <= t || on == null) on = e;
      }
      if (on == null) {
        lost.add('chords in an empty measure');
      } else {
        on.chord = c;
      }
    }
    final empty = starts.isEmpty;
    if (right != null && !(ours && empty)) bar(right);
  }
  if (inSlur) lastNote?.join = false;
  return ReadSong(song, lost);
}
