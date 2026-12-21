import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

Future<bool> sendToPrinter(
  BuildContext context,
  String name,
  Uint8List bytes,
) async {
  if (!context.mounted) return false;
  // Only open the tab on a direct gesture, after the server authorized the PDF.
  bool blocked = false;
  final opened = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: const Text('Printable PDF'),
        content: Text(
          blocked ? 'Allow pop-ups for this site, then try again.' : 'Open the PDF in a new tab and use the browser print button. Close the tab when finished to protect patient privacy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final blob = web.Blob(
                [bytes.toJS].toJS,
                web.BlobPropertyBag(type: 'application/pdf'),
              );
              final url = web.URL.createObjectURL(blob);
              final tab = web.window.open(url, '_blank');
              if (tab == null) {
                web.URL.revokeObjectURL(url);
                refresh(() => blocked = true);
                return;
              }
              tab.opener = null;
              Timer(
                const Duration(minutes: 1),
                () => web.URL.revokeObjectURL(url),
              );
              Navigator.pop(dialog, true);
            },
            child: const Text('Open PDF'),
          ),
        ],
      ),
    ),
  );
  return opened == true;
}
