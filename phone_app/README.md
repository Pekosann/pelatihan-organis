# Music Sheet: Android app

Phone companion to the PC sorter. It scans sheets with the camera, guesses title, language
and pages per song, and lets you fix everything on a review screen. It saves songs to an
outbox that `sync_phone.bat` imports on the PC. The Library tab searches the PC catalog and
opens sheets and lyrics that the sync copied to the phone.

No AI model on the phone: **ML Kit text recognition** (on-device, Chinese + Latin) plus
simple rules (`lib/analysis.dart`): the title is the biggest text near the top, and so on.
It's less precise than the PC's vision model by design. The review screen is where you
correct it.

## Using it

1. Install: plug in the phone (USB debugging on), run **`install_phone_app.bat`** (repo root).
2. Open "Music Sheet" and allow "manage all files". Files live in
   `Documents/MusicSheet/` so the PC can reach them over USB.
3. **Scan** tab: *Scan pages* (Google document scanner: edge detection, crop, deskew,
   gallery import), *Photos*, or *PDF* (a PDF received on WhatsApp, e-mail, Downloads...: every
   page becomes a picture, 2400 px on the long side). Pages are read and grouped into songs.
   **Share menu**: in WhatsApp / Gmail / Files, *Share* (or *Open with*) a PDF or pictures →
   *Music Sheet* → they land in the Scan tab the same way (`MainActivity.kt` copies them to the
   app cache, channel `musicsheet/share`, `importFiles()` in scan_screen.dart).
   iPhone HEIC/HEIF photos are converted to JPEG automatically; a picture that can't be opened
   is skipped with a short message (the others are still read).
   - tap a song → edit title / English title / language / category / folder / composer /
     lyrics, or untick it;
   - drag a page by its handle to move it into another song; page menu → *Rotate / crop*
     (the picture itself is changed, the page is read again), *Copy page* (booklet: copy, crop
     one copy to the left half and one to the right half; two songs on one page: copy, crop
     each, move one into its own song), *Start a new song here* / *Remove page*; song menu →
     *Merge into song above*;
   - **Save ticked songs** → `outbox/`. Unsaved pages survive app restarts (`.work/batch.json`).
4. Plug in and run **`sync_phone.bat`** on the PC: outbox → PC folders + `catalog.md`,
   and catalog + sheets + lyrics → phone.
The 🎨 button (Scan, Library, Lists) switches the whole app and the viewer between
**Light / Dark / Sepia** (`app_settings.json`).

5. **Library** tab: keyword search by Chinese, English or pinyin (e.g. `shengyan`): every word must
   appear, in any order; a number matches whole numbers, so `綠 58` finds 綠本 57 + 58 (`lib/search.dart`).
   Filter by folder (folders with sub folders, e.g. classic → Organ / Piano..., get a second
   row of chips) or **Starred** (starred songs are always listed first). **Tap** a song → the in-app viewer, like a one-song list (all
   its files one after another; ⋮ → *Open in another app*). **Swipe right** → star / unstar
   (`favorites.json`). **Swipe left** → delete (asks *Delete?* first, then Undo is still offered): the song is hidden at once and the
   next `sync_phone.bat` removes its catalog.md entry and **moves** its PDF + lyrics to
   `deleted\<date>\` on the PC (`delete_requests.json`; a file another entry still uses stays).
   Pending deletes are listed under *Waiting for the PC* with an Undo button.
   Lyrics button for lyrics with pinyin. **Long-press** a song to start
   selecting (numbers show the order) → *Add to list*, or **Send**: the selected PDFs go to
   WhatsApp, Gmail, Drive... as separate files (all versions of a song with several files).
6. **Lists** tab: song lists (e.g. one per Mass). **Swipe right** → star (starred lists on top,
   `"starred": true` in lists.json), **swipe left** → delete the list (asks first; sheets untouched). The search box finds lists by name or by a song in them. Open a list to reorder (drag handle), remove
   (swipe left, asks first, then Undo) or *Add songs*. **Send as one PDF** (share button in the list, or ⋮ in the Lists tab)
   joins all its songs, in order, into one PDF named after the list (drawings not included). Several PDFs for one song ask which sheet(s) to use.
   **View** (▶, or tap a song to start there) opens every page of every song, in order, inside
   the app, full screen, screen kept on:
   - tap anywhere → next page; swipe left-to-right (or the back gesture) → previous page;
   - long-press (or the faint ⋮ button) → compact menu (one grid of small buttons, no scrolling:
     Light/Dark/Sepia + organ chips; Songs, Draw, 2 pages, Perform, Layout, Reg mark, Regs, Jump,
     Crop, Copy pg, Del copy, Reset, Ink→song, + List, Close; with two pages shown, page actions
     ask left / right) → **Light / Dark / Sepia**, **Two pages side by
     side** (1-2, 3-4...; every song starts on the left), draw, jump to a song, close;
     on the first page, back closes the list. Mode and two-page setting are remembered
     (`app_settings.json`); Dark also darkens the app.
   - **two fingers** → zoom (up to 4×) and move, also while drawing; one finger moves a zoomed
     page; zoom resets on page turn. Gestures come from raw pointers (`Listener`), not
     PageView/InteractiveViewer, so pinch, swipe, tap and drawing don't fight.
   - menu → **Rotate / crop this page** (turn ↺ ↻, drag corners / edges, or Left / Right /
     Top / Bottom half), **Copy this page** (show it twice, then crop each copy), *Remove this
     copy*, *Reset this sheet*. Saved per PDF in `page_layout.json`, so it applies in every list
     and in the Library viewer; the PDF is never changed. Drawings stay attached to the music
     (stored in unrotated page coordinates), so two crops of one page each show their part.
     *Send as one PDF* sends the PDFs as they are (no crop / rotation).
   - faint pen button → **draw**: black/red/blue pen, highlighter, thin/medium/thick,
     eraser (touch a stroke), undo, ‹ › to turn pages, Done. Page turning by tap/swipe is off while drawing. Ink is
     stored per song in that list (`lists.json`, points as fractions of the page), the PDF is
     never changed; it is saved 2 s after each stroke and on Done / close.
   - draw → **拼 / ㄅ**: touch a Chinese character and its **pinyin or zhuyin** is written above it
     (below it in the last of several verses)
     (switch at the bottom; it changes how *all* readings are shown, remembered in
     `app_settings.json`). Colour = the last pen colour, size = thin / medium / thick. Touch a
     reading (or its character again) → pick another reading, type one (`yue4` = yuè), type the
     right character if it was misread, or remove it. Readings are ink: eraser, undo, *Save
     drawings to this song* and the PC backup work the same (`lists.json` / `sheet_marks.json`
     strokes with `py`, `ch`). Offline: ML Kit finds the character (`lib/page_reader.dart`), the
     reading comes from the words around it (`lib/readings.dart`, `assets/readings.txt`, made by
     `python tools\make_readings.py`; add phrases to `EXTRA` there and rebuild the app).
   - draw → **T**: touch the page and type a text (colour = last pen colour, size = thin / medium /
     thick when added); touch it to change or remove it. **With 拼 or T on, drag a reading or a
     text to move it** (undo works). Stored as ink strokes with `tx`.
   - menu → **Save drawings to this song**: the song's drawings in this list *move* to the sheet
     itself (`sheet_marks.json`, per PDF): shown under the list's own drawings in every list, in
     performance mode and in the Library viewer (drawing there also goes to the sheet). They can
     still be erased / added to from any list.
   - menu → **Add a jump button**: a pink box on the page; tap it → a page of this song or of
     another song in the list. Practice mode: drag it to move, drag its ↘ corner to resize,
     long-press to change the target or delete. Switch **In every list** (only for a jump inside
     the same song): on = saved with the sheet (`sheet_marks.json`), off = only in this list.
   - **Organ registrations** (written down only; the combinations are saved in Hauptwerk): menu →
     *Organ* (Caen / Friesach / St Anne's Moseley, remembered) and **Add a registration mark**: a blue
     box on the page with the number you type (e.g. the Hauptwerk combination number) in a text
     size you choose (slider); the box itself is resized by its ↘ corner and moved by dragging
     (practice mode). Pick the stops by tapping them (the organ's stoplist, `lib/organs.dart`; Caen looks like Hauptwerk's Simple Jamb page, `lib/screens/stop_jamb.dart`: colour / dark grey = on), or
     link a **general registration** (menu → *General registrations*, per organ,
     `registrations.json`: editing it changes every mark linked to it). Tap a mark → its stops;
     long-press → edit / delete. Several marks per song; stored with the sheet (`sheet_marks.json`)
     so they show in every list, performance mode and the Library; only the chosen organ's marks
     are shown.
   - **Performance mode** (one setup per list, menu → *Set up / Edit performance screens*, then the
     *Performance mode* switch; off = practice mode as above): saved screens, each cut into
     areas by dividers (Split │ / Split ─, drag the blue divider, Remove area, or *Layout* →
     ready-made layouts: 2 side by side / top-bottom, 3 columns / rows, full + 2, 4 tiles /
     rows / columns, 3 rows + full...). *Page* puts a song's page in an area; "continue" fills
     the next areas with the next pages and adds screens as needed. *Zoom / crop* per area (or pinch with two fingers inside the area, drag
     with one finger to move the page), **Undo** in the top bar,
     *Fit* (whole part) or *Fill* (area filled, edges cut). *Layout → Whole list* builds every
     screen from the list at once. Performance mode follows the whole list: pages not on any screen are shown as in practice
     mode, and each screen comes at the place of its earliest page in the list. In performance mode nothing can be moved (no crop / copy /
     jump editing); tap = next screen, jump buttons work, drawings from practice mode are shown
     (and you can still draw). Stored in the list (`lists.json` → `perf`; items have an `id`).

7. **Type** tab: type a song with numbers, chords and lyrics, shown as **jianpu** or **Parnumation**
   (button at the top; the same song, only drawn differently). *New song*, or open a `.musicxml` file
   (a copy is made). Bars are typed by hand; there is no time signature that places them.
   - **Notes**: choose a length (1, ½, ¼, ⅛ beat; it stays on), then the numbers. **Slide a number up
     = dot above, down = dot below.** *longer* (– / .) adds a beat (Parnumation: the chosen length),
     *dotted*, *triplet* (switches off after three), *slur* (to the next note), ♯ ♭, bars, new line,
     *Reff: / text*. **Touch a note** → it is marked: length, octave, ♯ ♭, delete change that note and
     a number replaces it. Touch beside the notes → move the cursor.
   - **Chords**: touch a note (or a hold dot), then the chord; chords already used in the song and
     those of the key are in the top row.
   - **Lyrics**: type the whole verse with the Android keyboard: a space or `-` goes to the next note, a
     Chinese character is a syllable, `_` skips a note, `~` puts two syllables on one note. Slurred
     notes share a syllable. Words without a note wait (red counter) until there are more notes.
   - Title (tap it): key, composer, how short notes are joined, and a time to print (text only).
   - Saved by itself. ⋮ → share as PDF or MusicXML; sharing the PDF to *Music Sheet* puts it in the Scan
     tab, and from there in the Library. A real keyboard uses the Not Angka letters
     (`1-7`, Shift = high, `q-u` = low, `j k l`, `. / \ | [ ]`, `a` triplet, `z` slur).

## Phone storage layout (shared with `tools/sync_phone.py`)

```
/sdcard/Documents/MusicSheet/
  outbox/<id>/song.pdf + song.json   new songs → PC (json written last; PC imports when both exist)
  library/<folder>/<file>.pdf        mirror of the PC sheets (sync_phone, phone_copy_sheets)
  library/lyrics/*.txt               lyrics with pinyin (made on the PC)
  lists.json                         song lists + drawings -> backed up to the PC's phone_backup\ at every sync
  app_settings.json                  viewer colour mode + two-page setting
  page_layout.json                   rotate / crop / copied pages per PDF -> backed up to phone_backup\
  favorites.json                     starred songs (first file path) -> backed up to phone_backup\
  typed/<title>.musicxml             songs typed in the Type tab -> backed up to phone_backup\typed\
  delete_requests.json               songs swiped away -> deleted on the PC at the next sync, then removed
  catalog.json                       {generated, folders, ignore_text, songs:[{n,title,pinyin,files,lyrics,fields}]}
  .work/                             scanned images + batch.json (unsaved review state)
```
`song.json`: `id, created, title_original, title_english, language, category, folder,
composer, arrangement, pages, lyrics, app_version`.

## Code

| File | Purpose |
|---|---|
| `lib/analysis.dart` | OCR lines → title / English / language / composer / page no. / lyrics (pure Dart) |
| `lib/grouping.dart` | pages → songs (same rules as `sort_sheets.group_pages`) |
| `lib/models.dart` | `ScannedPage`, `SongDraft`, folder mapping, file naming (same as PC) |
| `lib/ocr.dart` | ML Kit Chinese recognizer → `OcrLine`s |
| `lib/readings.dart` | pinyin / zhuyin: touched character, dictionary, conversion (pure Dart; tests in `rule_tests/test/readings_test.dart`) |
| `lib/page_reader.dart` | reads a PDF page with ML Kit, finds the touched character |
| `lib/screens/reading_dialog.dart` | change a reading |
| `lib/typed_song.dart` | typed song: events, keys, line groups, lyrics splitting (pure Dart) |
| `lib/typed_editor.dart` | what the keys do: cursor, marked note, undo (pure Dart) |
| `lib/typed_xml.dart` | MusicXML writer / reader; hidden `<time>` per measure, app settings in `miscellaneous-field` (pure Dart; tests in `rule_tests/test/typed_song_test.dart`) |
| `lib/typed_page.dart` | layout + drawing, jianpu and Parnumation, PDF pages (`assets/Parnumation4.ttf`) |
| `lib/typed_store.dart` | files in `typed/` |
| `lib/screens/type_screen.dart`, `type_editor.dart`, `typing_keyboard.dart` | Type tab, editor, keyboards; tests with pictures in `widget_tests/` |
| `lib/storage.dart` | permission, paths, catalog.json, batch persistence, PDF building, outbox |
| `lib/screens/scan_screen.dart` | scan + review (ReorderableListView of song headers and pages) |
| `lib/screens/song_editor.dart` | edit sheet |
| `lib/screens/library_screen.dart` | catalog search, open PDF / lyrics, outbox list, multi-select (also pick mode for lists) |
| `lib/search.dart` | keyword search (Library, Lists); tests in `rule_tests/test/search_test.dart` |
| `lib/share.dart` | Send: library PDFs as separate files, a list joined into one PDF (pdfrx) |
| `lib/setlists.dart` | `SetList` / `SetItem`, `lists.json` load/save |
| `lib/page_layout.dart` | `SheetPage` (page, quarter turns, crop), `page_layout.json` |
| `lib/library_marks.dart` | favorites + delete requests |
| `lib/screens/swipe_tile.dart` | swipe left / right rows (Library, Lists, list songs); only counts a swipe at ≥ 70° from vertical, steeper = scrolling |
| `lib/screens/crop_editor.dart` | rotate / crop screen (viewer and Scan tab) |
| `lib/screens/lists_screen.dart` | Lists tab, list editor, add-to-list flow |
| `lib/screens/setlist_viewer.dart` | in-app full-screen viewer (lists, and one song from the Library) |
| `rule_tests/test/analysis_test.dart` | rule tests with simulated OCR of a real 3-page scan |

Tune the rules in `analysis.dart` (title zone, size ratios, composer words, language words)
and add a test case to `rule_tests/test/analysis_test.dart` for every page type that goes wrong.
The rule tests are a separate pure-Dart package because `flutter test` in the app would run
pdfrx's native build hook, which needs a C compiler (Visual Studio) on the PC.

## Building and downloads

The public app repository can build a release APK with GitHub Actions after each push to `main`.
The workflow publishes a GitHub Release with `MusicSheet.apk`; the latest build is available from
`https://github.com/Pekosann/pelatihan-organis/releases/latest/download/MusicSheet.apk`.

The workflow needs the existing Android debug signing key as the repository Actions secret
`ANDROID_DEBUG_KEYSTORE_BASE64`. Never commit the keystore itself. The same signing key is needed
for APK updates to install over existing copies of the app.

For a local build, install Flutter, Java 17, and the Android SDK, then run `flutter build apk
--release` from this directory. The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.
Note: the document scanner is a Google Play services module. On a phone without Play services
use *Photos* instead.
