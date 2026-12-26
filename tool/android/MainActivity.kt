import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Lit les noms et numéros du répertoire, après l'accord de la personne. */
class MainActivity : FlutterActivity() {
    private val contactsRequest = 7341
    private var waiting: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/contacts")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") {
                    result.notImplemented()
                } else if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
                    read(result)
                } else if (waiting != null) {
                    result.error("busy", null, null)
                } else {
                    waiting = result
                    requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), contactsRequest)
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != contactsRequest) return
        val result = waiting ?: return
        waiting = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) read(result) else result.success(null)
    }

    private fun read(result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        thread {
            try {
                val rows = ArrayList<Map<String, String>>()
                contentResolver.query(
                    Phone.CONTENT_URI,
                    arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val phone = cursor.getString(1) ?: continue
                        rows.add(mapOf("name" to (cursor.getString(0) ?: phone), "phone" to phone))
                    }
                }
                main.post { result.success(rows) }
            } catch (error: Exception) {
                main.post { result.error("read", null, null) }
            }
        }
    }
}
