package itms.fsi.com.ph

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Environment
import android.os.StatFs
import android.provider.Settings
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val storageChannel = "fsi_courier/storage"
    private val timeChangeChannel = "fsi_courier/time_changes"

    private var timeChangeSink: EventChannel.EventSink? = null
    private var timeChangeReceiver: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Enable edge-to-edge display for Android 15 (SDK 35) compatibility.
        // WindowCompat works on Activity (unlike enableEdgeToEdge() which requires ComponentActivity).
        // FlutterActivity extends Activity, so this is the correct approach for Flutter apps.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ── Storage + settings method channel ────────────────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getFreeDiskSpaceGb" -> {
                        try {
                            val stat = StatFs(Environment.getDataDirectory().path)
                            val freeBytes = stat.blockSizeLong * stat.availableBlocksLong
                            result.success(freeBytes.toDouble() / (1024.0 * 1024.0 * 1024.0))
                        } catch (e: Exception) {
                            result.error("UNAVAILABLE", e.message, null)
                        }
                    }
                    "openDateTimeSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_DATE_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(null)
                        } catch (e: Exception) {
                            try {
                                val fallback = Intent(Settings.ACTION_SETTINGS).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(fallback)
                                result.success(null)
                            } catch (e2: Exception) {
                                result.error("UNAVAILABLE", e2.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ── Time-change event channel ─────────────────────────────────────────
        // Pushes an event to Dart whenever the user changes the device clock or
        // timezone while the app is in the foreground, so TimeEnforcer can
        // re-validate immediately without waiting for the periodic timer.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, timeChangeChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    timeChangeSink = events
                    timeChangeReceiver = object : BroadcastReceiver() {
                        override fun onReceive(context: Context, intent: Intent) {
                            events.success(intent.action)
                        }
                    }
                    val filter = IntentFilter().apply {
                        addAction(Intent.ACTION_TIME_CHANGED)
                        addAction(Intent.ACTION_TIMEZONE_CHANGED)
                    }
                    registerReceiver(timeChangeReceiver, filter)
                }

                override fun onCancel(arguments: Any?) {
                    timeChangeReceiver?.let { unregisterReceiver(it) }
                    timeChangeReceiver = null
                    timeChangeSink = null
                }
            })
    }
}
