import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../features/campaigns/campaign_runner.dart';
import '../database/app_database.dart';
import '../evolution_api/evolution_api_client.dart';
import '../security/secret_storage.dart';

/// Debug-only: build with `--dart-define=WA_PROBE_NUMBER=91XXXXXXXXXX` to
/// send one text and one poster to that number at startup and print the
/// server's replies to logcat. Does nothing in normal builds.
const String _probeNumber = String.fromEnvironment('WA_PROBE_NUMBER');

Future<void> runSendProbeIfRequested(AppDatabase db) async {
  if (!kDebugMode || _probeNumber.isEmpty) return;
  final settings = await CampaignRunner.loadSettings(
    db,
    FlutterSecretStorage(),
  );
  final key = await FlutterSecretStorage().readToken();
  if (key == null) {
    debugPrint('WA_PROBE no api key saved');
    return;
  }
  var base = settings.apiBaseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  final inst = Uri.encodeComponent(settings.instanceName.trim());

  Future<void> post(String label, EvolutionSendRequest req) async {
    final payload = req.toPayload();
    final started = DateTime.now();
    try {
      final res = await http
          .post(
            Uri.parse('$base/${req.endpointPath}/$inst'),
            headers: {
              'apikey': key,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 120));
      final body = res.body.length > 800
          ? '${res.body.substring(0, 800)}...'
          : res.body;
      debugPrint(
        'WA_PROBE $label -> HTTP ${res.statusCode} in '
        '${DateTime.now().difference(started).inMilliseconds}ms: $body',
      );
    } catch (e) {
      debugPrint('WA_PROBE $label -> error: $e');
    }
  }

  await post(
    'text',
    EvolutionSendRequest(
      numberDigits: _probeNumber,
      isTemplate: false,
      textBody: 'WA Send Desk test: text message',
    ),
  );

  final png = await _drawPoster();
  debugPrint('WA_PROBE poster png bytes=${png.length}');
  await post(
    'poster',
    EvolutionSendRequest(
      numberDigits: _probeNumber,
      isTemplate: false,
      textBody: 'WA Send Desk test: poster + text',
      mediaBase64: base64Encode(png),
      mediaMimeType: 'image/png',
      mediaFileName: 'poster.png',
    ),
  );

  // A photo-sized image (~4 MB), like a picture from the phone's camera.
  final big = await _drawNoise(820, 1000);
  debugPrint('WA_PROBE big png bytes=${big.length}');
  await post(
    'poster-big',
    EvolutionSendRequest(
      numberDigits: _probeNumber,
      isTemplate: false,
      textBody: 'WA Send Desk test: big poster',
      mediaBase64: base64Encode(big),
      mediaMimeType: 'image/png',
      mediaFileName: 'big.png',
    ),
  );
}

Future<Uint8List> _drawNoise(int w, int h) async {
  final rnd = Uint8List(w * h * 4);
  var seed = 7;
  for (var i = 0; i < rnd.length; i++) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    rnd[i] = (i % 4 == 3) ? 255 : (seed >> 16) & 0xff;
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rnd,
    w,
    h,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  final image = await completer.future;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// A simple 1080×1350 green poster, drawn in memory.
Future<Uint8List> _drawPoster() async {
  const w = 1080.0, h = 1350.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(w, h), [
        const Color(0xFF13806B),
        const Color(0xFF0A5547),
      ]),
  );
  final tp = TextPainter(
    text: const TextSpan(
      text: 'WA Send Desk\nPoster test',
      style: TextStyle(
        color: Colors.white,
        fontSize: 96,
        fontWeight: FontWeight.w800,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: w - 120);
  tp.paint(canvas, Offset((w - tp.width) / 2, (h - tp.height) / 2));
  final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
