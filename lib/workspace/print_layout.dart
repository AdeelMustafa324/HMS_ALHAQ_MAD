import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

// Create fonts per document. The PDF library subsets glyphs during serialization.
Future<pw.ThemeData> printTheme() async {
  final fonts = [
    for (final name in [
      'NotoSans-Regular',
      'NotoSans-Bold',
      'NotoSansArabic-Regular',
    ])
      pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf')),
  ];
  return pw.ThemeData.withFont(
    base: fonts[0],
    bold: fonts[1],
    italic: fonts[0],
    boldItalic: fonts[1],
    fontFallback: [fonts[2]],
  );
}

pw.TextDirection printDirection(String text) =>
    RegExp(r'[\u0600-\u06ff\u0750-\u077f\u08a0-\u08ff]').hasMatch(text)
    ? pw.TextDirection.rtl
    : pw.TextDirection.ltr;
// Keep the whole Arabic run in one font so shaping can join adjacent letters.
pw.Text printText(
  pw.ThemeData theme,
  String text, {
  double size = 11,
  bool span = false,
}) {
  final rtl = printDirection(text) == pw.TextDirection.rtl;
  final style = theme.defaultTextStyle;
  return pw.Text(
    text,
    textDirection: printDirection(text),
    overflow: span ? pw.TextOverflow.span : null,
    style: pw.TextStyle(
      fontSize: size,
      lineSpacing: span ? 3 : 0,
      font: rtl ? style.fontFallback.first : style.font,
      fontFallback: rtl ? [style.font!] : style.fontFallback,
    ),
  );
}

pw.Widget printField(pw.ThemeData theme, String label, String text) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    pw.SizedBox(
      width: 106,
      child: pw.Text(
        label,
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
      ),
    ),
    pw.Expanded(child: printText(theme, text.isEmpty ? 'Not recorded' : text)),
  ],
);
