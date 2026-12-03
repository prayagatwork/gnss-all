package com.skytrack.gps

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.hoho.android.usbserial.driver.UsbSerialPort
import com.hoho.android.usbserial.driver.UsbSerialProber
import com.hoho.android.usbserial.util.SerialInputOutputManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** USB host access for the 7Semi L89 and standard USB serial GNSS receivers. */
class UsbGnssBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val manager = activity.getSystemService(Context.USB_SERVICE) as UsbManager
    private val main = Handler(Looper.getMainLooper())
    private val permissionAction = activity.packageName + ".GNSS_USB_PERMISSION"
    private var events: EventChannel.EventSink? = null
    private var port: UsbSerialPort? = null
    private var connection: UsbDeviceConnection? = null
    private var io: SerialInputOutputManager? = null
    private var pending: (() -> Unit)? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingDevice: UsbDevice? = null
    @Volatile private var generation = 0

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == permissionAction) {
                val action = pending
                val result = pendingResult
                val device = pendingDevice
                pending = null; pendingResult = null; pendingDevice = null
                if (device != null && manager.hasPermission(device)) action?.invoke()
                else result?.error("USB_PERMISSION", "Allow USB access to read the GNSS receiver.", null)
            } else if (intent.action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                @Suppress("DEPRECATION") val detached = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
                if (detached?.deviceId == port?.device?.deviceId) {
                    events?.error("USB_DISCONNECTED", "USB GNSS receiver unplugged.", null)
                    disconnect()
                }
            }
        }
    }

    init {
        val filter = IntentFilter(permissionAction).apply { addAction(UsbManager.ACTION_USB_DEVICE_DETACHED) }
        if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        else { @Suppress("DEPRECATION") activity.registerReceiver(receiver, filter) }
        EventChannel(messenger, "com.skytrack.gps/usb_data").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) { events = sink }
            override fun onCancel(arguments: Any?) { events = null; disconnect() }
        })
    }

    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "usbDevices" -> {
                val drivers = UsbSerialProber.getDefaultProber().findAllDrivers(manager)
                result.success(drivers.flatMap { driver -> driver.ports.mapIndexed { index, _ ->
                    mapOf("address" to "usb:${driver.device.deviceId}:$index", "name" to "${driver.device.productName ?: "USB GNSS"} · port ${index + 1}")
                } })
            }
            "connectUsb" -> connect(call.argument<String>("address") ?: "", call.argument<Int>("baudRate") ?: 9600, result)
            "disconnectUsb" -> { disconnect(); result.success(null) }
            else -> return false
        }
        return true
    }

    private fun connect(address: String, baud: Int, result: MethodChannel.Result) {
        if (pending != null) { result.error("USB_BUSY", "Finish the USB permission prompt first.", null); return }
        val parts = address.split(":")
        val driver = UsbSerialProber.getDefaultProber().findAllDrivers(manager).find { it.device.deviceId == parts.getOrNull(1)?.toIntOrNull() }
        val selected = driver?.ports?.getOrNull(parts.getOrNull(2)?.toIntOrNull() ?: 0)
        if (driver == null || selected == null) { result.error("USB_NOT_FOUND", "Attach the L89 using USB OTG, then refresh and select the receiver.", null); return }
        if (!manager.hasPermission(driver.device)) {
            pending = { connect(address, baud, result) }; pendingResult = result; pendingDevice = driver.device
            val intent = Intent(permissionAction).setPackage(activity.packageName)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            manager.requestPermission(driver.device, PendingIntent.getBroadcast(activity, 8202, intent, flags))
            return
        }
        disconnect()
        val token = generation
        Thread({
            var opened: UsbDeviceConnection? = null
            try {
                opened = manager.openDevice(driver.device) ?: throw IllegalStateException("Could not open USB receiver.")
                selected.open(opened)
                selected.setParameters(baud, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
                runCatching { selected.dtr = true }
                runCatching { selected.rts = true }
                main.post {
                    if (token != generation) {
                        runCatching { selected.close() }; opened.close()
                        result.error("USB_CANCELLED", "USB connection cancelled.", null)
                    } else {
                        port = selected; connection = opened
                        io = SerialInputOutputManager(selected, object : SerialInputOutputManager.Listener {
                            override fun onNewData(data: ByteArray) { main.post { if (token == generation) events?.success(data) } }
                            override fun onRunError(error: Exception) { main.post { if (token == generation) { events?.error("USB_READ", error.message, null); disconnect() } } }
                        }).also { it.start() }
                        result.success(null)
                    }
                }
            } catch (error: Exception) {
                runCatching { selected.close() }; opened?.close()
                main.post { result.error("USB_CONNECT", error.message, null) }
            }
        }, "gnss-usb-connect").start()
    }

    private fun disconnect() {
        generation++
        pendingResult?.error("USB_CANCELLED", "USB connection cancelled.", null)
        pending = null; pendingResult = null; pendingDevice = null
        io?.setListener(null); io?.stop(); io = null
        runCatching { port?.close() }; port = null
        connection?.close(); connection = null
    }

    fun dispose() { disconnect(); activity.unregisterReceiver(receiver); events = null }
}
