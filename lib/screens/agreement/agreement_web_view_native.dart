import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/borrow_agreement_service.dart';

class AgreementWebView extends StatefulWidget {
  const AgreementWebView({
    super.key,
    required this.url,
    required this.onMessage,
    this.onExternalUrl,
  });

  final String url;
  final ValueChanged<Object?> onMessage;
  final ValueChanged<String>? onExternalUrl;

  @override
  State<AgreementWebView> createState() => _AgreementWebViewState();
}

class _AgreementWebViewState extends State<AgreementWebView> {
  static const _channelName = 'UniAppBridge';
  static const _bridgeScript = r'''
(function () {
  if (window.__QIHU_UNI_BRIDGE_INSTALLED__) return;
  window.__QIHU_UNI_BRIDGE_INSTALLED__ = true;

  function send(value) {
    try {
      if (window.UniAppBridge) {
        window.UniAppBridge.postMessage(JSON.stringify({
          __uniapp_bridge__: true,
          data: value
        }));
      }
    } catch (_) {}
  }

  function patchUni(target) {
    var uni = target;
    if (uni == null) uni = {};
    if (typeof uni !== 'object' && typeof uni !== 'function') return uni;
    try {
      uni.postMessage = function (message) { send(message); };
      var webview = uni.webview;
      if (webview == null || typeof webview !== 'object') webview = {};
      webview.postMessage = function (message) { send(message); };
      uni.webview = webview;
      uni.getEnv = function (callback) {
        if (typeof callback === 'function') {
          callback({
            plus: true,
            app: true,
            appPlus: true,
            nvue: false,
            miniProgram: false,
            h5: false
          });
        }
      };
    } catch (_) {}
    return uni;
  }

  var currentUni = patchUni(window.uni);
  try {
    Object.defineProperty(window, 'uni', {
      configurable: true,
      get: function () { return currentUni; },
      set: function (value) { currentUni = patchUni(value); }
    });
  } catch (_) {
    window.uni = currentUni;
  }

  function announce() {
    currentUni = patchUni(window.uni || currentUni);
    try {
      document.dispatchEvent(new Event('plusready'));
      document.dispatchEvent(new Event('UniAppJSBridgeReady'));
    } catch (_) {}
  }

  window.addEventListener('message', function (event) {
    if (event && event.data != null) send(event.data);
  }, false);

  document.addEventListener('DOMContentLoaded', announce);
  window.addEventListener('load', announce);

  var patchAttempts = 0;
  var patchTimer = setInterval(function () {
    currentUni = patchUni(window.uni || currentUni);
    patchAttempts += 1;
    if (patchAttempts >= 40) {
      clearInterval(patchTimer);
      patchTimer = null;
    }
  }, 250);

  setTimeout(function () {
    announce();
  }, 0);
})();
''';

  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController(onPermissionRequest: _handlePermission)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel(
        _channelName,
        onMessageReceived: (message) => widget.onMessage(message.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _injectBridge(),
          onPageFinished: (_) => _injectBridge(),
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.scheme == 'http' || uri.scheme == 'https') {
              if (widget.onExternalUrl != null &&
                  isExternalWebUrl(request.url)) {
                widget.onExternalUrl!(request.url);
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            }
            if (request.isMainFrame && uri.hasScheme) {
              widget.onExternalUrl?.call(request.url);
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<void> _injectBridge() async {
    try {
      await _controller.runJavaScript(_bridgeScript);
    } on Object {
      // The page may still be loading; load callbacks retry.
    }
  }

  Future<void> _handlePermission(WebViewPermissionRequest request) async {
    final permissions = <Permission>{
      if (request.types.contains(WebViewPermissionResourceType.camera))
        Permission.camera,
      if (request.types.contains(WebViewPermissionResourceType.microphone))
        Permission.microphone,
    };
    if (permissions.isEmpty) {
      await request.grant();
      return;
    }
    final result = await permissions.toList().request();
    if (result.values.every((status) => status.isGranted)) {
      await request.grant();
    } else {
      await request.deny();
    }
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
