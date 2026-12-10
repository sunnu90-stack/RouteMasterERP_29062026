// ============================================================
// slim_upload.dart — part of liquid_logistics main library
// Smaller pictures before they leave the phone: less mobile data for
// users and lower cloud bills for NavGati (OCR, AI reading, storage).
//   • Camera / gallery photos: ImagePicker shrinks them while taking them
//     (SlimUpload.pickDocPhoto / docMaxSide / docQuality).
//   • Pictures chosen as files (JPG / PNG): SlimUpload.forUpload re-saves
//     them as JPEG, longest side 1600 px, in a background isolate.
// PDFs and voice notes are sent as they are.
// DO NOT add imports here — all imports live in main.dart
// ============================================================
part of 'package:liquid_logistics/main.dart';

class SlimUpload {
  SlimUpload._();

  /// Document photos (RC, DL, Aadhaar, LR, invoices): sharp enough to read
  /// and for OCR, usually 150–400 KB instead of 2–6 MB.
  static const double docMaxSide = 1600;
  static const int docQuality = 75;

  /// Trip proof photos (Loaded / Unloaded) are stored inside the database,
  /// so they are kept smaller still.
  static const double proofMaxSide = 1280;
  static const int proofQuality = 40;

  /// Files at or below this size are sent as they are.
  static const int _keepBelowBytes = 300 * 1024;

  /// Takes a document photo already shrunk by the camera / gallery picker.
  static Future<XFile?> pickDocPhoto(ImageSource source,
          {CameraDevice camera = CameraDevice.rear}) =>
      ImagePicker().pickImage(
          source: source,
          imageQuality: docQuality,
          maxWidth: docMaxSide,
          maxHeight: docMaxSide,
          preferredCameraDevice: camera);

  static bool isPicture(String nameOrPath) =>
      RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false)
          .hasMatch(nameOrPath);

  /// The picture made smaller (JPEG, longest side [maxSide]) when that
  /// saves space; otherwise the original bytes. Never throws.
  static Future<Uint8List> forUpload(Uint8List bytes,
      {int maxSide = 1600, int quality = docQuality}) async {
    if (bytes.length <= _keepBelowBytes) return bytes;
    try {
      final out = await compute(_slimPicture,
          <String, Object>{'b': bytes, 's': maxSide, 'q': quality});
      if (out.length < bytes.length) {
        debugPrint(
            'SlimUpload: ${bytes.length ~/ 1024} KB -> ${out.length ~/ 1024} KB');
        return out;
      }
    } catch (e) {
      debugPrint('SlimUpload skipped: $e');
    }
    return bytes;
  }

  /// A file's bytes, made smaller first when it is a JPG / PNG / WebP.
  static Future<Uint8List> fileForUpload(String path,
      {int maxSide = 1600, int quality = docQuality}) async {
    final bytes = await File(path).readAsBytes();
    if (!isPicture(path)) return bytes;
    return forUpload(bytes, maxSide: maxSide, quality: quality);
  }

  /// JPEG / PNG from the first bytes (after [forUpload] most pictures are
  /// JPEG, even if the original was a PNG).
  static String mimeOf(Uint8List b, String fallback) {
    if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E) {
      return 'image/png';
    }
    return fallback;
  }
}

/// Runs in a background isolate (compute), so the screen doesn't freeze.
Uint8List _slimPicture(Map<String, Object> a) {
  final src = a['b'] as Uint8List;
  final maxSide = a['s'] as int;
  final quality = a['q'] as int;
  final decoded = imglib.decodeImage(src);
  if (decoded == null) return src;
  // Camera photos keep "rotate me" in their EXIF data; apply it first.
  var im = imglib.bakeOrientation(decoded);
  final longest = im.width > im.height ? im.width : im.height;
  if (longest > maxSide) {
    im = im.width >= im.height
        ? imglib.copyResize(im,
            width: maxSide, interpolation: imglib.Interpolation.average)
        : imglib.copyResize(im,
            height: maxSide, interpolation: imglib.Interpolation.average);
  }
  if (im.hasAlpha) {
    // Transparent parts (PNG) become white instead of black in a JPEG.
    final bg = imglib.Image(width: im.width, height: im.height);
    imglib.fill(bg, color: imglib.ColorRgb8(255, 255, 255));
    im = imglib.compositeImage(bg, im);
  }
  return imglib.encodeJpg(im, quality: quality);
}
