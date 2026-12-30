import 'package:material_ui/material_ui.dart';

import '../services/udp_client.dart';

/// Virtual Xbox-style gamepad overlay using the PNG assets from `assets/`.
class VirtualGamepadOverlay extends StatelessWidget {
  const VirtualGamepadOverlay({
    super.key,
    required this.client,
    this.opacity = 0.85,
  });

  final UdpJoystickClient client;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Stack(
        children: [
          // Top shoulders & triggers
          Positioned(
            top: 38,
            left: 0,
            child: Opacity(
              opacity: opacity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TriggerButton(
                    idleAsset: 'assets/LT_idle.png',
                    pressedAsset: 'assets/LT_pressed.png',
                    onChanged: (pressed) =>
                        client.sendLeftTrigger(pressed ? 1.0 : 0.0),
                  ),
                  const SizedBox(height: 6),
                  _ImageButton(
                    idleAsset: 'assets/LB_idle.png',
                    pressedAsset: 'assets/LB_pressed.png',
                    width: 82,
                    onChanged: (pressed) => client.sendButton(310, pressed),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 38,
            right: 0,
            child: Opacity(
              opacity: opacity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _TriggerButton(
                    idleAsset: 'assets/RT_idle.png',
                    pressedAsset: 'assets/RT_pressed.png',
                    onChanged: (pressed) =>
                        client.sendRightTrigger(pressed ? 1.0 : 0.0),
                  ),
                  const SizedBox(height: 6),
                  _ImageButton(
                    idleAsset: 'assets/RB_idle.png',
                    pressedAsset: 'assets/RB_pressed.png',
                    width: 82,
                    onChanged: (pressed) => client.sendButton(311, pressed),
                  ),
                ],
              ),
            ),
          ),

          // Left stick & D-pad
          Positioned(
            left: 10,
            bottom: 10,
            child: Opacity(
              opacity: opacity,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _AnalogStick(
                        size: 112,
                        knobSize: 44,
                        onChanged: (x, y) => client.sendLeftStick(x, y),
                      ),
                      const SizedBox(height: 8),
                      _ImageButton(
                        idleAsset: 'assets/L_idle.png',
                        pressedAsset: 'assets/L_pressed.png',
                        width: 44,
                        onChanged: (pressed) => client.sendButton(317, pressed),
                      ),
                    ],
                  ),
                  const SizedBox(width: 18),
                  _DPad(
                    size: 116,
                    onChanged: (x, y) => client.sendDpad(x, y),
                  ),
                ],
              ),
            ),
          ),

          // Center View / Menu buttons
          Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: Center(
              child: Opacity(
                opacity: opacity,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ImageButton(
                      idleAsset: 'assets/View_idle.png',
                      pressedAsset: 'assets/View_pressed.png',
                      width: 46,
                      onChanged: (pressed) => client.sendButton(314, pressed),
                    ),
                    const SizedBox(width: 28),
                    _ImageButton(
                      idleAsset: 'assets/Menu_idle.png',
                      pressedAsset: 'assets/Menu_pressed.png',
                      width: 46,
                      onChanged: (pressed) => client.sendButton(315, pressed),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Right stick & ABXY cluster
          Positioned(
            right: 10,
            bottom: 10,
            child: Opacity(
              opacity: opacity,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _AnalogStick(
                        size: 112,
                        knobSize: 44,
                        onChanged: (x, y) => client.sendRightStick(x, y),
                      ),
                      const SizedBox(height: 8),
                      _ImageButton(
                        idleAsset: 'assets/R_idle.png',
                        pressedAsset: 'assets/R_pressed.png',
                        width: 44,
                        onChanged: (pressed) => client.sendButton(318, pressed),
                      ),
                    ],
                  ),
                  const SizedBox(width: 18),
                  _ActionButtons(client: client),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageButton extends StatefulWidget {
  const _ImageButton({
    required this.idleAsset,
    required this.pressedAsset,
    required this.onChanged,
    this.width = 56,
  });

  final String idleAsset;
  final String pressedAsset;
  final ValueChanged<bool> onChanged;
  final double width;

  @override
  State<_ImageButton> createState() => _ImageButtonState();
}

class _ImageButtonState extends State<_ImageButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: Image.asset(
        _pressed ? widget.pressedAsset : widget.idleAsset,
        width: widget.width,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ),
    );
  }
}

class _TriggerButton extends StatelessWidget {
  const _TriggerButton({
    required this.idleAsset,
    required this.pressedAsset,
    required this.onChanged,
  });

  final String idleAsset;
  final String pressedAsset;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _ImageButton(
      idleAsset: idleAsset,
      pressedAsset: pressedAsset,
      width: 72,
      onChanged: onChanged,
    );
  }
}

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({required this.client});

  final UdpJoystickClient client;

  @override
  Widget build(BuildContext context) {
    const btnSize = 48.0;
    const boxSize = 136.0;
    return SizedBox(
      width: boxSize,
      height: boxSize,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: (boxSize - btnSize) / 2,
            child: _ImageButton(
              idleAsset: 'assets/Y_idle.png',
              pressedAsset: 'assets/Y_pressed.png',
              width: btnSize,
              onChanged: (p) => client.sendButton(308, p),
            ),
          ),
          Positioned(
            bottom: 0,
            left: (boxSize - btnSize) / 2,
            child: _ImageButton(
              idleAsset: 'assets/A_idle.png',
              pressedAsset: 'assets/A_pressed.png',
              width: btnSize,
              onChanged: (p) => client.sendButton(304, p),
            ),
          ),
          Positioned(
            left: 0,
            top: (boxSize - btnSize) / 2,
            child: _ImageButton(
              idleAsset: 'assets/X_idle.png',
              pressedAsset: 'assets/X_pressed.png',
              width: btnSize,
              onChanged: (p) => client.sendButton(307, p),
            ),
          ),
          Positioned(
            right: 0,
            top: (boxSize - btnSize) / 2,
            child: _ImageButton(
              idleAsset: 'assets/B_idle.png',
              pressedAsset: 'assets/B_pressed.png',
              width: btnSize,
              onChanged: (p) => client.sendButton(305, p),
            ),
          ),
        ],
      ),
    );
  }
}

class _DPad extends StatefulWidget {
  const _DPad({required this.size, required this.onChanged});

  final double size;
  final void Function(int x, int y) onChanged;

  @override
  State<_DPad> createState() => _DPadState();
}

class _DPadState extends State<_DPad> {
  int _x = 0;
  int _y = 0;

  void _updateFromLocal(Offset local) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final delta = local - center;
    final deadzone = widget.size * 0.14;
    final nx = delta.dx.abs() < deadzone ? 0 : (delta.dx > 0 ? 1 : -1);
    final ny = delta.dy.abs() < deadzone ? 0 : (delta.dy > 0 ? 1 : -1);
    if (nx != _x || ny != _y) {
      setState(() {
        _x = nx;
        _y = ny;
      });
      widget.onChanged(_x, _y);
    }
  }

  void _reset() {
    if (_x != 0 || _y != 0) {
      setState(() {
        _x = 0;
        _y = 0;
      });
      widget.onChanged(0, 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) => _updateFromLocal(e.localPosition),
      onPointerMove: (e) => _updateFromLocal(e.localPosition),
      onPointerUp: (_) => _reset(),
      onPointerCancel: (_) => _reset(),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/Dpad_bg.png', fit: BoxFit.contain),
            if (_y == -1) Image.asset('assets/Up.png', fit: BoxFit.contain),
            if (_y == 1) Image.asset('assets/Down.png', fit: BoxFit.contain),
            if (_x == -1) Image.asset('assets/Left.png', fit: BoxFit.contain),
            if (_x == 1) Image.asset('assets/Right.png', fit: BoxFit.contain),
          ],
        ),
      ),
    );
  }
}

class _AnalogStick extends StatefulWidget {
  const _AnalogStick({
    required this.size,
    required this.knobSize,
    required this.onChanged,
  });

  final double size;
  final double knobSize;
  final void Function(double x, double y) onChanged;

  @override
  State<_AnalogStick> createState() => _AnalogStickState();
}

class _AnalogStickState extends State<_AnalogStick> {
  Offset _offset = Offset.zero;

  double get _maxRadius => (widget.size - widget.knobSize) / 2;

  void _update(Offset local) {
    final center = Offset(widget.size / 2, widget.size / 2);
    var delta = local - center;
    final dist = delta.distance;
    if (dist > _maxRadius) {
      delta = delta * (_maxRadius / dist);
    }
    setState(() => _offset = delta);
    widget.onChanged(delta.dx / _maxRadius, delta.dy / _maxRadius);
  }

  void _reset() {
    setState(() => _offset = Offset.zero);
    widget.onChanged(0, 0);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) => _update(e.localPosition),
      onPointerMove: (e) => _update(e.localPosition),
      onPointerUp: (_) => _reset(),
      onPointerCancel: (_) => _reset(),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Image.asset(
              'assets/circle.png',
              width: widget.size,
              height: widget.size,
              fit: BoxFit.contain,
            ),
            Transform.translate(
              offset: _offset,
              child: Container(
                width: widget.knobSize,
                height: widget.knobSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xCC8B5CF6),
                  border: Border.all(color: Colors.white70, width: 2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
