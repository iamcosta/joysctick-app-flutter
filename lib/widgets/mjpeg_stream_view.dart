import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Displays an HTTP MJPEG stream (multipart/x-mixed-replace) with zero external
/// packages by incrementally scanning incoming bytes for JPEG SOI/EOI markers
/// and decoding frames directly via [ui.instantiateImageCodec] (bypassing
/// Flutter's [ImageCache]).
class MjpegStreamView extends StatefulWidget {
  const MjpegStreamView({
    super.key,
    required this.url,
    this.fit = BoxFit.contain,
    this.reconnectDelay = const Duration(seconds: 2),
    this.onFpsChanged,
    this.onStatusChanged,
  });

  final String url;
  final BoxFit fit;
  final Duration reconnectDelay;
  final ValueChanged<double>? onFpsChanged;
  final ValueChanged<bool>? onStatusChanged;

  @override
  State<MjpegStreamView> createState() => _MjpegStreamViewState();
}

class _MjpegStreamViewState extends State<MjpegStreamView> {
  HttpClient? _client;
  StreamSubscription<List<int>>? _subscription;
  Timer? _reconnectTimer;
  Timer? _fpsTimer;
  int _frameCount = 0;
  DateTime? _lastFpsSample;
  ui.Image? _currentImage;
  Uint8List? _pendingFrame;
  bool _decoding = false;
  String? _statusMessage = 'Connecting to screen stream...';
  bool _disposed = false;

  // Reusable accumulator buffer for incremental SOI/EOI scanning.
  Uint8List _buf = Uint8List(256 * 1024);
  int _writeLen = 0;
  int _startIndex = -1;
  int _scanPos = 0;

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
      _disposeImage();
      _statusMessage = 'Connecting to screen stream...';
      _startStream();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopStream();
    _disposeImage();
    super.dispose();
  }

  void _disposeImage() {
    _currentImage?.dispose();
    _currentImage = null;
  }

  void _resetParser() {
    _writeLen = 0;
    _startIndex = -1;
    _scanPos = 0;
    _pendingFrame = null;
  }

  void _stopStream() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _fpsTimer?.cancel();
    _fpsTimer = null;
    _frameCount = 0;
    _lastFpsSample = null;
    _subscription?.cancel();
    _subscription = null;
    _client?.close(force: true);
    _client = null;
    _resetParser();
  }

  void _startFpsTimer() {
    _fpsTimer?.cancel();
    _frameCount = 0;
    _lastFpsSample = DateTime.now();
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      final now = DateTime.now();
      final last = _lastFpsSample ?? now;
      final elapsedMs = now.difference(last).inMilliseconds;
      final fps = elapsedMs > 0 ? (_frameCount * 1000.0) / elapsedMs : 0.0;
      _frameCount = 0;
      _lastFpsSample = now;
      widget.onFpsChanged?.call(fps);
    });
  }

  void _scheduleReconnect(String message) {
    if (_disposed) return;
    widget.onStatusChanged?.call(false);
    widget.onFpsChanged?.call(0);
    setState(() {
      _statusMessage = message;
    });
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(widget.reconnectDelay, _startStream);
  }

  void _appendChunk(List<int> chunk) {
    final needed = _writeLen + chunk.length;
    if (needed > _buf.length) {
      var newSize = _buf.length * 2;
      while (newSize < needed) {
        newSize *= 2;
      }
      final next = Uint8List(newSize);
      next.setRange(0, _writeLen, _buf);
      _buf = next;
    }
    _buf.setRange(_writeLen, needed, chunk);
    _writeLen = needed;
  }

  void _compactFrom(int offset) {
    final remaining = _writeLen - offset;
    if (remaining > 0) {
      _buf.setRange(0, remaining, _buf, offset);
    }
    _writeLen = remaining;
    _startIndex = -1;
    _scanPos = 0;
  }

  void _onChunk(List<int> chunk) {
    if (_disposed || chunk.isEmpty) return;
    _appendChunk(chunk);

    Uint8List? latestFrame;

    while (true) {
      if (_startIndex == -1) {
        var found = -1;
        final limit = _writeLen - 1;
        for (var i = _scanPos; i < limit; i++) {
          if (_buf[i] == 0xFF && _buf[i + 1] == 0xD8) {
            found = i;
            break;
          }
        }
        if (found == -1) {
          // Keep last byte in case 0xFF is split across chunks.
          if (_writeLen > 1) {
            _buf[0] = _buf[_writeLen - 1];
            _writeLen = 1;
          }
          _scanPos = 0;
          break;
        }
        _startIndex = found;
        _scanPos = found + 2;
      }

      var endIndex = -1;
      final limit = _writeLen - 1;
      for (var i = _scanPos; i < limit; i++) {
        if (_buf[i] == 0xFF && _buf[i + 1] == 0xD9) {
          endIndex = i + 2;
          break;
        }
      }

      if (endIndex == -1) {
        // Remember where to resume scanning on the next chunk.
        _scanPos = _writeLen > 1 ? _writeLen - 1 : _startIndex + 2;
        break;
      }

      final frameLen = endIndex - _startIndex;
      latestFrame = Uint8List(frameLen)
        ..setRange(0, frameLen, _buf, _startIndex);
      _compactFrom(endIndex);
    }

    if (latestFrame != null) {
      _queueDecode(latestFrame);
    }
  }

  void _queueDecode(Uint8List frameBytes) {
    _pendingFrame = frameBytes;
    if (_decoding) return;
    _decodeLoop();
  }

  Future<void> _decodeLoop() async {
    _decoding = true;
    while (!_disposed && _pendingFrame != null) {
      final bytes = _pendingFrame!;
      _pendingFrame = null;
      ui.Codec? codec;
      try {
        codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        if (_disposed) {
          frame.image.dispose();
          break;
        }
        final old = _currentImage;
        _frameCount++;
        setState(() {
          _currentImage = frame.image;
          _statusMessage = null;
        });
        old?.dispose();
      } catch (_) {
        // Skip malformed frame and continue with the next one.
      } finally {
        codec?.dispose();
      }
    }
    _decoding = false;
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

      _resetParser();
      _startFpsTimer();
      widget.onStatusChanged?.call(true);

      _subscription = response.listen(
        _onChunk,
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
    final image = _currentImage;
    if (image != null) {
      return RepaintBoundary(
        child: RawImage(
          image: image,
          fit: widget.fit,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.low,
        ),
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
