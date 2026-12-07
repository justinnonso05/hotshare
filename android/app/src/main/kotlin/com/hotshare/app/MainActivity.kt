package com.hotshare.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val channelName = "com.hotshare.app/share_target"
    private val clipboardChannelName = "com.hotshare.app/clipboard"
    private val updaterChannelName = "com.hotshare.app/updater"
    private val pickFilesRequestCode = 7001
    private val pickFolderRequestCode = 7002

    private var methodChannel: MethodChannel? = null
    private var clipboardChannel: MethodChannel? = null
    private var updaterChannel: MethodChannel? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSharedFiles = mutableListOf<String>()
    private var pendingSharedText: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFilesFast" -> {
                        if (pendingPickResult != null) {
                            result.error("PICK_IN_PROGRESS", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, pickFilesRequestCode)
                    }
                    "pickFolderFast" -> {
                        if (pendingPickResult != null) {
                            result.error("PICK_IN_PROGRESS", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, pickFolderRequestCode)
                    }
                    "stageContentUri" -> {
                        val uriStr = call.argument<String>("uri")
                        val rawName = call.argument<String>("name") ?: "file_${System.currentTimeMillis()}"
                        val leafName = File(rawName.replace('\\', '/')).name.ifBlank { "file_${System.currentTimeMillis()}" }
                        if (uriStr == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        thread {
                            try {
                                val uri = Uri.parse(uriStr)
                                val cacheFolder = File(cacheDir, "share_incoming").apply { mkdirs() }
                                val destDir = File(cacheFolder, UUID.randomUUID().toString()).apply { mkdirs() }
                                val destFile = File(destDir, leafName)
                                destFile.parentFile?.mkdirs()
                                contentResolver.openInputStream(uri)?.use { input ->
                                    FileOutputStream(destFile).use { output ->
                                        input.copyTo(output)
                                    }
                                }
                                runOnUiThread { result.success(destFile.absolutePath) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("STAGE_ERROR", e.message, null) }
                            }
                        }
                    }
                    "saveToDownloads" -> {
                        val tempPath = call.argument<String>("tempPath")
                        val relativePath = call.argument<String>("relativePath")
                        if (tempPath.isNullOrBlank() || relativePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing tempPath or relativePath", null)
                            return@setMethodCallHandler
                        }
                        thread {
                            val srcFile = File(tempPath)
                            try {
                                if (!srcFile.exists()) {
                                    runOnUiThread { result.error("NOT_FOUND", "Temp file missing", null) }
                                    return@thread
                                }
                                val normalized = relativePath.replace('\\', '/').trimStart('/')
                                val lastSlash = normalized.lastIndexOf('/')
                                val fileName = if (lastSlash >= 0) normalized.substring(lastSlash + 1) else normalized
                                val subDir = if (lastSlash > 0) normalized.substring(0, lastSlash) else ""
                                val relDir = if (subDir.isNotEmpty()) {
                                    "${Environment.DIRECTORY_DOWNLOADS}/HotShare/$subDir"
                                } else {
                                    "${Environment.DIRECTORY_DOWNLOADS}/HotShare"
                                }

                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    val values = android.content.ContentValues().apply {
                                        put(android.provider.MediaStore.Downloads.DISPLAY_NAME, fileName)
                                        put(android.provider.MediaStore.Downloads.RELATIVE_PATH, relDir)
                                        put(android.provider.MediaStore.Downloads.IS_PENDING, 1)
                                    }
                                    val collection = android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI
                                    val itemUri = contentResolver.insert(collection, values)
                                        ?: throw Exception("MediaStore insert returned null")
                                    try {
                                        contentResolver.openOutputStream(itemUri)?.use { out ->
                                            srcFile.inputStream().use { input ->
                                                input.copyTo(out)
                                            }
                                        } ?: throw Exception("Failed to open MediaStore output stream")

                                        val doneValues = android.content.ContentValues().apply {
                                            put(android.provider.MediaStore.Downloads.IS_PENDING, 0)
                                        }
                                        contentResolver.update(itemUri, doneValues, null, null)

                                        var savedPath: String? = null
                                        contentResolver.query(
                                            itemUri,
                                            arrayOf(android.provider.MediaStore.Downloads.DATA),
                                            null,
                                            null,
                                            null
                                        )?.use { cursor ->
                                            if (cursor.moveToFirst()) {
                                                val idx = cursor.getColumnIndex(android.provider.MediaStore.Downloads.DATA)
                                                if (idx != -1) savedPath = cursor.getString(idx)
                                            }
                                        }
                                        runOnUiThread { result.success(savedPath ?: itemUri.toString()) }
                                    } catch (e: Exception) {
                                        try { contentResolver.delete(itemUri, null, null) } catch (_: Exception) {}
                                        throw e
                                    }
                                } else {
                                    val baseDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                                    val targetDir = File(baseDir, if (subDir.isNotEmpty()) "HotShare/$subDir" else "HotShare").apply { mkdirs() }
                                    val destFile = File(targetDir, fileName)
                                    srcFile.inputStream().use { input ->
                                        FileOutputStream(destFile).use { out ->
                                            input.copyTo(out)
                                        }
                                    }
                                    runOnUiThread { result.success(destFile.absolutePath) }
                                }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("SAVE_ERROR", e.message, null) }
                            } finally {
                                try { srcFile.delete() } catch (_: Exception) {}
                            }
                        }
                    }
                    "openFileUri" -> {
                        val uriStr = call.argument<String>("uri")
                        if (uriStr.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriStr)
                            val mime = contentResolver.getType(uri) ?: "*/*"
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mime)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, null))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri: Uri = if (path.startsWith("content://")) {
                                Uri.parse(path)
                            } else {
                                val file = File(path)
                                if (!file.exists()) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                androidx.core.content.FileProvider.getUriForFile(
                                    this@MainActivity,
                                    "$packageName.fileprovider",
                                    file
                                )
                            }
                            val ext = path.substringAfterLast('.', "").lowercase()
                            val mime = contentResolver.getType(uri)
                                ?: android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                                ?: "*/*"
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mime
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share file"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getInitialSharedFiles" -> {
                        val files = ArrayList(pendingSharedFiles)
                        pendingSharedFiles.clear()
                        result.success(files)
                    }
                    "clearShareCache" -> {
                        clearShareCache()
                        result.success(true)
                    }
                    "getDeviceName" -> {
                        val manufacturer = android.os.Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                        val model = android.os.Build.MODEL
                        val name = if (model.startsWith(manufacturer, ignoreCase = true)) {
                            model
                        } else {
                            "$manufacturer $model"
                        }
                        result.success(name)
                    }
                    "scanFile" -> {
                        val path = call.argument<String>("path")
                        if (path != null) {
                            android.media.MediaScannerConnection.scanFile(
                                applicationContext,
                                arrayOf(path),
                                null,
                                null
                            )
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }

        clipboardChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, clipboardChannelName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getClipboardText" -> {
                        try {
                            val clipboard = getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                            if (clipboard.hasPrimaryClip()) {
                                val item = clipboard.primaryClip?.getItemAt(0)
                                val text = item?.text?.toString() ?: ""
                                val isSensitive = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                                    clipboard.primaryClipDescription?.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true
                                } else {
                                    false
                                }
                                result.success(mapOf("text" to text, "sensitive" to isSensitive))
                            } else {
                                result.success(null)
                            }
                        } catch (e: Exception) {
                            result.error("CLIPBOARD_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }

        updaterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "canRequestPackageInstalls" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            result.success(packageManager.canRequestPackageInstalls())
                        } else {
                            result.success(true)
                        }
                    }
                    "openUnknownAppSourcesSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Deliver pending files if already extracted before engine was ready
        if (pendingSharedFiles.isNotEmpty()) {
            val files = ArrayList(pendingSharedFiles)
            pendingSharedFiles.clear()
            methodChannel?.invokeMethod("onFilesShared", files)
        }

        if (pendingSharedText != null) {
            val text = pendingSharedText
            pendingSharedText = null
            clipboardChannel?.invokeMethod("onTextShared", text)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.let { handleShareIntent(it) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    private fun handleShareIntent(intent: Intent) {
        val action = intent.action ?: return
        val type = intent.type ?: return

        if (action == Intent.ACTION_SEND) {
            val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (uri != null) {
                processUris(listOf(uri))
            } else {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (!text.isNullOrEmpty()) {
                    runOnUiThread {
                        if (clipboardChannel != null) {
                            clipboardChannel?.invokeMethod("onTextShared", text)
                        } else {
                            pendingSharedText = text
                        }
                    }
                }
            }
        } else if (action == Intent.ACTION_SEND_MULTIPLE) {
            val uris = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            if (!uris.isNullOrEmpty()) {
                processUris(uris)
            }
        }
    }

    private fun processUris(uris: List<Uri>) {
        thread {
            val copiedPaths = mutableListOf<String>()
            val cacheFolder = File(cacheDir, "share_incoming").apply { mkdirs() }

            for (uri in uris) {
                try {
                    val name = getFileName(uri) ?: "share_${System.currentTimeMillis()}"
                    val destDir = File(cacheFolder, UUID.randomUUID().toString()).apply { mkdirs() }
                    val destFile = File(destDir, name)

                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output)
                        }
                    }

                    if (destFile.exists() && destFile.length() > 0) {
                        copiedPaths.add(destFile.absolutePath)
                    }
                } catch (e: Exception) {
                    e.printStackTrace()
                }
            }

            if (copiedPaths.isNotEmpty()) {
                runOnUiThread {
                    if (methodChannel != null) {
                        methodChannel?.invokeMethod("onFilesShared", copiedPaths)
                    } else {
                        pendingSharedFiles.addAll(copiedPaths)
                    }
                }
            }
        }
    }

    private fun processSharedText(text: String) {
        thread {
            try {
                val cacheFolder = File(cacheDir, "share_incoming").apply { mkdirs() }
                val destDir = File(cacheFolder, UUID.randomUUID().toString()).apply { mkdirs() }
                val destFile = File(destDir, "shared_note_${System.currentTimeMillis()}.txt")
                destFile.writeText(text)

                runOnUiThread {
                    val paths = listOf(destFile.absolutePath)
                    if (methodChannel != null) {
                        methodChannel?.invokeMethod("onFilesShared", paths)
                    } else {
                        pendingSharedFiles.addAll(paths)
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun getFileName(uri: Uri): String? {
        if (uri.scheme == "content") {
            try {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (index != -1) return cursor.getString(index)
                    }
                }
            } catch (_: Exception) {}
        }
        return uri.lastPathSegment
    }

    private fun clearShareCache() {
        thread {
            try {
                File(cacheDir, "share_incoming").deleteRecursively()
            } catch (_: Exception) {}
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pickFilesRequestCode) {
            val result = pendingPickResult
            pendingPickResult = null
            if (result == null) return

            if (resultCode != Activity.RESULT_OK || data == null) {
                result.success(emptyList<Map<String, Any?>>())
                return
            }

            thread {
                val uris = mutableListOf<Uri>()
                val clipData = data.clipData
                if (clipData != null) {
                    for (i in 0 until clipData.itemCount) {
                        clipData.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }

                val picked = uris.map { uri ->
                    val meta = getUriMetadata(uri)
                    val directPath = tryResolveDirectPath(uri)
                    mapOf(
                        "path" to directPath,
                        "uri" to uri.toString(),
                        "name" to meta.first,
                        "size" to meta.second
                    )
                }

                runOnUiThread {
                    result.success(picked)
                }
            }
        } else if (requestCode == pickFolderRequestCode) {
            val result = pendingPickResult
            pendingPickResult = null
            if (result == null) return

            val treeUri = data?.data
            if (resultCode != Activity.RESULT_OK || treeUri == null) {
                result.success(emptyList<Map<String, Any?>>())
                return
            }

            thread {
                val picked = mutableListOf<Map<String, Any?>>()
                try {
                    val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
                    val rootName = getTreeRootName(treeUri, treeDocId)
                    collectTreeFiles(treeUri, treeDocId, rootName, picked)
                } catch (e: Exception) {
                    e.printStackTrace()
                }
                runOnUiThread {
                    result.success(picked)
                }
            }
        }
    }

    private fun getTreeRootName(treeUri: Uri, treeDocId: String): String {
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
        try {
            contentResolver.query(
                docUri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                    if (idx != -1) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        } catch (_: Exception) {}
        val fallback = treeDocId.substringAfterLast(':').substringAfterLast('/')
        return if (fallback.isNotBlank()) fallback else "Folder"
    }

    private fun collectTreeFiles(
        treeUri: Uri,
        parentDocId: String,
        relativePrefix: String,
        out: MutableList<Map<String, Any?>>
    ) {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE
        )
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)

            while (cursor.moveToNext()) {
                if (idIdx == -1) continue
                val docId = cursor.getString(idIdx) ?: continue
                val displayName = if (nameIdx != -1) cursor.getString(nameIdx) else null
                val safeName = if (!displayName.isNullOrBlank()) displayName else "item"
                val mimeType = if (mimeIdx != -1) cursor.getString(mimeIdx) else null
                val size = if (sizeIdx != -1 && !cursor.isNull(sizeIdx)) cursor.getLong(sizeIdx) else 0L

                if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
                    collectTreeFiles(treeUri, docId, "$relativePrefix/$safeName", out)
                } else {
                    val fileUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                    val directPath = tryResolveDirectPath(fileUri)
                    out.add(
                        mapOf(
                            "path" to directPath,
                            "uri" to fileUri.toString(),
                            "name" to "$relativePrefix/$safeName",
                            "size" to size
                        )
                    )
                }
            }
        }
    }

    private fun getUriMetadata(uri: Uri): Pair<String, Long> {
        var name = uri.lastPathSegment ?: "file_${System.currentTimeMillis()}"
        var size = 0L
        if (uri.scheme == "content") {
            try {
                contentResolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                    null,
                    null,
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIdx != -1) {
                            cursor.getString(nameIdx)?.let { name = it }
                        }
                        val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIdx != -1 && !cursor.isNull(sizeIdx)) {
                            size = cursor.getLong(sizeIdx)
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        return Pair(name, size)
    }

    private fun tryResolveDirectPath(uri: Uri): String? {
        try {
            if ("file".equals(uri.scheme, ignoreCase = true)) {
                val p = uri.path
                if (p != null && File(p).canRead()) return p
            }
            if (DocumentsContract.isDocumentUri(this, uri)) {
                val docId = DocumentsContract.getDocumentId(uri)
                when (uri.authority) {
                    "com.android.externalstorage.documents" -> {
                        val split = docId.split(":")
                        if (split.size >= 2 && "primary".equals(split[0], ignoreCase = true)) {
                            val candidate = File(Environment.getExternalStorageDirectory(), split[1])
                            if (candidate.exists() && candidate.canRead()) {
                                return candidate.absolutePath
                            }
                        }
                    }
                    "com.android.providers.downloads.documents" -> {
                        if (docId.startsWith("raw:")) {
                            val candidate = File(docId.removePrefix("raw:"))
                            if (candidate.exists() && candidate.canRead()) {
                                return candidate.absolutePath
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return null
    }
}
