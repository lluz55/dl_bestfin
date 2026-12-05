package com.bestfin.bestfin

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

class MainActivity: FlutterFragmentActivity() {
    private val SECURE_SCREEN_CHANNEL = "com.bestfin.bestfin/secure_screen"

    // Recebimento de conteúdo compartilhado ("Compartilhar com o BestFin").
    // Os content:// URIs nunca saem do processo nativo: cada arquivo é copiado
    // para o cache do app e o Dart recebe apenas caminhos locais + mimeType.
    private val SHARE_INTAKE_CHANNEL = "bestfin/share_intake"
    private val SHARED_DIR = "shared_intake"
    private val MAX_SHARED_FILES = 10
    private val STALE_FILE_AGE_MS = 24L * 60L * 60L * 1000L

    private var shareChannel: MethodChannel? = null
    private var dartReady = false
    private val pendingSharedFiles = mutableListOf<Map<String, String>>()
    private val intakeExecutor = Executors.newSingleThreadExecutor()
    private val fileCounter = AtomicInteger(0)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_SCREEN_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecureScreen" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Um novo engine significa um novo lado Dart: só marcar como pronto
        // quando o Dart pedir os arquivos iniciais.
        dartReady = false
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_INTAKE_CHANNEL)
        shareChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedFiles" -> {
                    dartReady = true
                    result.success(drainPendingSharedFiles())
                }
                else -> result.notImplemented()
            }
        }

        runIntakeTask { pruneStaleFiles() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Em recriação da activity o intent original seria processado de novo.
        if (savedInstanceState == null) {
            handleShareIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    override fun onDestroy() {
        shareChannel?.setMethodCallHandler(null)
        shareChannel = null
        intakeExecutor.shutdown()
        super.onDestroy()
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val uris = extractStreamUris(intent)
        if (uris.isEmpty()) return
        val fallbackType = intent.type

        runIntakeTask {
            val copied = mutableListOf<Map<String, String>>()
            for (uri in uris) {
                if (copied.size >= MAX_SHARED_FILES) break
                val mimeType = resolveMimeType(uri, fallbackType) ?: continue
                if (!isSupportedMimeType(mimeType)) continue
                val file = copyToCache(uri, mimeType) ?: continue
                copied.add(
                    mapOf(
                        "path" to file.absolutePath,
                        "mimeType" to mimeType,
                    )
                )
            }
            if (copied.isEmpty()) return@runIntakeTask
            runOnUiThread { deliverSharedFiles(copied) }
        }
    }

    private fun runIntakeTask(block: () -> Unit) {
        try {
            intakeExecutor.execute(block)
        } catch (_: Exception) {
            // Activity destruída: o conteúdo compartilhado é descartado.
        }
    }

    /** Copia os URIs recebidos para `dartReady`; sem log de nomes/URIs. */
    private fun deliverSharedFiles(files: List<Map<String, String>>) {
        pendingSharedFiles.addAll(files)
        if (!dartReady) return
        val batch = drainPendingSharedFiles()
        if (batch.isEmpty()) return
        shareChannel?.invokeMethod("onSharedFiles", batch)
    }

    private fun drainPendingSharedFiles(): List<Map<String, String>> {
        val batch = pendingSharedFiles.toList()
        pendingSharedFiles.clear()
        return batch
    }

    private fun extractStreamUris(intent: Intent): List<Uri> {
        val uris = mutableListOf<Uri>()
        if (intent.action == Intent.ACTION_SEND) {
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (uri != null) uris.add(uri)
        } else {
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (list != null) uris.addAll(list)
        }
        return uris
    }

    private fun resolveMimeType(uri: Uri, fallbackType: String?): String? {
        val fromResolver = try {
            contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        }
        return (fromResolver ?: fallbackType)?.lowercase()
    }

    private fun isSupportedMimeType(mimeType: String): Boolean {
        return mimeType == "application/pdf" || mimeType.startsWith("image/")
    }

    private fun extensionFor(mimeType: String): String {
        MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)?.let { return ".$it" }
        return when {
            mimeType == "application/pdf" -> ".pdf"
            mimeType.startsWith("image/") -> ".img"
            else -> ".bin"
        }
    }

    private fun copyToCache(uri: Uri, mimeType: String): File? {
        val directory = File(cacheDir, SHARED_DIR)
        if (!directory.isDirectory && !directory.mkdirs()) return null

        val name = "shared_${System.currentTimeMillis()}_${fileCounter.incrementAndGet()}${extensionFor(mimeType)}"
        val target = File(directory, name)
        return try {
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { source ->
                target.outputStream().use { output -> source.copyTo(output) }
            }
            if (target.length() <= 0L) {
                target.delete()
                null
            } else {
                target
            }
        } catch (_: Exception) {
            target.delete()
            null
        }
    }

    /** Remove restos de execuções anteriores (processo morto no meio). */
    private fun pruneStaleFiles() {
        val directory = File(cacheDir, SHARED_DIR)
        if (!directory.isDirectory) return
        val cutoff = System.currentTimeMillis() - STALE_FILE_AGE_MS
        directory.listFiles()?.forEach { file ->
            if (file.lastModified() < cutoff) file.delete()
        }
    }
}
