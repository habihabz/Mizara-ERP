import 'dart:typed_data';

/// Phone apps scan live with the camera (mobile_scanner); reading a photo is only needed in the browser version.
const bool canDecodeBarcodePhotos = false;

const String barcodeLibraryUrl = '';

class BarcodeReaderUnavailable implements Exception {
  final String detail;
  BarcodeReaderUnavailable(this.detail);
  @override
  String toString() => detail;
}

Future<String?> decodeBarcodePhoto(Uint8List bytes) async => null;
