package top.pengyg.antiproxy

import android.Manifest
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Base64
import android.webkit.ValueCallback
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.LaunchedEffect
import androidx.core.view.WindowCompat
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.MainWorkspaceScreen
import top.pengyg.antiproxy.ui.theme.AgyRemoteTheme
import top.pengyg.antiproxy.web.WebCoordinator

class MainActivity : ComponentActivity() {
    private lateinit var appState: AppState
    private lateinit var coordinator: WebCoordinator
    private lateinit var voiceController: VoiceInputController

    private var pendingAudioPermDeferred: CompletableDeferred<Boolean>? = null
    private var pendingWebFileCallback: ValueCallback<Array<Uri>>? = null

    private val audioPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        pendingAudioPermDeferred?.complete(granted)
        pendingAudioPermDeferred = null
    }

    private val nativeAttachLauncher = registerForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNullOrEmpty()) return@registerForActivityResult
        lifecycleScope.launch {
            handleNativeAttachmentUris(uris)
        }
    }

    private val webFileMultiLauncher = registerForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        val cb = pendingWebFileCallback
        pendingWebFileCallback = null
        if (cb != null) {
            if (uris.isNullOrEmpty()) {
                cb.onReceiveValue(null)
            } else {
                cb.onReceiveValue(uris.toTypedArray())
            }
        }
    }

    private val webFileSingleLauncher = registerForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        val cb = pendingWebFileCallback
        pendingWebFileCallback = null
        if (cb != null) {
            if (uri == null) {
                cb.onReceiveValue(null)
            } else {
                cb.onReceiveValue(arrayOf(uri))
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        appState = AppState(this)
        updateSystemDarkState(resources.configuration)

        coordinator = WebCoordinator(
            context = this,
            appState = appState,
            onRequestNativeAttachments = {
                nativeAttachLauncher.launch(arrayOf("image/*", "*/*"))
            },
            onRequestWebFileChooser = { callback, allowMultiple ->
                pendingWebFileCallback?.onReceiveValue(null)
                pendingWebFileCallback = callback
                if (allowMultiple) {
                    webFileMultiLauncher.launch(arrayOf("*/*"))
                } else {
                    webFileSingleLauncher.launch(arrayOf("*/*"))
                }
            }
        )

        voiceController = VoiceInputController(this) {
            val deferred = CompletableDeferred<Boolean>()
            pendingAudioPermDeferred?.complete(false)
            pendingAudioPermDeferred = deferred
            audioPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
            deferred.await()
        }

        val backCallback = object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (!coordinator.goBackIfPossible()) {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            }
        }
        onBackPressedDispatcher.addCallback(this, backCallback)

        setContent {
            val sysDark = isSystemInDarkTheme()
            LaunchedEffect(sysDark) {
                appState.systemIsDark = sysDark
            }

            val effectiveDark = appState.isEffectiveDarkTheme()
            LaunchedEffect(effectiveDark, appState.appColorScheme) {
                val insetsController = WindowCompat.getInsetsController(window, window.decorView)
                insetsController.isAppearanceLightStatusBars = !effectiveDark
                insetsController.isAppearanceLightNavigationBars = !effectiveDark
                coordinator.syncColorScheme(appState.appColorScheme, appState.systemIsDark)
            }

            AgyRemoteTheme(darkTheme = effectiveDark) {
                MainWorkspaceScreen(
                    appState = appState,
                    coordinator = coordinator,
                    voiceController = voiceController
                )
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        updateSystemDarkState(newConfig)
    }

    override fun onDestroy() {
        pendingAudioPermDeferred?.complete(false)
        pendingWebFileCallback?.onReceiveValue(null)
        pendingWebFileCallback = null
        voiceController.destroy()
        coordinator.destroy()
        super.onDestroy()
    }

    private fun updateSystemDarkState(config: Configuration) {
        val uiNight = config.uiMode and Configuration.UI_MODE_NIGHT_MASK
        appState.systemIsDark = uiNight == Configuration.UI_MODE_NIGHT_YES
    }

    private suspend fun handleNativeAttachmentUris(uris: List<Uri>) {
        val limited = uris.take(AppConstants.MAX_ATTACHMENT_COUNT)
        var skippedLarge = false
        val payloadArr = withContext(Dispatchers.IO) {
            val arr = JSONArray()
            for (uri in limited) {
                try {
                    val mime = contentResolver.getType(uri) ?: "application/octet-stream"
                    val displayName = resolveDisplayName(uri) ?: "attachment"
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: continue
                    if (bytes.size.toLong() > AppConstants.MAX_ATTACHMENT_BYTES) {
                        skippedLarge = true
                        continue
                    }
                    val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
                    arr.put(
                        JSONObject().apply {
                            put("name", displayName)
                            put("mime", mime)
                            put("b64", b64)
                        }
                    )
                } catch (_: Throwable) {
                    // 单文件读取异常忽略并继续处理其余附件
                }
            }
            arr
        }

        if (skippedLarge) {
            appState.showToast("部分超过 15MB 的文件已跳过")
        }
        if (payloadArr.length() > 0) {
            coordinator.attachNativeFiles(payloadArr.toString())
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) return cursor.getString(idx)
                }
            }
        } catch (_: Throwable) {
        }
        return uri.lastPathSegment
    }
}
