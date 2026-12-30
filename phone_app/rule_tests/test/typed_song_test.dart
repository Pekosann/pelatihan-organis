// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:xml/xml.dart';
import '../../lib/typed_editor.dart';
import '../../lib/typed_song.dart';
import '../../lib/typed_xml.dart';

String show(List<Ev> ev) => ev.join(' ');
String showSong(TypedSong s) => '${s.title}|${s.composer}|${s.key}|${s.time}|${s.parnumation}|${s.beatGroup}|'
    '${s.spareLyrics}|${show(s.events)}';

/// Type a string: digits, "-" one beat longer, "." half longer, "_" next notes half a beat,
/// "=" quarter of a beat, "+" one beat, "|" bar, "~" slur, "/" new line, "T" triplet.
SongEditor type(String keys, [TypedSong? song]) {
  final e = SongEditor(song ?? TypedSong());
  for (final k in keys.split('')) {
    switch (k) {
      case '-':
        e.hold(0);
      case '.':
        e.dotted();
      case '_':
        e.setLevel(1);
      case '=':
        e.setLevel(2);
      case '+':
        e.setLevel(0);
      case '|':
        e.bar(Bar.single);
      case '~':
        e.toggleJoin();
      case '/':
        e.newLine();
      case 'T':
        e.toggleTriplet();
      case ' ':
        break;
      default:
        e.digit(int.parse(k));
    }
  }
  return e;
}

/// What can't come back from a file: a slur that has no next note.
void dropOpenSlurs(List<Ev> ev) {
  Ev? note;
  for (final e in ev) {
    if (e.kind == Kind.rest) {
      note?.join = false;
      note = null;
    }
    if (e.kind == Kind.note) note = e;
  }
  note?.join = false;
}

void main() {
  group('typing', () {
    test('notes, holds, dots and bars', () {
      expect(show(type('5._5+6-|1--|').events), '5 ._ 5_ 6 . | 1 . . |');
      expect(show(type('0-').events), '0 0', reason: 'a longer rest is one more rest');
      expect(show(type('_5.=6').events), '5_ .__ 6__');
    });
    test('a triplet switches itself off when it is complete', () {
      final e = type('_T123 4');
      expect(show(e.events), '1_t 2_t 3_t 4_');
      final f = type('T+1_2+3');
      expect(show(f.events), '1t 2_t 3');
      expect(tripletGroups(f.events), {0: 1});
    });
    test('writing over a touched note keeps length, chord and lyrics', () {
      final e = type('_12');
      e.events[0]
        ..chord = 'C'
        ..lyrics[1] = 'Tu-';
      e.mark(0);
      e.digit(5, octave: 1);
      expect(show(e.events), "5'_{C}{1: Tu-} 2_");
      expect(e.cursor, 1);
      e.mark(1);
      e.setLevel(0);
      e.alter(1);
      expect(show(e.events), "5'_{C}{1: Tu-} 2#");
      expect(e.level, 1, reason: 'the length for new notes is not changed');
    });
    test('deleting a note deletes its holds, undo and redo', () {
      final e = type('12--|-3');
      e.mark(1);
      e.backspace();
      expect(show(e.events), '1 | 3');
      expect(e.cursor, 1);
      e.undo();
      expect(show(e.events), '1 2 . . | . 3');
      e.redo();
      expect(show(e.events), '1 | 3');
    });
    test('bars never pile up', () {
      final e = type('1|');
      e.bar(Bar.double);
      expect(show(e.events), '1 ||');
      e.bar(Bar.close);
      e.bar(Bar.open);
      expect(show(e.events), '1 :| |:');
      e.bar(Bar.single);
      expect(show(e.events), '1 :| |');
      expect(show(type('1|/|2').events), '1 | / | 2', reason: 'a line may start with a bar');
    });
    test('a rest typed inside a held note', () {
      final e = type('1--');
      e.placeCursor(1);
      e.digit(0);
      expect(show(e.events), '1 0 0 0');
    });
  });

  group('pitches', () {
    test('1 is the key', () {
      expect(pitchOf(Ev.note(1), 'F'), (step: 'F', alter: 0, octave: 4));
      expect(pitchOf(Ev.note(4), 'F'), (step: 'B', alter: -1, octave: 4));
      expect(pitchOf(Ev.note(5), 'F'), (step: 'C', alter: 0, octave: 5));
      expect(pitchOf(Ev.note(7, octave: -1), 'D'), (step: 'C', alter: 1, octave: 4));
      expect(pitchOf(Ev.note(4, alter: 1), 'C'), (step: 'F', alter: 1, octave: 4));
    });
    test('and back, in every key', () {
      for (final k in keyFifths.keys) {
        for (var d = 1; d <= 7; d++) {
          for (final a in [-1, 0, 1]) {
            for (final o in [-2, -1, 0, 1, 2]) {
              final n = Ev.note(d, alter: a, octave: o);
              expect('${noteOf(pitchOf(n, k), k)}', '$n', reason: k);
            }
          }
        }
        // the pitches of the scale are the ones the key signature says
        final f = keyFifths[k]!;
        const sharps = 'FCGDAEB', flats = 'BEADGCF';
        for (var d = 1; d <= 7; d++) {
          final p = pitchOf(Ev.note(d), k);
          final want = f > 0 && sharps.substring(0, f).contains(p.step)
              ? 1
              : f < 0 && flats.substring(0, -f).contains(p.step)
                  ? -1
                  : 0;
          expect(p.alter, want, reason: '$k $d');
        }
      }
    });
    test('chords of the key', () {
      expect(chordsOfKey('F'), ['F', 'Bb', 'C', 'Dm', 'Gm', 'Am', 'C7']);
      expect(chordsOfKey('D'), ['D', 'G', 'A', 'Bm', 'Em', 'F#m', 'A7']);
    });
  });

  group('lyrics', () {
    List<String> split(String s) => [for (final x in splitLyrics(s)) x.text];
    test('Indonesian and English', () {
      expect(split('Ba-pa ka-mi, yang  ada\ndi sur-ga!'),
          ['Ba-', 'pa', 'ka-', 'mi,', 'yang', 'ada', 'di', 'sur-', 'ga!']);
      expect(split('Tu _ han'), ['Tu', '', 'han']);
      expect(split('di~a da-tang'), ['di‿a', 'da-', 'tang']);
      expect(split("can't for-"), ["can't", 'for-']);
    });
    test('Chinese', () {
      expect(split('上主，求祢垂憐。'), ['上', '主，', '求', '祢', '垂', '憐。']);
      expect(split('「主啊」我們_來'), ['「主', '啊」', '我', '們', '', '來']);
      expect(split('主Jesus愛我'), ['主', 'Jesus', '愛', '我']);
    });
    test('slurred notes share a syllable; what is left waits for more notes', () {
      final e = type('1~23|4');
      applyLyrics(e.song, 1, 'Tu-han ka-mi ini');
      expect(show(e.events), '1~{1: Tu-} 2 3{1: han} | 4{1: ka-}');
      expect(e.song.spareLyrics, {1: 'mi ini'});
      expect(lyricsText(e.song, 1), 'Tu-han ka-mi ini');
      e.digit(5);
      e.digit(6);
      applyLyrics(e.song, 1, lyricsText(e.song, 1));
      expect(e.song.spareLyrics, isEmpty);
      expect(lyricsText(e.song, 1), 'Tu-han ka-mi ini');
    });
    test('text -> notes -> text -> notes stays the same', () {
      for (final t in [
        'Ba-pa ka-mi\nyang ada', '上主，求祢垂憐。', 'Tu _ han', '_ _ a-_ men', '「主啊」我們_來', '主Jesus愛我', 'di~a da-tang', //
        '主~啊 來', 'a _上 _ b', '上-主', 'A - B',
      ]) {
        final e = type('1234|/567123');
        applyLyrics(e.song, 1, t);
        final before = show(e.events);
        final text = lyricsText(e.song, 1);
        applyLyrics(e.song, 1, text);
        expect(show(e.events), before, reason: '$t -> $text');
      }
    });
  });

  group('lines', () {
    test('join inside a beat; a pickup is counted from the end', () {
      final e = type('_5|12+3_4');
      expect(lineGroups(e.song), [0, -1, 1, 1, 2, 3]);
      final f = type('=5|', TypedSong());
      expect(lineGroups(f.song).first, 0);
      final g = type('_123456|', TypedSong(beatGroup: 36));
      expect(lineGroups(g.song), [0, 0, 0, 1, 1, 1, -1]);
    });
  });

  group('MusicXML', () {
    TypedSong back(TypedSong s) {
      final r = readMusicXml(writeMusicXml(s));
      expect(r.lost, isEmpty);
      return r.song;
    }

    test('a song comes back as it was typed', () {
      final s = TypedSong(title: 'Take <Our> Bread & 餅', composer: 'J. Wise', key: 'Bb', time: '4/4', parnumation: true);
      final e = type('_34|+5._5 65=43.|/', s);
      e.addText('Reff:');
      e.bar(Bar.open);
      for (final k in [3, 4]) {
        e.digit(k);
      }
      e.hold(1);
      e.bar(Bar.close);
      e.events[3].chord = 'C';
      e.events[4].chord = 'F#m7/C#'; // over the dot
      applyLyrics(s, 1, 'Take our bread, we ask you');
      applyLyrics(s, 2, '我們獻上餅酒');
      expect(showSong(back(s)), showSong(s));
    });

    test('bars decide the measures', () {
      final s = type('_5|+123|1234|1_2').song;
      final x = XmlDocument.parse(writeMusicXml(s));
      final m = x.findAllElements('measure').toList();
      expect(m.length, 4);
      expect(m.first.getAttribute('implicit'), 'yes');
      expect([for (final t in x.findAllElements('time')) '${t.getElement('beats')!.innerText}/${t.getElement('beat-type')!.innerText}'],
          ['1/8', '3/4', '4/4', '3/8']);
      expect(x.findAllElements('time').every((t) => t.getAttribute('print-object') == 'no'), isTrue);
    });

    test('long notes are written as one note', () {
      final s = type('5---|5--|5._5|_5.=5+5|_5+-').song;
      final x = XmlDocument.parse(writeMusicXml(s));
      final got = [
        for (final n in x.findAllElements('note'))
          '${n.getElement('type')!.innerText}${'.' * n.findElements('dot').length}'
              '${n.findElements('tie').map((t) => t.getAttribute('type')![2]).join()}'
      ];
      expect(got, ['whole', 'half.', 'quarter.', 'eighth', 'eighth.', '16th', 'quarter', 'eightha', 'quartero']);
      expect(showSong(back(s)), showSong(s));
    });

    test('random typing survives saving', () {
      for (var seed = 0; seed < 300; seed++) {
        final r = Random(seed);
        final s = TypedSong(
            key: keyFifths.keys.elementAt(r.nextInt(13)), parnumation: r.nextBool(), beatGroup: [24, 36, 48][r.nextInt(3)]);
        final e = SongEditor(s);
        final deletes = seed.isOdd;
        for (var i = 0; i < 40; i++) {
          switch (r.nextInt(deletes ? 18 : 16)) {
            case < 5:
              e.digit(r.nextInt(8), octave: r.nextInt(5) - 2);
            case 5:
              e.setLevel(r.nextInt(4));
            case 6:
              e.hold();
            case 7:
              e.dotted();
            case 8:
              e.hold(0);
            case 9 || 10:
              e.bar(Bar.values[r.nextInt(5)]);
            case 11:
              e.toggleJoin();
            case 12:
              e.newLine();
            case 13:
              e.toggleTriplet();
            case 14:
              if (r.nextInt(3) == 0) e.addText('Reff $i:');
              e.alter(r.nextBool() ? 1 : -1);
            case 15:
              e.markTimed(-1);
              e.setChord(['C', 'Dm7', 'G7/B', 'Bbmaj7', 'F#dim', 'Gsus4', 'Cadd9', 'Ebm7b5'][r.nextInt(8)]);
              e.placeCursor(s.events.length);
            case 16:
              e.placeCursor(r.nextInt(s.events.length + 1));
            case 17:
              e.backspace();
          }
        }
        applyLyrics(s, 1, 'Ba-pa ka-mi 上主求祢 a _ b');
        dropOpenSlurs(s.events);
        final xml = writeMusicXml(s);
        final read = readMusicXml(xml).song;
        if (deletes) {
          // deleting can leave bars side by side, which a file can't hold; nothing else may change
          String noBars(TypedSong t) => show([for (final x in t.events) if (x.kind != Kind.bar) x]);
          expect(noBars(read), noBars(s), reason: 'seed $seed');
          expect(writeMusicXml(read), xml, reason: 'seed $seed');
        } else {
          expect(showSong(read), showSong(s), reason: 'seed $seed');
        }
      }
    });

    test('files of other programs', () {
      final r = readMusicXml('''<?xml version="1.0"?><score-partwise version="3.1"><part-list/>
<part id="P1"><measure number="1"><attributes><divisions>2</divisions><key><fifths>1</fifths></key>
<time><beats>3</beats><beat-type>4</beat-type></time></attributes>
<harmony><root><root-step>G</root-step></root><kind>minor-seventh</kind></harmony>
<note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>half</type>
<lyric><syllabic>begin</syllabic><text>Glo</text></lyric></note>
<note><chord/><pitch><step>B</step><octave>4</octave></pitch><duration>4</duration></note>
<harmony><root><root-step>D</root-step></root><kind>dominant</kind><offset>1</offset></harmony>
<note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>2</duration><voice>1</voice></note>
<backup><duration>6</duration></backup><note><rest/><duration>6</duration><voice>2</voice></note></measure>
<measure number="2"><barline location="left"><repeat direction="forward"/></barline>
<note><rest measure="yes"/><duration>6</duration><voice>1</voice></note></measure></part></score-partwise>''');
      expect(show(r.song.events), '1{Gm7}{1: Glo-} . 7,{D7} |: 0 0 0 |');
      expect(r.song.key, 'G');
      expect(r.song.time, '3/4');
      expect(r.lost, {'notes under another note', 'other voices'});
      expect(() => readMusicXml('hello'), throwsFormatException);
      expect(() => readMusicXml('<html/>'), throwsFormatException);
    });

    final own = Directory('D:/musik-1/Music Sheets');
    test('files of the Not Angka editor', () {
      for (final f in own.listSync().whereType<File>().where((f) => f.path.endsWith('.musicxml'))) {
        final r = readMusicXml(f.readAsStringSync());
        expect(r.song.events, isNotEmpty, reason: f.path);
        expect(r.lost, isEmpty, reason: f.path);
      }
    }, skip: own.existsSync() ? false : 'only on the PC that has them');
  });
}
