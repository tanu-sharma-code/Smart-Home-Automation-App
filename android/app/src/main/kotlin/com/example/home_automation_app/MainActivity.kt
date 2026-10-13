
package com.example.home_automation_app

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val methodChannelName = "home_automation/classic"
    private val eventChannelName = "home_automation/classic_events"
    private val permissionRequestCode = 1001

    private var eventSink: EventChannel.EventSink? = null
    private var pendingScan = false
    private var receiverRegistered = false

    private val bluetoothAdapter: BluetoothAdapter?
        get() = BluetoothAdapter.getDefaultAdapter()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND -> {
                    val device: BluetoothDevice? =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(
                                BluetoothDevice.EXTRA_DEVICE,
                                BluetoothDevice::class.java
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                        }

                    device?.let {
                        try {
                            val name = if (
                                ActivityCompat.checkSelfPermission(
                                    this@MainActivity,
                                    Manifest.permission.BLUETOOTH_CONNECT
                                ) == PackageManager.PERMISSION_GRANTED
                            ) {
                                it.name ?: "Unknown Device"
                            } else {
                                "Unknown Device"
                            }

                            eventSink?.success(
                                mapOf(
                                    "name" to name,
                                    "id" to it.address
                                )
                            )
                        } catch (_: SecurityException) {
                            eventSink?.error(
                                "PERMISSION_ERROR",
                                "Bluetooth permission is required.",
                                null
                            )
                        }
                    }
                }

                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    eventSink?.success(
                        mapOf("status" to "finished")
                    )
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            eventChannelName
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(
                arguments: Any?,
                events: EventChannel.EventSink?
            ) {
                eventSink = events
            }

            override fun onCancel(arguments: Any?) {
                eventSink = null
            }
        })

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            methodChannelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startClassicScan" -> {
                    val adapter = bluetoothAdapter

                    if (adapter == null) {
                        result.error(
                            "UNSUPPORTED",
                            "Bluetooth is not supported.",
                            null
                        )
                    } else if (!adapter.isEnabled) {
                        result.error(
                            "BLUETOOTH_OFF",
                            "Please turn on Bluetooth.",
                            null
                        )
                    } else {
                        pendingScan = true

                        val permissions = if (
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
                        ) {
                            arrayOf(
                                Manifest.permission.BLUETOOTH_SCAN,
                                Manifest.permission.BLUETOOTH_CONNECT
                            )
                        } else {
                            arrayOf(
                                Manifest.permission.ACCESS_FINE_LOCATION
                            )
                        }

                        val missing = permissions.filter {
                            ActivityCompat.checkSelfPermission(
                                this,
                                it
                            ) != PackageManager.PERMISSION_GRANTED
                        }

                        if (missing.isNotEmpty()) {
                            ActivityCompat.requestPermissions(
                                this,
                                missing.toTypedArray(),
                                permissionRequestCode
                            )
                            result.success("permission_requested")
                        } else {
                            startClassicDiscovery()
                            result.success("started")
                        }
                    }
                }

                "stopClassicScan" -> {
                    try {
                        bluetoothAdapter?.cancelDiscovery()
                    } catch (_: SecurityException) {
                        // Permission may have been revoked.
                    }
                    result.success("stopped")
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun startClassicDiscovery() {
        val adapter = bluetoothAdapter ?: return

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ActivityCompat.checkSelfPermission(
                    this,
                    Manifest.permission.BLUETOOTH_SCAN
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                return
            }

            if (!receiverRegistered) {
                val filter = IntentFilter().apply {
                    addAction(BluetoothDevice.ACTION_FOUND)
                    addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
                } else {
                    @Suppress("DEPRECATION")
                    registerReceiver(receiver, filter)
                }

                receiverRegistered = true
            }

            adapter.startDiscovery()
            pendingScan = false
        } catch (e: SecurityException) {
            eventSink?.error("PERMISSION_ERROR", e.message, null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(
            requestCode,
            permissions,
            grantResults
        )

        if (requestCode == permissionRequestCode && pendingScan) {
            if (grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            ) {
                startClassicDiscovery()
            } else {
                pendingScan = false
                eventSink?.error(
                    "PERMISSION_DENIED",
                    "Bluetooth permission was denied.",
                    null
                )
            }
        }
    }

    override fun onDestroy() {
        try {
            bluetoothAdapter?.cancelDiscovery()
        } catch (_: SecurityException) {
            // Ignore cleanup errors.
        }

        if (receiverRegistered) {
            try {
                unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
                // Receiver was already unregistered.
            }
            receiverRegistered = false
        }

        super.onDestroy()
    }
}