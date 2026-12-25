/// Native Android photo/gallery receipt picker over MethodChannel.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Selected receipt image bytes ready for chat display and Gemini multimodal input.
@immutable
class PickedReceiptImage {
  const PickedReceiptImage({
    required this.bytes,
    required this.mimeType,
    required this.name,
  });

  final Uint8List bytes;
  final String mimeType;
  final String name;
}

/// Bridges Flutter UI to the native Android receipt photo picker and camera.
class MediaPickerService {
  MediaPickerService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('saldo/media');

  final MethodChannel _channel;

  Future<PickedReceiptImage?> pickReceiptFromGallery() =>
      _invokePicker('pickImage');

  Future<PickedReceiptImage?> captureReceiptPhoto() =>
      _invokePicker('capturePhoto');

  Future<PickedReceiptImage?> _invokePicker(String method) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(method);
      if (raw == null) return null;
      final bytes = raw['bytes'];
      if (bytes is! Uint8List || bytes.isEmpty) return null;
      return PickedReceiptImage(
        bytes: bytes,
        mimeType: (raw['mimeType'] as String?) ?? 'image/jpeg',
        name: (raw['name'] as String?) ?? 'receipt.jpg',
      );
    } on MissingPluginException {
      return null;
    } on FlutterError {
      return null;
    } on AssertionError {
      return null;
    }
  }
}
