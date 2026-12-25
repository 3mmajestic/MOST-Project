package pl.majestic.most

import android.Manifest
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import java.io.File
import java.security.MessageDigest
import android.util.Base64
import java.util.concurrent.Executors
import java.util.zip.Deflater
import java.util.zip.ZipOutputStream
import java.util.zip.ZipEntry
import android.content.Context
import android.content.Intent
import android.app.PendingIntent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.provider.Settings
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.Locale

class MainActivity : FlutterActivity() {
    private val channelName = "pl.majestic.most/android"
    private var multicastLock: WifiManager.MulticastLock? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private data class Payload(val bytes: ByteArray?, val staged: File?, val size: Long, val hash: String)
    private var pendingSave: Payload? = null

    private val worker get() = MainActivity.worker
    private var treeResult: MethodChannel.Result? = null
    private val settings by lazy { getSharedPreferences("most-storage", MODE_PRIVATE) }
    private var bridge: MethodChannel? = null
    private val shares = mutableListOf<Map<String, Any>>()
    private var installSession = -1
    // The quick settings tile asked for the list of files (FlitTile).
    private var pickAsked = false

    companion object {
        private const val TREE = 7521
        private const val NOTICE_CONNECT = 45875
        private const val NOTICE_OFFER = 45876
        private const val NOTICE_TEXT = 45877
        private const val NOTICE_SAVED = 45878
        private const val NOTICE_SENT = 45879
        private const val NOTICE_CHANNEL = "most_requests"
        private const val ZIP_TREE = 7522
        // A plain ZIP holds at most 65535 entries. More would need ZIP64,
        // which not every program and Android version reads.
        private const val ZIP_ENTRIES = 65_000
        // One approval on the other device covers at most 100 files.
        private const val SHARED_FILES = 100
        private const val MAX = 9007199254740991L
        private const val CREATE_DOCUMENT_REQUEST = 7421
        // Private copies of files to send: made by file_picker (each in a
        // folder of its own) and by cacheItem below.
        private const val PICKED = "file_picker"
        private const val OUTGOING = "most-outgoing"
        private var swept = false
        private const val INSTALL_ACTION = "pl.majestic.most.UPDATE_STATUS"

        // One worker for the whole process: a save started by a closed
        // activity still finishes before the process ends.
        val worker = Executors.newSingleThreadExecutor()
        // Checksums run apart from saves, so neither waits for the other.
        private val hasher = Executors.newSingleThreadExecutor()
        private val vaultWorker = Executors.newSingleThreadExecutor()
        private const val VAULT_ALIAS = "most_identity_wrap"
        private val VAULT_AAD = "MOST-identity-v1".toByteArray()
        @Volatile private var openActivities = 0

        // Flutter destroys the Dart side together with its activity, but the
        // sockets it opened (UDP 45873, TCP 45874) stay bound while the
        // process lives, for example kept alive by MostTransferService. The
        // next start then cannot use those ports. So when MOST is closed the
        // process ends, after any save still in progress. force: the task
        // was removed from recents, so no activity of this task remains.
        fun endProcessWhenClosed(force: Boolean) {
            worker.execute {
                if (force || openActivities == 0) android.os.Process.killProcess(android.os.Process.myPid())
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        openActivities++
        // Before anything of this start can be copied there.
        if (!swept) {
            swept = true
            // Some Android versions round file times down to a second.
            val started = System.currentTimeMillis() - 2000
            worker.execute { sweepCopies(started) }
        }
        super.onCreate(savedInstanceState)
        // Only a fresh start: a screen that Android restores keeps the old intent.
        if (savedInstanceState == null) receivePick(intent)
    }

    // The list of files to send lives only as long as the process, so copies
    // from before it have no owner: a crash or a forced close left them.
    private fun sweepCopies(started: Long) {
        fun old(file: File) = file.lastModified() < started
        runCatching {
            File(cacheDir, OUTGOING).listFiles()?.filter { it.isFile && old(it) }?.forEach { it.delete() }
            File(cacheDir, PICKED).listFiles()?.filter { it.isDirectory && old(it) }?.forEach { folder ->
                folder.listFiles()?.filter { it.isFile && old(it) }?.forEach { it.delete() }
                folder.delete() // only when empty
            }
        }
    }

    // One copy that the app no longer needs. Anything outside the two
    // folders of copies is left alone.
    private fun dropCopy(path: String) {
        runCatching {
            val file = File(path).canonicalFile
            val folder = file.parentFile ?: return
            val picked = folder.parentFile == File(cacheDir, PICKED).canonicalFile
            if (!file.isFile || (!picked && folder != File(cacheDir, OUTGOING).canonicalFile)) return
            if (file.delete() && picked) folder.delete() // only when empty
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        if (intent != null) receiveShare(intent)
        bridge!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    "hardwareModel" -> result.success(mapOf(
                        "brand" to android.os.Build.MANUFACTURER,
                        "model" to android.os.Build.MODEL
                    ))
                    "progress" -> {
                        MostTransferService.report(call.arguments as? Int ?: 0)
                        result.success(null)
                    }
                    "sharedItems" -> {
                        result.success(shares.toList())
                        shares.clear()
                    }
                    "takePick" -> {
                        result.success(pickAsked)
                        pickAsked = false
                    }
                    "folderLabel" -> result.success(settings.getString("label", ""))
                    // Not on the worker: packing a folder keeps it busy for minutes.
                    "folderReady" -> Thread {
                        val ready = folderReady()
                        runOnUiThread { result.success(ready) }
                    }.start()
                    "appBuild" -> result.success(installedBuild())
                    "installUpdate" -> installUpdate(call.argument<String>("path"), result)
                    "forgetFolder" -> {
                        forgetTree()
                        result.success("")
                    }
                    "chooseFolder", "zipFolder" -> {
                        if (treeResult != null) {
                            result.error("BUSY", null, null)
                        } else {
                            treeResult = result
                            try {
                                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE),
                                    if (call.method == "chooseFolder") TREE else ZIP_TREE)
                            } catch (e: Exception) {
                                treeResult = null
                                result.error("TREE", null, null)
                            }
                        }
                    }
                    "acquireMulticastLock" -> {
                        try {
                            acquireMulticastLock()
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("MULTICAST_LOCK_FAILED", error.message, null)
                        }
                    }
                    "releaseMulticastLock" -> {
                        releaseMulticastLock()
                        result.success(null)
                    }
                    "getBroadcastAddresses" -> {
                        try {
                            result.success(getBroadcastAddresses())
                        } catch (error: Exception) {
                            result.error("NETWORK_ENUMERATION_FAILED", error.message, null)
                        }
                    }
                    "startTransferService" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7422)
                            }
                            val intent = Intent(this, MostTransferService::class.java)
                                .putExtra("english", call.argument<Boolean>("english") == true)
                                .putExtra("progress", call.argument<Boolean>("progress") == true)
                                .putExtra("receiving", call.argument<Boolean>("receiving") == true)
                                .putExtra("busy", call.argument<Boolean>("busy") != false)
                                .putExtra("connected", call.argument<Boolean>("connected") != false)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("TRANSFER_SERVICE_START_FAILED", error.message, null)
                        }
                    }
                    "notice" -> {
                        showNotice(call.argument<String>("kind") ?: "", call.argument<Boolean>("english") == true)
                        result.success(null)
                    }
                    "clearNotices" -> {
                        runCatching {
                            val manager = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
                            manager.cancel(NOTICE_CONNECT)
                            manager.cancel(NOTICE_OFFER)
                            manager.cancel(NOTICE_TEXT)
                            manager.cancel(NOTICE_SAVED)
                            manager.cancel(NOTICE_SENT)
                        }
                        result.success(null)
                    }
                    "stopTransferService" -> {
                        stopService(Intent(this, MostTransferService::class.java))
                        result.success(null)
                    }
                    "dropCopies" -> {
                        val paths = call.argument<List<String>>("paths").orEmpty()
                        worker.execute { paths.forEach { dropCopy(it) } }
                        result.success(null)
                    }
                    "saveFile" -> launchSaveDialog(call, result)
                    "vaultSeal", "vaultOpen" -> {
                        // The identity key, sealed by Android Keystore.
                        val data = call.argument<ByteArray>("data")
                        if (data == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                            result.error("VAULT_UNAVAILABLE", null, null)
                        } else {
                            vaultWorker.execute {
                                try {
                                    val out = if (call.method == "vaultSeal") vaultSeal(data) else vaultOpen(data)
                                    runOnUiThread { result.success(out) }
                                } catch (error: Exception) {
                                    // A box that this phone can never open is null; any other
                                    // failure may pass, so the app must not replace the key.
                                    val name = error.javaClass.simpleName
                                    val lost = call.method == "vaultOpen" && (error is VaultLostException ||
                                        name == "AEADBadTagException" || name == "KeyPermanentlyInvalidatedException")
                                    runOnUiThread {
                                        if (lost) result.success(null) else result.error("VAULT_FAILED", name, null)
                                    }
                                }
                            }
                        }
                    }
                    "sha256File" -> {
                        // The whole file's SHA-256 before it is offered. The
                        // system digest uses the CPU's crypto instructions,
                        // far faster than hashing in Dart on a phone.
                        val path = call.argument<String>("path")
                        val id = call.argument<Int>("id") ?: 0
                        if (path.isNullOrEmpty()) {
                            result.error("HASH_FAILED", null, null)
                        } else {
                            hasher.execute {
                                try {
                                    val digest = MessageDigest.getInstance("SHA-256")
                                    val buffer = ByteArray(1 shl 20)
                                    var done = 0L
                                    var reported = 0L
                                    File(path).inputStream().use { input ->
                                        while (true) {
                                            val count = input.read(buffer)
                                            if (count < 0) break
                                            digest.update(buffer, 0, count)
                                            done += count
                                            if (done - reported >= (32L shl 20)) {
                                                reported = done
                                                val value = done
                                                runOnUiThread {
                                                    bridge?.invokeMethod("hashProgress", mapOf("id" to id, "done" to value))
                                                }
                                            }
                                        }
                                    }
                                    val answer = Base64.encodeToString(digest.digest(), Base64.NO_WRAP)
                                    runOnUiThread { result.success(answer) }
                                } catch (_: Exception) {
                                    runOnUiThread { result.error("HASH_FAILED", null, null) }
                                }
                            }
                        }
                    }
                    "freeSpace" -> {
                        // Free bytes for MOST on the volume of a private folder.
                        val path = call.argument<String>("path")
                        try {
                            val target = if (path.isNullOrEmpty()) cacheDir else File(path)
                            result.success(android.os.StatFs(target.path).availableBytes)
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Heads-up notices while MOST is in the background: a computer asks to
    // connect, or a file waits for a decision. Generic text only, so the
    // lock screen shows no names, addresses or codes.
    private fun showNotice(kind: String, english: Boolean) {
        val (id, title, text) = when (kind) {
            "connect" -> Triple(NOTICE_CONNECT,
                if (english) "A computer wants to connect" else "Komputer chce się połączyć",
                if (english) "Open Flit and compare the code on both screens." else "Otwórz Flit i porównaj kod na obu ekranach.")
            "offer" -> Triple(NOTICE_OFFER,
                if (english) "A file is waiting" else "Plik czeka na decyzję",
                if (english) "Open Flit to accept or decline it." else "Otwórz Flit, aby go przyjąć lub odrzucić.")
            "text" -> Triple(NOTICE_TEXT,
                if (english) "A text arrived" else "Otrzymano tekst",
                if (english) "Open Flit to see it." else "Otwórz Flit, aby go zobaczyć.")
            "saved" -> Triple(NOTICE_SAVED,
                if (english) "Files arrived" else "Odebrano pliki",
                if (english) "They came from your trusted device." else "Przyszły z Twojego zaufanego urządzenia.")
            // Sending to several devices (several.dart): one of them is new,
            // or all of them had their turn.
            "code" -> Triple(NOTICE_CONNECT,
                if (english) "Compare the code" else "Porównaj kod",
                if (english) "Open Flit and compare the code on both screens." else "Otwórz Flit i porównaj kod na obu ekranach.")
            "delivered" -> Triple(NOTICE_SENT,
                if (english) "Sent to all devices" else "Wysłane do wszystkich",
                if (english) "Each device you chose has it now." else "Każde wybrane urządzenie już to ma.")
            "undelivered" -> Triple(NOTICE_SENT,
                if (english) "Not sent everywhere" else "Nie wszędzie się udało",
                if (english) "Open Flit to try the rest again." else "Otwórz Flit, aby ponowić resztę.")
            else -> return
        }
        runCatching {
            if (Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
            val manager = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(android.app.NotificationChannel(
                    NOTICE_CHANNEL, if (english) "Flit requests" else "Prośby Flit",
                    android.app.NotificationManager.IMPORTANCE_HIGH).apply {
                    description = if (english) "Connection requests and files to accept." else "Prośby o połączenie i pliki do akceptacji."
                })
            }
            val open = android.app.PendingIntent.getActivity(this, id,
                Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                },
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                android.app.Notification.Builder(this, NOTICE_CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(this).setPriority(android.app.Notification.PRIORITY_HIGH)
            }
            manager.notify(id, builder
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .setContentTitle(title)
                .setContentText(text)
                .setCategory(android.app.Notification.CATEGORY_MESSAGE)
                .setVisibility(android.app.Notification.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(open)
                .apply { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) setTimeoutAfter(120_000) }
                .build())
        }
    }

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicastLock = wifi.createMulticastLock("MOST-discovery").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseMulticastLock() {
        val lock = multicastLock ?: return
        if (lock.isHeld) lock.release()
        multicastLock = null
    }

    private fun getBroadcastAddresses(): List<String> {
        val result = linkedSetOf<String>()
        val interfaces = NetworkInterface.getNetworkInterfaces() ?: return emptyList()
        while (interfaces.hasMoreElements()) {
            val networkInterface = interfaces.nextElement()
            if (!networkInterface.isUp || networkInterface.isLoopback) continue
            for (entry in networkInterface.interfaceAddresses) {
                val address = entry.address
                val broadcast = entry.broadcast
                if (address is Inet4Address && broadcast is Inet4Address &&
                    !address.isLoopbackAddress) {
                    broadcast.hostAddress?.let(result::add)
                }
            }
        }
        return result.toList()
    }

    // The type Android itself gives this extension, looked up the way the
    // system does it (FileUtils.splitFileName). With any other type, also the
    // general one, a second "a.zip" is saved as "a.zip (1)", not "a (1).zip".
    private fun documentType(fileName: String): String =
        MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(fileName.substringAfterLast('.', "").lowercase(Locale.getDefault()))
            ?: "application/octet-stream"

    private fun launchSaveDialog(call: MethodCall, result: MethodChannel.Result) {
        if (pendingSaveResult != null) {
            result.error("SAVE_IN_PROGRESS", "A save dialog is already open.", null)
            return
        }
        val fileName = call.argument<String>("fileName")
        val bytes = call.argument<ByteArray>("bytes")
        val staged = call.argument<String>("stagedPath")?.let { File(it) }
        val size = call.argument<Number>("size")?.toLong() ?: -1L
        val hash = call.argument<String>("sha256")
        if (fileName.isNullOrBlank() || hash.isNullOrBlank() || size !in 0L..MAX ||
            (bytes == null) == (staged == null)) {
            result.error("INVALID_SAVE_REQUEST", "Invalid file payload.", null)
            return
        }
        val payload = Payload(bytes, staged, size, hash)
        // "ask": the chosen folder is gone, so the user picks a place.
        val tree = if (call.argument<Boolean>("ask") == true) null else settings.getString("tree", null)?.let(Uri::parse)
        if (tree != null) {
            worker.execute {
                var document: Uri? = null
                try {
                    val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                    val target = DocumentsContract.createDocument(contentResolver, parent, documentType(fileName), fileName)
                        ?: throw IOException()
                    document = target
                    writePayload(target, payload)
                    runOnUiThread { result.success(target.toString()) }
                } catch (_: Exception) {
                    document?.let { runCatching { DocumentsContract.deleteDocument(contentResolver, it) } }
                    runOnUiThread { result.error("SAVE_FAILED", null, null) }
                }
            }
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = documentType(fileName)
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        pendingSaveResult = result
        pendingSave = payload
        try {
            startActivityForResult(intent, CREATE_DOCUMENT_REQUEST)
        } catch (error: Exception) {
            pendingSaveResult = null
            pendingSave = null
            result.error("SAVE_DIALOG_FAILED", error.message, null)
        }
    }

    @Deprecated("Deprecated in Android, retained for FlutterActivity compatibility.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == TREE || requestCode == ZIP_TREE) {
            val result = treeResult ?: return
            treeResult = null
            val selected = data?.data
            if (resultCode != RESULT_OK || selected == null) {
                result.success(null)
                return
            }
            worker.execute {
                try {
                    val answer: Any = if (requestCode == ZIP_TREE) archive(selected) else {
                        val label = DocumentsContract.getTreeDocumentId(selected).substringAfterLast('/').take(100)
                        contentResolver.takePersistableUriPermission(selected, Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        if (settings.getString("tree", null) != selected.toString()) forgetTree()
                        settings.edit().putString("tree", selected.toString()).putString("label", label).apply()
                        label
                    }
                    runOnUiThread { result.success(answer) }
                } catch (error: Exception) {
                    val code = if (error is TooManyEntriesException) "TREE_TOO_MANY" else "TREE_FAILED"
                    runOnUiThread { result.error(code, null, null) }
                }
            }
            return
        }
        if (requestCode != CREATE_DOCUMENT_REQUEST) return
        val callback = pendingSaveResult ?: return
        val payload = pendingSave
        pendingSaveResult = null
        pendingSave = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            callback.success(null)
            return
        }
        worker.execute {
            try {
                writePayload(uri, payload ?: throw IOException())
                runOnUiThread { callback.success(uri.toString()) }
            } catch (_: Exception) {
                runOnUiThread { callback.error("SAVE_FAILED", null, null) }
            }
        }
    }

    // The system picker may outlive its TCP session. Open the private
    // staging file before touching the destination and check it while copying.
    private fun writePayload(uri: Uri, payload: Payload) {
        val staged = payload.staged?.canonicalFile
        if (staged != null) {
            require(staged.path.startsWith(File(applicationInfo.dataDir).canonicalPath + File.separator))
            require(staged.name == ".most-part" && staged.parentFile?.name?.startsWith("MOST-") == true)
            require(staged.isFile && staged.length() == payload.size)
        }
        val input = staged?.inputStream() ?: payload.bytes?.inputStream() ?: throw IOException()
        input.use { source ->
            val output = contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
            output.use { target ->
                val digest = MessageDigest.getInstance("SHA-256")
                val buffer = ByteArray(65536)
                var copied = 0L
                while (true) {
                    val n = source.read(buffer)
                    if (n < 0) break
                    copied += n
                    if (copied > payload.size || staged?.exists() == false) throw IOException()
                    digest.update(buffer, 0, n)
                    target.write(buffer, 0, n)
                }
                if (copied != payload.size ||
                    Base64.encodeToString(digest.digest(), Base64.NO_WRAP) != payload.hash) throw IOException()
                target.flush()
            }
        }
    }

    // Whether a file could be saved in the chosen folder now. Its address
    // stays after the folder was deleted, its card taken out or the access
    // taken back in the system settings.
    private fun folderReady(): Boolean {
        val tree = settings.getString("tree", null)?.let(Uri::parse) ?: return false
        return try {
            val type = DocumentsContract.Document.COLUMN_MIME_TYPE
            val flags = DocumentsContract.Document.COLUMN_FLAGS
            val folder = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            contentResolver.persistedUriPermissions.any { it.uri == tree && it.isWritePermission } &&
                contentResolver.query(folder, arrayOf(type, flags), null, null, null)?.use {
                    it.moveToFirst() &&
                        it.getString(it.getColumnIndexOrThrow(type)) == DocumentsContract.Document.MIME_TYPE_DIR &&
                        (it.getInt(it.getColumnIndexOrThrow(flags)) and DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE) != 0
                } == true
        } catch (_: Exception) {
            false
        }
    }

    private fun forgetTree() {
        settings.getString("tree", null)?.let {
            runCatching {
                contentResolver.releasePersistableUriPermission(Uri.parse(it),
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            }
        }
        settings.edit().clear().apply()
    }

    private fun cleanName(raw: String): String {
        val safe = raw.map { if (it.code < 32 || it in "<>:\"/\\|?*") '_' else it }
            .joinToString("").trim().trimEnd('.').take(160)
        return safe.ifEmpty { "Flit" }
    }

    private fun cacheItem(name: String, write: (File) -> Unit): Map<String, Any> {
        val dir = File(cacheDir, OUTGOING).apply { mkdirs() }
        val file = File.createTempFile("out", ".tmp", dir)
        try {
            write(file)
            require(file.length() <= MAX)
            return mapOf("path" to file.path, "name" to name, "size" to file.length())
        } catch (e: Exception) {
            file.delete()
            throw e
        }
    }

    private fun copyBounded(uri: Uri, stream: java.io.OutputStream, remaining: Long): Long {
        val input = contentResolver.openInputStream(uri) ?: throw IOException()
        var written = 0L
        input.use {
            val buffer = ByteArray(32768)
            while (true) {
                val n = it.read(buffer)
                if (n < 0) break
                written += n
                require(written <= remaining)
                stream.write(buffer, 0, n)
            }
        }
        return written
    }

    private fun archive(tree: Uri): Map<String,Any> {
        val root = DocumentsContract.getTreeDocumentId(tree)
        val label = cleanName(root.substringAfterLast('/').substringAfterLast(':'))
        return cacheItem("$label.zip") { file ->
            var remaining = minOf(MAX, file.parentFile?.usableSpace ?: MAX)
            var entries = 0
            ZipOutputStream(file.outputStream().buffered()).use { zip ->
                // As on Windows: photos and videos do not get smaller, so a
                // higher level would only take longer.
                zip.setLevel(Deflater.BEST_SPEED)
                fun visit(id: String, prefix: String, depth: Int) {
                    require(depth <= 32)
                    val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
                    val cursor = contentResolver.query(children, arrayOf(
                        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                        DocumentsContract.Document.COLUMN_MIME_TYPE), null, null, null) ?: throw IOException()
                    val names = EntryNames()
                    cursor.use {
                        while (it.moveToNext()) {
                            if (++entries > ZIP_ENTRIES) throw TooManyEntriesException()
                            val child = it.getString(0)
                            val name = prefix + names.unique(cleanName(it.getString(1)))
                            val folder = it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                            zip.putNextEntry(ZipEntry(if (folder) "$name/" else name))
                            if (!folder) {
                                remaining -= copyBounded(DocumentsContract.buildDocumentUriUsingTree(tree, child), zip, remaining)
                            }
                            zip.closeEntry()
                            if (folder) visit(child, "$name/", depth+1)
                        }
                    }
                }
                visit(root, "", 0)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == INSTALL_ACTION) {
            installStatus(intent)
            return
        }
        receivePick(intent)
        receiveShare(intent)
    }

    // Opened again from recent apps, the intent of the tile is an old one.
    private fun receivePick(source: Intent?) {
        if (source?.action != FlitTile.PICK) return
        source.action = null
        if (source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        pickAsked = true
        bridge?.invokeMethod("pickFiles", null)
    }

    @Suppress("DEPRECATION")
    private fun receiveShare(source: Intent) {
        if (source.action != Intent.ACTION_SEND && source.action != Intent.ACTION_SEND_MULTIPLE) return
        val uris = if (source.action == Intent.ACTION_SEND_MULTIPLE)
            source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
        else listOfNotNull(source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        // A link or a text shared without a file, for example from a browser.
        val text = if (uris.isEmpty() && source.action == Intent.ACTION_SEND)
            source.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.takeIf { it.isNotBlank() } else null
        source.action = null
        worker.execute {
            val items = mutableListOf<Map<String, Any>>()
            for (uri in uris.take(SHARED_FILES)) {
                try {
                    require(uri.scheme == "content" && uri.authority != null)
                    val title = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "shared.bin"
                    items.add(cacheItem(cleanName(title)) { f ->
                        f.outputStream().use { output -> copyBounded(uri, output, minOf(MAX, f.parentFile?.usableSpace ?: MAX)) }
                    })
                } catch (_: Exception) { items.add(emptyMap()) }
            }
            if (text != null) items.add(mapOf("text" to text))
            else if (uris.isEmpty()) items.add(emptyMap())
            else if (uris.size > SHARED_FILES) items.add(mapOf("skipped" to uris.size - SHARED_FILES))
            runOnUiThread {
                shares.addAll(items)
                bridge?.invokeMethod("shared", null)
            }
        }
    }

    private fun installedBuild(): Long {
        val info = if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        return if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    // Hands a downloaded update to the system installer. Android shows its own
    // confirmation and installs it only if the APK has this app's signing key.
    private fun installUpdate(path: String?, result: MethodChannel.Result) {
        // Flutter's Directory.systemTemp is code_cache on Android, so accept the
        // app's private data directory and require the updater's own folder.
        val file = path?.let { File(it).canonicalFile }
        val data = File(applicationInfo.dataDir).canonicalFile
        if (file == null || !file.isFile || !file.name.endsWith(".apk") ||
            file.parentFile?.name != "most-update" ||
            !file.path.startsWith(data.path + File.separator)) {
            result.error("UPDATE_FILE", null, null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            runCatching {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            }
            result.error("UPDATE_PERMISSION", null, null)
            return
        }
        worker.execute {
            try {
                val installer = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(packageName)
                val id = installer.createSession(params)
                installer.openSession(id).use { session ->
                    session.openWrite("most-update.apk", 0, file.length()).use { output ->
                        file.inputStream().use { it.copyTo(output, 65536) }
                        session.fsync(output)
                    }
                    val status = Intent(this, MainActivity::class.java).setAction(INSTALL_ACTION)
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                    runOnUiThread { installSession = id }
                    session.commit(PendingIntent.getActivity(this, id, status, flags).intentSender)
                }
                runOnUiThread { result.success(null) }
            } catch (error: Exception) {
                runOnUiThread { result.error("UPDATE_INSTALL", error.message, null) }
            }
        }
    }

    // The activity is exported, so accept only the status of our own session
    // and open only a confirmation screen that belongs to a system app.
    private fun installStatus(intent: Intent) {
        val session = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -2)
        if (installSession < 0 || session != installSession) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)?.take(160) ?: ""
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                val target = confirm?.resolveActivity(packageManager)
                val system = target != null && runCatching {
                    val app = packageManager.getApplicationInfo(target.packageName, 0)
                    app.flags and ApplicationInfo.FLAG_SYSTEM != 0
                }.getOrDefault(false)
                if (confirm != null && system) {
                    startActivity(confirm)
                    bridge?.invokeMethod("updateStatus", "confirm")
                } else {
                    installSession = -1
                    bridge?.invokeMethod("updateStatus", "failed:CONFIRM_REJECTED")
                }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                installSession = -1
                bridge?.invokeMethod("updateStatus", "success")
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                installSession = -1
                bridge?.invokeMethod("updateStatus", "aborted")
            }
            else -> {
                installSession = -1
                bridge?.invokeMethod("updateStatus", "failed:$status $message".trim())
            }
        }
    }

    override fun onDestroy() {
        bridge = null
        releaseMulticastLock()
        openActivities--
        val closing = !isChangingConfigurations
        if (closing && openActivities == 0) {
            // Without the activity the session cannot go on.
            stopService(Intent(this, MostTransferService::class.java))
        }
        super.onDestroy()
        if (closing) endProcessWhenClosed(false)
    }

    // AES-256-GCM with a Keystore key that never leaves the system. The box
    // is the 12-byte IV followed by the ciphertext and its tag.
    @android.annotation.TargetApi(Build.VERSION_CODES.M)
    private fun vaultKey(create: Boolean): javax.crypto.SecretKey? {
        val store = java.security.KeyStore.getInstance("AndroidKeyStore")
        store.load(null)
        (store.getKey(VAULT_ALIAS, null) as? javax.crypto.SecretKey)?.let { return it }
        if (!create) return null
        val generator = javax.crypto.KeyGenerator.getInstance(
            android.security.keystore.KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(android.security.keystore.KeyGenParameterSpec.Builder(VAULT_ALIAS,
            android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or android.security.keystore.KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build())
        return generator.generateKey()
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.M)
    private fun vaultSeal(data: ByteArray): ByteArray {
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, vaultKey(true))
        cipher.updateAAD(VAULT_AAD)
        val iv = cipher.iv
        if (iv.size != 12) throw IllegalStateException("IV")
        return iv + cipher.doFinal(data)
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.M)
    private fun vaultOpen(box: ByteArray): ByteArray {
        if (box.size < 12 + 16 + 1) throw VaultLostException()
        val key = vaultKey(false) ?: throw VaultLostException()
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(javax.crypto.Cipher.DECRYPT_MODE, key, javax.crypto.spec.GCMParameterSpec(128, box, 0, 12))
        cipher.updateAAD(VAULT_AAD)
        return cipher.doFinal(box, 12, box.size - 12)
    }
}

// The sealed identity key cannot be opened on this phone any more.
private class VaultLostException : Exception()

private class TooManyEntriesException : Exception()

// Two names of one folder can become the same after cleaning, and a ZIP with
// a repeated entry cannot be written: the second is "name (2).ext". Compared
// without case, because Windows would unpack "A" and "a" into one file.
internal class EntryNames {
    private val used = HashSet<String>()
    // The next number to try, so many equal names do not start from 2 again.
    private val numbers = HashMap<String, Int>()

    fun unique(name: String): String {
        val key = name.lowercase()
        if (used.add(key)) return name
        val dot = name.lastIndexOf('.').takeIf { it > 0 } ?: name.length
        var number = numbers[key] ?: 2
        while (true) {
            val next = "${name.substring(0, dot)} ($number)${name.substring(dot)}"
            number++
            if (used.add(next.lowercase())) {
                numbers[key] = number
                return next
            }
        }
    }
}
