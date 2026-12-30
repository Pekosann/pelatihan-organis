import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/library_screen.dart';
import 'screens/lists_screen.dart';
import 'screens/scan_screen.dart';
import 'screens/theme_button.dart';
import 'screens/type_screen.dart';
import 'setlists.dart';
import 'storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MusicSheetApp());
}

class MusicSheetApp extends StatelessWidget {
  const MusicSheetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: colorMode,
      builder: (context, mode, _) => MaterialApp(
      title: 'Music Sheet',
      themeMode: mode == 'dark' ? ThemeMode.dark : ThemeMode.light,
      theme: appTheme(mode),
      darkTheme: darkAppTheme,
      home: const PermissionGate(child: HomeShell()),
    ),
    );
  }
}

/// Asks once for "All files access" (needed to share files with the PC over USB).
class PermissionGate extends StatefulWidget {
  final Widget child;
  const PermissionGate({super.key, required this.child});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> with WidgetsBindingObserver {
  bool? _ok;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _ok != true) _check();
  }

  Future<void> _check() async {
    final ok = await hasStoragePermission();
    if (ok) {
      await ensureDirs();
      await loadPrefs();
    }
    if (mounted) setState(() => _ok = ok);
  }

  @override
  Widget build(BuildContext context) {
    if (_ok == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_ok!) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.folder_shared, size: 64),
            const SizedBox(height: 16),
            const Text('Allow file access',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text(
              'Music Sheet keeps its files in Documents/MusicSheet so your PC can sync '
              'them over USB. Please turn on "Allow access to manage all files" on the next screen.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () async {
                await requestStoragePermission();
                await _check();
              },
              child: const Text('Continue'),
            ),
          ]),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _scanKey = GlobalKey<ScanScreenState>();
  final _libraryKey = GlobalKey<LibraryScreenState>();
  final _listsKey = GlobalKey<ListsScreenState>();
  final _typeKey = GlobalKey<TypeScreenState>();

  // Share menu / "Open with": files arrive from MainActivity.kt and go to the Scan tab.
  static const _share = MethodChannel('musicsheet/share');

  @override
  void initState() {
    super.initState();
    _share.setMethodCallHandler((call) async {
      if (call.method == 'sharedReady') await _takeShared();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  Future<void> _takeShared() async {
    List<String> files;
    try {
      files = List<String>.from(await _share.invokeMethod<List<Object?>>('takeShared') ?? const []);
    } catch (_) {
      return;
    }
    if (files.isEmpty || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst); // e.g. close an open viewer
    setState(() => _tab = 0);
    await _scanKey.currentState?.importFiles(files);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        ScanScreen(key: _scanKey, onSaved: () => _libraryKey.currentState?.reload()),
        LibraryScreen(key: _libraryKey),
        ListsScreen(key: _listsKey),
        TypeScreen(key: _typeKey),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          if (i == 1) _libraryKey.currentState?.reload();
          if (i == 2) _listsKey.currentState?.reload();
          if (i == 3) _typeKey.currentState?.reload();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.document_scanner_outlined), label: 'Scan'),
          NavigationDestination(icon: Icon(Icons.library_music_outlined), label: 'Library'),
          NavigationDestination(icon: Icon(Icons.queue_music), label: 'Lists'),
          NavigationDestination(icon: Icon(Icons.keyboard_outlined), label: 'Type'),
        ],
      ),
    );
  }
}
