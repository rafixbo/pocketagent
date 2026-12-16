package com.rafixbo.pocketagent

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * PocketAgent platform channels:
 *  - pocketagent/saf: Storage Access Framework folder grant. The user
 *    grants ONE folder; permission is persisted; every operation resolves
 *    paths inside that document tree only.
 *  - pocketagent/install: APK install prompt for downloaded artifacts.
 */
class MainActivity : FlutterActivity() {
    private var pendingPick: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocketagent/saf")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "pickFolder" -> pickFolder(result)
                        "revoke" -> {
                            val uri = Uri.parse(call.argument<String>("uri"))
                            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            try {
                                contentResolver.releasePersistableUriPermission(uri, flags)
                            } catch (_: Exception) {
                            }
                            result.success(null)
                        }
                        "list" -> result.success(list(call.argument("treeUri")!!, call.argument("path") ?: ""))
                        "read" -> result.success(read(call.argument("treeUri")!!, call.argument("path")!!))
                        "write" -> {
                            write(
                                call.argument("treeUri")!!,
                                call.argument("path")!!,
                                call.argument<ByteArray>("bytes")!!
                            )
                            result.success(null)
                        }
                        "mkdir" -> {
                            ensureDir(call.argument("treeUri")!!, call.argument("path")!!)
                            result.success(null)
                        }
                        "delete" -> {
                            delete(call.argument("treeUri")!!, call.argument("path")!!)
                            result.success(null)
                        }
                        "rename" -> {
                            rename(
                                call.argument("treeUri")!!,
                                call.argument("from")!!,
                                call.argument("to")!!
                            )
                            result.success(null)
                        }
                        "exists" -> result.success(
                            find(call.argument("treeUri")!!, call.argument("path")!!) != null
                        )
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("saf_error", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocketagent/install")
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    try {
                        val file = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(
                            this, "$packageName.fileprovider", file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("install_error", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 4711)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 4711) return
        val result = pendingPick ?: return
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return
        }
        val uri = data.data!!
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        contentResolver.takePersistableUriPermission(uri, flags)
        val docId = DocumentsContract.getTreeDocumentId(uri)
        val name = docId.substringAfterLast('/').substringAfterLast(':')
            .ifEmpty { "Folder" }
        result.success(mapOf("uri" to uri.toString(), "name" to name))
    }

    private fun rootDocId(treeUri: String): String =
        DocumentsContract.getTreeDocumentId(Uri.parse(treeUri))

    private fun children(treeUri: String, parentDocId: String): List<Map<String, Any>> {
        val tree = Uri.parse(treeUri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentDocId)
        val out = mutableListOf<Map<String, Any>>()
        contentResolver.query(
            childrenUri,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_SIZE
            ),
            null, null, null
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                out.add(
                    mapOf(
                        "docId" to (cursor.getString(0) ?: ""),
                        "name" to (cursor.getString(1) ?: ""),
                        "isDir" to (cursor.getString(2) ==
                            DocumentsContract.Document.MIME_TYPE_DIR),
                        "size" to (if (cursor.isNull(3)) 0L else cursor.getLong(3))
                    )
                )
            }
        }
        return out
    }

    /** Resolve a workspace-relative path to a document id inside the tree. */
    private fun find(treeUri: String, path: String): String? {
        var current = rootDocId(treeUri)
        if (path.isEmpty()) return current
        for (part in path.split('/')) {
            if (part.isEmpty() || part == ".") continue
            if (part == "..") throw SecurityException("Path escapes workspace")
            val next = children(treeUri, current).firstOrNull { it["name"] == part }
                ?: return null
            current = next["docId"] as String
        }
        return current
    }

    private fun list(treeUri: String, path: String): List<Map<String, Any>> {
        val dirId = find(treeUri, path) ?: return emptyList()
        return children(treeUri, dirId).map { child ->
            mapOf(
                "path" to if (path.isEmpty()) child["name"] as String
                else "$path/${child["name"]}",
                "isDir" to child["isDir"] as Boolean,
                "size" to (child["size"] as Long).toInt()
            )
        }.sortedWith(compareBy({ !(it["isDir"] as Boolean) }, { it["path"] as String }))
    }

    private fun read(treeUri: String, path: String): ByteArray {
        val docId = find(treeUri, path)
            ?: throw NoSuchFileException(File(path))
        val uri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUri), docId)
        return contentResolver.openInputStream(uri)?.readBytes()
            ?: throw IllegalStateException("Cannot read $path")
    }

    private fun ensureDir(treeUri: String, path: String): String {
        var current = rootDocId(treeUri)
        var walked = ""
        for (part in path.split('/')) {
            if (part.isEmpty() || part == ".") continue
            if (part == "..") throw SecurityException("Path escapes workspace")
            walked = if (walked.isEmpty()) part else "$walked/$part"
            val existing = children(treeUri, current).firstOrNull { it["name"] == part }
            current = if (existing != null) {
                existing["docId"] as String
            } else {
                val parentUri = DocumentsContract.buildDocumentUriUsingTree(
                    Uri.parse(treeUri), current
                )
                val created = DocumentsContract.createDocument(
                    contentResolver, parentUri,
                    DocumentsContract.Document.MIME_TYPE_DIR, part
                ) ?: throw IllegalStateException("Cannot create folder $walked")
                DocumentsContract.getDocumentId(created)
            }
        }
        return current
    }

    private fun write(treeUri: String, path: String, bytes: ByteArray) {
        val parentPath = path.substringBeforeLast('/', "")
        val name = path.substringAfterLast('/')
        val parentId = if (parentPath.isEmpty()) rootDocId(treeUri)
        else ensureDir(treeUri, parentPath)
        val existing = find(treeUri, path)
        val docUri = if (existing != null) {
            DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUri), existing)
        } else {
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(
                Uri.parse(treeUri), parentId
            )
            DocumentsContract.createDocument(
                contentResolver, parentUri, "application/octet-stream", name
            ) ?: throw IllegalStateException("Cannot create $path")
        }
        contentResolver.openOutputStream(docUri, "wt")?.use { it.write(bytes) }
            ?: throw IllegalStateException("Cannot write $path")
    }

    private fun delete(treeUri: String, path: String) {
        val docId = find(treeUri, path) ?: return
        val uri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUri), docId)
        DocumentsContract.deleteDocument(contentResolver, uri)
    }

    private fun rename(treeUri: String, from: String, to: String) {
        val bytes = read(treeUri, from)
        write(treeUri, to, bytes)
        delete(treeUri, from)
    }
}
