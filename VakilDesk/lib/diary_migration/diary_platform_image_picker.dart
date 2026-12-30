import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class DiaryPlatformImagePicker {
  static const _channel = MethodChannel('com.vakildesk/diary_image_picker');

  bool get ownsTemporaryCopies =>
      defaultTargetPlatform == TargetPlatform.android;

  Future<XFile?> pickImage(ImageSource source) async {
    if (!ownsTemporaryCopies) {
      return ImagePicker().pickImage(source: source);
    }

    final path = await _channel.invokeMethod<String>(
      'pickDiaryImage',
      <String, Object>{'source': source.name},
    );
    return path == null ? null : XFile(path);
  }
}
