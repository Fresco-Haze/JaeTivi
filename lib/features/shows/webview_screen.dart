import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;

import 'ad_block_script.dart';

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
  StreamSubscription<String>? _urlSub;
  win.ScriptID? _scriptId;
  String? _error;
  String? _lastGood;
  bool _bouncing = false;
  bool _blockAds = true;

  bool get _isWindows => Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _lastGood = widget.url;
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
      await controller.setPopupWindowPolicy(
        win.WebviewPopupWindowPolicy.deny,
      );
      _urlSub = controller.url.listen(_onWinUrlChanged);
      if (_blockAds) {
        _scriptId =
            await controller.addScriptToExecuteOnDocumentCreated(kAdBlockScript);
      }
      await controller.loadUrl(widget.url);
    
      if (!mounted) return;
      setState(() => _winController = controller);
    } catch (e) {
      if (mounted) setState(() => _error = 'WebView2 failed: $e');
    }
  }

  void _onWinUrlChanged(String url) {
    if (!_blockAds || _bouncing || url.isEmpty) return;
    if (isBlockedUrl(url)) {
      _bouncing = true;
      _winController?.loadUrl(_lastGood ?? widget.url).whenComplete(() {
        _bouncing = false;
      });
      return;
    }
    _lastGood = url;
  }

  void _initWeb() {
    final controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            if (_blockAds && isBlockedUrl(req.url)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (_) async {
            _lastGood = await controller.currentUrl() ?? _lastGood;
            if (_blockAds) await controller.runJavaScript(kAdBlockScript);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
    setState(() => _webController = controller);
  }

  Future<void> _reload() async {
    _bouncing = false;
    if (_isWindows) {
      await _winController?.reload();
    } else {
      await _webController?.reload();
    }
  }

  Future<void> _toggleAds() async {
    final enable = !_blockAds;
    setState(() => _blockAds = enable);

    if (_isWindows) {
      final controller = _winController;
      if (controller != null) {
        await controller.setPopupWindowPolicy(
          enable
              ? win.WebviewPopupWindowPolicy.deny
              : win.WebviewPopupWindowPolicy.allow,
        );
        if (enable && _scriptId == null) {
          _scriptId = await controller
              .addScriptToExecuteOnDocumentCreated(kAdBlockScript);
        } else if (!enable && _scriptId != null) {
          await controller.removeScriptToExecuteOnDocumentCreated(_scriptId!);
          _scriptId = null;
        }
      }
    }

    await _reload();
  }

  Future<void> _openExternal() async {
    final uri = Uri.parse(widget.url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  void dispose() {
    _urlSub?.cancel();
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
            icon: Icon(
              _blockAds ? Icons.shield : Icons.shield_outlined,
              color: _blockAds ? const Color(0xFF6C5CE7) : Colors.white38,
            ),
            tooltip: _blockAds ? 'Ad block on' : 'Ad block off',
            onPressed: _toggleAds,
          ),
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