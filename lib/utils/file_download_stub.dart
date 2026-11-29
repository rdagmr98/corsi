import 'dart:typed_data';
import 'package:printing/printing.dart';

Future<void> downloadBytes(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async {
  await Printing.sharePdf(bytes: bytes, filename: filename);
}

Future<String?> pickTextFile({String accept = '.json'}) async => null;

Future<Uint8List?> pickBytesFile({String accept = '.zip'}) async => null;
