import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Browser version: reads a barcode from a photo with zxing-wasm 3.1.8, served by our own server from web/zxing/
/// (zxing-reader.js = dist/iife/reader/index.js with its .wasm address pointed at zxing/ next to it, so no CDN is
/// needed: some iPhones block cdn.jsdelivr.net). Used on iPhone, where the live camera preview in the page is
/// unreliable; the iPhone's own camera takes the photo instead.
final String barcodeLibraryUrl = Uri.base.resolve('zxing/zxing-reader.js').toString();

/// Thrown when the reader script or its engine could not be loaded.
class BarcodeReaderUnavailable implements Exception {
  final String detail;
  BarcodeReaderUnavailable(this.detail);
  @override
  String toString() => detail;
}

const bool canDecodeBarcodePhotos = true;

@JS('ZXingWASM')
external _ZXing? get _zxing;

extension type _ZXing._(JSObject _) implements JSObject {
  external JSPromise<JSArray<_Result>> readBarcodes(JSAny input, JSAny options);
}

extension type _Result._(JSObject _) implements JSObject {
  external String get text;
  external bool get isValid;
}

Future<void>? _loading;

Future<void> _load() {
  if (_zxing != null) return Future.value();
  return _loading ??= () async {
    final done = Completer<void>();
    final s = web.HTMLScriptElement()
      ..src = barcodeLibraryUrl
      ..async = true;
    s.onload = ((web.Event _) => done.complete()).toJS;
    s.onerror = ((web.Event _) => done.completeError(BarcodeReaderUnavailable('could not load $barcodeLibraryUrl'))).toJS;
    web.document.head!.append(s);
    try {
      await done.future.timeout(const Duration(seconds: 20),
          onTimeout: () => throw BarcodeReaderUnavailable('timed out loading the reader'));
    } catch (_) {
      _loading = null; // let the next try load it again
      rethrow;
    }
  }();
}

/// The first barcode in the photo, or null when none could be read.
Future<String?> decodeBarcodePhoto(Uint8List bytes) async {
  await _load();
  final zx = _zxing;
  if (zx == null) throw BarcodeReaderUnavailable('the reader did not start');
  final blob = web.Blob([bytes.toJS].toJS);
  final options = {'tryHarder': true, 'tryRotate': true, 'tryInvert': true, 'maxNumberOfSymbols': 1}.jsify()!;
  final results = (await zx.readBarcodes(blob, options).toDart).toDart;
  for (final r in results) {
    final text = r.text.trim();
    if (r.isValid && text.isNotEmpty) return text;
  }
  return null;
}
