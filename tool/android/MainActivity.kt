import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import java.io.File
import kotlin.concurrent.thread

/** Le répertoire, après l'accord de la personne, et le dossier COLOMBE de l'appareil. */
class MainActivity : FlutterActivity() {
    private val contactsRequest = 7341
    private var waiting: MethodChannel.Result? = null
    private val filesRequest = 7342
    private var waitingFile: Pair<MethodCall, MethodChannel.Result>? = null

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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/files")
            .setMethodCallHandler { call, result ->
                val old = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
                if (call.method != "save") {
                    result.notImplemented()
                } else if (!old || checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED) {
                    save(call, result)
                } else if (call.argument<Boolean>("ask") != true || waitingFile != null) {
                    result.success(null)
                } else {
                    waitingFile = Pair(call, result)
                    requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), filesRequest)
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == filesRequest) {
            val (call, answer) = waitingFile ?: return
            waitingFile = null
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) save(call, answer) else answer.success(null)
            return
        }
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

    /** Photos dans la galerie, sons dans Musique, le reste dans Téléchargements : toujours un dossier COLOMBE. */
    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        val name = call.argument<String>("name") ?: "COLOMBE"
        val mime = call.argument<String>("mime") ?: "application/octet-stream"
        val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
        thread {
            try {
                val (folder, label) = when {
                    mime.startsWith("image/") -> Pair(Environment.DIRECTORY_PICTURES, "Galerie, COLOMBE")
                    mime.startsWith("video/") -> Pair(Environment.DIRECTORY_MOVIES, "Vidéos, COLOMBE")
                    mime.startsWith("audio/") -> Pair(Environment.DIRECTORY_MUSIC, "Musique, COLOMBE")
                    else -> Pair(Environment.DIRECTORY_DOWNLOADS, "Téléchargements, COLOMBE")
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val collection = when (folder) {
                        Environment.DIRECTORY_PICTURES -> MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                        Environment.DIRECTORY_MOVIES -> MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                        Environment.DIRECTORY_MUSIC -> MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                        else -> MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                    }
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                        put(MediaStore.MediaColumns.MIME_TYPE, mime)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/COLOMBE")
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(collection, values) ?: throw IllegalStateException("insert")
                    try {
                        contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: throw IllegalStateException("open")
                        values.clear()
                        values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                        contentResolver.update(uri, values, null, null)
                    } catch (error: Exception) {
                        contentResolver.delete(uri, null, null)
                        throw error
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val directory = File(Environment.getExternalStoragePublicDirectory(folder), "COLOMBE")
                    directory.mkdirs()
                    val dot = name.lastIndexOf('.')
                    val base = if (dot > 0) name.substring(0, dot) else name
                    val end = if (dot > 0) name.substring(dot) else ""
                    var target = File(directory, name)
                    var number = 2
                    while (target.exists()) target = File(directory, "$base (${number++})$end")
                    target.writeBytes(bytes)
                    MediaScannerConnection.scanFile(this, arrayOf(target.path), arrayOf(mime), null)
                }
                main.post { result.success(label) }
            } catch (error: Exception) {
                main.post { result.error("save", null, null) }
            }
        }
    }
}
