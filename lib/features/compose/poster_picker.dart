import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'compose_models.dart';

/// Result of picking a poster: the ready-to-send image, or why it failed.
class PosterPickResult {
  const PosterPickResult._(this.media, this.error, [this.sourcePath = '']);

  final ComposeMedia? media;
  final String? error;

  /// Where the picked file lives on the device (used by drafts).
  final String sourcePath;
}

/// Opens the gallery and prepares the picked photo for WhatsApp.
///
/// Camera photos are often 5–10 MB, so every image is resized (longest side
/// [maxSide] px) and re-encoded as JPEG. That keeps uploads small and fast and
/// accepts any format the decoder understands. Returns null when cancelled.
Future<PosterPickResult?> pickPosterImage({int maxSide = 1600}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.image,
    withData: true,
  );
  if (picked == null || picked.files.isEmpty) return null;
  final file = picked.files.first;
  final bytes =
      file.bytes ??
      (file.path != null ? await File(file.path!).readAsBytes() : null);
  if (bytes == null || bytes.isEmpty) {
    return const PosterPickResult._(null, 'Could not read that image.');
  }

  final jpeg = await compute(posterToJpeg, (bytes, maxSide));
  if (jpeg == null) {
    return const PosterPickResult._(
      null,
      'This image format is not supported. Pick a JPG, PNG or WEBP photo.',
    );
  }
  if (jpeg.length > ComposeMedia.maxBytes) {
    return const PosterPickResult._(null, 'Image is still larger than 5 MB.');
  }

  final base = file.name.contains('.')
      ? file.name.substring(0, file.name.lastIndexOf('.'))
      : file.name;
  return PosterPickResult._(
    ComposeMedia(
      kind: ComposeKind.poster,
      bytes: jpeg,
      fileName: '${base.isEmpty ? 'poster' : base}.jpg',
      mimeType: 'image/jpeg',
    ),
    null,
    file.path ?? '',
  );
}

/// Runs in a background isolate: decode, shrink, encode as JPEG.
@visibleForTesting
Uint8List? posterToJpeg((Uint8List, int) args) {
  final (bytes, maxSide) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  // Respect the camera's rotation flag before resizing.
  var image = img.bakeOrientation(decoded);
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide)
        : img.copyResize(image, height: maxSide);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 85));
}
