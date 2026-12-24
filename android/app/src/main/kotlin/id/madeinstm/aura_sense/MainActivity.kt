
package id.madeinstm.aura_sense

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fileResult: MethodChannel.Result? = null
    private var body: String? = null
    private var permissionResult: MethodChannel.Result? = null
    private var locationResult: MethodChannel.Result? = null
    private var locationListener: LocationListener? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val locationTimeout = Runnable { finishLocation(null) }
    private val locations get() = getSystemService(LocationManager::class.java)
    private val alerts get() = getSystemService(NotificationManager::class.java)

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "id.madeinstm.aura_sense/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> {
                        if (fileResult != null) {
                            result.error("busy", "Simpan berkas sebelumnya terlebih dahulu.", null)
                        } else {
                            fileResult = result
                            body = call.argument<String>("csv")
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "text/csv"
                                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                            }
                            try { startActivityForResult(intent, 801) }
                            catch (e: Exception) {
                                fileResult = null
                                body = null
                                result.error("picker", "Pemilih berkas tidak tersedia.", null)
                            }
                        }
                    }
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (permissionResult != null) result.success(false)
                            else {
                                permissionResult = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 802)
                            }
                        } else result.success(alerts.areNotificationsEnabled())
                    }
                    "notify" -> {
                        if (alerts.areNotificationsEnabled()) {
                            val builder = if (Build.VERSION.SDK_INT >= 26) {
                                val channel = NotificationChannel("aura_updates", "Panduan perangkat", NotificationManager.IMPORTANCE_LOW)
                                alerts.createNotificationChannel(channel)
                                Notification.Builder(this, channel.id)
                            } else Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
                            val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java),
                                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                            val notice = builder.setSmallIcon(R.drawable.ic_notice)
                                .setContentTitle("AURA-Sense").setContentText("Panduan Rebalance tersedia.")
                                .setVisibility(Notification.VISIBILITY_PRIVATE)
                                .setContentIntent(open).setAutoCancel(true).build()
                            alerts.notify(1, notice)
                        }
                        result.success(null)
                    }
                    "supportLocation" -> {
                        if (locationResult != null) {
                            result.success(null)
                        } else {
                            locationResult = result
                            if (locationAllowed()) requestSnapshot()
                            else requestPermissions(
                                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                                803
                            )
                        }
                    }
                    "shareInvitation" -> {
                        val url = call.argument<String>("url")
                        if (url == null || !url.matches(Regex("https://t\\.me/[A-Za-z0-9_]+\\?start=[A-Za-z0-9_-]{43}"))) {
                            result.success(false)
                        } else {
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, url)
                            }
                            result.success(openActivity(Intent.createChooser(intent, "Bagikan undangan AURA-Sense")))
                        }
                    }
                    "dialSupport" -> {
                        val phone = call.argument<String>("phone")
                        val number = phone?.takeIf { it.matches(Regex("\\+?[0-9]{5,18}")) }.orEmpty()
                        val intent = Intent(Intent.ACTION_DIAL)
                        if (number.isNotEmpty()) intent.data = Uri.fromParts("tel", number, null)
                        result.success(openActivity(intent))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        when (requestCode) {
            802 -> {
                permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
                permissionResult = null
            }
            803 -> if (locationAllowed()) requestSnapshot() else finishLocation(null)
            else -> super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    private fun openActivity(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: android.content.ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    private fun locationAllowed() =
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @android.annotation.SuppressLint("MissingPermission")
    private fun requestSnapshot() {
        if (locationResult == null || !locationAllowed()) return
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (location.hasAccuracy() && kotlin.math.abs(System.currentTimeMillis() - location.time) <= 120_000) {
                    finishLocation(location)
                }
            }
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            @Deprecated("Deprecated Android callback")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        locationListener = listener
        var subscribed = false
        for (provider in listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)) {
            try {
                if (locations.isProviderEnabled(provider)) {
                    locations.requestLocationUpdates(provider, 0L, 0f, listener, Looper.getMainLooper())
                    subscribed = true
                }
            } catch (_: SecurityException) {
                // Approximate permission can limit the providers Android exposes.
            } catch (_: IllegalArgumentException) {
                // A provider may be unavailable on this device.
            }
        }
        if (subscribed) mainHandler.postDelayed(locationTimeout, 6_000) else finishLocation(null)
    }

    private fun finishLocation(location: Location?) {
        mainHandler.removeCallbacks(locationTimeout)
        try {
            locationListener?.let { locations.removeUpdates(it) }
        } catch (_: SecurityException) {
            // The user may have revoked location permission during the request.
        }
        locationListener = null
        val pending = locationResult
        locationResult = null
        pending?.success(location?.let {
            mapOf(
                "latitude" to it.latitude,
                "longitude" to it.longitude,
                "accuracy_m" to it.accuracy.toDouble(),
                "captured_ms" to it.time,
                "source" to "phone"
            )
        })
    }

    override fun onStop() {
        if (locationListener != null) finishLocation(null)
        super.onStop()
    }

    override fun onDestroy() {
        finishLocation(null)
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 801) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val pending = fileResult
        val text = body
        body = null
        fileResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null || text == null) {
            pending?.success(false)
            return
        }
        Thread {
            try {
                val out = contentResolver.openOutputStream(uri, "wt") ?: error("File unavailable")
                out.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                runOnUiThread { pending?.success(true) }
            } catch (e: Exception) {
                runOnUiThread { pending?.error("write", "CSV gagal disimpan.", null) }
            }
        }.start()
    }
}

