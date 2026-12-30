package com.example.joystick_app

import android.content.Context
import android.os.BatteryManager
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.joystick_app/gamepad"
    private val batteryChannelName = "com.example.joystick_app/battery"
    private val prefsChannelName = "com.example.joystick_app/prefs"
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, batteryChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "getBatteryInfo") {
                    val bm = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                    val level = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
                    val charging = bm.isCharging
                    result.success(mapOf("level" to level, "charging" to charging))
                } else {
                    result.notImplemented()
                }
            }
        val prefs = getSharedPreferences("joystick_app_prefs", Context.MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, prefsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> result.success(prefs.getString("config", null))
                    "save" -> {
                        val json = call.argument<String>("json")
                        prefs.edit().putString("config", json).apply()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isGamepadSource(source: Int): Boolean {
        return (source and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
            (source and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK ||
            (source and InputDevice.SOURCE_DPAD) == InputDevice.SOURCE_DPAD
    }

    private fun isHandledGamepadKey(keyCode: Int): Boolean {
        return when (keyCode) {
            KeyEvent.KEYCODE_BUTTON_A,
            KeyEvent.KEYCODE_BUTTON_B,
            KeyEvent.KEYCODE_BUTTON_X,
            KeyEvent.KEYCODE_BUTTON_Y,
            KeyEvent.KEYCODE_BUTTON_L1,
            KeyEvent.KEYCODE_BUTTON_R1,
            KeyEvent.KEYCODE_BUTTON_L2,
            KeyEvent.KEYCODE_BUTTON_R2,
            KeyEvent.KEYCODE_BUTTON_SELECT,
            KeyEvent.KEYCODE_BUTTON_START,
            KeyEvent.KEYCODE_BUTTON_THUMBL,
            KeyEvent.KEYCODE_BUTTON_THUMBR,
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT -> true
            else -> false
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val ch = channel
        if (ch != null && isGamepadSource(event.source) && isHandledGamepadKey(event.keyCode)) {
            if (event.repeatCount == 0 &&
                (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP)
            ) {
                val pressed = event.action == KeyEvent.ACTION_DOWN
                ch.invokeMethod(
                    "onKey",
                    mapOf(
                        "keyCode" to event.keyCode,
                        "pressed" to pressed
                    )
                )
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        val ch = channel
        if (ch != null && isGamepadSource(event.source) && event.action == MotionEvent.ACTION_MOVE) {
            val leftX = event.getAxisValue(MotionEvent.AXIS_X)
            val leftY = event.getAxisValue(MotionEvent.AXIS_Y)

            // Standard Android mapping uses AXIS_Z / AXIS_RZ for right stick;
            // some GameSir/HID modes report AXIS_RX / AXIS_RY instead.
            val z = event.getAxisValue(MotionEvent.AXIS_Z)
            val rz = event.getAxisValue(MotionEvent.AXIS_RZ)
            val rx = event.getAxisValue(MotionEvent.AXIS_RX)
            val ry = event.getAxisValue(MotionEvent.AXIS_RY)
            val rightX = if (kotlin.math.abs(z) >= kotlin.math.abs(rx)) z else rx
            val rightY = if (kotlin.math.abs(rz) >= kotlin.math.abs(ry)) rz else ry

            val lt = maxOf(
                event.getAxisValue(MotionEvent.AXIS_LTRIGGER),
                event.getAxisValue(MotionEvent.AXIS_BRAKE)
            )
            val rt = maxOf(
                event.getAxisValue(MotionEvent.AXIS_RTRIGGER),
                event.getAxisValue(MotionEvent.AXIS_GAS)
            )

            val hatX = event.getAxisValue(MotionEvent.AXIS_HAT_X)
            val hatY = event.getAxisValue(MotionEvent.AXIS_HAT_Y)

            ch.invokeMethod(
                "onMotion",
                mapOf(
                    "leftX" to leftX.toDouble(),
                    "leftY" to leftY.toDouble(),
                    "rightX" to rightX.toDouble(),
                    "rightY" to rightY.toDouble(),
                    "lt" to lt.toDouble(),
                    "rt" to rt.toDouble(),
                    "hatX" to hatX.toDouble(),
                    "hatY" to hatY.toDouble()
                )
            )
            return true
        }
        return super.dispatchGenericMotionEvent(event)
    }
}
