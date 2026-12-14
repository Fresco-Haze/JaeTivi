import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/datasources/local/database.dart' as db;
import '../../data/services/dead_stream_checker.dart';
import '../providers/provider_manager.dart' show databaseProvider;

enum _Phase { idle, checking, done }

/// Tests every live channel and hides the ones that are clearly dead.
/// Hidden channels stay hidden across playlist refreshes and can be restored.
class ChannelCleanupScreen extends ConsumerStatefulWidget {
  const ChannelCleanupScreen({super.key});

  @override
  ConsumerState<ChannelCleanupScreen> createState() =>
      _ChannelCleanupScreenState();
}

class _ChannelCleanupScreenState extends ConsumerState<ChannelCleanupScreen> {
  final _checker = DeadStreamChecker();
  _Phase _phase = _Phase.idle;

  List<db.Channel> _channels = [];
  Map<String, db.Channel> _byId = {};
  Map<String, List<String>> _idsByUrl = {};
  int _hiddenCount = 0;

  int _done = 0;
  int _total = 0;
  int _liveDead = 0;
  bool _cancelled = false;
  DateTime _lastUi = DateTime.fromMillisecondsSinceEpoch(0);

  List<StreamCheckResult> _results = [];
  Set<String> _deadIds = {};
  int _aliveChannels = 0;
  int _unsureChannels = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final database = ref.read(databaseProvider);
    final channels = await database.getCheckableChannels();
    final hidden = await database.countHiddenChannels();
    if (!mounted) return;
    setState(() {
      _channels = channels;
      _byId = {for (final c in channels) c.id: c};
      _hiddenCount = hidden;
    });
  }

  Future<void> _start() async {
    setState(() {
      _message = null;
      _phase = _Phase.checking;
      _cancelled = false;
      _done = 0;
      _liveDead = 0;
      _total = 0;
    });

    final online = await _checker.hasInternet();
    if (!online) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.idle;
        _message = 'No internet connection. Connect and try again.';
      });
      return;
    }

    final byUrl = <String, List<String>>{};
    for (final c in _channels) {
      (byUrl[c.streamUrl] ??= []).add(c.id);
    }
    _idsByUrl = byUrl;
    final urls = byUrl.keys.toList();
    setState(() => _total = urls.length);

    final results = await _checker.checkAll(
      urls,
      onProgress: (done, dead) {
        final now = DateTime.now();
        if (now.difference(_lastUi).inMilliseconds < 150 &&
            done != urls.length) {
          return;
        }
        _lastUi = now;
        if (mounted) {
          setState(() {
            _done = done;
            _liveDead = dead;
          });
        }
      },
      cancelled: () => _cancelled,
    );
    if (!mounted) return;
    _finish(results);
  }

  void _finish(List<StreamCheckResult> results) {
    var alive = 0;
    var unsure = 0;
    final deadIds = <String>{};
    for (final r in results) {
      final ids = _idsByUrl[r.url] ?? const <String>[];
      if (r.status == StreamStatus.alive) {
        alive += ids.length;
      } else if (r.status == StreamStatus.unsure) {
        unsure += ids.length;
      } else {
        deadIds.addAll(ids);
      }
    }
    setState(() {
      _results = results;
      _deadIds = deadIds;
      _aliveChannels = alive;
      _unsureChannels = unsure;
      _phase = _Phase.done;
    });
  }

  Future<void> _hide() async {
    final database = ref.read(databaseProvider);
    final count = _deadIds.length;
    await database.setChannelsHidden(_deadIds, true);
    await _load();
    if (!mounted) return;
    setState(() {
      _deadIds = {};
      _results = [];
      _phase = _Phase.idle;
      _message =
          'Hid $count dead channels. Close and reopen JaeTivi to see the cleaned lists.';
    });
  }

  Future<void> _restoreAll() async {
    final database = ref.read(databaseProvider);
    await database.unhideAllChannels();
    await _load();
    if (!mounted) return;
    setState(() {
      _message =
          'All hidden channels restored. Close and reopen JaeTivi to see them.';
    });
  }

  bool get _suspicious {
    final tested = _aliveChannels + _unsureChannels + _deadIds.length;
    return tested > 0 && _deadIds.length / tested > 0.6;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Remove dead channels')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Tests every live channel and hides the ones that are clearly dead: '
                'not found, no response, or not a real stream. Channels that might '
                'just be blocked or need special access are kept. Hidden channels '
                'stay hidden when you refresh a playlist, and you can restore them '
                'any time.',
                style: TextStyle(fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 20),
              Text(
                '${_channels.length} live channels to test'
                '${_hiddenCount > 0 ? '  |  $_hiddenCount hidden' : ''}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Text(_message!, style: const TextStyle(fontSize: 15)),
              ],
              const SizedBox(height: 24),
              if (_phase == _Phase.idle) _idleBody(),
              if (_phase == _Phase.checking) _checkingBody(),
              if (_phase == _Phase.done) _doneBody(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _idleBody() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        FilledButton.icon(
          onPressed: _channels.isEmpty ? null : _start,
          icon: const Icon(Icons.search),
          label: const Text('Start check'),
        ),
        if (_hiddenCount > 0)
          OutlinedButton.icon(
            onPressed: _restoreAll,
            icon: const Icon(Icons.restore),
            label: const Text('Restore all hidden'),
          ),
      ],
    );
  }

  Widget _checkingBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: _total == 0 ? null : _done / _total,
        ),
        const SizedBox(height: 12),
        Text(
          _total == 0
              ? 'Getting ready...'
              : 'Checked $_done of $_total addresses  |  $_liveDead dead so far',
          style: const TextStyle(fontSize: 15),
        ),
        const SizedBox(height: 6),
        const Text(
          'This takes a few minutes. Keep the app open.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: () => setState(() => _cancelled = true),
          child: Text(_cancelled ? 'Stopping...' : 'Stop'),
        ),
      ],
    );
  }

  Widget _doneBody() {
    final dead = _deadIds.length;
    final deadResults = _results
        .where((r) => r.status == StreamStatus.dead)
        .take(15)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_cancelled)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Stopped early, so these results are partial.'),
          ),
        Text(
          'Working: $_aliveChannels   |   Dead: $dead   |   Kept (unsure): $_unsureChannels',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        if (_suspicious)
          const Text(
            'More than 60% failed. That usually means a network problem, not '
            'dead channels, so nothing will be hidden. Check your connection and '
            'run it again.',
            style: TextStyle(fontSize: 15, color: Colors.orangeAccent),
          )
        else if (dead > 0) ...[
          const Text('Examples of dead channels:'),
          const SizedBox(height: 6),
          for (final r in deadResults)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${_nameFor(r.url)}  -  ${r.reason}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _hide,
            icon: const Icon(Icons.visibility_off),
            label: Text('Hide $dead dead channels'),
          ),
        ] else
          const Text('No dead channels found.'),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => setState(() => _phase = _Phase.idle),
          child: const Text('Back'),
        ),
      ],
    );
  }

  String _nameFor(String url) {
    final ids = _idsByUrl[url];
    if (ids == null || ids.isEmpty) return url;
    return _byId[ids.first]?.name ?? url;
  }
}
