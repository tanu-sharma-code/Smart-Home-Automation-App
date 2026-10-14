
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

    private fun hasBluetoothConnectPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ActivityCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
    }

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
                            intent.getParcelableExtra(
                                BluetoothDevice.EXTRA_DEVICE
                            )
                        }

                    device?.let {
                        try {
                            val name = if (hasBluetoothConnectPermission()) {
                                it.name ?: "Unknown Device"
                            } else {
                                "Unknown Device"
                            }

                            val bondState = if (hasBluetoothConnectPermission()) {
                                when (it.bondState) {
                                    BluetoothDevice.BOND_BONDED -> "paired"
                                    BluetoothDevice.BOND_BONDING -> "pairing"
                                    else -> "not_paired"
                                }
                            } else {
                                "unknown"
                            }

                            eventSink?.success(
                                mapOf(
                                    "name" to name,
                                    "id" to it.address,
                                    "bondState" to bondState
                                )
                            )
                        } catch (e: SecurityException) {
                            eventSink?.error(
                                "PERMISSION_ERROR",
                                "Bluetooth permission is required.",
                                null
                            )
                        }
                    }
                }

                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    val device: BluetoothDevice? =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(
                                BluetoothDevice.EXTRA_DEVICE,
                                BluetoothDevice::class.java
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(
                                BluetoothDevice.EXTRA_DEVICE
                            )
                        }

                    device?.let {
                        try {
                            val state = intent.getIntExtra(
                                BluetoothDevice.EXTRA_BOND_STATE,
                                BluetoothDevice.ERROR
                            )

                            val status = when (state) {
                                BluetoothDevice.BOND_BONDED -> "paired"
                                BluetoothDevice.BOND_BONDING -> "pairing"
                                else -> "not_paired"
                            }

                            eventSink?.success(
                                mapOf(
                                    "status" to status,
                                    "name" to (it.name ?: "Unknown Device"),
                                    "id" to it.address,
                                    "bondState" to status
                                )
                            )
                        } catch (e: SecurityException) {
                            eventSink?.error(
                                "PERMISSION_ERROR",
                                "Bluetooth permission is required.",
                                null
                            )
                        }
                    }
                }

                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    eventSink?.success(mapOf("status" to "finished"))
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
                        return@setMethodCallHandler
                    }

                    if (!adapter.isEnabled) {
                        result.error(
                            "BLUETOOTH_OFF",
                            "Please turn Bluetooth on.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val permissions =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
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
                        pendingScan = true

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

                "stopClassicScan" -> {
                    try {
                        if (hasBluetoothConnectPermission()) {
                            bluetoothAdapter?.cancelDiscovery()
                        }
                    } catch (_: SecurityException) {
                        // Permission may have been revoked.
                    }

                    result.success("stopped")
                }

                "pairClassicDevice" -> {
                    val address = call.argument<String>("address")

                    if (address.isNullOrBlank()) {
                        result.error(
                            "INVALID_ADDRESS",
                            "Bluetooth device address is required.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val adapter = bluetoothAdapter

                    if (adapter == null || !adapter.isEnabled) {
                        result.error(
                            "BLUETOOTH_OFF",
                            "Please turn Bluetooth on.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    if (!hasBluetoothConnectPermission()) {
                        result.error(
                            "PERMISSION_DENIED",
                            "Bluetooth Connect permission is required.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val device = adapter.getRemoteDevice(address)

                        when (device.bondState) {
                            BluetoothDevice.BOND_BONDED -> {
                                result.success("already_paired")
                            }

                            BluetoothDevice.BOND_BONDING -> {
                                result.success("pairing_started")
                            }

                            else -> {
                                val started = device.createBond()

                                result.success(
                                    if (started) {
                                        "pairing_started"
                                    } else {
                                        "pairing_failed"
                                    }
                                )
                            }
                        }
                    } catch (e: IllegalArgumentException) {
                        result.error(
                            "INVALID_ADDRESS",
                            e.message,
                            null
                        )
                    } catch (e: SecurityException) {
                        result.error(
                            "PERMISSION_DENIED",
                            e.message,
                            null
                        )
                    }
                }

                "openBluetoothSettings" -> {
                    try {
                        startActivity(
                            Intent(
                                android.provider.Settings
                                    .ACTION_BLUETOOTH_SETTINGS
                            )
                        )
                        result.success("settings_opened")
                    } catch (e: Exception) {
                        result.error(
                            "SETTINGS_ERROR",
                            e.message,
                            null
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun startClassicDiscovery() {
        val adapter = bluetoothAdapter ?: return

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (!hasBluetoothConnectPermission() ||
                    ActivityCompat.checkSelfPermission(
                        this,
                        Manifest.permission.BLUETOOTH_SCAN
                    ) != PackageManager.PERMISSION_GRANTED
                ) {
                    pendingScan = false
                    return
                }
            }

            if (!receiverRegistered) {
                val filter = IntentFilter().apply {
                    addAction(BluetoothDevice.ACTION_FOUND)
                    addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
                    addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    registerReceiver(
                        receiver,
                        filter,
                        Context.RECEIVER_EXPORTED
                    )
                } else {
                    @Suppress("DEPRECATION")
                    registerReceiver(receiver, filter)
                }

                receiverRegistered = true
            }

            adapter.startDiscovery()
            pendingScan = false

        } catch (e: SecurityException) {
            pendingScan = false
            eventSink?.error(
                "PERMISSION_ERROR",
                e.message,
                null
            )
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
                grantResults.all {
                    it == PackageManager.PERMISSION_GRANTED
                }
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
            if (hasBluetoothConnectPermission()) {
                bluetoothAdapter?.cancelDiscovery()
            }
        } catch (_: SecurityException) {
            // Ignore cleanup errors.
        }

        if (receiverRegistered) {
            try {
                unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
                // Already unregistered.
            }

            receiverRegistered = false
        }

        super.onDestroy()
    }
}
