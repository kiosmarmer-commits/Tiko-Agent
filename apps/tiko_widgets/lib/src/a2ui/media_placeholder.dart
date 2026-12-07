import 'package:flutter/material.dart';

import '../tiko_widget_labels.dart';

/// Placeholder non-web: kontrak jujur (tanpa klaim pemutaran).
Widget buildMediaPlaceholder(
  BuildContext context, {
  required String kind,
  required String src,
  String? poster,
}) {
  final isVideo = kind == 'video';
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(isVideo ? Icons.videocam_outlined : Icons.audiotrack_outlined),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isVideo
                      ? TikoWidgetLabels.of(context).videoLabel
                      : TikoWidgetLabels.of(context).audioLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            src,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
          const SizedBox(height: 6),
          Text(
            TikoWidgetLabels.of(context).webPlaybackNotice,
            style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    ),
  );
}
