import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:flutter/material.dart';

Future<bool> sendToPrinter(
  BuildContext context,
  String name,
  Uint8List bytes,
) => Printing.layoutPdf(name: name, onLayout: (_) => bytes);
