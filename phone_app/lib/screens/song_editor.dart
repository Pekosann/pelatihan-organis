import 'package:material_ui/material_ui.dart';

import '../models.dart';

/// Bottom sheet to edit a song's details. Returns true when saved.
Future<bool> showSongEditor(BuildContext context, SongDraft s, List<String> folders) async {
  final orig = TextEditingController(text: s.titleOriginal);
  final eng = TextEditingController(text: s.titleEnglish);
  final comp = TextEditingController(text: s.composer);
  final arr = TextEditingController(text: s.arrangement);
  final lyr = TextEditingController(text: s.lyrics);
  var lang = languages.contains(s.language) ? s.language : 'Other';
  var cat = categories.contains(s.category) ? s.category : 'church';
  var folder = s.folder;
  var manual = s.folderManual;
  var process = s.process;
  final folderList = {...folders, folder}.toList()..sort();

  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      void autoFolder() {
        if (!manual) folder = folderFor(lang, cat);
        if (!folderList.contains(folder)) folderList.add(folder);
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            Row(children: [
              const Expanded(child: Text('Song details', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              Switch(value: process, onChanged: (v) => set(() => process = v)),
              const Text('Save'),
            ]),
            const SizedBox(height: 8),
            TextField(controller: orig, decoration: const InputDecoration(labelText: 'Title (as printed)')),
            TextField(controller: eng, decoration: const InputDecoration(labelText: 'English title')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: lang,
                  decoration: const InputDecoration(labelText: 'Language'),
                  items: [for (final l in languages) DropdownMenuItem(value: l, child: Text(l))],
                  onChanged: (v) => set(() {
                    lang = v!;
                    autoFolder();
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: cat,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [for (final k in categories) DropdownMenuItem(value: k, child: Text(k))],
                  onChanged: (v) => set(() {
                    cat = v!;
                    autoFolder();
                  }),
                ),
              ),
            ]),
            DropdownButtonFormField<String>(
              key: ValueKey(folder),
              initialValue: folder,
              decoration: const InputDecoration(labelText: 'Folder on the PC'),
              items: [for (final f in folderList) DropdownMenuItem(value: f, child: Text(f))],
              onChanged: (v) => set(() {
                folder = v!;
                manual = true;
              }),
            ),
            TextField(controller: comp, decoration: const InputDecoration(labelText: 'Composer / lyricist')),
            TextField(controller: arr, decoration: const InputDecoration(labelText: 'Arrangement (e.g. SATB, melody)')),
            const SizedBox(height: 8),
            TextField(
              controller: lyr,
              minLines: 3,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: 'Lyrics (draft - pinyin is added on the PC)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
            ]),
          ],
        ),
      );
    }),
  );
  if (ok != true) return false;
  s
    ..titleOriginal = orig.text.trim()
    ..titleEnglish = eng.text.trim()
    ..language = lang
    ..category = cat
    ..folder = folder
    ..folderManual = manual
    ..composer = comp.text.trim()
    ..arrangement = arr.text.trim()
    ..lyrics = lyr.text
    ..process = process;
  return true;
}
