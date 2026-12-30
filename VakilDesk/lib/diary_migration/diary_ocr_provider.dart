import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

enum DiaryOcrScript { latin, devanagari }

abstract interface class DiaryOcrProvider {
  Future<String> recognize(File image, {required DiaryOcrScript script});
}

class GoogleMlKitOfflineOcrProvider implements DiaryOcrProvider {
  @override
  Future<String> recognize(File image, {required DiaryOcrScript script}) async {
    final recognizer = TextRecognizer(
      script: script == DiaryOcrScript.latin
          ? TextRecognitionScript.latin
          : TextRecognitionScript.devanagiri,
    );
    try {
      final result = await recognizer.processImage(
        InputImage.fromFilePath(image.path),
      );
      return result.text;
    } finally {
      await recognizer.close();
    }
  }
}

class MockDiaryOcrProvider implements DiaryOcrProvider {
  MockDiaryOcrProvider({this.text = '', this.error});

  final String text;
  final Object? error;

  @override
  Future<String> recognize(File image, {required DiaryOcrScript script}) async {
    if (error case final error?) throw error;
    return text;
  }
}
