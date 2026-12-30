// ML Kit text recognition (on-device, offline; Chinese model also reads Latin text).
import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdf/widgets.dart' as pw;

import 'analysis.dart';
import 'models.dart';

class PageReader {
  final _recognizer = TextRecognizer(script: TextRecognitionScript.chinese);

  Future<ScannedPage> read(String imagePath, List<String> ignore) async {
    // upright size (EXIF orientation applied), same as the PDF page will use
    final img = pw.MemoryImage(await File(imagePath).readAsBytes());
    final w = (img.width ?? 1).toDouble(), h = (img.height ?? 1).toDouble();
    final result = await _recognizer.processImage(InputImage.fromFilePath(imagePath));
    final lines = <OcrLine>[
      for (final b in result.blocks)
        for (final l in b.lines)
          OcrLine(l.text, l.boundingBox.left, l.boundingBox.top, l.boundingBox.width, l.boundingBox.height),
    ];
    return ScannedPage(imagePath, w, h, analyzePage(lines, w, h, ignore: ignore));
  }

  Future<void> close() => _recognizer.close();
}
