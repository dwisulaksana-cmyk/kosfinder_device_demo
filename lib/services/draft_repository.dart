import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DraftRepository {
  static const _draftKey = 'kosfinder_device_demo_draft_v1';

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  Future<Map<String, dynamic>> load() async {
    final json = await _prefs.getString(_draftKey);
    if (json == null) {
      return {};
    }

    final decoded = jsonDecode(json);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    return {};
  }

  Future<void> save(Map<String, dynamic> draft) async {
    await _prefs.setString(_draftKey, jsonEncode(draft));
  }

  Future<String> savePermanentPhoto(XFile selected) async {
    final ext = selected.name.split('.').last.toLowerCase();
    if (!{'jpg', 'jpeg', 'png'}.contains(ext)) {
      throw FormatException('Foto harus berupa JPG/JPEG/PNG.');
    }

    if (await selected.length() > 5 * 1024 * 1024) {
      throw FormatException('Ukuran foto maksimal 5 MB.');
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    final folder = Directory('${documentsDirectory.path}/kosfinder_photos');
    await folder.create(recursive: true);

    final outputPath =
        '${folder.path}/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await selected.saveTo(outputPath);
    return outputPath;
  }
}
