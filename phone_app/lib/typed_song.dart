// A song typed in the app (Type tab): numbers, bars, chords and lyrics, in the order they were
// typed. Bars are typed by hand; no time signature decides where they go.
// The same song is shown as jianpu or as Parnumation (typed_layout.dart) and saved as MusicXML
// (typed_xml.dart). Pure Dart: tested in rule_tests/test/typed_song_test.dart.

/// Length of a quarter note; every length the keyboard can make is a whole number of these.
const quarter = 24;

enum Kind { note, rest, hold, bar, lineBreak, text }

enum Bar { single, double, end, open, close }

/// One typed thing. A [Kind.hold] makes the note before it longer.
class Ev {
  final Kind kind;
  int degree; // 1-7
  int octave; // 0 = middle, 1 = one dot above, -1 = one dot below
  int alter; // 1 = sharp, -1 = flat
  int level; // 0 = one beat, 1 = half, 2 = quarter, 3 = eighth of a beat (= number of lines)
  bool triplet;
  bool join; // slurred to the next note (sung on the same syllable)
  Bar bar;
  String text;
  String chord;
  Map<int, String> lyrics; // verse (from 1) -> syllable; "Tu-" = the word goes on

  Ev(this.kind,
      {this.degree = 1,
      this.octave = 0,
      this.alter = 0,
      this.level = 0,
      this.triplet = false,
      this.join = false,
      this.bar = Bar.single,
      this.text = '',
      this.chord = '',
      Map<int, String>? lyrics})
      : lyrics = lyrics ?? {};

  Ev.note(int degree, {int octave = 0, int alter = 0, int level = 0, bool triplet = false, bool join = false})
      : this(Kind.note,
            degree: degree, octave: octave, alter: alter, level: level, triplet: triplet, join: join);
  Ev.rest({int level = 0, bool triplet = false}) : this(Kind.rest, level: level, triplet: triplet);
  Ev.hold({int level = 0, bool triplet = false}) : this(Kind.hold, level: level, triplet: triplet);
  Ev.barLine(Bar bar) : this(Kind.bar, bar: bar);
  Ev.lineBreak() : this(Kind.lineBreak);
  Ev.text(String text) : this(Kind.text, text: text);

  Ev copy() => Ev(kind,
      degree: degree,
      octave: octave,
      alter: alter,
      level: level,
      triplet: triplet,
      join: join,
      bar: bar,
      text: text,
      chord: chord,
      lyrics: Map.of(lyrics));

  bool get timed => kind == Kind.note || kind == Kind.rest || kind == Kind.hold;

  int get ticks {
    if (!timed) return 0;
    final t = quarter >> level;
    return triplet ? t * 2 ~/ 3 : t;
  }

  @override
  String toString() => switch (kind) {
        Kind.note => '$degree${octave > 0 ? "'" * octave : ',' * -octave}'
            '${alter > 0 ? '#' : alter < 0 ? 'b' : ''}${'_' * level}${triplet ? 't' : ''}${join ? '~' : ''}'
            '${chord.isEmpty ? '' : '{$chord}'}${lyrics.isEmpty ? '' : lyrics}',
        Kind.rest => '0${'_' * level}${triplet ? 't' : ''}${chord.isEmpty ? '' : '{$chord}'}',
        Kind.hold => '.${'_' * level}${triplet ? 't' : ''}${chord.isEmpty ? '' : '{$chord}'}',
        Kind.bar => const {
            Bar.single: '|',
            Bar.double: '||',
            Bar.end: '|]',
            Bar.open: '|:',
            Bar.close: ':|'
          }[bar]!,
        Kind.lineBreak => '/',
        Kind.text => '"$text"',
      };
}

class TypedSong {
  String title, composer;
  String key; // the note that is 1 (do)
  String time; // only shown under the title, e.g. "4/4"; may be empty
  bool parnumation; // false = jianpu
  int beatGroup; // ticks joined under one line
  List<Ev> events;
  Map<int, String> spareLyrics; // syllables typed before there were notes for them

  TypedSong({
    this.title = '',
    this.composer = '',
    this.key = 'C',
    this.time = '',
    this.parnumation = false,
    this.beatGroup = quarter,
    List<Ev>? events,
    Map<int, String>? spareLyrics,
  })  : events = events ?? [],
        spareLyrics = spareLyrics ?? {};

  int get verses {
    var n = 1;
    for (final e in events) {
      for (final v in e.lyrics.keys) {
        if (v > n) n = v;
      }
    }
    for (final v in spareLyrics.keys) {
      if (v > n) n = v;
    }
    return n;
  }
}

// ---------------------------------------------------------------- keys and pitches

const keyFifths = {
  'C': 0, 'G': 1, 'D': 2, 'A': 3, 'E': 4, 'B': 5, 'F#': 6, //
  'F': -1, 'Bb': -2, 'Eb': -3, 'Ab': -4, 'Db': -5, 'Gb': -6,
};
const _letters = 'CDEFGAB';
const _letterSemis = [0, 2, 4, 5, 7, 9, 11];

String keyOfFifths(int f) => keyFifths.entries.firstWhere((e) => e.value == f, orElse: () => keyFifths.entries.first).key;

typedef Pitch = ({String step, int alter, int octave});

/// (letter index, semitone change) of degree 1-7 in [key].
(int, int) _scaleNote(int degree, String key) {
  final tonic = _letters.indexOf(key[0]);
  final tonicSemi = _letterSemis[tonic] + (key.endsWith('#') ? 1 : key.length > 1 ? -1 : 0);
  final letter = (tonic + degree - 1) % 7;
  var alter = (tonicSemi + _letterSemis[degree - 1] - _letterSemis[letter]) % 12;
  if (alter > 6) alter -= 12;
  return (letter, alter);
}

Pitch pitchOf(Ev n, String key) {
  final tonic = _letters.indexOf(key[0]);
  final (letter, alter) = _scaleNote(n.degree, key);
  return (step: _letters[letter], alter: alter + n.alter, octave: 4 + n.octave + (letter < tonic ? 1 : 0));
}

Ev noteOf(Pitch p, String key) {
  final tonic = _letters.indexOf(key[0]);
  final letter = _letters.indexOf(p.step);
  final degree = (letter - tonic) % 7 + 1;
  return Ev.note(degree,
      octave: p.octave - 4 - (letter < tonic ? 1 : 0), alter: p.alter - _scaleNote(degree, key).$2);
}

/// The chords that belong to [key]: 1 4 5 6m 2m 3m and 5(7).
List<String> chordsOfKey(String key) {
  String name(int degree) {
    final (l, a) = _scaleNote(degree, key);
    return '${_letters[l]}${a > 0 ? '#' : a < 0 ? 'b' : ''}';
  }

  return [name(1), name(4), name(5), '${name(6)}m', '${name(2)}m', '${name(3)}m', '${name(5)}7'];
}

// ---------------------------------------------------------------- measures and groups

/// Position of every timed event inside its group of joined lines: (group number, start in ticks).
/// Notes with lines are joined only inside one group. A short first measure (pickup) is counted
/// from its end, so that its last note ends on a beat.
List<int> lineGroups(TypedSong song) {
  final ev = song.events;
  final out = List.filled(ev.length, -1);
  var group = 0, start = 0;
  var maybePickup = true;
  while (start <= ev.length) {
    var end = start;
    var total = 0;
    while (end < ev.length && ev[end].kind != Kind.bar) {
      total += ev[end].ticks;
      end++;
    }
    final closed = end < ev.length;
    final g = song.beatGroup;
    var pos = maybePickup && closed ? (-total) % g : 0;
    final base = group;
    for (var i = start; i < end; i++) {
      if (!ev[i].timed) continue;
      out[i] = base + pos ~/ g;
      group = out[i] + 1;
      pos += ev[i].ticks;
    }
    if (closed && total > 0) maybePickup = false;
    if (closed && ev[end].bar != Bar.single) maybePickup = true;
    start = end + 1;
  }
  return out;
}

/// Groups of three: start index -> index of the last member. A triplet is complete as soon as
/// its written length divides by three (three halves, or a beat and a half...).
Map<int, int> tripletGroups(List<Ev> ev) {
  final out = <int, int>{};
  int? first;
  var units = 0, n = 0, last = 0;
  for (var i = 0; i < ev.length; i++) {
    final e = ev[i];
    if (e.kind == Kind.lineBreak || e.kind == Kind.text) continue;
    if (!e.timed || !e.triplet) {
      if (first != null && n > 1) out[first] = last;
      first = null;
      continue;
    }
    if (first == null) {
      first = i;
      units = n = 0;
    }
    units += 8 >> e.level;
    n++;
    last = i;
    if (units % 3 == 0) {
      out[first] = i;
      first = null;
    }
  }
  if (first != null && n > 1) out[first] = last;
  return out;
}

// ---------------------------------------------------------------- lyrics

/// The notes that take a syllable: every note that isn't slurred to the one before it.
List<int> lyricSlots(List<Ev> ev) {
  final out = <int>[];
  var joined = false;
  for (var i = 0; i < ev.length; i++) {
    if (ev[i].kind == Kind.rest) joined = false;
    if (ev[i].kind != Kind.note) continue;
    if (!joined) out.add(i);
    joined = ev[i].join;
  }
  return out;
}

class Syllable {
  final String text; // '' = this note has no syllable
  final int start, end; // place in the typed text
  Syllable(this.text, this.start, this.end);
}

/// Han characters and kana: one character = one syllable.
bool _isWide(int c) =>
    (c >= 0x4e00 && c <= 0x9fff) || (c >= 0x3400 && c <= 0x4dbf) || (c >= 0x3040 && c <= 0x30ff) ||
    (c >= 0xf900 && c <= 0xfaff) || (c >= 0x20000 && c <= 0x3ffff) || c == 0x3007;

const _openers = '「『（《〈【“‘([{"\'';
const _wideMarks = '，。、！？；：」』）》〉】…—';

/// Split typed lyrics: a space or a new line ends a syllable, "-" splits a word ("Tu-han"),
/// a Chinese character is a syllable by itself, "_" skips a note, "~" sings two on one note.
List<Syllable> splitLyrics(String text) {
  final out = <Syllable>[];
  final buf = StringBuffer();
  var start = 0;
  var wide = false; // buf already holds a Chinese character

  void flush(int end) {
    if (buf.isEmpty) return;
    final t = buf.toString();
    out.add(Syllable(t == '_' ? '' : t.replaceAll('~', '‿'), start, end));
    buf.clear();
    wide = false;
  }

  var pos = 0;
  var glue = false; // after "~": the next character stays on this note
  for (final r in text.runes) {
    final ch = String.fromCharCode(r);
    final next = pos + ch.length;
    if (ch.trim().isEmpty) {
      // a mark standing alone ("Tuhan !") belongs to the syllable before it
      flush(pos);
    } else if (ch == '-') {
      if (buf.isEmpty) {
        if (out.isNotEmpty && out.last.text.isNotEmpty && !out.last.text.endsWith('-')) {
          out.last = Syllable('${out.last.text}-', out.last.start, next); // "Tu -han"
        }
      } else {
        buf.write('-');
        flush(next);
      }
    } else if (ch == '_') {
      flush(pos);
      out.add(Syllable('', pos, next));
    } else {
      final isWide = _isWide(r);
      final onlyOpeners = buf.isNotEmpty && buf.toString().split('').every(_openers.contains);
      if (buf.isNotEmpty && !glue && !onlyOpeners) {
        if (isWide || (wide && !_wideMarks.contains(ch) && RegExp(r'[\p{L}\p{N}「『（《〈【“‘(]', unicode: true).hasMatch(ch))) {
          flush(pos);
        }
      }
      if (buf.isEmpty) {
        // Chinese punctuation after a space or at the very start of a line
        if (_wideMarks.contains(ch) && out.isNotEmpty && out.last.text.isNotEmpty) {
          out.last = Syllable('${out.last.text}$ch', out.last.start, next);
          pos = next;
          continue;
        }
        start = pos;
      }
      buf.write(ch);
      if (isWide) wide = true;
      glue = ch == '~';
    }
    pos = next;
  }
  flush(pos);
  return out;
}

/// The lyrics of [verse] as text that can be edited; a new line where the music has one.
String lyricsText(TypedSong song, int verse) {
  final b = StringBuffer();
  final slots = lyricSlots(song.events).toSet();
  final spare = song.spareLyrics[verse] ?? '';
  var lastUsed = -1;
  for (var i = 0; i < song.events.length; i++) {
    if ((song.events[i].lyrics[verse] ?? '').isNotEmpty) lastUsed = i;
  }
  var sep = '';
  var tight = false; // last syllable was Chinese or ended in "-"
  for (var i = 0; i <= lastUsed; i++) {
    final e = song.events[i];
    if (e.kind == Kind.lineBreak && b.isNotEmpty) sep = '\n';
    final s = e.lyrics[verse] ?? '';
    if (e.kind != Kind.note || (!slots.contains(i) && s.isEmpty)) continue;
    final t = s.isEmpty ? '_' : s.replaceAll('‿', '~');
    if (sep == '\n') {
      b.write(sep);
    } else if (b.isNotEmpty && !(tight && (t == '_' || !b.toString().endsWith('_')))) {
      b.write(' ');
    }
    b.write(t);
    tight = t.endsWith('-') || (_isWide(t.runes.first) && !t.contains('~')) || _wideMarks.contains(t[t.length - 1]);
    sep = '';
  }
  if (spare.isNotEmpty) {
    if (b.isNotEmpty && !b.toString().endsWith('-')) b.write(' ');
    b.write(spare);
  }
  return b.toString();
}

/// Put typed lyrics under the notes. Syllables without a note wait in [TypedSong.spareLyrics].
void applyLyrics(TypedSong song, int verse, String text) {
  final slots = lyricSlots(song.events);
  final syl = splitLyrics(text);
  for (final e in song.events) {
    e.lyrics.remove(verse);
  }
  for (var i = 0; i < slots.length && i < syl.length; i++) {
    if (syl[i].text.isNotEmpty) song.events[slots[i]].lyrics[verse] = syl[i].text;
  }
  if (syl.length > slots.length) {
    var from = slots.length;
    while (from > 0 && syl[from - 1].text.isEmpty) {
      from--; // skipped notes just before them, so that the place isn't lost
    }
    song.spareLyrics[verse] = text.substring(syl[from].start).trim();
  } else {
    song.spareLyrics.remove(verse);
  }
}
