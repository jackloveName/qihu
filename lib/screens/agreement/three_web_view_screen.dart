import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/borrow_agreement_service.dart';
import '../../widgets/app_widgets.dart';
import 'agreement_web_view.dart';

class ThreeWebViewScreen extends StatefulWidget {
  const ThreeWebViewScreen({super.key, required this.url});

  final String url;

  @override
  State<ThreeWebViewScreen> createState() => _ThreeWebViewScreenState();
}

class _ThreeWebViewScreenState extends State<ThreeWebViewScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final url = normalizeThreeWebUrl(widget.url);
      if (!isSafeWebUrl(url)) {
        showAppMessage(context, '链接地址无效');
        Navigator.pop(context);
        return;
      }
      if (isExternalWebUrl(url)) {
        _openExternal(url);
      }
    });
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(normalizeThreeWebUrl(url));
    var opened = false;
    if (uri != null) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } on Object {
        opened = false;
      }
    }
    if (mounted) {
      if (!opened) showAppMessage(context, '无法打开外部链接');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = normalizeThreeWebUrl(widget.url);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        toolbarHeight: 42,
        title: const SizedBox.shrink(),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: isSafeWebUrl(url) && !isExternalWebUrl(url)
          ? AgreementWebView(
              key: ValueKey(url),
              url: url,
              onMessage: (_) {},
              onExternalUrl: _openExternal,
            )
          : const SizedBox.shrink(),
    );
  }
}
