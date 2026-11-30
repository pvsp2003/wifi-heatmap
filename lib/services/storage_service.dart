import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import '../models/survey.dart';

/// Saves and loads surveys as JSON files in the app's private folder:
///
///   `[app documents]/surveys/[id].json`          ← the survey data
///   `[app documents]/floorplans/plan_[id].jpg`   ← copied floor-plan images
///
/// These folders are deleted automatically if the app is uninstalled.
class StorageService {
  StorageService._();

  static Future<Directory> _folder(String name) async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/$name');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Directory> _surveysDir() => _folder('surveys');
  static Future<Directory> _floorPlansDir() => _folder('floorplans');

  /// All saved surveys, newest first. Broken files are skipped.
  static Future<List<Survey>> listSurveys() async {
    final dir = await _surveysDir();
    final surveys = <Survey>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entity.readAsString());
        surveys.add(Survey.fromJson(Map<String, dynamic>.from(json as Map)));
      } catch (_) {
        // Ignore unreadable files instead of crashing.
      }
    }
    surveys.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return surveys;
  }

  /// Writes (or overwrites) the survey's JSON file.
  static Future<void> saveSurvey(Survey survey) async {
    final dir = await _surveysDir();
    final file = File('${dir.path}/${survey.id}.json');
    // Write to a temp file first, then rename — so a crash mid-write can't
    // leave a half-written, corrupted file behind.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(survey.toJson()));
    await tmp.rename(file.path);
  }

  /// Deletes the survey and its floor-plan image.
  static Future<void> deleteSurvey(Survey survey) async {
    final dir = await _surveysDir();
    final file = File('${dir.path}/${survey.id}.json');
    if (await file.exists()) await file.delete();
    final image = survey.imageFileName;
    if (image != null) await deleteFloorPlan(image);
  }

  /// The image file for a survey's floor plan.
  static Future<File> floorPlanFile(String fileName) async {
    final dir = await _floorPlansDir();
    return File('${dir.path}/$fileName');
  }

  static Future<void> deleteFloorPlan(String fileName) async {
    final file = await floorPlanFile(fileName);
    if (await file.exists()) await file.delete();
  }

  /// Copies a picked image into the app folder and creates a survey for it.
  static Future<Survey> createImageSurvey({
    required String sourcePath,
    required String name,
  }) async {
    final now = DateTime.now();
    final id = now.millisecondsSinceEpoch.toString();

    // Keep the original extension (.jpg / .png) if it looks sensible.
    var ext = '.jpg';
    final dot = sourcePath.lastIndexOf('.');
    if (dot != -1 && sourcePath.length - dot <= 5) ext = sourcePath.substring(dot);

    final dir = await _floorPlansDir();
    final fileName = 'plan_$id$ext';
    final copy = await File(sourcePath).copy('${dir.path}/$fileName');

    return Survey(
      id: id,
      name: name,
      type: FloorPlanType.image,
      imageFileName: fileName,
      aspectRatio: await _imageAspectRatio(copy),
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Decodes the image just to learn its width ÷ height.
  static Future<double> _imageAspectRatio(File file) async {
    final codec = await ui.instantiateImageCodec(await file.readAsBytes());
    final frame = await codec.getNextFrame();
    final ratio = frame.image.width / frame.image.height;
    frame.image.dispose();
    codec.dispose();
    return ratio;
  }
}
