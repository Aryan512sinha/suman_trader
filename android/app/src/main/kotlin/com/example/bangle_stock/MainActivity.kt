package com.example.bangle_stock

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "suman_traders/reminders")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "permission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        if (permissionResult != null) {
                            result.success(false)
                        } else {
                            permissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 201)
                        }
                    } else {
                        result.success(getSystemService(NotificationManager::class.java).areNotificationsEnabled())
                    }
                }
                "replace" -> {
                    CollectionAlarmReceiver.replace(this, call.arguments as List<*>)
                    result.success(null)
                }
                "takeTarget" -> {
                    val id = intent.getIntExtra("wholesaler", 0)
                    intent.removeExtra("wholesaler")
                    result.success(id.takeIf { it != 0 })
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra("wholesaler")) channel?.invokeMethod("targetAvailable", null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 201) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }
}
