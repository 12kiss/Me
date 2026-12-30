import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Paint
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.Image
import android.media.ImageReader
import android.media.MediaScannerConnection
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PersistableBundle
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.MediaStore
import android.util.DisplayMetrics
import android.util.Log
import android.util.Rational
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

/** L'empreinte pour ouvrir le verrou, et la position envoyée une seule fois. */
class DeviceHelp(private val activity: FlutterActivity) {
    companion object { const val PLACE_REQUEST = 7345 }
    private var waiting: MethodChannel.Result? = null

    fun answer(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "finger" -> result.success(finger())
            "loud" -> result.success(loud(call.argument<Boolean>("lift") == true))
            "wired" -> result.success(wired(activity.getSystemService(AudioManager::class.java)))
            "quiet" -> {
                quiet()
                result.success(null)
            }
            "open" -> open(call.argument<String>("title") ?: "COLOMBE", call.argument<String>("cancel") ?: "Annuler", result)
            "place" -> if (waiting != null) {
                result.error("busy", null, null)
            } else {
                waiting = result
                val wanted = arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
                if (wanted.any { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) find() else activity.requestPermissions(wanted, PLACE_REQUEST)
            }
            else -> result.notImplemented()
        }
    }

    /** Le volume des appels avant, et celui que COLOMBE a mis. */
    private var volume: Pair<Int, Int>? = null
    private var asked = false

    private fun wired(sound: AudioManager): Boolean {
        val types = setOf(AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_USB_HEADSET)
        return sound.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { it.type in types }
    }

    /** Le son passe par les enceintes. Un casque à fil garde le son. Vrai si c'est fait. */
    @Suppress("DEPRECATION")
    private fun loud(lift: Boolean): Boolean = try {
        val sound = activity.getSystemService(AudioManager::class.java)
        if (wired(sound)) {
            true
        } else {
            asked = true
            val done = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val speaker = sound.availableCommunicationDevices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                if (speaker != null) sound.setCommunicationDevice(speaker) else sound.isSpeakerphoneOn = true
                sound.communicationDevice?.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
            } else {
                sound.isSpeakerphoneOn = true
                sound.isSpeakerphoneOn
            }
            if (lift && volume == null) {
                val before = sound.getStreamVolume(AudioManager.STREAM_VOICE_CALL)
                val wanted = Math.round(sound.getStreamMaxVolume(AudioManager.STREAM_VOICE_CALL) * 0.85f)
                if (before < wanted) {
                    sound.setStreamVolume(AudioManager.STREAM_VOICE_CALL, wanted, 0)
                    volume = before to wanted
                }
            }
            done
        }
    } catch (error: Exception) {
        false
    }

    /** Rend le chemin du son, et le volume si la personne n'y a pas touché. */
    private fun quiet() {
        try {
            val sound = activity.getSystemService(AudioManager::class.java)
            volume?.let { (before, wanted) ->
                if (sound.getStreamVolume(AudioManager.STREAM_VOICE_CALL) == wanted) sound.setStreamVolume(AudioManager.STREAM_VOICE_CALL, before, 0)
            }
            if (asked) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) sound.clearCommunicationDevice() else @Suppress("DEPRECATION") sound.setSpeakerphoneOn(false)
            }
        } catch (error: Exception) {
            // Le téléphone garde ses réglages.
        }
        volume = null
        asked = false
    }

    /** Seulement une empreinte ou un visage que ce téléphone juge sûr. */
    private fun finger(): Boolean = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> activity.getSystemService(android.hardware.biometrics.BiometricManager::class.java)
            ?.canAuthenticate(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG) == android.hardware.biometrics.BiometricManager.BIOMETRIC_SUCCESS
        else -> false
    }

    private fun open(title: String, cancel: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || !finger()) return result.success(false)
        var said = false
        fun say(good: Boolean) {
            if (!said) {
                said = true
                result.success(good)
            }
        }
        try {
            android.hardware.biometrics.BiometricPrompt.Builder(activity)
                .setTitle(title)
                .setAllowedAuthenticators(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG)
                .setNegativeButton(cancel, activity.mainExecutor) { _, _ -> say(false) }
                .build()
                .authenticate(android.os.CancellationSignal(), activity.mainExecutor, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(done: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) = say(true)
                    override fun onAuthenticationError(code: Int, words: CharSequence?) = say(false)
                })
        } catch (error: Exception) {
            say(false)
        }
    }

    fun allowed(yes: Boolean) {
        if (yes) find() else finish { it.success(null) }
    }

    private fun finish(say: (MethodChannel.Result) -> Unit) {
        val result = waiting ?: return
        waiting = null
        say(result)
    }

    /** Un seul relevé, puis plus rien : COLOMBE ne suit personne. */
    @Suppress("DEPRECATION", "MissingPermission")
    private fun find() {
        try {
            val manager = activity.getSystemService(android.location.LocationManager::class.java)
            val fine = activity.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
            val ways = manager.getProviders(true).filter { it != "passive" && (fine || it != "gps") }
            if (ways.isEmpty()) return finish { it.error("off", null, null) }
            val main = Handler(Looper.getMainLooper())
            val ears = ArrayList<android.location.LocationListener>()
            fun done(place: android.location.Location?) {
                ears.forEach { manager.removeUpdates(it) }
                ears.clear()
                main.removeCallbacksAndMessages(null)
                finish { if (place == null) it.error("none", null, null) else it.success(mapOf("lat" to place.latitude, "lng" to place.longitude)) }
            }
            for (way in ways) {
                val ear = object : android.location.LocationListener {
                    override fun onLocationChanged(place: android.location.Location) = done(place)
                    override fun onProviderEnabled(name: String) {}
                    override fun onProviderDisabled(name: String) {}
                    @Deprecated("Avant Android 10") override fun onStatusChanged(name: String?, status: Int, extras: android.os.Bundle?) {}
                }
                ears.add(ear)
                manager.requestLocationUpdates(way, 0L, 0f, ear, Looper.getMainLooper())
            }
            // Dans une maison, le signal manque parfois : un relevé de moins de dix minutes suffit.
            main.postDelayed({
                done(ways.mapNotNull { manager.getLastKnownLocation(it) }.filter { System.currentTimeMillis() - it.time < 600_000 }.maxByOrNull { it.time })
            }, 25_000)
        } catch (error: Exception) {
            finish { it.error("none", null, null) }
        }
    }
}

/** Le répertoire, après l'accord de la personne, et le dossier COLOMBE de l'appareil. */
class MainActivity : FlutterActivity() {
    private val contactsRequest = 7341
    private var waiting: MethodChannel.Result? = null
    private val filesRequest = 7342
    private val screenRequest = 7344
    private var waitingScreen: MethodChannel.Result? = null
    private var eye: ScreenEye? = null
    private var waitingFile: Pair<MethodCall, MethodChannel.Result>? = null

    private val help = DeviceHelp(this)

    private var videoCall = false
    private var inCall = false

    override fun onStart() {
        super.onStart()
        SelfUpdate.visible = true
        SelfUpdate.cancel(this)
    }

    /** On quitte COLOMBE : la mise à jour prête s'installera dans quelques minutes, si on ne revient pas. */
    override fun onStop() {
        super.onStop()
        SelfUpdate.visible = false
        if (!inCall && eye == null && waitingScreen == null) SelfUpdate.plan(this)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Le partage d'écran ouvre lui aussi une autre fenêtre : on n'y touche pas.
        if (!videoCall || eye != null || waitingScreen != null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(3, 4)).build())
        } catch (error: Exception) {
            // Certains téléphones n'ont pas la petite fenêtre.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/appareil").setMethodCallHandler(help::answer)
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
        // Pendant un appel : écran allumé, et petite fenêtre vidéo si on sort.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/appel")
            .setMethodCallHandler { call, result ->
                if (call.method != "set") {
                    result.notImplemented()
                } else {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.argument<Boolean>("awake") == true) window.addFlags(flag) else window.clearFlags(flag)
                    inCall = call.argument<Boolean>("awake") == true
                    videoCall = call.argument<Boolean>("video") == true
                    result.success(null)
                }
            }
        // Mise à jour : réseau gratuit ou non, puis installation pendant l'absence de la personne.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/miseajour")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "free" -> result.success(!getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered)
                    "later" -> {
                        SelfUpdate.path = call.argument<String>("path")
                        result.success(SelfUpdate.path != null && SelfUpdate.allowed(this))
                    }
                    else -> result.notImplemented()
                }
            }
        // Les emojis que ce téléphone ne sait pas dessiner.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/emojis")
            .setMethodCallHandler { call, result ->
                val all = call.arguments as? List<*>
                if (call.method != "missing" || all == null) {
                    result.notImplemented()
                } else thread {
                    val pen = Paint()
                    val missing = all.filterIsInstance<String>().filterNot { pen.hasGlyph(it) }
                    runOnUiThread { result.success(missing) }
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "colombe/screen")
            .setMethodCallHandler { call, result ->
                val service = Intent(this, ScreenService::class.java)
                when (call.method) {
                    // L'écran reste allumé pendant un cours en direct.
                    "awake" -> {
                        val keep = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(keep) else window.clearFlags(keep)
                        result.success(null)
                    }
                    "start" -> try {
                        ScreenService.ready = { ok -> result.success(ok) }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(service) else startService(service)
                    } catch (error: Exception) {
                        ScreenService.ready = null
                        result.success(false)
                    }
                    "watch" -> if (waitingScreen != null) {
                        result.error("busy", null, null)
                    } else {
                        waitingScreen = result
                        val manager = getSystemService(MediaProjectionManager::class.java)
                        startActivityForResult(manager.createScreenCaptureIntent(), screenRequest)
                    }
                    "look" -> eye?.look { bytes -> runOnUiThread { result.success(bytes) } } ?: result.success(null)
                    "stop" -> {
                        eye?.close()
                        eye = null
                        stopService(service)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != screenRequest) return
        val answer = waitingScreen ?: return
        waitingScreen = null
        if (resultCode != RESULT_OK || data == null) {
            answer.success(false)
            return
        }
        ScreenService.ready = { ok ->
            try {
                if (!ok) throw IllegalStateException("service")
                val metrics = DisplayMetrics().also { windowManager.defaultDisplay.getRealMetrics(it) }
                val manager = getSystemService(MediaProjectionManager::class.java)
                eye?.close()
                val projection = manager.getMediaProjection(resultCode, data) ?: throw IllegalStateException("projection")
                eye = ScreenEye(projection, metrics)
                answer.success(true)
            } catch (error: Exception) {
                stopService(Intent(this, ScreenService::class.java))
                answer.error("screen", error.message, null)
            }
        }
        val service = Intent(this, ScreenService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(service) else startService(service)
        } catch (error: Exception) {
            ScreenService.ready = null
            answer.error("screen", error.message, null)
        }
    }

    override fun onDestroy() {
        if (eye != null) {
            eye?.close()
            eye = null
            stopService(Intent(this, ScreenService::class.java))
        }
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == DeviceHelp.PLACE_REQUEST) return help.allowed(grantResults.any { it == PackageManager.PERMISSION_GRANTED })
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

/** Garde seulement la dernière image de l'écran, même quand plus rien ne bouge. Rien n'est écrit dans l'appareil. */
class ScreenEye(private val projection: MediaProjection, metrics: DisplayMetrics) {
    private val main = Handler(Looper.getMainLooper())
    private val scale = minOf(1.0, 1600.0 / maxOf(metrics.widthPixels, metrics.heightPixels))
    private val width = (metrics.widthPixels * scale).toInt()
    private val height = (metrics.heightPixels * scale).toInt()
    private val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3)
    private var last: Image? = null
    private var display: VirtualDisplay? = null
    private var closed = false

    init {
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() = close()
        }, main)
        reader.setOnImageAvailableListener({
            val next = if (closed) null else it.acquireLatestImage()
            if (next != null) {
                last?.close()
                last = next
            }
        }, main)
        display = projection.createVirtualDisplay(
            "COLOMBE",
            width,
            height,
            metrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            main,
        )
    }

    fun look(done: (ByteArray?) -> Unit) {
        val image = last
        if (closed || image == null) return done(null)
        val plane = image.planes[0]
        val wide = Bitmap.createBitmap(plane.rowStride / plane.pixelStride, height, Bitmap.Config.ARGB_8888)
        plane.buffer.rewind()
        wide.copyPixelsFromBuffer(plane.buffer)
        thread {
            val picture = Bitmap.createBitmap(wide, 0, 0, width, height)
            val out = ByteArrayOutputStream()
            picture.compress(Bitmap.CompressFormat.JPEG, 92, out)
            done(out.toByteArray())
        }
    }

    fun close() {
        if (closed) return
        closed = true
        display?.release()
        last?.close()
        last = null
        reader.close()
        projection.stop()
    }
}

/** Pendant un partage d'écran, Android demande un avis toujours visible. Toucher l'avis ramène à COLOMBE. */
class ScreenService : Service() {
    companion object {
        var ready: ((Boolean) -> Unit)? = null
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val answer = ready
        ready = null
        try {
            val back = PendingIntent.getActivity(
                this,
                0,
                Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel("colombe_screen", "Partage d’écran", NotificationManager.IMPORTANCE_LOW),
                )
                Notification.Builder(this, "colombe_screen")
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val notice = builder
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle("Ton écran est partagé")
                .setContentText("Touche ici pour revenir à COLOMBE et arrêter.")
                .setContentIntent(back)
                .setOngoing(true)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                    types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                }
                startForeground(7343, notice, types)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(7343, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else {
                startForeground(7343, notice)
            }
            answer?.invoke(true)
        } catch (error: Exception) {
            answer?.invoke(false)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()
}

/** La mise à jour sans question : Android 12 et plus, quand la personne a déjà autorisé COLOMBE à installer. */
object SelfUpdate {
    private const val JOB = 7345
    @Volatile var visible = false
    var path: String? = null

    fun allowed(context: Context) =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && context.packageManager.canRequestPackageInstalls()

    fun plan(context: Context) {
        val file = path ?: return
        if (!allowed(context)) return
        val wait = 3 * 60 * 1000L
        val job = JobInfo.Builder(JOB, ComponentName(context, UpdateJob::class.java))
            .setMinimumLatency(wait)
            .setOverrideDeadline(wait * 10)
            .setExtras(PersistableBundle().apply { putString("path", file) })
            .build()
        context.getSystemService(JobScheduler::class.java).schedule(job)
    }

    fun cancel(context: Context) = context.getSystemService(JobScheduler::class.java).cancel(JOB)

    /** Android vérifie lui-même que la signature est celle de l'application installée. */
    fun install(context: Context, file: File) {
        if (!allowed(context) || !file.canRead()) {
            Log.i("COLOMBE", "mise à jour : pas autorisée ou fichier absent")
            return
        }
        val packages = context.packageManager
        val found = packages.getPackageArchiveInfo(file.path, 0)
        if (found == null) {
            Log.i("COLOMBE", "mise à jour : fichier illisible")
            return
        }
        val mine = packages.getPackageInfo(context.packageName, 0)
        if (found.packageName != context.packageName || found.longVersionCode <= mine.longVersionCode) return
        val installer = packages.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        params.setSize(file.length())
        params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("colombe", 0, file.length()).use { out ->
                    file.inputStream().use { it.copyTo(out) }
                    session.fsync(out)
                }
                val answer = Intent(context, UpdateReceiver::class.java).putExtra("session", id)
                if (visible) throw IllegalStateException("la personne est revenue")
                session.commit(
                    PendingIntent.getBroadcast(context, id, answer, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE).intentSender,
                )
            }
        } catch (error: Exception) {
            Log.i("COLOMBE", "mise à jour : $error")
            try {
                installer.abandonSession(id)
            } catch (gone: Exception) {
                // Déjà finie.
            }
        }
    }
}

class UpdateJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val path = params.extras.getString("path")
        if (SelfUpdate.visible || path == null) return false
        thread {
            try {
                SelfUpdate.install(applicationContext, File(path))
            } catch (error: Exception) {
                Log.i("COLOMBE", "mise à jour : $error")
            }
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters) = false
}

/** Si Android veut quand même une réponse, on n'interrompt personne : « Installer » reste dans COLOMBE. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        Log.i("COLOMBE", "mise à jour : réponse $status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) return
        try {
            context.packageManager.packageInstaller.abandonSession(intent.getIntExtra("session", -1))
        } catch (error: Exception) {
            // Déjà finie.
        }
    }
}
