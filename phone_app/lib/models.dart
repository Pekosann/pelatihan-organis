import 'analysis.dart';

const languages = ['Mandarin', 'English', 'Indonesian', 'Latin', 'Other'];
const categories = ['church', 'pop', 'classical'];

/// Same mapping as sort_sheets.py target_folder().
String folderFor(String language, String category) {
  if (category == 'pop') return 'Pop';
  if (category == 'classical') return 'classic';
  return const {
        'Mandarin': 'church-mandarin',
        'English': 'church-english',
        'Indonesian': 'church-indonesian',
        'Latin': 'church-latin',
      }[language] ??
      'church-other';
}

class ScannedPage {
  final String imagePath;
  final double width, height; // upright image size in pixels
  final PageInfo info;
  ScannedPage(this.imagePath, this.width, this.height, this.info);

  Map<String, dynamic> toJson() =>
      {'image': imagePath, 'w': width, 'h': height, 'info': info.toJson()};
  factory ScannedPage.fromJson(Map<String, dynamic> j) => ScannedPage(
      j['image'], (j['w'] as num).toDouble(), (j['h'] as num).toDouble(),
      PageInfo.fromJson(Map<String, dynamic>.from(j['info'])));
}

class SongDraft {
  final String id;
  List<ScannedPage> pages;
  String titleOriginal, titleEnglish, language, category, folder, composer, arrangement, lyrics;
  bool process;
  bool folderManual;

  SongDraft({
    required this.id,
    required this.pages,
    this.titleOriginal = '',
    this.titleEnglish = '',
    this.language = 'Other',
    this.category = 'church',
    String? folder,
    this.composer = '',
    this.arrangement = '',
    this.lyrics = '',
    this.process = true,
    this.folderManual = false,
  }) : folder = folder ?? folderFor(language, category);

  /// Same naming as sort_sheets.song_basename(): `<original> <English>`.
  String get baseName {
    final o = titleOriginal.trim(), e = titleEnglish.trim();
    String s;
    if (o.isEmpty) {
      s = e;
    } else if (e.isEmpty || e.toLowerCase() == o.toLowerCase() || o.toLowerCase().contains(e.toLowerCase())) {
      s = o;
    } else {
      s = '$o $e';
    }
    s = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 150 ? s.substring(0, 150) : s;
  }

  bool get hasTitle => baseName.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'pages': pages.map((p) => p.toJson()).toList(),
        'title_original': titleOriginal,
        'title_english': titleEnglish,
        'language': language,
        'category': category,
        'folder': folder,
        'composer': composer,
        'arrangement': arrangement,
        'lyrics': lyrics,
        'process': process,
        'folder_manual': folderManual,
      };

  factory SongDraft.fromJson(Map<String, dynamic> j) => SongDraft(
        id: j['id'],
        pages: (j['pages'] as List).map((p) => ScannedPage.fromJson(Map<String, dynamic>.from(p))).toList(),
        titleOriginal: j['title_original'] ?? '',
        titleEnglish: j['title_english'] ?? '',
        language: j['language'] ?? 'Other',
        category: j['category'] ?? 'church',
        folder: j['folder'],
        composer: j['composer'] ?? '',
        arrangement: j['arrangement'] ?? '',
        lyrics: j['lyrics'] ?? '',
        process: j['process'] ?? true,
        folderManual: j['folder_manual'] ?? false,
      );
}
