import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

// The browser test binding has no app engine to dispatch flutter/assets.
// Serve the same local TTF bytes through the Flutter test server.
void loadTestPrintAssets() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) return;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (message) async {
        if (message == null) return null;
        final key = utf8.decode(
          message.buffer.asUint8List(
            message.offsetInBytes,
            message.lengthInBytes,
          ),
        );
        if (!key.startsWith('assets/fonts/') || !key.endsWith('.ttf')) {
          return null;
        }
        final uri = Uri.base.resolve('/qa_fonts/${key.split('/').last}');
        final bytes = await http.readBytes(uri);
        return ByteData.sublistView(bytes);
      });
}
