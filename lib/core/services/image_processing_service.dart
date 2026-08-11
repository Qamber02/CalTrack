import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ProcessedImage {
  const ProcessedImage({
    required this.bytes,
    required this.sha256Hash,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String sha256Hash;
  final String mimeType;
}

abstract final class ImageProcessingService {
  /// Downscales image to max ~1280px on longest edge and strips EXIF/GPS metadata.
  static Future<ProcessedImage> compressAndStripExif(File imageFile) async {
    final (Uint8List rawBytes, String hash) = await compute(
      (String path) async {
        final Uint8List bytes = await File(path).readAsBytes();
        final String sha = sha256.convert(bytes).toString();
        return (bytes, sha);
      },
      imageFile.path,
    );

    final Uint8List compressed = await FlutterImageCompress.compressWithList(
      rawBytes,
      minWidth: 1280,
      minHeight: 1280,
      quality: 80,
      format: CompressFormat.jpeg,
      keepExif: false, // Strips EXIF & GPS location metadata
    );

    return ProcessedImage(
      bytes: compressed,
      sha256Hash: hash,
      mimeType: 'image/jpeg',
    );
  }

  /// Creates a small 512px thumbnail in app-private storage if retainImage is enabled.
  static Future<String?> createThumbnail(File imageFile, String sha256Hash) async {
    try {
      final Directory dir = await getApplicationSupportDirectory();
      final String thumbDir = p.join(dir.path, 'thumbnails');
      await Directory(thumbDir).create(recursive: true);

      final String thumbPath = p.join(thumbDir, 'thumb_$sha256Hash.jpg');

      final Uint8List rawBytes = await imageFile.readAsBytes();
      final Uint8List compressed = await FlutterImageCompress.compressWithList(
        rawBytes,
        minWidth: 512,
        minHeight: 512,
        quality: 70,
        format: CompressFormat.jpeg,
        keepExif: false,
      );

      final File file = File(thumbPath);
      await file.writeAsBytes(compressed);
      return thumbPath;
    } catch (_) {
      // Thumbnail failure should not block scan pipeline
    }
    return null;
  }

  /// Deletes thumbnail files older than keepDays.
  static Future<int> purgeOldThumbnails(int keepDays) async {
    int deleted = 0;
    try {
      final Directory dir = await getApplicationSupportDirectory();
      final Directory thumbDir = Directory(p.join(dir.path, 'thumbnails'));
      if (!await thumbDir.exists()) return 0;

      final DateTime cutoff = DateTime.now().subtract(Duration(days: keepDays));

      await for (final FileSystemEntity entity in thumbDir.list()) {
        if (entity is File) {
          final FileStat stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
            deleted++;
          }
        }
      }
    } catch (_) {}
    return deleted;
  }
}
