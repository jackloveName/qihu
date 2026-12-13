import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DocumentPreviewMessage {
  const DocumentPreviewMessage({
    required this.requestId,
    required this.payload,
  });

  final String requestId;
  final Object? payload;
}

/// Bridges in-app document pages to the native iOS container.
///
/// The native side owns the full-screen presentation and reports messages or
/// dismissal back through the same channel.
abstract final class DocumentPreviewService {
  static const _channel = MethodChannel('com.petcare.qihu/documentPreview');
  static final _messages = StreamController<DocumentPreviewMessage>.broadcast();
  static final _closed = StreamController<String>.broadcast();
  static bool _handlerInstalled = false;

  static Stream<DocumentPreviewMessage> get messages => _messages.stream;
  static Stream<String> get closed => _closed.stream;

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static void _ensureHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      final arguments = _map(call.arguments);
      final requestId = arguments['requestId']?.toString() ?? '';
      switch (call.method) {
        case 'documentMessage':
          _messages.add(
            DocumentPreviewMessage(
              requestId: requestId,
              payload: arguments['payload'],
            ),
          );
        case 'documentClosed':
          _closed.add(requestId);
      }
    });
  }

  static Future<bool> open({
    required String url,
    required String requestId,
    String title = '详情',
  }) async {
    if (!isSupported) return false;
    _ensureHandler();
    try {
      return await _channel.invokeMethod<bool>('open', {
            'url': url,
            'requestId': requestId,
            'title': title,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> navigate({
    required String url,
    String title = '详情',
  }) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('navigate', {
            'url': url,
            'title': title,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> close() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('close');
    } on PlatformException {
      // The native page may already have been dismissed.
    } on MissingPluginException {
      // Preview is optional when running on another platform.
    }
  }

  static Future<bool> openSystem(String url) async {
    if (!isSupported) return false;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) return false;
    try {
      return await _channel.invokeMethod<bool>('openSystem', {
            'url': uri.toString(),
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Map<Object?, Object?> _map(Object? value) {
    if (value is Map) return value;
    return const {};
  }
}
