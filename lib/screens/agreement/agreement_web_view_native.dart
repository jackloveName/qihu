import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/document_preview_service.dart';

class AgreementWebView extends StatefulWidget {
  const AgreementWebView({
    super.key,
    required this.url,
    required this.onMessage,
    this.onClosed,
    this.title = '服务',
  });

  final String url;
  final ValueChanged<Object?> onMessage;
  final VoidCallback? onClosed;
  final String title;

  @override
  State<AgreementWebView> createState() => _AgreementWebViewState();
}

class _AgreementWebViewState extends State<AgreementWebView> {
  late final String _requestId;
  StreamSubscription<DocumentPreviewMessage>? _messageSubscription;
  StreamSubscription<String>? _closedSubscription;
  String? _error;

  @override
  void initState() {
    super.initState();
    _requestId =
        'document-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
    _messageSubscription = DocumentPreviewService.messages.listen((message) {
      if (message.requestId == _requestId) widget.onMessage(message.payload);
    });
    _closedSubscription = DocumentPreviewService.closed.listen((requestId) {
      if (requestId == _requestId) widget.onClosed?.call();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPreview());
  }

  Future<void> _openPreview() async {
    final opened = await DocumentPreviewService.open(
      url: widget.url,
      requestId: _requestId,
      title: widget.title,
    );
    if (!opened && mounted) {
      setState(() {
        _error = DocumentPreviewService.isSupported
            ? '暂时无法打开服务页面'
            : '内嵌服务页面仅支持 iOS App';
      });
    }
  }

  @override
  void dispose() {
    _messageSubscription?.cancel();
    _closedSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.white,
      child: Center(
        child: _error == null
            ? const CircularProgressIndicator(strokeWidth: 2)
            : Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _openPreview,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
