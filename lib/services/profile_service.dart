// Profile (Me page): display name + display picture (DP).
//
// Stored LOCALLY only — this wallet has no server for profiles:
//   - Name: SharedPreferences.
//   - DP: the picked image is copied into the app documents directory and
//     only its local path is saved in SharedPreferences. The picture is
//     never uploaded anywhere.
//
// The image picker is wrapped in [ProfileImagePicker] so tests can inject
// a fake instead of opening the gallery.

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Picks one image from the gallery. The real implementation uses
/// image_picker; tests inject a fake.
abstract class ProfileImagePicker {
  Future<XFile?> pickImage();
}

class GalleryImagePicker implements ProfileImagePicker {
  final ImagePicker _picker = ImagePicker();

  @override
  Future<XFile?> pickImage() =>
      _picker.pickImage(source: ImageSource.gallery);
}

class ProfileService {
  ProfileService({
    SharedPreferences? prefs,
    Directory? documentsDir,
    ProfileImagePicker? imagePicker,
  })  : _prefsOverride = prefs,
        _documentsDirOverride = documentsDir,
        _imagePicker = imagePicker ?? GalleryImagePicker();

  static const String nameKey = 'profile_name';
  static const String dpPathKey = 'profile_dp_path';

  /// Shown when the user has not set a name yet.
  static const String defaultName = 'My Wallet';

  static const String dpFileName = 'profile_dp.jpg';

  final SharedPreferences? _prefsOverride;
  final Directory? _documentsDirOverride;
  final ProfileImagePicker _imagePicker;

  Future<SharedPreferences> _prefs() async =>
      _prefsOverride ?? await SharedPreferences.getInstance();

  Future<Directory> _docsDir() async =>
      _documentsDirOverride ?? await getApplicationDocumentsDirectory();

  /// Saved display name, or [defaultName] when none is set.
  Future<String> getName() async {
    final prefs = await _prefs();
    final name = prefs.getString(nameKey)?.trim();
    if (name == null || name.isEmpty) return defaultName;
    return name;
  }

  /// Saves the display name. An empty name clears it (back to default).
  Future<void> setName(String name) async {
    final prefs = await _prefs();
    final value = name.trim();
    if (value.isEmpty) {
      await prefs.remove(nameKey);
    } else {
      await prefs.setString(nameKey, value);
    }
  }

  /// Local path of the saved DP, or null when none is set (or the file
  /// was deleted outside the app).
  Future<String?> getDpPath() async {
    final prefs = await _prefs();
    final path = prefs.getString(dpPathKey);
    if (path == null || path.isEmpty) return null;
    if (!await File(path).exists()) return null;
    return path;
  }

  /// Lets the user pick a gallery image and saves a local copy.
  /// Returns the saved path, or null when the user cancels the picker.
  Future<String?> pickAndSaveDp() async {
    final picked = await _imagePicker.pickImage();
    if (picked == null) return null;
    final dir = await _docsDir();
    final target = File('${dir.path}/$dpFileName');
    await File(picked.path).copy(target.path);
    final prefs = await _prefs();
    await prefs.setString(dpPathKey, target.path);
    return target.path;
  }

  /// Removes the saved DP (file + saved path).
  Future<void> removeDp() async {
    final prefs = await _prefs();
    final path = prefs.getString(dpPathKey);
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    await prefs.remove(dpPathKey);
  }
}
