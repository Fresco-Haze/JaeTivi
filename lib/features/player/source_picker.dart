import 'package:flutter/material.dart';

/// One selectable stream for the channel that is playing.
class PlayerSource {
  final String url;

  /// Provider name shown in the list and on the control bar.
  final String label;

  /// Why this stream is considered the same channel (e.g. "tvgId", "name").
  final String detail;

  /// Match + health score, 0.0 – 1.0. Null when unknown.
  final double? health;

  const PlayerSource({
    required this.url,
    required this.label,
    this.detail = '',
    this.health,
  });
}

/// Bottom-sheet source selector. Returns the chosen source, or null if the
/// sheet was dismissed or the already-playing source was tapped.
Future<PlayerSource?> showSourcePicker(
  BuildContext context, {
  required List<PlayerSource> sources,
  required String? currentUrl,
  Set<String> failedUrls = const {},
}) {
  return showModalBottomSheet<PlayerSource>(
    context: context,
    backgroundColor: const Color(0xFF1A1A2E),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      final maxHeight = MediaQuery.of(ctx).size.height * 0.7;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.swap_horiz, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Sources',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Playback switches automatically if a source stalls.',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final s in sources)
                      _SourceTile(
                        source: s,
                        isActive: s.url == currentUrl,
                        hasFailed: failedUrls.contains(s.url),
                        onTap: () => Navigator.of(ctx)
                            .pop(s.url == currentUrl ? null : s),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SourceTile extends StatelessWidget {
  final PlayerSource source;
  final bool isActive;
  final bool hasFailed;
  final VoidCallback onTap;

  const _SourceTile({
    required this.source,
    required this.isActive,
    required this.hasFailed,
    required this.onTap,
  });

  Color get _healthColor {
    final h = source.health;
    if (h == null) return Colors.white24;
    if (h >= 0.7) return Colors.greenAccent;
    if (h >= 0.4) return Colors.amber;
    return Colors.redAccent;
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (source.detail.isNotEmpty) source.detail,
      if (hasFailed) 'stalled earlier',
    ].join(' · ');

    return ListTile(
      dense: true,
      autofocus: isActive,
      leading: Icon(Icons.circle, size: 10, color: _healthColor),
      title: Text(
        source.label,
        style: TextStyle(
          color: hasFailed ? Colors.white38 : (isActive ? Colors.white : Colors.white70),
          fontSize: 13,
          fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle,
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
      trailing: isActive
          ? const Icon(Icons.check, color: Colors.greenAccent, size: 18)
          : (hasFailed
              ? const Icon(Icons.close, color: Colors.redAccent, size: 16)
              : null),
      onTap: onTap,
    );
  }
}
