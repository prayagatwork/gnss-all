import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/gps_fix.dart';
import 'jpeg_gps_exif.dart';
import 'visible_geotag_overlay.dart';

class GeotaggedPhotoSaver {
  static Future<String?> save({
    required String sourcePath,
    required GpsFix fix,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;

    final directory = await _photoDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final bytes = await source.readAsBytes();
    final visibleTaggedBytes = _drawVisibleGeotag(bytes, fix);
    final taggedBytes = JpegGpsExif.geotag(visibleTaggedBytes, fix);
    final output = File('${directory.path}/${_fileName(DateTime.now())}');
    await output.writeAsBytes(taggedBytes, flush: true);
    return output.path;
  }

  static Future<Directory> _photoDirectory() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory('${documents.path}/GNSS TrackMap/Photos');
    } catch (_) {
      return Directory('${Directory.systemTemp.path}/GNSS TrackMap/Photos');
    }
  }

  static String _fileName(DateTime value) {
    String pad(int number, [int width = 2]) =>
        number.toString().padLeft(width, '0');
    return 'geotag_${pad(value.year, 4)}${pad(value.month)}${pad(value.day)}_'
        '${pad(value.hour)}${pad(value.minute)}${pad(value.second)}'
        '${pad(value.millisecond, 3)}.jpg';
  }

  static Uint8List _drawVisibleGeotag(Uint8List bytes, GpsFix fix) {
    final image = img.decodeImage(bytes);
    if (image == null) return bytes;

    final lines = VisibleGeotagOverlay.lines(fix);

    const padding = 18;
    const lineHeight = 18;
    final bannerHeight = padding * 2 + lines.length * lineHeight;
    final top = (image.height - bannerHeight).clamp(0, image.height);
    img.drawRect(
      image,
      x1: 0,
      y1: top,
      x2: image.width,
      y2: image.height,
      color: img.ColorRgba8(0, 0, 0, 178),
    );

    var y = top + padding;
    for (final line in lines) {
      img.drawString(
        image,
        line,
        font: img.arial14,
        x: padding,
        y: y,
        color: img.ColorRgb8(255, 255, 255),
      );
      y += lineHeight;
    }

    return Uint8List.fromList(img.encodeJpg(image, quality: 92));
  }
}
