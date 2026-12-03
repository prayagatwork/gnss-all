package com.skytrack.gps

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.GnssStatus
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** Android's paired SPP receiver stream and actual GNSS status; no simulated satellites. */
class GnssPlatformBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val usb = UsbGnssBridge(activity, messenger)
    private val location = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var receiverEvents: EventChannel.EventSink? = null
    private var satelliteEvents: EventChannel.EventSink? = null
    private var pendingPermission: (() -> Unit)? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    @Volatile private var socket: BluetoothSocket? = null
    @Volatile private var generation = 0

    private val gnssCallback = object : GnssStatus.Callback() {
        override fun onSatelliteStatusChanged(status: GnssStatus) {
            val now = System.currentTimeMillis()
            satelliteEvents?.success((0 until status.satelliteCount).map { i ->
                mapOf(
                    "prn" to status.getSvid(i).toString(),
                    "system" to when (status.getConstellationType(i)) {
                        GnssStatus.CONSTELLATION_GPS -> "GPS"
                        GnssStatus.CONSTELLATION_GLONASS -> "GLONASS"
                        GnssStatus.CONSTELLATION_GALILEO -> "Galileo"
                        GnssStatus.CONSTELLATION_BEIDOU -> "BeiDou"
                        GnssStatus.CONSTELLATION_SBAS -> "SBAS"
                        GnssStatus.CONSTELLATION_QZSS -> "QZSS"
                        GnssStatus.CONSTELLATION_IRNSS -> "NavIC"
                        else -> "Other"
                    },
                    "elevation" to status.getElevationDegrees(i).toDouble(),
                    "azimuth" to status.getAzimuthDegrees(i).toDouble(),
                    "snr" to status.getCn0DbHz(i).toDouble(),
                    "usedInFix" to status.usedInFix(i),
                    "observedAt" to now
                )
            })
        }

        override fun onStopped() { satelliteEvents?.success(emptyList<Any>()) }
    }

    init {
        MethodChannel(messenger, "com.skytrack.gps/gnss").setMethodCallHandler { call, result ->
            when (call.method) {
                "bluetoothDevices" -> withBluetoothPermission(result) {
                    try {
                        val adapter = bluetoothAdapter()
                        result.success(adapter.bondedDevices.map {
                            mapOf("address" to it.address, "name" to (it.name ?: "GNSS receiver"))
                        }.sortedBy { it["name"] })
                    } catch (error: Exception) { result.error("BLUETOOTH", error.message, null) }
                }
                "connectBluetooth" -> withBluetoothPermission(result) {
                    connect(call.argument<String>("address") ?: "", result)
                }
                "disconnectBluetooth" -> { disconnect(); result.success(null) }
                "bluetoothSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    result.success(null)
                }
                else -> if (!usb.handle(call, result)) result.notImplemented()
            }
        }
        EventChannel(messenger, "com.skytrack.gps/bluetooth_data").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) { receiverEvents = events }
            override fun onCancel(arguments: Any?) { receiverEvents = null; disconnect() }
        })
        EventChannel(messenger, "com.skytrack.gps/satellites").setStreamHandler(object : EventChannel.StreamHandler {
            @SuppressLint("MissingPermission")
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                satelliteEvents = events
                if (activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                    events.error("LOCATION_PERMISSION", "Precise location permission is required for satellite telemetry.", null)
                    return
                }
                try {
                    if (!location.registerGnssStatusCallback(gnssCallback, main)) {
                        events.error("GNSS_UNAVAILABLE", "This device does not expose GNSS satellite status.", null)
                    }
                } catch (error: Exception) { events.error("GNSS_UNAVAILABLE", error.message, null) }
            }
            override fun onCancel(arguments: Any?) {
                location.unregisterGnssStatusCallback(gnssCallback)
                satelliteEvents = null
            }
        })
    }

    @SuppressLint("MissingPermission")
    private fun bluetoothAdapter() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        ?.also { check(it.isEnabled) { "Turn Bluetooth on in Android settings, then refresh paired receivers." } }
        ?: throw IllegalStateException("Bluetooth is unavailable on this device.")

    private fun withBluetoothPermission(result: MethodChannel.Result, action: () -> Unit) {
        if (Build.VERSION.SDK_INT < 31 || activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
            action()
        } else if (pendingPermission != null) {
            result.error("PERMISSION_PENDING", "Finish the Nearby devices permission request first.", null)
        } else {
            pendingPermission = action
            pendingPermissionResult = result
            activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), 8201)
        }
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != 8201) return
        val action = pendingPermission
        val result = pendingPermissionResult
        pendingPermission = null
        pendingPermissionResult = null
        if (grants.isNotEmpty() && grants.all { it == PackageManager.PERMISSION_GRANTED }) action?.invoke()
        else result?.error("BLUETOOTH_PERMISSION", "Allow Nearby devices access to connect the receiver.", null)
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String, result: MethodChannel.Result) {
        val candidate: BluetoothSocket
        try {
            candidate = bluetoothAdapter().getRemoteDevice(address)
                .createRfcommSocketToServiceRecord(UUID.fromString("00001101-0000-1000-8000-00805F9B34FB"))
        } catch (error: Exception) { result.error("BLUETOOTH", error.message, null); return }
        disconnect()
        val token = generation
        socket = candidate
        val timeout = Runnable { if (token == generation && !candidate.isConnected) runCatching { candidate.close() } }
        main.postDelayed(timeout, 15000)
        Thread({
            var connected = false
            try {
                candidate.connect()
                if (token != generation) throw IllegalStateException("Receiver connection cancelled.")
                connected = true
                main.post { result.success(null) }
                val bytes = ByteArray(4096)
                while (token == generation) {
                    val count = candidate.inputStream.read(bytes)
                    if (count < 0) throw IllegalStateException("Bluetooth receiver disconnected.")
                    val packet = bytes.copyOf(count)
                    main.post { if (token == generation) receiverEvents?.success(packet) }
                }
            } catch (error: Exception) {
                if (!connected) main.post { result.error("BLUETOOTH_CONNECT", "Could not connect: ${error.message}. Pair a Bluetooth Classic/SPP NMEA receiver in Android settings.", null) }
                else main.post { if (token == generation) receiverEvents?.error("BLUETOOTH_DISCONNECTED", error.message, null) }
            } finally {
                main.removeCallbacks(timeout)
                runCatching { candidate.close() }
                if (token == generation) socket = null
            }
        }, "gnss-bluetooth-reader").start()
    }

    private fun disconnect() {
        generation++
        val previous = socket
        socket = null
        runCatching { previous?.close() }
    }

    fun dispose() {
        usb.dispose()
        disconnect()
        location.unregisterGnssStatusCallback(gnssCallback)
        satelliteEvents = null
        receiverEvents = null
        pendingPermissionResult?.error("CANCELLED", "Activity closed.", null)
        pendingPermission = null
        pendingPermissionResult = null
    }
}
