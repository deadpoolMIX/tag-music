package app.tagmusic.player

import android.app.Activity
import android.app.NotificationManager
import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.database.Cursor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Music reads use SAF URIs. Image export writes a new gallery entry. */
class DocumentBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.tagmusic.player/documents")
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "notificationsEnabled") {
                result.success(notificationsEnabled())
            } else if (call.method == "requestNotifications") {
                if (notificationRequest != null) result.error("busy", "通知授权正在处理", null)
                else if (Build.VERSION.SDK_INT >= 33 &&
                    activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    notificationRequest = result
                    try {
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS)
                    } catch (e: Exception) {
                        notificationRequest = null
                        result.error("notifications", e.message, null)
                    }
                } else result.success(notificationsEnabled())
            } else if (call.method == "openNotificationSettings") {
                try {
                    activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("notifications", e.message, null)
                }
            } else if (call.method == "cancelMusicHash") {
                hashGeneration.incrementAndGet()
                result.success(null)
            } else if (call.method == "pickBackupDirectory") {
                if (backupTreePicker != null || backupPicker != null || picker != null) result.error("busy", "文件选择器已打开", null)
                else try {
                    val write = call.argument<Boolean>("write") == true
                    backupTreePicker = result to write
                    val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                        if (write) flags or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION else flags
                    ), PICK_BACKUP_TREE)
                } catch (e: Exception) {
                    backupTreePicker = null
                    result.error("backup", e.message, null)
                }
            } else if (call.method == "exportLibraryBackup" || call.method == "importLibraryBackup") {
                if (backupTreePicker != null || backupPicker != null || picker != null) result.error("busy", "文件选择器已打开", null)
                else try {
                    val exporting = call.method == "exportLibraryBackup"
                    val bytes = if (exporting) requireNotNull(call.argument<ByteArray>("bytes")) else null
                    require(bytes == null || bytes.size <= BACKUP_BYTE_LIMIT) { "备份超过 64 MiB" }
                    backupPicker = result to bytes
                    val intent = Intent(if (exporting) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(if (exporting) "application/octet-stream" else "*/*")
                    if (exporting) intent.putExtra(Intent.EXTRA_TITLE, requireNotNull(call.argument<String>("name")))
                    activity.startActivityForResult(intent, PICK_BACKUP)
                } catch (e: Exception) {
                    backupPicker = null
                    result.error("backup", e.message, null)
                }
            } else if (call.method == "pickDirectory") {
                if (picker != null || backupPicker != null || backupTreePicker != null) result.error("busy", "文件选择器已打开", null)
                else {
                    picker = result
                    temporaryPicker = call.argument<Boolean>("temporary") == true
                    try {
                        activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                        }, PICK_DIRECTORY)
                    } catch (e: Exception) {
                        picker = null
                        result.error("picker", e.message, null)
                    }
                }
            } else {
                // Companion traversal must never block playback descriptor ownership.
                val lyricRequest = if (call.method == "findLyrics") lyricGeneration.incrementAndGet() else 0L
                val hashRequest = if (call.method == "hashMusic") hashGeneration.get() else 0L
                val executor = when (call.method) {
                    "findLyrics", "readLyrics" -> lyricsWorker
                    "hashMusic" -> hashWorker
                    "backupFolderList", "backupFolderCreate", "backupFolderRead", "backupFolderWrite", "backupFolderRemove", "persistBackupDirectory" -> backupWorker
                    else -> worker
                }
                executor.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "backupFolderList", "backupFolderCreate", "backupFolderRead", "backupFolderWrite", "backupFolderRemove", "persistBackupDirectory" -> backupFolderOperation(call)
                            "beginScan" -> {
                                val tree = Uri.parse(requireNotNull(call.argument<String>("uri")))
                                require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree))
                                val token = ++scanToken
                                scans[token] = Scan(tree, activity.applicationContext.contentResolver)
                                token
                            }
                            "nextScan" -> requireNotNull(scans[call.argument<Int>("token")]).next()
                            "endScan" -> { scans.remove(call.argument<Int>("token"))?.close(); null }
                            "directoryName" -> directoryName(Uri.parse(requireNotNull(call.argument<String>("uri"))))
                            "persistMusicDirectory" -> {
                                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                                require(uri.scheme == "content" && DocumentsContract.isTreeUri(uri))
                                activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                null
                            }
                            "hashMusic" -> hashMusic(
                                Uri.parse(requireNotNull(call.argument<String>("uri"))),
                                (call.argument<Number>("size"))?.toLong(),
                                (call.argument<Number>("modified"))?.toLong(),
                                hashRequest
                            )
                            "saveCover" -> saveCover(
                                requireNotNull(call.argument<String>("name")),
                                requireNotNull(call.argument<String>("mimeType")),
                                requireNotNull(call.argument<ByteArray>("bytes"))
                            )
                            "publishSessionArtwork" -> SessionArtworkProvider.publish(
                                activity.applicationContext,
                                requireNotNull(call.argument<ByteArray>("bytes"))
                            ).toString()
                            "list" -> list(Uri.parse(requireNotNull(call.argument<String>("uri"))))
                            "findLyrics" -> findLyrics(Uri.parse(requireNotNull(call.argument<String>("uri"))), lyricRequest)?.toString()
                            "readLyrics" -> {
                                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                                require(uri.scheme == "content") { "仅支持 SAF content URI" }
                                requireNotNull(activity.contentResolver.openInputStream(uri)).use { stream ->
                                    val output = java.io.ByteArrayOutputStream()
                                    val buffer = ByteArray(8192)
                                    while (true) {
                                        val count = stream.read(buffer)
                                        if (count < 0) break
                                        require(output.size() + count <= 1024 * 1024) { "歌词超过 1MiB 上限" }
                                        output.write(buffer, 0, count)
                                    }
                                    output.toByteArray()
                                }
                            }
                            "open" -> {
                                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                                require(uri.scheme == "content") { "仅支持 SAF content URI" }
                                val pfd = requireNotNull(activity.contentResolver.openFileDescriptor(uri, "r"))
                                descriptors[pfd.fd] = pfd
                                pfd.fd
                            }
                            "close" -> {
                                descriptors.remove(call.argument<Int>("fd"))?.close()
                                null
                            }
                            "diagnostics" -> mapOf(
                                "managedDescriptors" to descriptors.size,
                                "inputAcceptingText" to (activity.getSystemService(android.content.Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager).isAcceptingText,
                                "inputActive" to (activity.getSystemService(android.content.Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager).isActive,
                                "processDescriptors" to (java.io.File("/proc/self/fd").list()?.size ?: -1),
                                "persistedReadGrants" to activity.contentResolver.persistedUriPermissions.count { it.isReadPermission }
                            )
                            else -> throw IllegalArgumentException("未知文档操作")
                        }
                        main.post { result.success(value) }
                    } catch (e: Exception) {
                        main.post { result.error("documents", e.message ?: e.javaClass.simpleName, null) }
                    }
                }
            }
        }
    }

    private fun hashMusic(uri: Uri, size: Long?, modified: Long?, generation: Long): String {
        require(uri.scheme == "content" && DocumentsContract.isDocumentUri(activity, uri))
        val resolver = activity.contentResolver
        fun timestamp(): Long? {
            val column = DocumentsContract.Document.COLUMN_LAST_MODIFIED
            return resolver.query(uri, arrayOf(column), null, null, null)?.use {
                if (it.moveToFirst() && !it.isNull(0)) it.getLong(0).takeIf { value -> value > 0 } else null
            }
        }
        val before = timestamp()
        require(modified == null || before == null || modified == before) { "扫描后文件已变化" }
        val digest = java.security.MessageDigest.getInstance("SHA-256")
        var length = 0L
        requireNotNull(resolver.openInputStream(uri)).use { stream ->
            val buffer = ByteArray(128 * 1024)
            while (true) {
                check(generation == hashGeneration.get()) { "已取消" }
                val count = stream.read(buffer)
                if (count < 0) break
                length += count
                digest.update(buffer, 0, count)
            }
        }
        require((size == null || size == length) && before == timestamp()) { "计算期间文件已变化" }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private fun saveCover(name: String, mimeType: String, bytes: ByteArray): String {
        val resolver = activity.contentResolver
        val folder = "${Environment.DIRECTORY_PICTURES}/Tag Music"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = checkNotNull(resolver.insert(collection, values))
        try {
            checkNotNull(resolver.openOutputStream(uri)).use { it.write(bytes) }
            val published = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            check(resolver.update(uri, published, null, null) == 1)
        } catch (error: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw error
        }
        return "$folder/$name"
    }

    private fun notificationsEnabled(): Boolean =
        activity.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    fun onRequestPermissionsResult(requestCode: Int): Boolean {
        if (requestCode != NOTIFICATIONS) return false
        notificationRequest?.success(notificationsEnabled())
        notificationRequest = null
        return true
    }

    fun onActivityResult(request: Int, result: Int, data: Intent?): Boolean {
        if (request == PICK_BACKUP_TREE) {
            val (callback, write) = backupTreePicker ?: return true
            backupTreePicker = null
            val uri = data?.data
            if (result != Activity.RESULT_OK || uri == null) callback.success(null)
            else try {
                require(uri.scheme == "content" && DocumentsContract.isTreeUri(uri)) { "请选择备份文件夹" }
                if (write) {
                    val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    require(data.flags and flags == flags) { "备份文件夹需要读写授权" }
                }
                callback.success(uri.toString())
            } catch (e: Exception) {
                callback.error("permission", e.message, null)
            }
            return true
        }
        if (request == PICK_BACKUP) {
            val (callback, bytes) = backupPicker ?: return true
            backupPicker = null
            val uri = data?.data
            if (result != Activity.RESULT_OK || uri == null) callback.success(null)
            else backupWorker.execute {
                try {
                    require(uri.scheme == "content") { "请选择系统文件选择器中的备份" }
                    val resolver = activity.contentResolver
                    if (bytes != null) {
                        requireNotNull(resolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
                        main.post { callback.success(true) }
                    } else {
                        val imported = readBackupDocument(uri)
                        main.post { callback.success(imported) }
                    }
                } catch (e: Exception) {
                    if (bytes != null) runCatching { DocumentsContract.deleteDocument(activity.contentResolver, uri) }
                    main.post { callback.error("backup", e.message ?: e.javaClass.simpleName, null) }
                }
            }
            return true
        }
        if (request != PICK_DIRECTORY) return false
        val pending = picker ?: return true
        picker = null
        val temporary = temporaryPicker
        temporaryPicker = false
        if (result != Activity.RESULT_OK || data?.data == null) pending.success(null)
        else try {
            val uri = data.data!!
            val flags = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
            require(flags != 0) { "目录没有只读授权" }
            if (!temporary) activity.contentResolver.takePersistableUriPermission(uri, flags)
            pending.success(uri.toString())
        } catch (e: Exception) {
            pending.error("permission", e.message, null)
        }
        return true
    }

    private fun readBackupDocument(uri: Uri): ByteArray {
        val output = java.io.ByteArrayOutputStream()
        requireNotNull(activity.contentResolver.openInputStream(uri)).use { stream ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                require(output.size() + count <= BACKUP_BYTE_LIMIT) { "备份超过 64 MiB" }
                output.write(buffer, 0, count)
            }
        }
        return output.toByteArray()
    }

    private fun backupFolderOperation(call: io.flutter.plugin.common.MethodCall): Any? {
        val tree = Uri.parse(requireNotNull(call.argument<String>("tree")))
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree)) { "需要系统目录授权 URI" }
        val resolver = activity.contentResolver
        val folder = call.argument<String>("folder").orEmpty().ifEmpty { DocumentsContract.getTreeDocumentId(tree) }
        fun document(id: String) = DocumentsContract.buildDocumentUriUsingTree(tree, id)
        fun name(uri: Uri): String? = resolver.query(uri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }

        return when (call.method) {
            "persistBackupDirectory" -> {
                resolver.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                null
            }
            "backupFolderList" -> {
                val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, folder)
                val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
                val cursor = checkNotNull(resolver.query(children, projection, null, null, null)) { "备份文件夹不可访问" }
                cursor.use {
                    buildList {
                        while (it.moveToNext()) {
                            add(mapOf("id" to it.getString(0), "name" to it.getString(1),
                                "kind" to if (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) "directory" else "file"))
                        }
                    }
                }
            }
            "backupFolderRead" -> readBackupDocument(document(requireNotNull(call.argument<String>("document"))))
            "backupFolderRemove" -> {
                val target = document(requireNotNull(call.argument<String>("document")))
                require(name(target)?.matches(managedBackupName) == true) { "只移除应用创建的备份副本" }
                check(DocumentsContract.deleteDocument(resolver, target)) { "无法移除旧备份副本" }
                null
            }
            else -> {
                val backupName = requireNotNull(call.argument<String>("name"))
                val directory = call.method == "backupFolderCreate"
                require(backupName.matches(if (directory) backupDirectoryName else managedBackupName))
                val bytes = if (directory) null else requireNotNull(call.argument<ByteArray>("bytes"))
                require(bytes == null || bytes.size <= BACKUP_BYTE_LIMIT) { "备份超过 64 MiB" }
                val mime = if (directory) DocumentsContract.Document.MIME_TYPE_DIR else "application/octet-stream"
                val target = checkNotNull(DocumentsContract.createDocument(resolver, document(folder), mime, backupName)) { "无法创建备份文件或文件夹" }
                try {
                    check(name(target) == backupName) { "文件夹无法保留备份文件名，请选择其他位置" }
                    if (bytes == null) DocumentsContract.getDocumentId(target)
                    else {
                        checkNotNull(resolver.openOutputStream(target, "w")).use { it.write(bytes) }
                        null
                    }
                } catch (e: Exception) {
                    runCatching { DocumentsContract.deleteDocument(resolver, target) }
                    throw e
                }
            }
        }
    }

    private fun directoryName(tree: Uri): String? {
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree))
        val document = DocumentsContract.buildDocumentUriUsingTree(
            tree, DocumentsContract.getTreeDocumentId(tree)
        )
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        return activity.contentResolver.query(document, projection, null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
    }

    private fun list(tree: Uri): List<Map<String, String>> {
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree)) { "需要系统目录授权 URI" }
        val pending = java.util.ArrayDeque<String>()
        pending.add(DocumentsContract.getTreeDocumentId(tree))
        val visited = mutableSetOf<String>()
        val tracks = mutableListOf<Map<String, String>>()
        while (!pending.isEmpty()) {
            val id = pending.removeFirst()
            if (!visited.add(id)) continue
            require(visited.size <= 10000) { "R1 验证目录超过一万个子目录" }
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
            val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
            val cursor = activity.contentResolver.query(children, projection, null, null, null)
                ?: throw IllegalStateException("目录不可访问，请重新授权")
            cursor.use {
                while (it.moveToNext()) {
                    val childId = it.getString(0)
                    val name = it.getString(1) ?: childId
                    if (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) pending.add(childId)
                    else if (name.substringAfterLast('.', "").lowercase() in extensions) {
                        rememberParent(tree, childId, id)
                        require(tracks.size < 10000) { "R1 验证最多读取一万首" }
                        tracks.add(mapOf("location" to DocumentsContract.buildDocumentUriUsingTree(tree, childId).toString(), "name" to name))
                    }
                }
            }
        }
        return tracks.sortedBy { it["name"] }
    }

    /** Document IDs are opaque: discover the real parent by traversing the granted tree.
     * Never infer a parent path/ID from a provider's document ID. All cursors close via use.
     */
    private fun findLyrics(audio: Uri, generation: Long): Uri? {
        require(audio.scheme == "content" && DocumentsContract.isTreeUri(audio)) { "需要已授权树中的歌曲" }
        val treeId = DocumentsContract.getTreeDocumentId(audio)
        val tree = activity.contentResolver.persistedUriPermissions.firstOrNull {
            it.isReadPermission && it.uri.authority == audio.authority &&
                DocumentsContract.isTreeUri(it.uri) && DocumentsContract.getTreeDocumentId(it.uri) == treeId
        }?.uri ?: throw SecurityException("歌曲目录授权已失效")
        val target = DocumentsContract.getDocumentId(audio)
        val pending = java.util.ArrayDeque<String>()
        val knownParent = parents[ParentKey(audio.authority, treeId, target)]
        pending.add(knownParent ?: treeId)
        if (knownParent != null && knownParent != treeId) pending.add(treeId)
        val visited = mutableSetOf<String>()
        var examined = 0
        while (!pending.isEmpty()) {
            if (generation != lyricGeneration.get()) return null
            val parent = pending.removeFirst()
            if (!visited.add(parent)) continue
            require(visited.size <= 100000) { "歌词目录查询超过安全上限" }
            var audioName: String? = null
            val candidates = mutableListOf<Pair<String, String>>()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            val projection = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
            val cursor = activity.contentResolver.query(children, projection, null, null, null)
                ?: throw IllegalStateException("歌词目录不可访问")
            cursor.use {
                while (it.moveToNext()) {
                    if (generation != lyricGeneration.get()) return null
                    require(++examined <= 500000) { "歌词文件查询超过安全上限" }
                    val id = it.getString(0)
                    val name = it.getString(1) ?: continue
                    if (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) pending.add(id)
                    else {
                        rememberParent(tree, id, parent)
                        if (id == target) audioName = name
                        if (name.substringAfterLast('.', "").equals("lrc", ignoreCase = true)) candidates.add(id to name)
                    }
                }
            }
            val name = audioName ?: continue
            val stem = name.substringBeforeLast('.', name)
            val matching = candidates.filter { it.second.substringBeforeLast('.', it.second) == stem }
                .sortedBy { it.second }
            return matching.firstOrNull()?.let { DocumentsContract.buildDocumentUriUsingTree(tree, it.first) }
        }
        return null
    }

    /** Bounded pages; the single worker can service playback FD calls between pages. */
    private class Scan(private val tree: Uri, private val resolver: android.content.ContentResolver) {
        private val pending = java.util.ArrayDeque<Pair<String, String>>()
        private val visited = mutableSetOf<String>()
        private var cursor: Cursor? = null
        private var parentPath = ""
        private var parentId = ""
        init { pending.add(DocumentsContract.getTreeDocumentId(tree) to "") }
        fun close() { cursor?.close(); cursor = null; pending.clear() }
        fun next(): Map<String, Any> {
            val files = mutableListOf<Map<String, Any?>>()
            var examined = 0
            try {
                while (examined < 128) {
                    if (cursor == null) {
                        if (pending.isEmpty()) break
                        val (id, path) = pending.removeFirst()
                        if (!visited.add(id)) continue
                        require(visited.size <= 100000) { "目录数量超过安全上限" }
                        parentPath = path
                        parentId = id
                        cursor = resolver.query(
                            DocumentsContract.buildChildDocumentsUriUsingTree(tree, id),
                            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                                DocumentsContract.Document.COLUMN_MIME_TYPE,
                                DocumentsContract.Document.COLUMN_SIZE,
                                DocumentsContract.Document.COLUMN_LAST_MODIFIED), null, null, null)
                            ?: throw IllegalStateException("子目录不可访问，请重新授权")
                    }
                    val row = requireNotNull(cursor)
                    if (!row.moveToNext()) { row.close(); cursor = null; continue }
                    examined++
                    val id = row.getString(0)
                    val name = row.getString(1) ?: id
                    val path = if (parentPath.isEmpty()) name else "$parentPath/$name"
                    if (row.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) pending.add(id to path)
                    else if (name.substringAfterLast('.', "").lowercase() in extensions) {
                        rememberParent(tree, id, parentId)
                        files.add(mapOf("identity" to "${tree.authority}:$id",
                            "location" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            "name" to name, "relativePath" to path,
                            "size" to if (row.isNull(3)) null else row.getLong(3),
                            "modified" to if (row.isNull(4) || row.getLong(4) <= 0) null else row.getLong(4)))
                    }
                }
                return mapOf("files" to files, "done" to (cursor == null && pending.isEmpty()))
            } catch (e: Exception) { close(); throw e }
        }
    }

    companion object {
        private val extensions = setOf("mp3", "flac", "m4a", "aac", "wav", "ogg", "opus")
        private const val PICK_DIRECTORY = 4011
        private const val NOTIFICATIONS = 4012
        private const val PICK_BACKUP = 4013
        private const val PICK_BACKUP_TREE = 4014
        private const val BACKUP_BYTE_LIMIT = 64 * 1024 * 1024
        // AudioService's FlutterEngine survives Activity recreation. Descriptor
        // ownership must survive it too; every access is serialized by worker.
        private val worker = Executors.newSingleThreadExecutor()
        private val lyricsWorker = Executors.newSingleThreadExecutor()
        private val backupWorker = Executors.newSingleThreadExecutor()
        private val hashWorker = Executors.newSingleThreadExecutor()
        private val hashGeneration = java.util.concurrent.atomic.AtomicLong()
        private val lyricGeneration = java.util.concurrent.atomic.AtomicLong()
        private data class ParentKey(val authority: String?, val treeId: String, val childId: String)
        private val parents = java.util.concurrent.ConcurrentHashMap<ParentKey, String>()
        private fun rememberParent(tree: Uri, child: String, parent: String) {
            if (parents.size >= 100000) parents.clear()
            parents[ParentKey(tree.authority, DocumentsContract.getTreeDocumentId(tree), child)] = parent
        }
        private val descriptors = mutableMapOf<Int, ParcelFileDescriptor>()
        private var picker: MethodChannel.Result? = null
        private var temporaryPicker = false
        private var backupPicker: Pair<MethodChannel.Result, ByteArray?>? = null
        private var backupTreePicker: Pair<MethodChannel.Result, Boolean>? = null
        private val managedBackupName = Regex(
            "Tag Music-\\d{4}-\\d\\d-\\d\\d(?:-[1-9]\\d{0,8}|T\\d\\d-\\d\\d-\\d\\dZ-(full|increment)-[0-9a-f-]{36})?\\.tagmusic",
            RegexOption.IGNORE_CASE
        )
        private val backupDirectoryName = Regex("Tag Music 备份( \\d+)?")
        private var notificationRequest: MethodChannel.Result? = null
        private var scanToken = 0
        private val scans = mutableMapOf<Int, Scan>()
    }
}
