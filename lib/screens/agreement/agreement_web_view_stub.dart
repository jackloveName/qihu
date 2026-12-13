import 'package:flutter/material.dart';

class AgreementWebView extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return const Center(child: Text('内嵌服务页面仅支持 iOS App。'));
  }
}
