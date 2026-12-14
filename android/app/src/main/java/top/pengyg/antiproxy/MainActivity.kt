package top.pengyg.antiproxy

import android.Manifest
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Base64
import android.util.Log
import android.webkit.ValueCallback
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.protocol.BoqHttpClient
import top.pengyg.antiproxy.protocol.NativePendingAttachment
import top.pengyg.antiproxy.protocol.RemoteWorkspaceController
import top.pengyg.antiproxy.speech.SherpaModelManager
import top.pengyg.antiproxy.speech.SherpaOfflineAsrEngine
import top.pengyg.antiproxy.speech.VoiceInputController
import top.pengyg.antiproxy.state.AppState
import top.pengyg.antiproxy.ui.MainWorkspaceScreen
import top.pengyg.antiproxy.ui.theme.AgyRemoteTheme
import top.pengyg.antiproxy.web.WebCoordinator
import java.io.File

class MainActivity : ComponentActivity() {
    private lateinit var appState: AppState
    private lateinit var coordinator: WebCoordinator
    private lateinit var remoteController: RemoteWorkspaceController
    private lateinit var sherpaModelManager: SherpaModelManager
    private lateinit var sherpaOfflineAsrEngine: SherpaOfflineAsrEngine
    private lateinit var voiceController: VoiceInputController

    private var showLoginWebView by mutableStateOf(false)
    private var pendingAudioPermDeferred: CompletableDeferred<Boolean>? = null
    private var pendingWebFileCallback: ValueCallback<Array<Uri>>? = null
    private var pendingCameraUri: Uri? = null
    private var pendingCameraFile: File? = null

    private val audioPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        pendingAudioPermDeferred?.complete(granted)
        pendingAudioPermDeferred = null
    }

    private val cameraPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            launchCameraNow()
        } else {
            appState.showToast("未授予相机权限，无法拍照")
        }
    }

    private val takePictureLauncher = registerForActivityResult(
        ActivityResultContracts.TakePicture()
    ) { saved ->
        val uri = pendingCameraUri
        val file = pendingCameraFile
        pendingCameraUri = null
        pendingCameraFile = null
        if (saved && uri != null) {
            lifecycleScope.launch {
                handleNativeAttachmentUris(listOf(uri), tempFileToClean = file)
            }
        } else {
            runCatching { file?.delete() }
        }
    }

    private val galleryMultiLauncher = registerForActivityResult(
        ActivityResultContracts.PickMultipleVisualMedia(AppConstants.MAX_ATTACHMENT_COUNT)
    ) { uris ->
        if (uris.isNullOrEmpty()) return@registerForActivityResult
        lifecycleScope.launch {
            handleNativeAttachmentUris(uris)
        }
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

        remoteController = RemoteWorkspaceController(
            context = this,
            appState = appState,
            getLocalProxyPort = { coordinator.getActiveLocalPort() }
        )

        coordinator.onProxyReadyCallback = {
            if (appState.useNativeWorkspace && !showLoginWebView) {
                lifecycleScope.launch {
                    remoteController.startOrRefresh()
                }
            }
        }
        coordinator.onAuthPageCompletedCallback = {
            if (showLoginWebView) {
                showLoginWebView = false
                appState.updateUseNativeWorkspace(true)
                lifecycleScope.launch {
                    remoteController.startOrRefresh()
                }
            }
        }

        if (appState.useNativeWorkspace) {
            lifecycleScope.launch(Dispatchers.IO) {
                BoqHttpClient.warmUpCookieCache()
            }
            lifecycleScope.launch {
                coordinator.ensureTunnelReady()
            }
        }

        sherpaModelManager = SherpaModelManager(
            context = this,
            getLocalProxyPort = { coordinator.getActiveLocalPort() ?: 0 },
            onModelRemoved = { removedId ->
                if (::sherpaOfflineAsrEngine.isInitialized) {
                    sherpaOfflineAsrEngine.releaseIfLoaded(removedId)
                }
            }
        )
        sherpaOfflineAsrEngine = SherpaOfflineAsrEngine(sherpaModelManager)

        voiceController = VoiceInputController(
            context = this,
            appState = appState,
            sherpaModelManager = sherpaModelManager,
            sherpaEngine = sherpaOfflineAsrEngine
        ) {
            val deferred = CompletableDeferred<Boolean>()
            pendingAudioPermDeferred?.complete(false)
            pendingAudioPermDeferred = deferred
            audioPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
            deferred.await()
        }

        val backCallback = object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                when {
                    remoteController.showDevicePicker -> remoteController.showDevicePicker = false
                    remoteController.showDiffSheet -> remoteController.closeTurnDiff()
                    remoteController.showConversationDrawer -> remoteController.showConversationDrawer = false
                    showLoginWebView -> exitLoginToNative()
                    !coordinator.goBackIfPossible() -> {
                        isEnabled = false
                        onBackPressedDispatcher.onBackPressed()
                        isEnabled = true
                    }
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
                    remoteController = remoteController,
                    voiceController = voiceController,
                    showLoginWebView = showLoginWebView,
                    onRequestLogin = { openGoogleLoginWebView() },
                    onExitLoginToNative = { exitLoginToNative() },
                    onToggleWorkspaceMode = { toggleWorkspaceMode() },
                    onSwitchToWeb = { switchToWebWorkspace() },
                    onPickCamera = { launchCameraCapture() },
                    onPickGallery = { launchGalleryPicker() },
                    onPickFiles = { launchFilePicker() }
                )
            }
        }
    }

    private fun openGoogleLoginWebView() {
        showLoginWebView = true
        coordinator.beginAuthLoginFlow()
    }

    private fun exitLoginToNative() {
        showLoginWebView = false
        coordinator.cancelAuthLoginFlow()
        appState.updateUseNativeWorkspace(true)
        lifecycleScope.launch {
            remoteController.startOrRefresh()
        }
    }

    private fun switchToWebWorkspace() {
        appState.updateUseNativeWorkspace(false)
        coordinator.loadURL(appState.activeURLString)
    }

    private fun toggleWorkspaceMode() {
        if (showLoginWebView) {
            exitLoginToNative()
            return
        }
        val nextNative = !appState.useNativeWorkspace
        appState.updateUseNativeWorkspace(nextNative)
        if (nextNative) {
            lifecycleScope.launch {
                remoteController.startOrRefresh()
            }
        } else {
            val targetUrl = if (remoteController.activeCascadeId.isNotEmpty() &&
                remoteController.selectedInstanceUuid.isNotEmpty()
            ) {
                "${AppConstants.OFFICIAL_PORTAL_URL}/r/${remoteController.selectedInstanceUuid}"
            } else {
                appState.activeURLString
            }
            coordinator.loadURL(targetUrl)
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
        remoteController.dispose()
        coordinator.destroy()
        super.onDestroy()
    }

    private fun updateSystemDarkState(config: Configuration) {
        val uiNight = config.uiMode and Configuration.UI_MODE_NIGHT_MASK
        appState.systemIsDark = uiNight == Configuration.UI_MODE_NIGHT_YES
    }

    private fun remainingAttachmentSlots(): Int {
        val isNativeTarget = appState.useNativeWorkspace && !showLoginWebView
        val current = if (isNativeTarget) {
            remoteController.pendingAttachments.size
        } else {
            appState.pendingAttachments.size
        }
        return (AppConstants.MAX_ATTACHMENT_COUNT - current).coerceAtLeast(0)
    }

    private fun launchCameraCapture() {
        if (remainingAttachmentSlots() <= 0) {
            appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件")
            return
        }
        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            launchCameraNow()
        } else {
            cameraPermLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun launchCameraNow() {
        try {
            val captureDir = File(cacheDir, "camera_captures").apply { mkdirs() }
            val photoFile = File(captureDir, "photo_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", photoFile)
            pendingCameraFile = photoFile
            pendingCameraUri = uri
            takePictureLauncher.launch(uri)
        } catch (t: Throwable) {
            pendingCameraFile = null
            pendingCameraUri = null
            Log.w("AgyMain", "启动相机拍照失败: ${t.message ?: t.javaClass.simpleName}")
            appState.showToast("无法启动系统相机")
        }
    }

    private fun launchGalleryPicker() {
        if (remainingAttachmentSlots() <= 0) {
            appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件")
            return
        }
        try {
            galleryMultiLauncher.launch(
                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
            )
        } catch (_: Throwable) {
            // 极少数定制系统若未提供 Photo Picker，回退至多选图片文档选择器
            nativeAttachLauncher.launch(arrayOf("image/*"))
        }
    }

    private fun launchFilePicker() {
        if (remainingAttachmentSlots() <= 0) {
            appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件")
            return
        }
        nativeAttachLauncher.launch(arrayOf("*/*"))
    }

    private suspend fun handleNativeAttachmentUris(uris: List<Uri>, tempFileToClean: File? = null) {
        val isNativeTarget = appState.useNativeWorkspace && !showLoginWebView
        val slots = remainingAttachmentSlots()
        if (slots <= 0) {
            runCatching { tempFileToClean?.delete() }
            appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件")
            return
        }
        val truncatedByLimit = uris.size > slots
        val limited = uris.take(slots)
        var skippedLarge = false
        val payloadArr = JSONArray()
        val nativeItems = mutableListOf<NativePendingAttachment>()

        withContext(Dispatchers.IO) {
            val nowMs = System.currentTimeMillis()
            limited.forEachIndexed { idx, uri ->
                try {
                    val displayName = resolveDisplayName(uri) ?: "attachment_${idx + 1}"
                    val rawMime = contentResolver.getType(uri)
                    val mime = inferMimeType(rawMime, displayName)
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@forEachIndexed
                    if (bytes.size.toLong() > AppConstants.MAX_ATTACHMENT_BYTES) {
                        skippedLarge = true
                        return@forEachIndexed
                    }
                    val b64 = Base64.encodeToString(bytes, Base64.NO_WRAP)
                    if (isNativeTarget) {
                        nativeItems.add(
                            NativePendingAttachment(
                                id = "${nowMs}_$idx",
                                name = displayName,
                                mime = mime,
                                b64 = b64,
                                thumbnailDataURL = if (mime.startsWith("image/")) "data:$mime;base64,$b64" else "",
                                isImage = mime.startsWith("image/")
                            )
                        )
                    } else {
                        payloadArr.put(
                            JSONObject().apply {
                                put("name", displayName)
                                put("mime", mime)
                                put("b64", b64)
                            }
                        )
                    }
                } catch (_: Throwable) {
                    // 单文件读取异常忽略并继续处理其余附件
                }
            }
            runCatching { tempFileToClean?.delete() }
        }

        if (skippedLarge) {
            appState.showToast("部分超过 15MB 的文件已跳过")
        } else if (truncatedByLimit) {
            appState.showToast("最多添加 ${AppConstants.MAX_ATTACHMENT_COUNT} 个附件，超出部分已忽略")
        }
        if (isNativeTarget) {
            if (nativeItems.isNotEmpty()) {
                remoteController.addNativeAttachments(nativeItems)
            }
        } else if (payloadArr.length() > 0) {
            coordinator.attachNativeFiles(payloadArr.toString())
        }
    }

    private fun inferMimeType(rawMime: String?, displayName: String): String {
        if (!rawMime.isNullOrBlank() && rawMime != "application/octet-stream") {
            return rawMime
        }
        return when (displayName.substringAfterLast('.', "").lowercase()) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "heic", "heif" -> "image/heic"
            "pdf" -> "application/pdf"
            "txt", "md", "log" -> "text/plain"
            "json" -> "application/json"
            else -> rawMime ?: "application/octet-stream"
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
