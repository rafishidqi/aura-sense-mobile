
package id.madeinstm.aura_sense

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fileResult: MethodChannel.Result? = null
    private var body: String? = null
    private var permissionResult: MethodChannel.Result? = null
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
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == 802) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        } else super.onRequestPermissionsResult(requestCode, permissions, grantResults)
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

