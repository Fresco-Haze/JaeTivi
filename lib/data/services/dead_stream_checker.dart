import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';

enum StreamStatus { alive, dead, unsure }

class StreamCheckResult {
  final String url;
  final StreamStatus status;
  final String reason;
  const StreamCheckResult(this.url, this.status, this.reason);
}

/// Quick network check for stream addresses. Only clear failures are marked
/// dead (not found, no response, not a playlist). Anything that might just
/// need special headers or be geo-blocked is marked "unsure" and kept.
class DeadStreamChecker {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
    followRedirects: true,
    maxRedirects: 5,
    validateStatus: (_) => true,
    headers: const {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
    },
  ));

  /// True when the machine can reach the internet at all. Without this an
  /// offline run would mark every channel dead.
  Future<bool> hasInternet() async {
    try {
      final r = await _dio.get<dynamic>('https://www.gstatic.com/generate_204');
      final code = r.statusCode ?? 0;
      return code >= 200 && code < 400;
    } catch (_) {
      return false;
    }
  }

  Future<StreamCheckResult> check(String url) async {
    StreamCheckResult dead(String why) =>
        StreamCheckResult(url, StreamStatus.dead, why);
    StreamCheckResult unsure(String why) =>
        StreamCheckResult(url, StreamStatus.unsure, why);

    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return unsure('not an http link');
    }

    final cancel = CancelToken();
    try {
      final res = await _dio.getUri<ResponseBody>(
        uri,
        cancelToken: cancel,
        options: Options(responseType: ResponseType.stream),
      );
      final code = res.statusCode ?? 0;
      if (code == 404 || code == 410) return dead('HTTP $code');
      if (code < 200 || code >= 300) return unsure('HTTP $code');

      final body = res.data;
      if (body == null) return dead('empty response');

      Uint8List chunk;
      try {
        chunk = await body.stream.first.timeout(
          const Duration(seconds: 8),
          onTimeout: () => Uint8List(0),
        );
      } on StateError {
        return dead('empty response');
      }
      if (chunk.isEmpty) return dead('empty response');

      final contentType =
          (res.headers.value('content-type') ?? '').toLowerCase();
      final head = utf8
          .decode(chunk.take(512).toList(), allowMalformed: true)
          .replaceFirst('\uFEFF', '')
          .trimLeft();
      final looksHls = uri.path.toLowerCase().endsWith('.m3u8') ||
          contentType.contains('mpegurl');

      if (looksHls) {
        if (head.startsWith('#EXTM3U')) {
          return StreamCheckResult(url, StreamStatus.alive, 'ok');
        }
        return dead('not a playlist');
      }
      if (contentType.contains('text/html')) {
        return dead('web page, not a stream');
      }
      return StreamCheckResult(url, StreamStatus.alive, 'ok');
    } on DioException catch (e) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return dead('timed out');
        case DioExceptionType.connectionError:
          final msg = '${e.error ?? e.message}'.toLowerCase();
          if (msg.contains('host lookup') ||
              msg.contains('no such host') ||
              msg.contains('no address') ||
              msg.contains('refused') ||
              msg.contains('timed out')) {
            return dead('server unreachable');
          }
          return unsure('connection error');
        default:
          return unsure(e.type.name);
      }
    } on TimeoutException {
      return dead('timed out');
    } catch (_) {
      return unsure('error');
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
  }

  /// Checks every address with a small pool of workers.
  Future<List<StreamCheckResult>> checkAll(
    List<String> urls, {
    int concurrency = 24,
    void Function(int done, int dead)? onProgress,
    bool Function()? cancelled,
  }) async {
    final results = <StreamCheckResult>[];
    var next = 0;
    var dead = 0;

    Future<void> worker() async {
      while (true) {
        if (cancelled?.call() ?? false) return;
        final i = next++;
        if (i >= urls.length) return;
        final r = await check(urls[i]);
        results.add(r);
        if (r.status == StreamStatus.dead) dead++;
        onProgress?.call(results.length, dead);
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));
    return results;
  }
}
