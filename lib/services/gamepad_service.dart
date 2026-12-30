import 'package:flutter/services.dart';

import 'udp_client.dart';

/// Captures physical Android gamepad events (e.g. GameSir) via MethodChannel
/// and forwards them to [UdpJoystickClient] using the same protocol as the
/// Godot source app (`BTN:<code>:<0|1>` and `AXIS:<code>:<value>`).
class GamepadService {
  static const MethodChannel _channel =
      MethodChannel('com.example.joystick_app/gamepad');

  // Android KeyEvent constants
  static const int _keyDpadUp = 19;
  static const int _keyDpadDown = 20;
  static const int _keyDpadLeft = 21;
  static const int _keyDpadRight = 22;
  static const int _keyButtonA = 96;
  static const int _keyButtonB = 97;
  static const int _keyButtonX = 99;
  static const int _keyButtonY = 100;
  static const int _keyButtonL1 = 102;
  static const int _keyButtonR1 = 103;
  static const int _keyButtonL2 = 104;
  static const int _keyButtonR2 = 105;
  static const int _keyButtonThumbL = 106;
  static const int _keyButtonThumbR = 107;
  static const int _keyButtonStart = 108;
  static const int _keyButtonSelect = 109;

  static const double _deadzone = 0.08;

  final UdpJoystickClient client;

  int _dpadX = 0;
  int _dpadY = 0;
  double? _lastLeftX;
  double? _lastLeftY;
  double? _lastRightX;
  double? _lastRightY;
  double? _lastLt;
  double? _lastRt;

  GamepadService({required this.client});

  void start() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
  }

  double _applyDeadzone(double value) {
    return value.abs() < _deadzone ? 0.0 : value.clamp(-1.0, 1.0);
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (!client.isConnected) return;

    switch (call.method) {
      case 'onKey':
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return;
        final keyCode = args['keyCode'] as int?;
        final pressed = args['pressed'] as bool?;
        if (keyCode == null || pressed == null) return;
        _handleKey(keyCode, pressed);
        break;
      case 'onMotion':
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return;
        _handleMotion(args);
        break;
    }
  }

  void _handleKey(int keyCode, bool pressed) {
    switch (keyCode) {
      case _keyButtonA:
        client.sendButton(304, pressed);
        break;
      case _keyButtonB:
        client.sendButton(305, pressed);
        break;
      case _keyButtonX:
        client.sendButton(307, pressed);
        break;
      case _keyButtonY:
        client.sendButton(308, pressed);
        break;
      case _keyButtonL1:
        client.sendButton(310, pressed);
        break;
      case _keyButtonR1:
        client.sendButton(311, pressed);
        break;
      case _keyButtonSelect:
        client.sendButton(314, pressed);
        break;
      case _keyButtonStart:
        client.sendButton(315, pressed);
        break;
      case _keyButtonThumbL:
        client.sendButton(317, pressed);
        break;
      case _keyButtonThumbR:
        client.sendButton(318, pressed);
        break;
      case _keyButtonL2:
        client.sendLeftTrigger(pressed ? 1.0 : 0.0);
        break;
      case _keyButtonR2:
        client.sendRightTrigger(pressed ? 1.0 : 0.0);
        break;
      case _keyDpadUp:
        _dpadY = pressed ? -1 : (_dpadY == -1 ? 0 : _dpadY);
        client.sendDpad(_dpadX, _dpadY);
        break;
      case _keyDpadDown:
        _dpadY = pressed ? 1 : (_dpadY == 1 ? 0 : _dpadY);
        client.sendDpad(_dpadX, _dpadY);
        break;
      case _keyDpadLeft:
        _dpadX = pressed ? -1 : (_dpadX == -1 ? 0 : _dpadX);
        client.sendDpad(_dpadX, _dpadY);
        break;
      case _keyDpadRight:
        _dpadX = pressed ? 1 : (_dpadX == 1 ? 0 : _dpadX);
        client.sendDpad(_dpadX, _dpadY);
        break;
    }
  }

  void _handleMotion(Map<dynamic, dynamic> args) {
    final leftX = _applyDeadzone((args['leftX'] as num?)?.toDouble() ?? 0.0);
    final leftY = _applyDeadzone((args['leftY'] as num?)?.toDouble() ?? 0.0);
    final rightX = _applyDeadzone((args['rightX'] as num?)?.toDouble() ?? 0.0);
    final rightY = _applyDeadzone((args['rightY'] as num?)?.toDouble() ?? 0.0);
    final lt = ((args['lt'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
    final rt = ((args['rt'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
    final hatX = ((args['hatX'] as num?)?.toDouble() ?? 0.0).round();
    final hatY = ((args['hatY'] as num?)?.toDouble() ?? 0.0).round();

    if (leftX != _lastLeftX || leftY != _lastLeftY) {
      _lastLeftX = leftX;
      _lastLeftY = leftY;
      client.sendLeftStick(leftX, leftY);
    }
    if (rightX != _lastRightX || rightY != _lastRightY) {
      _lastRightX = rightX;
      _lastRightY = rightY;
      client.sendRightStick(rightX, rightY);
    }
    if (lt != _lastLt) {
      _lastLt = lt;
      client.sendLeftTrigger(lt);
    }
    if (rt != _lastRt) {
      _lastRt = rt;
      client.sendRightTrigger(rt);
    }

    if (hatX != _dpadX || hatY != _dpadY) {
      _dpadX = hatX.clamp(-1, 1);
      _dpadY = hatY.clamp(-1, 1);
      client.sendDpad(_dpadX, _dpadY);
    }
  }
}
