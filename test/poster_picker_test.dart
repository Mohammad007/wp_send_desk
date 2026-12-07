import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wa_send_desk/features/compose/compose_models.dart';
import 'package:wa_send_desk/features/compose/poster_picker.dart';

void main() {
  test('big camera photo is shrunk to a small JPEG', () {
    // 4000x3000 PNG with detail, like a large phone photo.
    final photo = img.Image(width: 4000, height: 3000);
    for (var y = 0; y < 3000; y += 7) {
      for (var x = 0; x < 4000; x += 7) {
        photo.setPixelRgb(x, y, x % 256, y % 256, (x * y) % 256);
      }
    }
    final png = Uint8List.fromList(img.encodePng(photo));

    final jpeg = posterToJpeg((png, 1600))!;
    final out = img.decodeJpg(jpeg)!;

    expect(out.width, 1600);
    expect(out.height, 1200);
    expect(jpeg.length, lessThan(ComposeMedia.maxBytes));
    expect(jpeg.sublist(0, 2), [0xFF, 0xD8]); // JPEG header
  });

  test('small image keeps its size', () {
    final png = Uint8List.fromList(
      img.encodePng(img.Image(width: 800, height: 1000)),
    );
    final out = img.decodeJpg(posterToJpeg((png, 1600))!)!;
    expect((out.width, out.height), (800, 1000));
  });

  test('not an image returns null', () {
    expect(posterToJpeg((Uint8List.fromList([1, 2, 3, 4]), 1600)), isNull);
  });
}
