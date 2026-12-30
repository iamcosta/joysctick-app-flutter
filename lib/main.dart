import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'services/gamepad_service.dart';
import 'services/udp_client.dart';
import 'widgets/mjpeg_stream_view.dart';
import 'widgets/virtual_gamepad.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const JoystickApp());
}

class JoystickApp extends StatelessWidget {
  const JoystickApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Joystick App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D0D12),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF8B5CF6),
          secondary: Color(0xFF22C55E),
          surface: Color(0xFF16161F),
        ),
      ),
      home: const JoystickHomePage(),
    );
  }
}

class _RadialAction {
  const _RadialAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.highlight = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final bool highlight;
}

class JoystickHomePage extends StatefulWidget {
  const JoystickHomePage({super.key});

  @override
  State<JoystickHomePage> createState() => _JoystickHomePageState();
}

class _JoystickHomePageState extends State<JoystickHomePage> {
  final UdpJoystickClient _client = UdpJoystickClient();
  late final GamepadService _gamepadService = GamepadService(client: _client);
  final TextEditingController _ipController = TextEditingController(
    text: '192.168.1.1',
  );
  final TextEditingController _udpPortController = TextEditingController(
    text: '65432',
  );
  final TextEditingController _streamPortController = TextEditingController(
    text: '8765',
  );

  bool _connected = false;
  bool _overlayVisible = true;
  bool _quickMenuOpen = false;
  bool _streamEnabled = true;
  bool _controlsVisible = true;
  bool _mouseMode = false;
  double _mouseSensitivity = 14.0;
  bool _showIpPort = true;
  bool _showFps = true;
  bool _showConnection = true;
  bool _showBattery = true;
  double _controlsOpacity = 0.78;
  final ValueNotifier<double> _streamFps = ValueNotifier(0);
  bool _streamActive = false;
  final ValueNotifier<int> _udpPps = ValueNotifier(0);
  int _lastPacketsSent = 0;
  int? _batteryLevel;
  bool _batteryCharging = false;
  int _metricsTick = 0;
  Timer? _metricsTimer;
  String _statusText = '';
  Color _statusColor = const Color(0xFF94A3B8);

  static const MethodChannel _batteryChannel = MethodChannel(
    'com.example.joystick_app/battery',
  );
  static const MethodChannel _prefsChannel = MethodChannel(
    'com.example.joystick_app/prefs',
  );

  String get _streamUrl =>
      'http://${_ipController.text.trim()}:${_streamPortController.text.trim()}/stream';

  @override
  void initState() {
    super.initState();
    _gamepadService.start();
    _loadPrefsAndInitIp();
    _refreshBattery();
    _metricsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final sent = _client.packetsSent;
      final delta = sent >= _lastPacketsSent ? sent - _lastPacketsSent : sent;
      _lastPacketsSent = sent;
      if (_udpPps.value != delta) {
        _udpPps.value = delta;
      }
      _metricsTick++;
      if (_metricsTick % 30 == 0) {
        _refreshBattery();
      }
    });
  }

  Future<void> _refreshBattery() async {
    try {
      final info = await _batteryChannel.invokeMapMethod<String, dynamic>(
        'getBatteryInfo',
      );
      if (!mounted || info == null) return;
      final level = info['level'] as int?;
      final charging = info['charging'] as bool? ?? false;
      if (level != null && level >= 0 && level <= 100) {
        if (level != _batteryLevel || charging != _batteryCharging) {
          setState(() {
            _batteryLevel = level;
            _batteryCharging = charging;
          });
        }
      }
    } catch (_) {
      // Ignore on platforms without battery channel.
    }
  }

  Future<void> _loadPrefsAndInitIp() async {
    bool hasSavedIp = false;
    try {
      final raw = await _prefsChannel.invokeMethod<String>('load');
      if (raw != null && raw.isNotEmpty && mounted) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final savedIp = map['ip'] as String?;
        if (savedIp != null && savedIp.isNotEmpty) {
          _ipController.text = savedIp;
          hasSavedIp = true;
        }
        final savedUdp = map['udpPort'] as String?;
        if (savedUdp != null && savedUdp.isNotEmpty) {
          _udpPortController.text = savedUdp;
        }
        final savedStream = map['streamPort'] as String?;
        if (savedStream != null && savedStream.isNotEmpty) {
          _streamPortController.text = savedStream;
        }
        setState(() {
          _streamEnabled = map['streamEnabled'] as bool? ?? _streamEnabled;
          _controlsVisible =
              map['controlsVisible'] as bool? ?? _controlsVisible;
          _mouseMode = map['mouseMode'] as bool? ?? _mouseMode;
          _mouseSensitivity =
              (map['mouseSensitivity'] as num?)?.toDouble().clamp(1.0, 40.0) ??
              _mouseSensitivity;
          _controlsOpacity =
              (map['controlsOpacity'] as num?)?.toDouble() ?? _controlsOpacity;
          _showIpPort = map['showIpPort'] as bool? ?? _showIpPort;
          _showFps = map['showFps'] as bool? ?? _showFps;
          _showConnection = map['showConnection'] as bool? ?? _showConnection;
          _showBattery = map['showBattery'] as bool? ?? _showBattery;
        });
      }
    } catch (_) {
      // Ignore on platforms without prefs channel.
    }
    if (!hasSavedIp) {
      await _initDefaultIp();
    }
  }

  Future<void> _savePrefs() async {
    try {
      final json = jsonEncode({
        'ip': _ipController.text.trim(),
        'udpPort': _udpPortController.text.trim(),
        'streamPort': _streamPortController.text.trim(),
        'streamEnabled': _streamEnabled,
        'controlsVisible': _controlsVisible,
        'mouseMode': _mouseMode,
        'mouseSensitivity': _mouseSensitivity,
        'controlsOpacity': _controlsOpacity,
        'showIpPort': _showIpPort,
        'showFps': _showFps,
        'showConnection': _showConnection,
        'showBattery': _showBattery,
      });
      await _prefsChannel.invokeMethod('save', {'json': json});
    } catch (_) {
      // Ignore on platforms without prefs channel.
    }
  }

  Future<void> _initDefaultIp() async {
    final ip = await UdpJoystickClient.detectLocalIp();
    if (!mounted) return;
    setState(() => _ipController.text = ip);
  }

  @override
  void dispose() {
    _metricsTimer?.cancel();
    _streamFps.dispose();
    _udpPps.dispose();
    _gamepadService.dispose();
    _client.disconnect();
    _ipController.dispose();
    _udpPortController.dispose();
    _streamPortController.dispose();
    super.dispose();
  }

  Future<void> _toggleConnection() async {
    if (_connected) {
      _client.disconnect();
      setState(() {
        _connected = false;
        _streamActive = false;
        _streamFps.value = 0;
        _udpPps.value = 0;
        _lastPacketsSent = 0;
        _statusText = 'Disconnected';
        _statusColor = const Color(0xFF94A3B8);
        _overlayVisible = true;
      });
      return;
    }

    final host = _ipController.text.trim();
    final udpPort = int.tryParse(_udpPortController.text.trim());
    final streamPort = int.tryParse(_streamPortController.text.trim());

    if (host.isEmpty) {
      _showStatus('IP address cannot be empty.', const Color(0xFFFF6161));
      return;
    }
    if (udpPort == null || udpPort < 1 || udpPort > 65535) {
      _showStatus('UDP port must be 1–65535.', const Color(0xFFFF6161));
      return;
    }
    if (_streamEnabled &&
        (streamPort == null || streamPort < 1 || streamPort > 65535)) {
      _showStatus('Stream port must be 1–65535.', const Color(0xFFFF6161));
      return;
    }

    _showStatus('Connecting...', const Color(0xFFFFD94D));
    final ok = await _client.connect(host, udpPort);
    if (!mounted) return;

    if (ok) {
      _savePrefs();
      _client.sendMode(_mouseMode ? 'mouse' : 'joystick');
      _client.sendMouseSensitivity(_mouseSensitivity);
      setState(() {
        _connected = true;
        _overlayVisible = false;
        _statusText = 'Connected $host:$udpPort';
        _statusColor = const Color(0xFF61FF8C);
      });
    } else {
      _showStatus(
        'Failed to bind UDP socket. Check IP/port.',
        const Color(0xFFFF6161),
      );
    }
  }

  void _showStatus(String msg, Color color) {
    setState(() {
      _statusText = msg;
      _statusColor = color;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // PC screen stream background
          if (_connected && _streamEnabled)
            MjpegStreamView(
              url: _streamUrl,
              fit: BoxFit.contain,
              onFpsChanged: (fps) {
                if (!mounted) return;
                _streamFps.value = fps;
              },
              onStatusChanged: (active) {
                if (!mounted) return;
                setState(() => _streamActive = active);
              },
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [Color(0xFF1A1628), Color(0xFF0D0D12)],
                  radius: 1.0,
                ),
              ),
              child: Center(
                child: Text(
                  'Connect to PC to start joystick & screen stream',
                  style: TextStyle(color: Color(0xFF475569), fontSize: 14),
                ),
              ),
            ),

          // Virtual gamepad overlay
          if (_controlsVisible)
            RepaintBoundary(
              child: VirtualGamepadOverlay(
                client: _client,
                opacity: _controlsOpacity,
              ),
            ),

          // Top bar (status pill + quick controls)
          Positioned(
            top: 8,
            left: 14,
            right: 14,
            child: Row(
              children: [
                if (_showIpPort) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC16161F),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFF2A2A3D)),
                    ),
                    child: Text(
                      _connected
                          ? '${_client.host} : ${_client.port}'
                          : 'Not connected',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _connected
                            ? const Color(0xFF4DFF99)
                            : const Color(0xFF7385AD),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (_showConnection) ...[
                  ValueListenableBuilder<int>(
                    valueListenable: _udpPps,
                    builder: (_, pps, __) => _metricPill(
                      icon: _connected ? Icons.wifi : Icons.wifi_off,
                      label: _connected
                          ? '${_streamActive && _streamEnabled ? "ON" : "UDP"} · $pps pps'
                          : 'OFF',
                      color: _connected
                          ? (_streamActive && _streamEnabled
                                ? const Color(0xFF4DFF99)
                                : const Color(0xFFFFD94D))
                          : const Color(0xFF7385AD),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (_showFps && _connected && _streamEnabled) ...[
                  ValueListenableBuilder<double>(
                    valueListenable: _streamFps,
                    builder: (_, fps, __) => _metricPill(
                      icon: Icons.speed,
                      label: _streamActive ? '${fps.round()} FPS' : '-- FPS',
                      color: _streamActive
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF7385AD),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (_showBattery && _batteryLevel != null)
                  _metricPill(
                    icon: _batteryCharging
                        ? Icons.battery_charging_full
                        : (_batteryLevel! <= 20
                              ? Icons.battery_alert
                              : Icons.battery_std),
                    label: '$_batteryLevel%',
                    color: _batteryCharging
                        ? const Color(0xFF4DFF99)
                        : (_batteryLevel! <= 20
                              ? const Color(0xFFFF6161)
                              : const Color(0xFFE2E8F0)),
                  ),
                const Spacer(),
              ],
            ),
          ),

          // Radial quick-action menu (top-right corner)
          _buildRadialMenu(),

          // Connection settings overlay
          if (_overlayVisible)
            ColoredBox(
              color: const Color(0xB80A0A10),
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 460),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16161F),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF2A2A3D)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 40),
                            const Expanded(
                              child: Text(
                                'Connect to Joystick Server',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close, size: 20),
                              onPressed: () =>
                                  setState(() => _overlayVisible = false),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _labeledField(
                                label: 'PC IP ADDRESS',
                                controller: _ipController,
                                enabled: !_connected,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: _labeledField(
                                label: 'UDP PORT',
                                controller: _udpPortController,
                                enabled: !_connected,
                                numeric: true,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: _labeledField(
                                label: 'STREAM PORT',
                                controller: _streamPortController,
                                enabled: !_connected,
                                numeric: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text(
                                  'Enable PC screen stream (MJPEG)',
                                  style: TextStyle(fontSize: 12),
                                ),
                                value: _streamEnabled,
                                onChanged: (v) {
                                  setState(() => _streamEnabled = v);
                                  _savePrefs();
                                },
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text(
                                  'Mouse mode (left stick: move, right: scroll)',
                                  style: TextStyle(fontSize: 12),
                                ),
                                value: _mouseMode,
                                onChanged: (v) {
                                  setState(() => _mouseMode = v);
                                  if (_connected) {
                                    _client.sendMode(
                                      _mouseMode ? 'mouse' : 'joystick',
                                    );
                                  }
                                  _savePrefs();
                                },
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const Text(
                              'Controls opacity',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: _controlsOpacity,
                                min: 0.25,
                                max: 1.0,
                                onChanged: (v) =>
                                    setState(() => _controlsOpacity = v),
                                onChangeEnd: (_) => _savePrefs(),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Text(
                              'Mouse sensitivity (${_mouseSensitivity.round()})',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: _mouseSensitivity,
                                min: 1.0,
                                max: 40.0,
                                divisions: 39,
                                onChanged: (v) {
                                  setState(() => _mouseSensitivity = v);
                                  if (_connected) {
                                    _client.sendMouseSensitivity(v);
                                  }
                                },
                                onChangeEnd: (_) => _savePrefs(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'OVERLAY METRICS',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            FilterChip(
                              label: const Text(
                                'IP:Port',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: _showIpPort,
                              visualDensity: VisualDensity.compact,
                              onSelected: (v) {
                                setState(() => _showIpPort = v);
                                _savePrefs();
                              },
                            ),
                            FilterChip(
                              label: const Text(
                                'FPS',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: _showFps,
                              visualDensity: VisualDensity.compact,
                              onSelected: (v) {
                                setState(() => _showFps = v);
                                _savePrefs();
                              },
                            ),
                            FilterChip(
                              label: const Text(
                                'Connection',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: _showConnection,
                              visualDensity: VisualDensity.compact,
                              onSelected: (v) {
                                setState(() => _showConnection = v);
                                _savePrefs();
                              },
                            ),
                            FilterChip(
                              label: const Text(
                                'Battery',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: _showBattery,
                              visualDensity: VisualDensity.compact,
                              onSelected: (v) {
                                setState(() => _showBattery = v);
                                _savePrefs();
                              },
                            ),
                          ],
                        ),
                        if (_statusText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _statusText,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: _statusColor),
                          ),
                        ],
                        const SizedBox(height: 12),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _connected
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _toggleConnection,
                          child: Text(
                            _connected ? 'DISCONNECT' : 'CONNECT',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRadialMenu() {
    final actions = <_RadialAction>[
      _RadialAction(
        icon: _overlayVisible ? Icons.close : Icons.settings,
        tooltip: 'Settings',
        active: _overlayVisible,
        onTap: () => setState(() {
          _overlayVisible = !_overlayVisible;
          _quickMenuOpen = false;
        }),
      ),
      if (_connected) ...[
        _RadialAction(
          icon: _streamEnabled ? Icons.tv : Icons.tv_off,
          tooltip: 'Toggle PC stream',
          active: _streamEnabled,
          onTap: () {
            setState(() => _streamEnabled = !_streamEnabled);
            _savePrefs();
          },
        ),
        _RadialAction(
          icon: _controlsVisible ? Icons.gamepad : Icons.gamepad_outlined,
          tooltip: 'Toggle controls',
          active: _controlsVisible,
          onTap: () {
            setState(() => _controlsVisible = !_controlsVisible);
            _savePrefs();
          },
        ),
        _RadialAction(
          icon: _mouseMode ? Icons.mouse : Icons.sports_esports,
          tooltip: _mouseMode
              ? 'Switch to joystick mode'
              : 'Switch to mouse mode',
          active: _mouseMode,
          highlight: _mouseMode,
          onTap: () {
            setState(() => _mouseMode = !_mouseMode);
            _client.sendMode(_mouseMode ? 'mouse' : 'joystick');
            _savePrefs();
          },
        ),
      ],
    ];

    // Precomputed unit-circle offsets in the bottom-left quadrant (180°..90°)
    // so actions fan out smoothly in an angle from the top-right corner.
    final count = actions.length;
    const radius = 84.0;
    const anchorTop = 8.0;
    const anchorRight = 14.0;
    const btnSize = 40.0;

    return Positioned(
      top: anchorTop,
      right: anchorRight,
      width: radius + btnSize + 12,
      height: radius + btnSize + 12,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < count; i++) ...[
            Builder(
              builder: (_) {
                final t = count == 1 ? 0.5 : i / (count - 1);
                // Angle from 180° (left) to 90° (down)
                final dx = radius * (1.0 - t) * (1.0 - 0.15 * t);
                final dy = radius * t * (0.85 + 0.15 * t);
                final action = actions[i];
                return AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  top: _quickMenuOpen ? dy : 0,
                  right: _quickMenuOpen ? dx : 0,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: _quickMenuOpen ? 1.0 : 0.0,
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      scale: _quickMenuOpen ? 1.0 : 0.4,
                      child: IgnorePointer(
                        ignoring: !_quickMenuOpen,
                        child: IconButton(
                          tooltip: action.tooltip,
                          style: IconButton.styleFrom(
                            backgroundColor: action.highlight
                                ? const Color(0xEE6D28D9)
                                : const Color(0xDD16161F),
                            side: BorderSide(
                              color: action.highlight
                                  ? const Color(0xFF8B5CF6)
                                  : const Color(0xFF2A2A3D),
                            ),
                            fixedSize: const Size(btnSize, btnSize),
                          ),
                          icon: Icon(action.icon, size: 18),
                          onPressed: action.onTap,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: _quickMenuOpen ? 'Close menu' : 'Quick actions',
              style: IconButton.styleFrom(
                backgroundColor: _quickMenuOpen
                    ? const Color(0xEE6D28D9)
                    : const Color(0xCC16161F),
                side: const BorderSide(color: Color(0xFF2A2A3D)),
                fixedSize: const Size(btnSize, btnSize),
              ),
              icon: AnimatedRotation(
                duration: const Duration(milliseconds: 200),
                turns: _quickMenuOpen ? 0.125 : 0.0,
                child: Icon(_quickMenuOpen ? Icons.add : Icons.menu, size: 20),
              ),
              onPressed: () => setState(() => _quickMenuOpen = !_quickMenuOpen),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricPill({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xCC16161F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2A2A3D)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _labeledField({
    required String label,
    required TextEditingController controller,
    required bool enabled,
    bool numeric = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Color(0xFF94A3B8),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: numeric ? TextInputType.number : TextInputType.url,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: const Color(0xFF0A0A10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFF2A2A3D)),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
          ),
        ),
      ],
    );
  }
}
