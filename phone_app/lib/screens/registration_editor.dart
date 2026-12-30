// Organ registration screens:
//   showRegMarkEditor  - a blue mark on a page: number / label (e.g. the Hauptwerk combination
//                        number), its font size, the organ, the stops (or a general registration)
//   showRegView        - what a mark holds, read only (tap a mark in the viewer)
//   GeneralRegsScreen  - the general ("overall") registrations, per organ
import 'package:material_ui/material_ui.dart';

import '../organs.dart';
import '../registrations.dart';
import '../setlists.dart';
import 'page_canvas.dart';
import 'stop_jamb.dart';

/// Text shown in a mark: its own number, else its general registration's number, else a name.
String regLabel(RegMark m, GeneralRegs g) {
  if (m.reg.number.trim().isNotEmpty) return m.reg.number.trim();
  final e = effectiveReg(m, g);
  if (e.number.trim().isNotEmpty) return e.number.trim();
  if (e.name.trim().isNotEmpty) return e.name.trim();
  return 'Reg';
}

// ---------------------------------------------------------------- stop picker

class StopPicker extends StatelessWidget {
  final String organ;
  final Set<String> stops; // "Division/Stop"
  final VoidCallback onChanged;
  const StopPicker({super.key, required this.organ, required this.stops, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final o = organById(organ);
    if (o.jamb != null) return StopJamb(rows: o.jamb!, stops: stops, onChanged: onChanged);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (div, list) in o.divisions) ...[
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(div, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final s in list)
            FilterChip(
              label: Text(s),
              selected: stops.contains('$div/$s'),
              visualDensity: VisualDensity.compact,
              onSelected: (on) {
                on ? stops.add('$div/$s') : stops.remove('$div/$s');
                onChanged();
              },
            ),
        ]),
      ],
    ]);
  }
}

/// The stops of [r] grouped by division, in organ order: [(division, [stop, ...])].
List<(String, List<String>)> groupedStops(Registration r) {
  final o = organById(r.organ);
  final out = <(String, List<String>)>[];
  final known = <String>{};
  for (final (div, list) in o.divisions) {
    final on = [for (final s in list) if (r.stops.contains('$div/$s')) s];
    known.addAll([for (final s in list) '$div/$s']);
    if (on.isNotEmpty) out.add((div, on));
  }
  final other = [for (final s in r.stops) if (!known.contains(s)) s];
  if (other.isNotEmpty) out.add(('Other', other));
  return out;
}

// ---------------------------------------------------------------- read-only view

Future<void> showRegView(BuildContext context, RegMark m, GeneralRegs g, {VoidCallback? onEdit}) {
  final r = effectiveReg(m, g);
  final linked = g.byId(m.general);
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: regColor, borderRadius: BorderRadius.circular(6)),
              child: Text(regLabel(m, g),
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (r.name.isNotEmpty) Text(r.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text(organShort(r.organ) + (linked != null ? ' · general registration' : '')),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          if (r.stops.isEmpty) const Text('No stops written down.'),
          for (final (div, list) in groupedStops(r))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$div: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                TextSpan(text: list.join(' · ')),
              ])),
            ),
          if (r.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(r.note)),
          if (onEdit != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  onEdit();
                },
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
            ),
        ]),
      ),
    ),
  );
}

// ---------------------------------------------------------------- mark editor

/// Edits [m] in place when saved. Returns 'save', 'delete' or null (cancelled).
Future<String?> showRegMarkEditor(BuildContext context, RegMark m, GeneralRegs g, {bool isNew = false}) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _RegMarkEditor(m, g, isNew)));

class _RegMarkEditor extends StatefulWidget {
  final RegMark mark;
  final GeneralRegs gen;
  final bool isNew;
  const _RegMarkEditor(this.mark, this.gen, this.isNew);

  @override
  State<_RegMarkEditor> createState() => _RegMarkEditorState();
}

class _RegMarkEditorState extends State<_RegMarkEditor> {
  late final _number = TextEditingController(text: widget.mark.reg.number);
  late final _name = TextEditingController(text: widget.mark.reg.name);
  late final _note = TextEditingController(text: widget.mark.reg.note);
  late double _font = widget.mark.font;
  late String _organ = widget.mark.reg.organ;
  late String _general = widget.mark.general;
  late Set<String> _own = {...widget.mark.reg.stops};
  final Map<String, Set<String>> _genStops = {}; // edited stops of general registrations

  Registration? get _linked => widget.gen.byId(_general);
  Set<String> get _stops => _linked == null ? _own : _genStops.putIfAbsent(_general, () => {..._linked!.stops});

  void _save() {
    final m = widget.mark;
    m.font = _font;
    m.general = _general;
    m.reg
      ..organ = _organ
      ..number = _number.text.trim()
      ..name = _name.text.trim()
      ..note = _note.text.trim()
      ..stops = _linked == null ? _own.toList() : m.reg.stops;
    _genStops.forEach((id, stops) => widget.gen.byId(id)?.stops = stops.toList());
    Navigator.pop(context, 'save');
  }

  Future<void> _makeGeneral() async {
    final name = TextEditingController(text: _name.text.trim());
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Save as general registration'),
        content: TextField(
            controller: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name, e.g. Fonds 8, Grand chœur')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final r = Registration(shortId(), _organ,
        name: name.text.trim(), number: _number.text.trim(), stops: _own.toList(), note: _note.text.trim());
    setState(() {
      widget.gen.all.add(r);
      _general = r.id;
      _name.text = r.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final generals = widget.gen.of(_organ);
    final preview = _number.text.trim().isEmpty ? (_linked?.number ?? 'Reg') : _number.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'New registration mark' : 'Registration mark'),
        actions: [
          if (!widget.isNew)
            IconButton(
              tooltip: 'Delete this mark',
              onPressed: () => Navigator.pop(context, 'delete'),
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _number,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          decoration: const InputDecoration(
            labelText: 'Number / label on the page',
            helperText: 'e.g. the combination number saved in Hauptwerk: 12, or "12 → 13"',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Row(children: [
          const Text('Text size'),
          Expanded(
            child: Slider(
              min: 0.01,
              max: 0.12,
              value: _font.clamp(0.01, 0.12),
              onChanged: (v) => setState(() => _font = v),
            ),
          ),
        ]),
        // preview at a typical page width (about 400 px)
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: regColor.withValues(alpha: 0.16),
              border: Border.all(color: regColor.withValues(alpha: 0.6), width: 1.5),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(preview,
                style: TextStyle(color: regColor, fontWeight: FontWeight.bold, fontSize: _font * 400)),
          ),
        ),
        const Text('The box itself: drag its ↘ corner on the page (practice mode).',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
        const Divider(height: 28),
        Row(children: [
          const Text('Organ: '),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: _organ,
              items: [for (final o in organs) DropdownMenuItem(value: o.id, child: Text(o.name))],
              onChanged: (v) => setState(() {
                if (v == null || v == _organ) return;
                _organ = v;
                _general = '';
                _own = {};
              }),
            ),
          ),
        ]),
        Row(children: [
          const Text('General registration: '),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: generals.any((r) => r.id == _general) ? _general : '',
              items: [
                const DropdownMenuItem(value: '', child: Text('— none (stops of this mark) —')),
                for (final r in generals)
                  DropdownMenuItem(
                      value: r.id,
                      child: Text([if (r.number.isNotEmpty) r.number, if (r.name.isNotEmpty) r.name].join(' · '),
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _general = v ?? ''),
            ),
          ),
        ]),
        if (_linked != null)
          const Text('Changing these stops changes the general registration in every song.',
              style: TextStyle(fontSize: 12, color: Colors.orange))
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _makeGeneral,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Save these stops as a general registration'),
            ),
          ),
        TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name (optional), e.g. Plein jeu, Solo Cromorne')),
        StopPicker(organ: _organ, stops: _stops, onChanged: () => setState(() {})),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }
}

// ---------------------------------------------------------------- general registrations

class GeneralRegsScreen extends StatefulWidget {
  final GeneralRegs gen;
  const GeneralRegsScreen({super.key, required this.gen});

  @override
  State<GeneralRegsScreen> createState() => _GeneralRegsScreenState();
}

class _GeneralRegsScreenState extends State<GeneralRegsScreen> {
  late String _organ = currentOrgan.value;

  Future<void> _edit(Registration? r) async {
    final copy = r?.copy() ?? Registration(shortId(), _organ);
    final res = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => _GeneralEditor(copy, isNew: r == null)));
    if (res == null) return;
    setState(() {
      final i = widget.gen.all.indexWhere((x) => x.id == copy.id);
      if (res == 'delete') {
        if (i >= 0) widget.gen.all.removeAt(i);
      } else if (i >= 0) {
        widget.gen.all[i] = copy;
      } else {
        widget.gen.all.add(copy);
      }
    });
    await widget.gen.save();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.gen.of(_organ);
    return Scaffold(
      appBar: AppBar(title: const Text('General registrations')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('New')),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<String>(
            segments: [for (final o in organs) ButtonSegment(value: o.id, label: Text(organShort(o.id)))],
            selected: {_organ},
            onSelectionChanged: (v) => setState(() => _organ = v.first),
          ),
        ),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('None yet. Tap New, or "Save these stops as a general registration" in a mark.',
                textAlign: TextAlign.center),
          ),
        for (final r in list)
          ListTile(
            leading: CircleAvatar(
              backgroundColor: regColor,
              foregroundColor: Colors.white,
              child: Text(r.number.isEmpty ? '–' : r.number, style: const TextStyle(fontSize: 13)),
            ),
            title: Text(r.name.isEmpty ? '(no name)' : r.name),
            subtitle: Text(
                [for (final (d, s) in groupedStops(r)) '$d: ${s.join(', ')}'].join('  |  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            onTap: () => _edit(r),
          ),
        const SizedBox(height: 80),
      ]),
    );
  }
}

class _GeneralEditor extends StatefulWidget {
  final Registration reg;
  final bool isNew;
  const _GeneralEditor(this.reg, {required this.isNew});

  @override
  State<_GeneralEditor> createState() => _GeneralEditorState();
}

class _GeneralEditorState extends State<_GeneralEditor> {
  late final _number = TextEditingController(text: widget.reg.number);
  late final _name = TextEditingController(text: widget.reg.name);
  late final _note = TextEditingController(text: widget.reg.note);
  late final Set<String> _stops = {...widget.reg.stops};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('${organShort(widget.reg.organ)}: ${widget.isNew ? 'new' : 'edit'} registration'),
          actions: [
            if (!widget.isNew)
              IconButton(
                  tooltip: 'Delete',
                  onPressed: () => Navigator.pop(context, 'delete'),
                  icon: const Icon(Icons.delete_outline)),
            TextButton(
              onPressed: () {
                widget.reg
                  ..number = _number.text.trim()
                  ..name = _name.text.trim()
                  ..note = _note.text.trim()
                  ..stops = _stops.toList();
                Navigator.pop(context, 'save');
              },
              child: const Text('Save'),
            ),
          ],
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(
              controller: _number,
              decoration: const InputDecoration(labelText: 'Combination number in Hauptwerk (optional)')),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name, e.g. Fonds 8')),
          StopPicker(organ: widget.reg.organ, stops: _stops, onChanged: () => setState(() {})),
          const SizedBox(height: 12),
          TextField(
              controller: _note,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder())),
          const SizedBox(height: 40),
        ]),
      );
}
