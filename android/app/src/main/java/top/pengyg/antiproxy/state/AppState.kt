package top.pengyg.antiproxy.state

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import top.pengyg.antiproxy.common.AppConstants
import top.pengyg.antiproxy.common.StorageKeys
import top.pengyg.antiproxy.model.AppColorScheme
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.RememberedDevice
import top.pengyg.antiproxy.model.RemoteAttachment
import top.pengyg.antiproxy.model.TunnelStatus
import top.pengyg.antiproxy.parser.ProxyURLParser
import top.pengyg.antiproxy.speech.SherpaModelCatalog
import top.pengyg.antiproxy.speech.VoiceRecognitionEngine

private val EXCLUDED_MODEL_NAMES = setOf("High", "Medium", "Low", "Turbo", "Fast")
private val DEVICE_SLUG_REGEX = Regex("^https?://[^/]*antigravity\\.google[^/]*/r/([^/?#]+)", RegexOption.IGNORE_CASE)

/**
 * 全局应用状态管理器（负责 SharedPreferences 持久化、节点缓存与 UI 实时态）
 */
class AppState(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(StorageKeys.PREFS_NAME, Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var toastJob: Job? = null

    var proxyConfig by mutableStateOf(ProxyConfig())
        private set
    var cachedNodes by mutableStateOf<List<ProxyConfig>>(emptyList())
        private set
    var nodeLatencies by mutableStateOf<Map<String, Int>>(emptyMap())
        private set
    var hasCompletedLatencyTest by mutableStateOf(false)
    var activeURLString by mutableStateOf(AppConstants.OFFICIAL_PORTAL_URL)
        private set
    var rememberedDevices by mutableStateOf<List<RememberedDevice>>(emptyList())
        private set
    var hasCompletedOnboarding by mutableStateOf(false)
        private set
    var showOnboardingSheet by mutableStateOf(false)
    var useNativeInputBar by mutableStateOf(true)
        private set
    var autoSendOnVoiceRelease by mutableStateOf(true)
        private set
    var voiceRecognitionEngine by mutableStateOf(VoiceRecognitionEngine.SHERPA_ONNX)
        private set
    var sherpaModelId by mutableStateOf(SherpaModelCatalog.DEFAULT_MODEL_ID)
        private set
    var hasPromptedSherpaDownload by mutableStateOf(false)
        private set
    var appColorScheme by mutableStateOf(AppColorScheme.System)
        private set
    var systemIsDark by mutableStateOf(false)
    var subscriptionURL by mutableStateOf("")
        private set
    var useNativeWorkspace by mutableStateOf(true)
        private set
    var lastInstanceUuid by mutableStateOf("")
        private set
    var lastInstanceName by mutableStateOf("")
        private set
    var lastCascadeId by mutableStateOf("")
        private set
    var lastCascadeTitle by mutableStateOf("")
        private set
    var lastCascadeStepCount by mutableStateOf(0)
        private set
    var lastWorkspaceUri by mutableStateOf("")
        private set

    var tunnelStatus by mutableStateOf(TunnelStatus.idle())
    var pageProgress by mutableFloatStateOf(0f)
    var isPageLoading by mutableStateOf(true)
    var pageLoadError by mutableStateOf<String?>(null)
    var isOnAuthPage by mutableStateOf(false)
    var hasDetectedRemoteInput by mutableStateOf(false)
    var pendingAttachments by mutableStateOf<List<RemoteAttachment>>(emptyList())
    var activeModelName by mutableStateOf("")
    var availableModels by mutableStateOf<List<String>>(emptyList())
    var hasPendingApproval by mutableStateOf(false)
    var pendingApprovalHint by mutableStateOf("")
    var toastMessage by mutableStateOf<String?>(null)

    init {
        loadFromPrefs()
    }

    private fun loadFromPrefs() {
        // 1. 已记忆远程设备
        val rawDevices = prefs.getString(StorageKeys.REMEMBERED_DEVICES, "") ?: ""
        val loadedDevices = mutableListOf<RememberedDevice>()
        if (rawDevices.isNotEmpty()) {
            try {
                val arr = JSONArray(rawDevices)
                for (i in 0 until arr.length()) {
                    val dev = RememberedDevice.fromJson(arr.optJSONObject(i)) ?: continue
                    if (!EXCLUDED_MODEL_NAMES.contains(dev.displayName)) {
                        loadedDevices.add(dev)
                    }
                }
            } catch (_: Throwable) {
                // 忽略损坏缓存
            }
        }
        rememberedDevices = loadedDevices

        // 2. 当前代理节点配置（自动清洗历史缓存中残留的 Unicode 转义节点名称）
        val rawProxy = prefs.getString(StorageKeys.PROXY_CONFIG, "") ?: ""
        val loadedProxy = if (rawProxy.isNotEmpty()) {
            try {
                ProxyConfig.fromJson(JSONObject(rawProxy))
            } catch (_: Throwable) {
                ProxyConfig()
            }
        } else {
            ProxyConfig()
        }
        val cleanedProxy = sanitizeLoadedNode(loadedProxy)
        proxyConfig = cleanedProxy
        if (cleanedProxy.name != loadedProxy.name) {
            prefs.edit().putString(StorageKeys.PROXY_CONFIG, cleanedProxy.toJson().toString()).apply()
        }

        // 3. 缓存节点池（同步完成历史 Emoji 转义自愈清洗）
        val rawCached = prefs.getString(StorageKeys.CACHED_NODES, "") ?: ""
        val loadedNodes = mutableListOf<ProxyConfig>()
        var cachedChanged = false
        if (rawCached.isNotEmpty()) {
            try {
                val arr = JSONArray(rawCached)
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let {
                        val original = ProxyConfig.fromJson(it)
                        val cleaned = sanitizeLoadedNode(original)
                        if (cleaned.name != original.name) cachedChanged = true
                        loadedNodes.add(cleaned)
                    }
                }
            } catch (_: Throwable) {
                // 忽略
            }
        }
        cachedNodes = loadedNodes
        if (cachedChanged) {
            val arr = JSONArray()
            loadedNodes.forEach { arr.put(it.toJson()) }
            prefs.edit().putString(StorageKeys.CACHED_NODES, arr.toString()).apply()
        }

        // 4. 活跃页面地址
        val savedUrl = prefs.getString(StorageKeys.ACTIVE_URL, "") ?: ""
        activeURLString = when {
            savedUrl.isNotEmpty() -> savedUrl
            loadedDevices.isNotEmpty() -> loadedDevices[0].lastURLString
            else -> AppConstants.OFFICIAL_PORTAL_URL
        }

        // 5. 引导及交互偏好
        val completed = prefs.getBoolean(StorageKeys.HAS_COMPLETED_ONBOARDING, false)
        hasCompletedOnboarding = completed
        showOnboardingSheet = !completed

        useNativeInputBar = prefs.getBoolean(StorageKeys.USE_NATIVE_INPUT_BAR, true)
        autoSendOnVoiceRelease = prefs.getBoolean(StorageKeys.AUTO_SEND_ON_VOICE_RELEASE, true)
        voiceRecognitionEngine = VoiceRecognitionEngine.fromId(
            prefs.getString(StorageKeys.VOICE_RECOGNITION_ENGINE, VoiceRecognitionEngine.SHERPA_ONNX.id)
        )
        sherpaModelId = SherpaModelCatalog.findById(
            prefs.getString(StorageKeys.SHERPA_MODEL_ID, SherpaModelCatalog.DEFAULT_MODEL_ID)
        ).id
        hasPromptedSherpaDownload = prefs.getBoolean(StorageKeys.HAS_PROMPTED_SHERPA_DOWNLOAD, false)
        useNativeWorkspace = prefs.getBoolean(StorageKeys.USE_NATIVE_WORKSPACE, true)
        lastInstanceUuid = prefs.getString(StorageKeys.LAST_INSTANCE_UUID, "") ?: ""
        lastInstanceName = prefs.getString(StorageKeys.LAST_INSTANCE_NAME, "") ?: ""
        lastCascadeId = prefs.getString(StorageKeys.LAST_CASCADE_ID, "") ?: ""
        lastCascadeTitle = prefs.getString(StorageKeys.LAST_CASCADE_TITLE, "") ?: ""
        lastCascadeStepCount = prefs.getInt(StorageKeys.LAST_CASCADE_STEP_COUNT, 0)
        lastWorkspaceUri = prefs.getString(StorageKeys.LAST_WORKSPACE_URI, "") ?: ""
        subscriptionURL = prefs.getString(StorageKeys.SUB_URL, "") ?: ""
        appColorScheme = AppColorScheme.fromLabel(
            prefs.getString(StorageKeys.APP_COLOR_SCHEME, AppColorScheme.System.label)
        )
    }

    fun currentActiveDevice(): RememberedDevice? {
        val slug = extractDeviceSlug(activeURLString) ?: return null
        return rememberedDevices.firstOrNull { it.deviceSlug == slug }
    }

    fun updateProxyConfig(config: ProxyConfig) {
        proxyConfig = config
        prefs.edit().putString(StorageKeys.PROXY_CONFIG, config.toJson().toString()).apply()
    }

    fun updateCachedNodes(nodes: List<ProxyConfig>) {
        cachedNodes = nodes
        val arr = JSONArray()
        nodes.forEach { arr.put(it.toJson()) }
        prefs.edit().putString(StorageKeys.CACHED_NODES, arr.toString()).apply()
    }

    fun updateNodeLatencies(map: Map<String, Int>) {
        nodeLatencies = map.toMap()
    }

    fun updateSingleNodeLatency(config: ProxyConfig, ms: Int) {
        val next = nodeLatencies.toMutableMap()
        next[config.nodeKey()] = ms
        nodeLatencies = next
    }

    fun getNodeLatency(config: ProxyConfig): Int? = nodeLatencies[config.nodeKey()]

    fun updateActiveURLString(url: String) {
        activeURLString = url
        prefs.edit().putString(StorageKeys.ACTIVE_URL, url).apply()
    }

    fun completeOnboarding() {
        hasCompletedOnboarding = true
        showOnboardingSheet = false
        prefs.edit().putBoolean(StorageKeys.HAS_COMPLETED_ONBOARDING, true).apply()
    }

    fun updateUseNativeInputBar(value: Boolean) {
        useNativeInputBar = value
        prefs.edit().putBoolean(StorageKeys.USE_NATIVE_INPUT_BAR, value).apply()
    }

    fun updateAutoSendOnVoiceRelease(value: Boolean) {
        autoSendOnVoiceRelease = value
        prefs.edit().putBoolean(StorageKeys.AUTO_SEND_ON_VOICE_RELEASE, value).apply()
    }

    fun updateVoiceRecognitionEngine(engine: VoiceRecognitionEngine) {
        voiceRecognitionEngine = engine
        prefs.edit().putString(StorageKeys.VOICE_RECOGNITION_ENGINE, engine.id).apply()
    }

    fun updateSherpaModelId(modelId: String) {
        val valid = SherpaModelCatalog.findById(modelId).id
        sherpaModelId = valid
        prefs.edit().putString(StorageKeys.SHERPA_MODEL_ID, valid).apply()
    }

    fun markSherpaDownloadPrompted(prompted: Boolean = true) {
        hasPromptedSherpaDownload = prompted
        prefs.edit().putBoolean(StorageKeys.HAS_PROMPTED_SHERPA_DOWNLOAD, prompted).apply()
    }

    fun updateAppColorScheme(scheme: AppColorScheme) {
        appColorScheme = scheme
        prefs.edit().putString(StorageKeys.APP_COLOR_SCHEME, scheme.label).apply()
    }

    fun updateSubscriptionURL(url: String) {
        subscriptionURL = url
        prefs.edit().putString(StorageKeys.SUB_URL, url).apply()
    }

    fun updateUseNativeWorkspace(value: Boolean) {
        useNativeWorkspace = value
        prefs.edit().putBoolean(StorageKeys.USE_NATIVE_WORKSPACE, value).apply()
    }

    fun updateLastInstanceUuid(uuid: String) {
        lastInstanceUuid = uuid
        prefs.edit().putString(StorageKeys.LAST_INSTANCE_UUID, uuid).apply()
    }

    fun updateLastInstance(uuid: String, name: String) {
        val cleanName = name.trim()
        if (uuid == lastInstanceUuid && (cleanName.isEmpty() || cleanName == lastInstanceName)) return
        lastInstanceUuid = uuid
        if (cleanName.isNotEmpty()) {
            lastInstanceName = cleanName
        }
        prefs.edit().apply {
            putString(StorageKeys.LAST_INSTANCE_UUID, uuid)
            if (cleanName.isNotEmpty()) {
                putString(StorageKeys.LAST_INSTANCE_NAME, cleanName)
            }
        }.apply()
    }

    fun updateLastConversation(cascadeId: String, title: String, stepCount: Int, workspaceUri: String) {
        val cleanTitle = title.trim()
        val cleanWs = workspaceUri.trim()
        val nextTitle = if (cleanTitle.isNotEmpty() && cleanTitle != "加载会话中...") cleanTitle else lastCascadeTitle
        val nextCount = if (stepCount > 0) stepCount else if (cascadeId != lastCascadeId) 0 else lastCascadeStepCount
        val nextWs = cleanWs.ifEmpty { if (cascadeId != lastCascadeId) "" else lastWorkspaceUri }

        if (cascadeId == lastCascadeId && nextTitle == lastCascadeTitle && nextCount == lastCascadeStepCount && nextWs == lastWorkspaceUri) {
            return
        }
        lastCascadeId = cascadeId
        lastCascadeTitle = nextTitle
        lastCascadeStepCount = nextCount
        lastWorkspaceUri = nextWs
        prefs.edit()
            .putString(StorageKeys.LAST_CASCADE_ID, cascadeId)
            .putString(StorageKeys.LAST_CASCADE_TITLE, nextTitle)
            .putInt(StorageKeys.LAST_CASCADE_STEP_COUNT, nextCount)
            .putString(StorageKeys.LAST_WORKSPACE_URI, nextWs)
            .apply()
    }

    fun updatePendingApproval(pending: Boolean, hint: String) {
        hasPendingApproval = pending
        pendingApprovalHint = hint
    }

    fun recordNativeInstance(uuid: String, name: String) {
        if (uuid.isBlank()) return
        val portalUrl = "${AppConstants.OFFICIAL_PORTAL_URL}/r/$uuid"
        recordDetectedDevice(portalUrl, hostName = name)
    }

    fun isEffectiveDarkTheme(): Boolean = when (appColorScheme) {
        AppColorScheme.Dark -> true
        AppColorScheme.Light -> false
        AppColorScheme.System -> systemIsDark
    }

    fun showToast(message: String) {
        toastMessage = message
        toastJob?.cancel()
        toastJob = scope.launch {
            delay(2400L)
            if (toastMessage == message) {
                toastMessage = null
            }
        }
    }

    fun recordDetectedDevice(urlString: String, hostName: String = "", projectName: String = "") {
        val slug = extractDeviceSlug(urlString) ?: return
        val cleanHost = hostName.trim()
        val cleanProj = projectName.trim()
        val list = rememberedDevices.toMutableList()
        val idx = list.indexOfFirst { it.deviceSlug == slug }
        if (idx >= 0) {
            val existing = list[idx]
            val finalName = if (cleanHost.isNotEmpty() && !EXCLUDED_MODEL_NAMES.contains(cleanHost)) {
                cleanHost
            } else {
                existing.displayName
            }
            val finalProj = cleanProj.ifEmpty { existing.lastProjectName }
            val updated = existing.copy(
                displayName = finalName,
                lastProjectName = finalProj,
                lastURLString = urlString,
                lastVisitedAt = System.currentTimeMillis()
            )
            list.removeAt(idx)
            list.add(0, updated)
        } else {
            val finalName = if (cleanHost.isNotEmpty() && !EXCLUDED_MODEL_NAMES.contains(cleanHost)) {
                cleanHost
            } else {
                "工作台-${slug.take(6)}"
            }
            list.add(
                0,
                RememberedDevice(
                    deviceSlug = slug,
                    displayName = finalName,
                    lastProjectName = cleanProj,
                    lastURLString = urlString,
                    lastVisitedAt = System.currentTimeMillis()
                )
            )
        }
        rememberedDevices = list
        saveRememberedDevices(list)
    }

    fun removeDevice(slug: String) {
        val next = rememberedDevices.filterNot { it.deviceSlug == slug }
        rememberedDevices = next
        saveRememberedDevices(next)
    }

    private fun sanitizeLoadedNode(cfg: ProxyConfig): ProxyConfig {
        val cleanedName = ProxyURLParser.decodeNodeNameEscapes(cfg.name)
        return if (cleanedName != cfg.name) cfg.copy(name = cleanedName) else cfg
    }

    private fun saveRememberedDevices(list: List<RememberedDevice>) {
        val arr = JSONArray()
        list.forEach { arr.put(it.toJson()) }
        prefs.edit().putString(StorageKeys.REMEMBERED_DEVICES, arr.toString()).apply()
    }

    companion object {
        fun extractDeviceSlug(urlString: String): String? {
            val match = DEVICE_SLUG_REGEX.find(urlString) ?: return null
            val slug = match.groupValues.getOrNull(1)?.trim() ?: ""
            return slug.ifEmpty { null }
        }
    }
}
