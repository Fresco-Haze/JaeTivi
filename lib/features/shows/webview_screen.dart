import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;

/// Plays an embed page in-app. Windows uses WebView2, mobile/macOS use the
/// platform WebView. Linux has no maintained package and falls back upstream.
class WebViewScreen extends StatefulWidget {
  final String url;
  final String title;

  const WebViewScreen({super.key, required this.url, required this.title});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  win.WebviewController? _winController;
  WebViewController? _webController;
  String? _error;

  bool get _isWindows => Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      _initWindows();
    } else {
      _initWeb();
    }
  }

  Future<void> _initWindows() async {
    final controller = win.WebviewController();
    try {
      await controller.initialize();
      await controller.loadUrl(widget.url);
      if (!mounted) return;
      setState(() => _winController = controller);
    } catch (e) {
      if (mounted) setState(() => _error = 'WebView2 failed: $e');
    }
  }

  void _initWeb() {
    setState(() {
      _webController = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF000000))
        ..loadRequest(Uri.parse(widget.url));
    });
  }

  Future<void> _reload() async {
    if (_isWindows) {
      await _winController?.reload();
    } else {
      await _webController?.reload();
    }
  }

  Future<void> _openExternal() async {
    final uri = Uri.parse(widget.url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  void dispose() {
    _winController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A1A),
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload',
            onPressed: _reload,
          ),
          IconButton(
            icon: const Icon(Icons.open_in_browser),
            tooltip: 'Open in browser',
            onPressed: _openExternal,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _openExternal,
                child: const Text('Open in browser instead'),
              ),
            ],
          ),
        ),
      );
    }

    if (_isWindows) {
      final controller = _winController;
      if (controller == null) {
        return const Center(
          child: CircularProgressIndicator(color: Color(0xFF6C5CE7)),
        );
      }
      return win.Webview(controller);
    }

    final controller = _webController;
    if (controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF6C5CE7)),
      );
    }
    return WebViewWidget(controller: controller);
  }
}