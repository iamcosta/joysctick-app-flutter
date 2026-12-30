import 'dart:convert';
import 'dart:io';

/// UDP client compatible with `joystick-server/src/jswin.py`.
///
/// Protocol messages (UTF-8):
/// - Buttons: `BTN:<code>:<0|1>`
///   - A: 304, B: 305, X: 307, Y: 308
///   - LB: 310, RB: 311, View/Back: 314, Menu/Start: 315
///   - L3: 317, R3: 318
/// - Axes: `AXIS:<code>:<value>`
///   - Left stick X/Y: 0 / 1 (`-32767..32767`)
///   - Right stick X/Y: 3 / 4 (`-32767..32767`)
///   - Triggers: RT = 2, LT = 5 (`0..1023`)
///   - D-Pad X/Y: 16 / 17 (`-1|0|1`)
class UdpJoystickClient {
  RawDatagramSocket? _socket;
  InternetAddress? _destAddress;
  int _destPort = 0;
  int _packetsSent = 0;

  bool get isConnected => _socket != null && _destAddress != null;
  String get host => _destAddress?.address ?? '';
  int get port => _destPort;
  int get packetsSent => _packetsSent;

  Future<bool> connect(String host, int port) async {
    disconnect();
    try {
      final address = InternetAddress(host);
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _socket = socket;
      _destAddress = address;
      _destPort = port;
      return true;
    } catch (_) {
      disconnect();
      return false;
    }
  }

  void disconnect() {
    _socket?.close();
    _socket = null;
    _destAddress = null;
    _destPort = 0;
    _packetsSent = 0;
  }

  void sendRaw(String message) {
    final socket = _socket;
    final address = _destAddress;
    if (socket == null || address == null) return;
    socket.send(utf8.encode(message), address, _destPort);
    _packetsSent++;
  }

  void sendButton(int code, bool pressed) {
    sendRaw('BTN:$code:${pressed ? 1 : 0}');
  }

  void sendAxis(int code, num value) {
    sendRaw('AXIS:$code:$value');
  }

  void sendMode(String mode) {
    sendRaw('MODE:$mode');
  }

  void sendMouseSensitivity(double sensitivity) {
    sendRaw('SENS:${sensitivity.clamp(1.0, 40.0).toStringAsFixed(1)}');
  }

  void sendLeftStick(double x, double y) {
    sendAxis(0, (x.clamp(-1.0, 1.0) * 32767).round());
    sendAxis(1, (y.clamp(-1.0, 1.0) * 32767).round());
  }

  void sendRightStick(double x, double y) {
    sendAxis(3, (x.clamp(-1.0, 1.0) * 32767).round());
    sendAxis(4, (y.clamp(-1.0, 1.0) * 32767).round());
  }

  void sendDpad(int x, int y) {
    sendAxis(16, x.clamp(-1, 1));
    sendAxis(17, y.clamp(-1, 1));
  }

  void sendLeftTrigger(double value) {
    sendAxis(5, (value.clamp(0.0, 1.0) * 1023).round());
  }

  void sendRightTrigger(double value) {
    sendAxis(2, (value.clamp(0.0, 1.0) * 1023).round());
  }

  /// Finds a sensible local IPv4 default for the IP text field.
  static Future<String> detectLocalIp({String fallback = '192.168.1.1'}) async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      String? best;
      var bestPriority = 999;
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('169.254.')) continue;
          final priority = ip.startsWith('192.168.')
              ? 1
              : ip.startsWith('10.')
                  ? 2
                  : ip.startsWith('172.')
                      ? 3
                      : 4;
          if (priority < bestPriority) {
            bestPriority = priority;
            best = ip;
            if (priority == 1) return best;
          }
        }
      }
      return best ?? fallback;
    } catch (_) {
      return fallback;
    }
  }
}
