// What the typing keyboard does to a song: cursor, marked note, undo. Pure Dart (tested).
import 'typed_song.dart';

class SongEditor {
  final TypedSong song;
  int cursor; // new things go in before events[cursor]
  int? marked; // the touched event: length, octave, sharp... change this one
  int level = 0; // length of the next note
  bool triplet = false;

  final _undo = <(List<Ev>, Map<int, String>, int)>[];
  final _redo = <(List<Ev>, Map<int, String>, int)>[];

  SongEditor(this.song) : cursor = song.events.length;

  List<Ev> get events => song.events;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  (List<Ev>, Map<int, String>, int) _now() =>
      ([for (final e in song.events) e.copy()], Map.of(song.spareLyrics), cursor);

  /// Remember the song as it is now; called before every change.
  void remember() {
    _undo.add(_now());
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
  }

  void _go(List<(List<Ev>, Map<int, String>, int)> from, List<(List<Ev>, Map<int, String>, int)> to) {
    if (from.isEmpty) return;
    to.add(_now());
    final (ev, spare, c) = from.removeLast();
    song.events = ev;
    song.spareLyrics = spare;
    cursor = c;
    marked = null;
    triplet = false;
  }

  void undo() => _go(_undo, _redo);
  void redo() => _go(_redo, _undo);

  Ev? get _markedEv => marked != null && marked! < events.length ? events[marked!] : null;

  /// The note the sharp / octave / slur keys work on: the marked one, else the last one typed.
  int? get target {
    if (_markedEv != null) {
      var i = marked!;
      while (i > 0 && events[i].kind == Kind.hold) {
        i--;
      }
      return events[i].kind == Kind.note ? i : null;
    }
    for (var i = cursor - 1; i >= 0; i--) {
      if (events[i].kind == Kind.note) return i;
      if (events[i].kind == Kind.rest) return null;
    }
    return null;
  }

  /// The length shown as chosen on the keyboard.
  int get shownLevel => _markedEv?.timed ?? false ? _markedEv!.level : level;
  bool get shownTriplet => _markedEv?.timed ?? false ? _markedEv!.triplet : triplet;

  void _insert(Ev e) {
    events.insert(cursor, e);
    cursor++;
    marked = null;
  }

  void digit(int degree, {int octave = 0}) {
    remember();
    final m = _markedEv;
    if (m != null && (m.kind == Kind.note || m.kind == Kind.rest)) {
      // write over the touched note; its length, chord and lyrics stay
      final isRest = degree == 0;
      final e = Ev(isRest ? Kind.rest : Kind.note,
          degree: isRest ? 1 : degree,
          octave: isRest ? 0 : octave,
          level: m.level,
          triplet: m.triplet,
          join: !isRest && m.join,
          chord: m.chord,
          lyrics: isRest ? {} : Map.of(m.lyrics));
      events[marked!] = e;
      if (isRest) _holdsToRests(marked! + 1);
      cursor = marked! + 1;
      while (cursor < events.length && events[cursor].kind == Kind.hold) {
        cursor++;
      }
      marked = null;
      return;
    }
    _insert(degree == 0
        ? Ev.rest(level: level, triplet: triplet)
        : Ev.note(degree, octave: octave, level: level, triplet: triplet));
    if (degree == 0) _holdsToRests(cursor);
    _endTriplet();
  }

  /// A rest can't be held: the holds after it become rests.
  void _holdsToRests(int from) {
    for (var i = from; i < events.length; i++) {
      final h = events[i];
      if (h.kind == Kind.hold) {
        events[i] = Ev(Kind.rest, level: h.level, triplet: h.triplet, chord: h.chord);
      } else if (h.timed) {
        break;
      }
    }
  }

  void _endTriplet() {
    if (!triplet) return;
    if (tripletGroups(events.sublist(0, cursor)).values.contains(cursor - 1)) {
      final units = _tripletUnits();
      if (units % 3 == 0) triplet = false;
    }
  }

  int _tripletUnits() {
    var units = 0;
    for (var i = cursor - 1; i >= 0 && (events[i].triplet || !events[i].timed); i--) {
      if (events[i].kind == Kind.bar) break;
      if (events[i].timed) units += 8 >> events[i].level;
    }
    return units;
  }

  /// Is there a note just before the cursor that can be made longer (bars and new lines between
  /// are fine)?
  Ev? get _before {
    for (var i = cursor - 1; i >= 0; i--) {
      if (events[i].timed) return events[i];
    }
    return null;
  }

  void _toCursorAfterMarked() {
    if (marked == null) return;
    cursor = marked! + 1;
    while (cursor < events.length && events[cursor].kind == Kind.hold) {
      cursor++;
    }
    marked = null;
  }

  /// One more length of [lvl] (default: the chosen length) on the note before the cursor;
  /// after a rest: another rest.
  void hold([int? lvl]) {
    _toCursorAfterMarked();
    final b = _before;
    if (b == null) return;
    remember();
    final l = lvl ?? level;
    _insert(b.kind == Kind.rest ? Ev.rest(level: l, triplet: triplet) : Ev.hold(level: l, triplet: triplet));
    _endTriplet();
  }

  /// Dotted note: half as long again.
  void dotted() {
    _toCursorAfterMarked();
    final b = _before;
    if (b == null || b.level >= 3) return;
    hold(b.level + 1);
  }

  void setLevel(int l) {
    final m = _markedEv;
    if (m != null && m.timed) {
      if (m.level == l) return;
      remember();
      events[marked!].level = l;
    } else {
      level = l;
    }
  }

  /// On: the next notes are a triplet; it switches itself off when the triplet is complete.
  /// With a marked note: take that note in or out of a triplet.
  void toggleTriplet() {
    final m = _markedEv;
    if (m != null && m.timed) {
      remember();
      events[marked!].triplet = !m.triplet;
    } else {
      triplet = !triplet;
    }
  }

  void alter(int a) {
    final t = target;
    if (t == null) return;
    remember();
    events[t].alter = events[t].alter == a ? 0 : a;
  }

  void shiftOctave(int by) {
    final t = target;
    if (t == null || (events[t].octave + by).abs() > 2) return;
    remember();
    events[t].octave += by;
  }

  /// Slur the note to the next one (also when that one still has to be typed).
  void toggleJoin() {
    final t = target;
    if (t == null) return;
    remember();
    events[t].join = !events[t].join;
  }

  void bar(Bar b) {
    final m = _markedEv;
    if (m != null && m.kind == Kind.bar) {
      if (m.bar == b) return;
      remember();
      m.bar = b;
      return;
    }
    if (m != null) _toCursorAfterMarked();
    // At most ":| |:" between two notes; anything else replaces the bar that is there.
    final near = <int>[];
    for (var i = cursor - 1; i >= 0 && !events[i].timed; i--) {
      if (events[i].kind == Kind.bar) near.add(i);
    }
    final atStart = _before == null;
    remember();
    if (near.isNotEmpty) {
      final last = near.first;
      final full = near.length >= 2 || atStart || events[last].bar == Bar.open;
      if (full || (last == cursor - 1 && b != Bar.open)) {
        events[last].bar = b;
        return;
      }
    }
    _insert(Ev.barLine(b));
  }

  void newLine() {
    if (_markedEv != null) _toCursorAfterMarked();
    remember();
    _insert(Ev.lineBreak());
  }

  void addText(String t) {
    if (_markedEv != null) _toCursorAfterMarked();
    remember();
    _insert(Ev.text(t));
  }

  void changeText(int i, String t) {
    remember();
    if (t.isEmpty) {
      _remove(i);
    } else {
      events[i].text = t;
    }
  }

  void _remove(int i) {
    final gone = events.removeAt(i);
    if (cursor > i) cursor--;
    marked = null;
    // holds of a deleted note go with it, or they would lengthen the note before it
    if (gone.kind == Kind.note) {
      for (var j = i; j < events.length && !(events[j].timed && events[j].kind != Kind.hold);) {
        if (events[j].kind == Kind.hold) {
          events.removeAt(j);
          if (cursor > j) cursor--;
        } else {
          j++;
        }
      }
    }
  }

  void backspace() {
    if (_markedEv != null) {
      remember();
      final i = marked!;
      _remove(i);
      cursor = i;
      return;
    }
    if (cursor == 0) return;
    remember();
    _remove(cursor - 1);
  }

  void move(int by) {
    if (marked != null) {
      cursor = by < 0 ? marked! : marked! + 1;
      marked = null;
      return;
    }
    cursor = (cursor + by).clamp(0, events.length);
  }

  void mark(int i) {
    marked = i;
    cursor = i + 1;
  }

  void placeCursor(int c) {
    marked = null;
    cursor = c.clamp(0, events.length);
  }

  /// The next / previous event that can carry a chord.
  void markTimed(int by) {
    var i = (marked ?? cursor - (by > 0 ? 1 : 0)) + by;
    while (i >= 0 && i < events.length && !events[i].timed) {
      i += by;
    }
    if (i >= 0 && i < events.length) mark(i);
  }

  void setChord(String chord) {
    final m = _markedEv;
    if (m == null || !m.timed || m.chord == chord) return;
    remember();
    events[marked!].chord = chord;
  }

  /// Chords already used in this song, the last ones first.
  List<String> get usedChords {
    final out = <String>[];
    for (final e in events.reversed) {
      if (e.chord.isNotEmpty && !out.contains(e.chord)) out.add(e.chord);
    }
    return out;
  }
}
