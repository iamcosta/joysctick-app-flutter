import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Displays an HTTP MJPEG stream (multipart/x-mixed-replace) with zero external
/// packages by scanning incoming bytes for JPEG SOI/EOI markers.
class MjpegStreamView extends StatefulWidget {
  const MjpegStreamView({
    super.key,
    required this.url,
    this.fit = BoxFit.contain,
    this.reconnectDelay = const Duration(seconds: 2),
  });

  final String url;
  final BoxFit fit;
  final Duration reconnectDelay;

  @override
  State<MjpegStreamView> createState() => _MjpegStreamViewState();
}

class _MjpegStreamViewState extends State<MjpegStreamView> {
  HttpClient? _client;
  StreamSubscription<List<int>>? _subscription;
  Timer? _reconnectTimer;
  Uint8List? _currentFrame;
  String? _statusMessage = 'Connecting to screen stream...';
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _startStream();
  }

  @override
  void didUpdateWidget(covariant MjpegStreamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _stopStream();
      _currentFrame = null;
      _statusMessage = 'Connecting to screen stream...';
      _startStream();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopStream();
    super.dispose();
  }

  void _stopStream() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _client?.close(force: true);
    _client = null;
  }

  void _scheduleReconnect(String message) {
    if (_disposed) return;
    setState(() {
      _statusMessage = message;
    });
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(widget.reconnectDelay, _startStream);
  }

  Future<void> _startStream() async {
    if (_disposed) return;
    _stopStream();

    final uri = Uri.tryParse(widget.url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      setState(() => _statusMessage = 'Invalid stream URL');
      return;
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    _client = client;

    try {
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (_disposed) return;

      if (response.statusCode != HttpStatus.ok) {
        _scheduleReconnect('Stream HTTP ${response.statusCode} — retrying...');
        return;
      }

      final buffer = BytesBuilder(copy: false);
      var startIndex = -1;

      _subscription = response.listen(
        (chunk) {
          if (_disposed) return;
          buffer.add(chunk);
          final bytes = buffer.toBytes();

          while (true) {
            if (startIndex == -1) {
              for (var i = 0; i < bytes.length - 1; i++) {
                if (bytes[i] == 0xFF && bytes[i + 1] == 0xD8) {
                  startIndex = i;
                  break;
                }
              }
              if (startIndex == -1) {
                if (bytes.length > 2) {
                  buffer.clear();
                  buffer.add(bytes.sublist(bytes.length - 2));
                }
                break;
              }
            }

            var endIndex = -1;
            for (var i = startIndex + 2; i < bytes.length - 1; i++) {
              if (bytes[i] == 0xFF && bytes[i + 1] == 0xD9) {
                endIndex = i + 2;
                break;
              }
            }

            if (endIndex == -1) {
              break;
            }

            final frame = Uint8List.fromList(bytes.sublist(startIndex, endIndex));
            final remaining = bytes.sublist(endIndex);
            buffer.clear();
            buffer.add(remaining);
            startIndex = -1;

            if (mounted) {
              setState(() {
                _currentFrame = frame;
                _statusMessage = null;
              });
            }
            return;
          }
        },
        onError: (_) => _scheduleReconnect('Stream lost — reconnecting...'),
        onDone: () => _scheduleReconnect('Stream ended — reconnecting...'),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect('Waiting for PC stream at ${widget.url}...');
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _currentFrame;
    if (frame != null) {
      return Image.memory(
        frame,
        fit: widget.fit,
        gaplessPlayback: true,
        width: double.infinity,
        height: double.infinity,
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.desktop_windows_outlined,
              size: 40, color: Color(0xFF475569)),
          const SizedBox(height: 10),
          Text(
            _statusMessage ?? 'No stream',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ],
      ),
    );
  }
}
