package top.pengyg.antiproxy.protocol

import org.json.JSONArray
import org.json.JSONObject
import java.net.URLDecoder
import java.util.Base64
import kotlin.math.roundToInt

const val LS_RPC_PREFIX = "/exa.language_server_pb.LanguageServerService/"

const val RPC_GET_STATUS = "${LS_RPC_PREFIX}GetStatus"
const val RPC_READ_PROJECTS = "${LS_RPC_PREFIX}ReadProjects"
const val RPC_LIST_PROJECTS = "${LS_RPC_PREFIX}ListProjects"
const val RPC_UPDATE_PROJECT = "${LS_RPC_PREFIX}UpdateProject"
const val RPC_DELETE_PROJECT = "${LS_RPC_PREFIX}DeleteProject"
const val RPC_GET_PERMISSION_SETTINGS = "${LS_RPC_PREFIX}GetPermissionSettings"
const val RPC_UPDATE_PERMISSION_SETTINGS = "${LS_RPC_PREFIX}UpdatePermissionSettings"
const val RPC_GET_USER_STATUS = "${LS_RPC_PREFIX}GetUserStatus"
const val RPC_GET_PROFILE_DATA = "${LS_RPC_PREFIX}GetProfileData"
const val RPC_RETRIEVE_USER_QUOTA_SUMMARY = "${LS_RPC_PREFIX}RetrieveUserQuotaSummary"
const val RPC_SUBSCRIBE_SUMMARIES = "${LS_RPC_PREFIX}JetboxSubscribeToSummaries"
const val RPC_SUBSCRIBE_STATE = "${LS_RPC_PREFIX}JetboxSubscribeToState"
const val RPC_JETBOX_WRITE_STATE = "${LS_RPC_PREFIX}JetboxWriteState"
const val RPC_STREAM_AGENT_STATE = "${LS_RPC_PREFIX}StreamAgentStateUpdates"
const val RPC_REQUEST_AGENT_PAGE = "${LS_RPC_PREFIX}RequestAgentStatePageUpdate"
const val RPC_GET_CASCADE_TRAJECTORY = "${LS_RPC_PREFIX}GetCascadeTrajectory"
const val RPC_START_CASCADE = "${LS_RPC_PREFIX}StartCascade"
const val RPC_SEND_USER_MESSAGE = "${LS_RPC_PREFIX}SendUserCascadeMessage"
const val RPC_CANCEL_CASCADE = "${LS_RPC_PREFIX}CancelCascadeInvocation"
const val RPC_HANDLE_INTERACTION = "${LS_RPC_PREFIX}HandleCascadeUserInteraction"
const val RPC_GET_TURN_DIFF = "${LS_RPC_PREFIX}GetTurnDiff"
const val RPC_SAVE_MEDIA = "${LS_RPC_PREFIX}SaveMediaAsArtifact"
const val RPC_UPDATE_CONVERSATION_ANNOTATIONS = "${LS_RPC_PREFIX}UpdateConversationAnnotations"
const val RPC_STAT_URI = "${LS_RPC_PREFIX}StatUri"
const val RPC_READ_FILE = "${LS_RPC_PREFIX}ReadFile"
const val RPC_GET_REVERT_PREVIEW = "${LS_RPC_PREFIX}GetRevertPreview"
const val RPC_REVERT_TO_STEP = "${LS_RPC_PREFIX}RevertToCascadeStep"
const val RPC_DELETE_QUEUED_STEP = "${LS_RPC_PREFIX}DeleteQueuedUserInputStep"

private const val TRAJECTORY_VERBOSITY_PROD_UI = 2
private val CHECKLIST_LINE_REGEX = Regex("^\\s*[-*]\\s+\\[([ >xX\\-!])\\]\\s+(.+?)\\s*$")
private val MODEL_EFFORT_PAREN_REGEX =
    Regex("^(.+?)\\s*\\((Minimal|Low|Medium|High|Extra High|Fast|Thinking|Reasoning)\\)\\s*$", RegexOption.IGNORE_CASE)
private val MODEL_EFFORT_SUFFIX_REGEX =
    Regex("^(.+?)\\s+(Minimal|Low|Medium|High|Extra High|Fast|Thinking|Reasoning)\\s*$", RegexOption.IGNORE_CASE)

/**
 * Antigravity LanguageServerService 核心 RPC 二进制 Protobuf 编解码器
 */
object AgentCodec {
    /**
     * 构造通用 Metadata 消息（exa.codeium_common_pb.Metadata）
     */
    fun encodeMetadata(sessionId: String = ""): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, "Antigravity")
        w.writeString(2, "2.40.0")
        w.writeString(4, "zh-CN")
        w.writeString(5, "android")
        w.writeString(7, "2.40.0")
        if (sessionId.isNotEmpty()) {
            w.writeString(10, sessionId)
        }
        w.writeString(12, "antigravity-remote")
        return w.toBytes()
    }

    fun encodeGetStatusRequest(): ByteArray {
        val w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        return w.toBytes()
    }

    data class ListProjectsDecoded(
        val projectIds: List<String> = emptyList(),
        val inlineProjects: List<RemoteProjectInfo> = emptyList()
    )

    fun encodeListProjectsRequest(): ByteArray = ByteArray(0)

    fun encodeReadProjectsRequest(ids: List<String> = emptyList()): ByteArray {
        val w = ProtoWriter()
        for (id in ids) {
            w.writeString(1, id)
        }
        return w.toBytes()
    }

    fun decodeListProjectsResponse(bytes: ByteArray): ListProjectsDecoded {
        val ids = mutableListOf<String>()
        val inline = mutableListOf<RemoteProjectInfo>()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                val raw = r.readBytes()
                if (raw.isEmpty()) continue
                if (looksLikeEncodedProjectMessage(raw)) {
                    val p = decodeProjectBytes(raw)
                    if (p.id.isNotEmpty() || p.name.isNotEmpty()) {
                        inline.add(p)
                        continue
                    }
                }
                val text = utf8Decode(raw).trim()
                if (text.isNotEmpty() && looksLikeReadableText(text)) {
                    ids.add(text)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ListProjectsDecoded(projectIds = ids.distinct(), inlineProjects = inline)
    }

    private fun looksLikeEncodedProjectMessage(raw: ByteArray): Boolean {
        if (raw.size < 4) return false
        val probe = ProtoReader(raw)
        var hasField1String = false
        var hasSubMessageField = false
        while (probe.hasMore()) {
            val tag = probe.readTag() ?: return false
            when (tag.fieldNumber) {
                1 -> {
                    if (tag.wireType != WIRE_LENGTH_DELIMITED) return false
                    val s = probe.readString()
                    if (s.isNotEmpty() && looksLikeReadableText(s)) {
                        hasField1String = true
                    }
                }
                2, 6, 9, 10, 11 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        hasSubMessageField = true
                    }
                    probe.skipField(tag.wireType)
                }
                else -> probe.skipField(tag.wireType)
            }
        }
        return hasField1String && hasSubMessageField
    }

    fun decodeReadProjectsResponse(bytes: ByteArray): List<RemoteProjectInfo> {
        val out = mutableListOf<RemoteProjectInfo>()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                out.add(decodeProjectBytes(r.readBytes()))
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    fun decodeProjectBytes(rawBytes: ByteArray): RemoteProjectInfo {
        var id = ""
        var name = ""
        var updatedAtSec = 0L
        var isWorkspaceOnly = false
        var archived = false
        var backendType = 0
        val folderUris = mutableListOf<String>()
        var grants = PermissionGrantsInfo()
        var settings = ProjectSettingsInfo()
        var rawGrantsWrapper = ByteArray(0)
        var rawSettings = ByteArray(0)

        val r = ProtoReader(rawBytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> id = r.readString()
                tag.fieldNumber == 2 -> name = r.readString()
                tag.fieldNumber == 6 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    folderUris.addAll(decodeProjectResources(r.readSubReader()))
                }
                tag.fieldNumber == 9 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    rawGrantsWrapper = r.readBytes()
                    grants = decodePermissionGrantsWrapper(rawGrantsWrapper)
                }
                tag.fieldNumber == 10 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    rawSettings = r.readBytes()
                    settings = decodeProjectSettings(rawSettings)
                }
                tag.fieldNumber == 11 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    updatedAtSec = decodeTimestampSec(r.readSubReader())
                }
                tag.fieldNumber == 12 -> isWorkspaceOnly = r.readBool()
                tag.fieldNumber == 13 -> archived = r.readBool()
                tag.fieldNumber == 14 -> backendType = r.readInt32()
                else -> r.skipField(tag.wireType)
            }
        }
        return RemoteProjectInfo(
            id = id,
            name = name,
            updatedAtSec = updatedAtSec,
            isWorkspaceOnly = isWorkspaceOnly,
            archived = archived,
            backendType = backendType,
            folderUris = folderUris.distinct(),
            permissionGrants = grants,
            settings = settings,
            rawProjectBytes = rawBytes,
            rawPermissionGrantsWrapperBytes = rawGrantsWrapper,
            rawSettingsBytes = rawSettings
        )
    }

    private fun decodeProjectResources(r: ProtoReader): List<String> {
        val uris = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                val resReader = r.readSubReader()
                while (resReader.hasMore()) {
                    val rt = resReader.readTag() ?: break
                    when {
                        rt.fieldNumber == 1 && rt.wireType == WIRE_LENGTH_DELIMITED -> {
                            val folder = resReader.readString().trim()
                            if (folder.isNotEmpty()) uris.add(folder)
                        }
                        (rt.fieldNumber == 2 || rt.fieldNumber == 3 || rt.fieldNumber == 4) &&
                            rt.wireType == WIRE_LENGTH_DELIMITED -> {
                            val extracted = extractReadableTextFromProto(resReader.readBytes(), 0)
                            if (extracted.isNotEmpty()) uris.add(extracted)
                        }
                        else -> resReader.skipField(rt.wireType)
                    }
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return uris
    }

    private fun decodePermissionGrantsWrapper(bytes: ByteArray): PermissionGrantsInfo {
        if (bytes.isEmpty()) return PermissionGrantsInfo()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                return decodePermissionGrantsConfig(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return PermissionGrantsInfo()
    }

    private fun decodeProjectSettings(bytes: ByteArray): ProjectSettingsInfo {
        if (bytes.isEmpty()) return ProjectSettingsInfo()
        var out = ProjectSettingsInfo()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> out = out.copy(fileAccessPolicy = r.readInt32())
                2 -> out = out.copy(internetPolicy = r.readInt32())
                3 -> out = out.copy(sandboxMode = r.readBool())
                4 -> out = out.copy(autoExecutionPolicy = r.readInt32())
                5 -> out = out.copy(artifactReviewMode = r.readInt32())
                7 -> out = out.copy(shellSetupScript = r.readString())
                8 -> out = out.copy(permissionPreset = r.readInt32())
                else -> r.skipField(tag.wireType)
            }
        }
        return out
    }

    fun encodeUpdateProjectRequest(
        project: RemoteProjectInfo,
        topLevelPatches: Map<Int, ByteArray?> = emptyMap(),
        settingsPatches: Map<Int, ByteArray?> = emptyMap(),
        updatedGrants: PermissionGrantsInfo? = null,
        rename: Boolean = false
    ): ByteArray {
        val patchedProjectBytes = buildPatchedProjectBytes(
            project = project,
            topLevelPatches = topLevelPatches,
            settingsPatches = settingsPatches,
            updatedGrants = updatedGrants
        )
        return ProtoWriter().apply {
            writeMessage(1, patchedProjectBytes, writeIfEmpty = true)
            if (rename) {
                writeBool(3, true)
            }
        }.toBytes()
    }

    fun buildPatchedProjectBytes(
        project: RemoteProjectInfo,
        topLevelPatches: Map<Int, ByteArray?> = emptyMap(),
        settingsPatches: Map<Int, ByteArray?> = emptyMap(),
        updatedGrants: PermissionGrantsInfo? = null
    ): ByteArray {
        val baseProjectBytes = if (project.rawProjectBytes.isNotEmpty()) {
            project.rawProjectBytes
        } else {
            ProtoWriter().apply {
                writeString(1, project.id)
                writeString(2, project.name)
            }.toBytes()
        }
        val mergedPatches = LinkedHashMap<Int, ByteArray?>()
        mergedPatches.putAll(topLevelPatches)
        if (settingsPatches.isNotEmpty()) {
            val nextSettings = patchProtoFields(project.rawSettingsBytes, settingsPatches)
            mergedPatches[10] = ProtoWriter().apply {
                writeMessage(10, nextSettings, writeIfEmpty = true)
            }.toBytes()
        }
        if (updatedGrants != null) {
            val grantsField = encodePermissionGrantsField(2, updatedGrants)
            val nextWrapper = patchProtoFields(
                project.rawPermissionGrantsWrapperBytes,
                mapOf(2 to grantsField)
            )
            mergedPatches[9] = ProtoWriter().apply {
                writeMessage(9, nextWrapper, writeIfEmpty = true)
            }.toBytes()
        }
        return patchProtoFields(baseProjectBytes, mergedPatches)
    }

    fun encodeDeleteProjectRequest(projectId: String): ByteArray =
        ProtoWriter().apply { writeString(1, projectId, writeIfEmpty = true) }.toBytes()

    fun encodeUpdatePermissionSettingsGrantsRequest(grants: PermissionGrantsInfo): ByteArray =
        ProtoWriter().apply {
            writeMessage(3, encodePermissionGrantsConfig(grants), writeIfEmpty = true)
        }.toBytes()

    fun decodePermissionGrantsConfig(r: ProtoReader): PermissionGrantsInfo {
        val allow = mutableListOf<String>()
        val deny = mutableListOf<String>()
        val ask = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> allow.add(r.readString())
                2 -> deny.add(r.readString())
                3 -> ask.add(r.readString())
                else -> r.skipField(tag.wireType)
            }
        }
        return PermissionGrantsInfo(allow = allow, deny = deny, ask = ask)
    }

    fun encodePermissionGrantsConfig(grants: PermissionGrantsInfo): ByteArray =
        ProtoWriter().apply {
            grants.allow.forEach { writeString(1, it) }
            grants.deny.forEach { writeString(2, it) }
            grants.ask.forEach { writeString(3, it) }
        }.toBytes()

    fun encodePermissionGrantsField(fieldNumber: Int, grants: PermissionGrantsInfo): ByteArray =
        ProtoWriter().apply {
            writeMessage(fieldNumber, encodePermissionGrantsConfig(grants), writeIfEmpty = true)
        }.toBytes()

    fun encodeGetUserStatusRequest(instanceId: String = ""): ByteArray {
        val w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        if (instanceId.isNotEmpty()) {
            w.writeString(2, instanceId)
        }
        return w.toBytes()
    }

    fun encodeRetrieveUserQuotaSummaryRequest(): ByteArray {
        val w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        return w.toBytes()
    }

    fun decodeRetrieveUserQuotaSummaryResponse(bytes: ByteArray): List<QuotaSummaryGroupInfo> {
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                return decodeQuotaSummaryPayload(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return emptyList()
    }

    private fun decodeQuotaSummaryPayload(r: ProtoReader): List<QuotaSummaryGroupInfo> {
        val looseBuckets = mutableListOf<QuotaSummaryBucketInfo>()
        val groups = mutableListOf<QuotaSummaryGroupInfo>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    looseBuckets.add(decodeQuotaSummaryBucket(r.readSubReader()))
                }
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    groups.add(decodeQuotaSummaryGroup(r.readSubReader()))
                }
                else -> r.skipField(tag.wireType)
            }
        }
        if (groups.isEmpty() && looseBuckets.isNotEmpty()) {
            groups.add(
                QuotaSummaryGroupInfo(
                    displayName = "模型配额",
                    description = "",
                    buckets = looseBuckets
                )
            )
        }
        return groups
    }

    private fun decodeQuotaSummaryGroup(r: ProtoReader): QuotaSummaryGroupInfo {
        val buckets = mutableListOf<QuotaSummaryBucketInfo>()
        var displayName = ""
        var description = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    buckets.add(decodeQuotaSummaryBucket(r.readSubReader()))
                }
                tag.fieldNumber == 2 -> displayName = r.readString()
                3 == tag.fieldNumber -> description = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return QuotaSummaryGroupInfo(
            displayName = displayName,
            description = description,
            buckets = buckets
        )
    }

    private fun decodeQuotaSummaryBucket(r: ProtoReader): QuotaSummaryBucketInfo {
        var bucketId = ""
        var displayName = ""
        var window = ""
        var remainingFraction: Float? = null
        var remainingAmount: Long? = null
        var resetTimeSec = 0L
        var description = ""
        var disabled = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> bucketId = r.readString()
                2 -> displayName = r.readString()
                3 -> window = r.readString()
                4 -> remainingFraction = r.readFloat()
                5 -> remainingAmount = r.readRawVarintLong()
                6 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        resetTimeSec = decodeTimestampSec(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                7 -> description = r.readString()
                8 -> disabled = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return QuotaSummaryBucketInfo(
            bucketId = bucketId,
            displayName = displayName,
            window = window,
            remainingFraction = remainingFraction,
            remainingAmount = remainingAmount,
            resetTimeSec = resetTimeSec,
            description = description,
            disabled = disabled
        )
    }

    fun decodeGetUserStatusResponse(bytes: ByteArray): UserStatusInfo {
        val info = UserStatusInfo()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                decodeUserStatusInto(r.readSubReader(), info)
            } else {
                r.skipField(tag.wireType)
            }
        }
        return info
    }

    fun decodeGetProfileDataResponse(bytes: ByteArray): String {
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1) {
                return r.readString().trim()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    private fun decodeUserStatusInto(r: ProtoReader, out: UserStatusInfo) {
        var defaultData: CascadeModelConfigDataParsed? = null
        var overrideData: CascadeModelConfigDataParsed? = null
        var g1Tier = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> out.isPro = r.readBool()
                3 -> out.name = r.readString()
                7 -> out.email = r.readString()
                12 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val pr = r.readSubReader()
                        while (pr.hasMore()) {
                            val pt = pr.readTag() ?: break
                            if (pt.fieldNumber == 2) {
                                out.planName = pr.readString()
                            } else {
                                pr.skipField(pt.wireType)
                            }
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                28 -> out.usedPromptCredits = r.readRawVarintLong()
                29 -> out.usedFlowCredits = r.readRawVarintLong()
                33 -> defaultData = decodeCascadeModelConfigData(r.readSubReader())
                35 -> g1Tier = r.readString()
                36 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        decodeUserTierInto(r.readSubReader(), out)
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                38 -> out.profilePictureUrl = r.readString()
                40 -> overrideData = decodeCascadeModelConfigData(r.readSubReader())
                else -> r.skipField(tag.wireType)
            }
        }
        if (out.tierName.isEmpty() && g1Tier.isNotEmpty()) {
            out.tierName = g1Tier
        }
        val activeModels = when {
            overrideData != null && overrideData.models.isNotEmpty() -> overrideData.models
            defaultData != null -> defaultData.models
            else -> emptyList()
        }
        val activeSorts = when {
            overrideData != null && overrideData.sorts.isNotEmpty() -> overrideData.sorts
            defaultData != null -> defaultData.sorts
            else -> emptyList()
        }
        val activeGrouped = when {
            overrideData != null && overrideData.groupedModels.isNotEmpty() -> overrideData.groupedModels
            defaultData != null -> defaultData.groupedModels
            else -> emptyList()
        }
        out.models = activeModels
        out.modelSorts = activeSorts
        out.groupedModels = activeGrouped
    }

    private fun decodeUserTierInto(r: ProtoReader, out: UserStatusInfo) {
        var tierName = ""
        var creditsSum = 0L
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 2 -> tierName = r.readString()
                tag.fieldNumber == 14 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val cr = r.readSubReader()
                    while (cr.hasMore()) {
                        val ct = cr.readTag() ?: break
                        if (ct.fieldNumber == 2) {
                            creditsSum += cr.readRawVarintLong().coerceAtLeast(0L)
                        } else {
                            cr.skipField(ct.wireType)
                        }
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        if (tierName.isNotEmpty()) out.tierName = tierName
        out.availableAiCredits = creditsSum
    }

    fun encodeJetboxSubscribeToStateRequest(): ByteArray = ByteArray(0)

    fun decodeJetboxSubscribeToStateResponse(bytes: ByteArray): JetboxStateSnapshot {
        var rawState = ByteArray(0)
        var rawAppState = ByteArray(0)
        var rawUserConfig = ByteArray(0)
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                when (tag.fieldNumber) {
                    1 -> rawState = r.readBytes()
                    2 -> rawAppState = r.readBytes()
                    3 -> rawUserConfig = r.readBytes()
                    else -> r.skipField(tag.wireType)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        var rawUserSettings = extractSubMessageBytes(rawUserConfig, targetField = 2)
        if (rawUserSettings.isEmpty() && rawState.isNotEmpty()) {
            rawUserSettings = extractSubMessageBytes(rawState, targetField = 2)
        }
        return JetboxStateSnapshot(
            rawStateBytes = rawState,
            rawAppStateBytes = rawAppState,
            rawUserConfigBytes = rawUserConfig,
            rawUserSettingsBytes = rawUserSettings,
            userSettings = decodeRemoteUserSettings(rawUserSettings)
        )
    }

    private fun extractSubMessageBytes(bytes: ByteArray, targetField: Int): ByteArray {
        if (bytes.isEmpty()) return ByteArray(0)
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == targetField && tag.wireType == WIRE_LENGTH_DELIMITED) {
                return r.readBytes()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ByteArray(0)
    }

    fun decodeRemoteUserSettings(bytes: ByteArray): RemoteUserSettings {
        if (bytes.isEmpty()) return RemoteUserSettings()
        var s = RemoteUserSettings()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> s = s.copy(autoExecutionPolicy = r.readInt32())
                3 -> s = s.copy(allowNonWorkspaceFiles = r.readBool())
                8, 19 -> s = s.copy(allowGitignoreFiles = r.readBool())
                9 -> s = s.copy(enableTerminalSandbox = r.readBool())
                11 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        s = s.copy(globalPermissionGrants = decodePermissionGrantsConfig(r.readSubReader()))
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                14 -> s = s.copy(sandboxAllowNetwork = r.readBool())
                18 -> s = s.copy(internetAccessPolicy = r.readInt32())
                20 -> s = s.copy(themeMode = r.readInt32())
                23 -> s = s.copy(browserJsExecutionPolicy = r.readInt32())
                28 -> s = s.copy(remoteControlEnabled = r.readBool())
                29 -> s = s.copy(useAiCredits = r.readBool())
                31 -> s = s.copy(conversationWidth = r.readInt32().takeIf { it > 0 } ?: 1)
                33 -> s = s.copy(remoteControlHostname = r.readString())
                34 -> s = s.copy(queuedMessageDeliveryStrategy = r.readInt32())
                37 -> s = s.copy(enableNotifications = r.readBool())
                39 -> s = s.copy(shellSetupScript = r.readString())
                40 -> s = s.copy(enableSounds = r.readBool())
                42 -> s = s.copy(cliRemoteControlHostname = r.readString())
                48 -> s = s.copy(terminalPlacement = r.readInt32().takeIf { it > 0 } ?: 1)
                49 -> s = s.copy(agentSoundVolume = r.readInt32().coerceIn(0, 100))
                54 -> s = s.copy(verboseConversationSteps = r.readBool())
                57 -> s = s.copy(contextUsageIndicatorEnabled = r.readBool())
                58 -> s = s.copy(artifactWidth = r.readInt32().takeIf { it > 0 } ?: 1)
                59 -> s = s.copy(contrastLevel = r.readInt32().takeIf { it > 0 } ?: 1)
                67 -> s = s.copy(guidedModelSelection = r.readBool())
                70 -> s = s.copy(nativeMemoryEnabled = r.readBool())
                else -> r.skipField(tag.wireType)
            }
        }
        return s
    }

    fun encodeJetboxWriteUserSettingsRequest(
        snapshot: JetboxStateSnapshot,
        settingsFieldPatches: Map<Int, ByteArray?>
    ): ByteArray {
        val patchedSettings = patchProtoFields(snapshot.rawUserSettingsBytes, settingsFieldPatches)
        val userSettingsFieldEntry = ProtoWriter().apply {
            writeMessage(2, patchedSettings, writeIfEmpty = true)
        }.toBytes()
        val patchedUserConfig = patchProtoFields(
            snapshot.rawUserConfigBytes,
            mapOf(2 to userSettingsFieldEntry)
        )
        return ProtoWriter().apply {
            if (snapshot.rawStateBytes.isNotEmpty()) {
                writeMessage(1, snapshot.rawStateBytes, writeIfEmpty = true)
            }
            if (snapshot.rawAppStateBytes.isNotEmpty()) {
                writeMessage(2, snapshot.rawAppStateBytes, writeIfEmpty = true)
            }
            writeMessage(3, patchedUserConfig, writeIfEmpty = true)
        }.toBytes()
    }

    fun encodeProtoInt32Field(fieldNumber: Int, value: Int, writeIfZero: Boolean = true): ByteArray =
        ProtoWriter().apply { writeInt32(fieldNumber, value, writeIfZero = writeIfZero) }.toBytes()

    fun encodeProtoBoolField(fieldNumber: Int, value: Boolean): ByteArray =
        ProtoWriter().apply { writeBool(fieldNumber, value, writeIfFalse = true) }.toBytes()

    fun encodeProtoStringField(fieldNumber: Int, value: String): ByteArray =
        ProtoWriter().apply { writeString(fieldNumber, value, writeIfEmpty = true) }.toBytes()

    private fun decodeCascadeModelConfigData(r: ProtoReader): CascadeModelConfigDataParsed {
        val parsed = CascadeModelConfigDataParsed()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val model = decodeClientModelConfig(r.readSubReader())
                    if (model.label.isNotEmpty()) {
                        parsed.models.add(model)
                    }
                }
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val sort = decodeClientModelSort(r.readSubReader())
                    if (sort.groups.isNotEmpty()) {
                        parsed.sorts.add(sort)
                    }
                }
                tag.fieldNumber == 7 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    decodeGroupedModelEntry(r.readSubReader())?.let { parsed.groupedModels.add(it) }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return parsed
    }

    private fun decodeClientModelSort(r: ProtoReader): ModelSortSection {
        var name = ""
        val groups = mutableListOf<ModelSortGroup>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> name = r.readString()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val grp = decodeClientModelGroup(r.readSubReader())
                        if (grp.modelLabels.isNotEmpty()) {
                            groups.add(grp)
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return ModelSortSection(name = name, groups = groups)
    }

    private fun decodeClientModelGroup(r: ProtoReader): ModelSortGroup {
        var groupName = ""
        val labels = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> groupName = r.readString()
                2 -> {
                    val lbl = r.readString()
                    if (lbl.isNotEmpty()) labels.add(lbl)
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return ModelSortGroup(groupName = groupName, modelLabels = labels)
    }

    private fun decodeGroupedModelEntry(r: ProtoReader): ModelVariantGroup? {
        var key = ""
        var valueReader: ProtoReader? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> key = r.readString()
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    valueReader = r.readSubReader()
                else -> r.skipField(tag.wireType)
            }
        }
        if (key.isEmpty() || valueReader == null) return null
        return decodeModelVariantList(key, valueReader)
    }

    private fun decodeModelVariantList(groupKey: String, r: ProtoReader): ModelVariantGroup {
        var displayName = ""
        val levels = mutableListOf<ThinkingLevelOption>()
        var defaultSuffix = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> displayName = r.readString()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        levels.add(decodeSupportedThinkingLevel(r.readSubReader()))
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                3 -> defaultSuffix = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return ModelVariantGroup(
            groupKey = groupKey,
            displayName = displayName,
            defaultThinkingSuffix = defaultSuffix,
            thinkingLevels = levels
        )
    }

    private fun decodeSupportedThinkingLevel(r: ProtoReader): ThinkingLevelOption {
        var suffix = ""
        var displayName = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> suffix = r.readString()
                2 -> displayName = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return ThinkingLevelOption(suffix = suffix, displayName = displayName.ifEmpty { suffix })
    }

    private data class DecodedQuotaInfo(
        val remainingFraction: Float,
        val resetTimeSec: Long
    )

    private fun decodeClientModelConfig(r: ProtoReader): RemoteModelOption {
        var label = ""
        var modelId = ""
        var modelEnum = 0
        var aliasEnum = 0
        var disabled = false
        var isRecommended = false
        var supportsImages = true
        var isPremium = false
        var provider = 0
        var hasQuotaInfo = false
        var remainingFraction = 1f
        var quotaResetTimeSec = 0L
        var description = ""
        var tagTitle = ""
        var tagDescription = ""
        val ctxOptions = mutableListOf<ContextWindowSpec>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> label = r.readString()
                2 -> {
                    val pair = decodeModelOrAlias(r.readSubReader())
                    modelEnum = pair.first
                    aliasEnum = pair.second
                }
                4 -> disabled = r.readBool()
                5 -> supportsImages = r.readBool()
                7 -> isPremium = r.readBool()
                10 -> provider = r.readInt32()
                11 -> isRecommended = r.readBool()
                14 -> description = r.readString()
                15 -> {
                    hasQuotaInfo = true
                    val q = decodeQuotaInfo(r.readSubReader())
                    remainingFraction = q.remainingFraction
                    quotaResetTimeSec = q.resetTimeSec
                }
                16 -> tagTitle = r.readString()
                17 -> tagDescription = r.readString()
                21 -> modelId = r.readString()
                22 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val cw = decodeContextWindowOption(r.readSubReader())
                        if (cw.name.isNotEmpty()) ctxOptions.add(cw)
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return RemoteModelOption(
            label = label,
            modelId = modelId,
            modelEnum = modelEnum,
            aliasEnum = aliasEnum,
            disabled = disabled,
            isRecommended = isRecommended,
            supportsImages = supportsImages,
            remainingFraction = remainingFraction,
            description = description,
            tagTitle = tagTitle,
            tagDescription = tagDescription,
            contextWindowOptions = ctxOptions,
            isPremium = isPremium,
            provider = provider,
            hasQuotaInfo = hasQuotaInfo,
            quotaResetTimeSec = quotaResetTimeSec
        )
    }

    private fun decodeContextWindowOption(r: ProtoReader): ContextWindowSpec {
        var name = ""
        var desc = ""
        var expensive = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> name = r.readString()
                2 -> desc = r.readString()
                3 -> expensive = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return ContextWindowSpec(name = name, description = desc, expensive = expensive)
    }

    private fun decodeModelOrAlias(r: ProtoReader): Pair<Int, Int> {
        var modelEnum = 0
        var aliasEnum = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> modelEnum = r.readInt32()
                2 -> aliasEnum = r.readInt32()
                else -> r.skipField(tag.wireType)
            }
        }
        return modelEnum to aliasEnum
    }

    private fun decodeQuotaInfo(r: ProtoReader): DecodedQuotaInfo {
        // Proto3 float 省略 0 值传输，默认必须为 0f 而非 1f，避免配额耗尽被误判为 100%
        var frac = 0f
        var resetSec = 0L
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> frac = r.readFloat()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        resetSec = decodeTimestampSec(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return DecodedQuotaInfo(remainingFraction = frac, resetTimeSec = resetSec)
    }

    /**
     * 按 Antigravity 官方 grouped_models + client_model_sorts 聚合成一/二级模型家族目录
     */
    fun buildModelFamilyCatalog(
        models: List<RemoteModelOption>,
        sorts: List<ModelSortSection>,
        groupedModels: List<ModelVariantGroup>
    ): List<ModelFamilyItem> {
        val enabled = models.filter { !it.disabled }
        if (enabled.isEmpty()) return emptyList()

        val labelToGroup = LinkedHashMap<String, String>()
        val orderedLabels = mutableListOf<String>()
        for (sort in sorts) {
            for (grp in sort.groups) {
                for (lbl in grp.modelLabels) {
                    if (!labelToGroup.containsKey(lbl)) {
                        labelToGroup[lbl] = grp.groupName
                        orderedLabels.add(lbl)
                    }
                }
            }
        }

        val optionByModelId = LinkedHashMap<String, RemoteModelOption>()
        for (opt in enabled) {
            if (opt.modelId.isNotEmpty()) {
                optionByModelId[opt.modelId.lowercase()] = opt
            }
        }

        // 1. 优先通过后端 grouped_models 将同家族多个思考档位聚合为二级选项
        val labelToFamily = LinkedHashMap<String, ModelFamilyItem>()
        val consumedLabels = HashSet<String>()

        for (vg in groupedModels) {
            val choices = mutableListOf<ModelVariantChoice>()
            var defaultOpt: RemoteModelOption? = null
            for (lvl in vg.thinkingLevels) {
                val candidateKeyA = if (lvl.suffix.isEmpty()) vg.groupKey else "${vg.groupKey}-${lvl.suffix}"
                val candidateKeyB = if (lvl.suffix.isEmpty()) vg.groupKey else "${vg.groupKey}_${lvl.suffix}"
                val matched = optionByModelId[candidateKeyA.lowercase()]
                    ?: optionByModelId[candidateKeyB.lowercase()]
                    ?: optionByModelId[vg.groupKey.lowercase()]?.takeIf { vg.thinkingLevels.size == 1 }
                if (matched != null && choices.none { it.option.label == matched.label }) {
                    choices.add(
                        ModelVariantChoice(
                            effortKey = lvl.suffix,
                            effortLabel = lvl.displayName.ifEmpty { lvl.suffix },
                            option = matched
                        )
                    )
                    if (lvl.suffix == vg.defaultThinkingSuffix || (defaultOpt == null && matched.isRecommended)) {
                        defaultOpt = matched
                    }
                }
            }
            if (choices.isNotEmpty()) {
                val fallbackDefault = defaultOpt
                    ?: choices.firstOrNull { it.effortKey.equals("medium", ignoreCase = true) }?.option
                    ?: choices.first().option
                val groupName = choices.firstNotNullOfOrNull { labelToGroup[it.option.label] } ?: "推荐模型"
                val family = ModelFamilyItem(
                    familyKey = vg.groupKey,
                    displayName = vg.displayName.ifEmpty { stripEffortFromLabel(fallbackDefault.label) },
                    groupName = groupName,
                    defaultOption = fallbackDefault,
                    variants = choices
                )
                for (c in choices) {
                    labelToFamily[c.option.label] = family
                    consumedLabels.add(c.option.label)
                }
            }
        }

        // 2. 对未被 grouped_models 覆盖的选项，按 label 后缀（如 "(High)" / "High"）二次聚合
        val fallbackGroups = LinkedHashMap<String, MutableList<Pair<String, RemoteModelOption>>>()
        for (opt in enabled) {
            if (consumedLabels.contains(opt.label)) continue
            val (baseName, effortName) = extractBaseAndEffort(opt.label)
            fallbackGroups.getOrPut(baseName) { mutableListOf() }.add(effortName to opt)
        }
        for ((baseName, pairList) in fallbackGroups) {
            if (pairList.size >= 2) {
                val choices = pairList.map { (effort, opt) ->
                    ModelVariantChoice(
                        effortKey = effort.lowercase(),
                        effortLabel = effort.ifEmpty { "默认" },
                        option = opt
                    )
                }
                val defaultOpt = choices.firstOrNull { it.option.isRecommended }?.option
                    ?: choices.firstOrNull { it.effortKey.equals("medium", ignoreCase = true) }?.option
                    ?: choices.first().option
                val groupName = choices.firstNotNullOfOrNull { labelToGroup[it.option.label] } ?: "全部模型"
                val family = ModelFamilyItem(
                    familyKey = "fallback_${baseName.lowercase()}",
                    displayName = baseName,
                    groupName = groupName,
                    defaultOption = defaultOpt,
                    variants = choices
                )
                for (c in choices) {
                    labelToFamily[c.option.label] = family
                    consumedLabels.add(c.option.label)
                }
            } else {
                val singleOpt = pairList.first().second
                val groupName = labelToGroup[singleOpt.label] ?: "全部模型"
                val family = ModelFamilyItem(
                    familyKey = singleOpt.modelId.ifEmpty { singleOpt.label },
                    displayName = singleOpt.label,
                    groupName = groupName,
                    defaultOption = singleOpt,
                    variants = listOf(
                        ModelVariantChoice(effortKey = "", effortLabel = "标准", option = singleOpt)
                    )
                )
                labelToFamily[singleOpt.label] = family
            }
        }

        // 3. 按服务端 sorts 顺序输出去重后的家族列表
        val optionByLabel = enabled.associateBy { it.label }
        val result = mutableListOf<ModelFamilyItem>()
        val emittedFamilies = HashSet<String>()

        for (lbl in orderedLabels) {
            if (!optionByLabel.containsKey(lbl)) continue
            val fam = labelToFamily[lbl] ?: continue
            if (emittedFamilies.add(fam.familyKey)) {
                result.add(fam)
            }
        }
        for (opt in enabled) {
            val fam = labelToFamily[opt.label] ?: continue
            if (emittedFamilies.add(fam.familyKey)) {
                result.add(fam)
            }
        }
        return result
    }

    private fun extractBaseAndEffort(label: String): Pair<String, String> {
        val m1 = MODEL_EFFORT_PAREN_REGEX.find(label.trim())
        if (m1 != null) {
            return m1.groupValues[1].trim() to m1.groupValues[2].trim()
        }
        val m2 = MODEL_EFFORT_SUFFIX_REGEX.find(label.trim())
        if (m2 != null) {
            return m2.groupValues[1].trim() to m2.groupValues[2].trim()
        }
        return label.trim() to ""
    }

    private fun stripEffortFromLabel(label: String): String = extractBaseAndEffort(label).first

    fun isCoordinatorModel(opt: RemoteModelOption): Boolean =
        opt.modelId.equals("gemini-pro-coordinator", ignoreCase = true)

    fun isOrchestratorModel(opt: RemoteModelOption): Boolean {
        val mid = opt.modelId.trim().lowercase()
        if (mid == "gemini-pro-coordinator" ||
            mid == "gemini-pro-orchestrator" ||
            mid.startsWith("gemini-pro-orchestrator-")
        ) {
            return true
        }
        return opt.label.trim().startsWith("Orchestrator", ignoreCase = true)
    }

    /**
     * 解析单个模型的有效剩余额度比例与重置时间戳（秒）：
     * 1. 优先匹配 RetrieveUserQuotaSummary 返回的聚合配额桶（含精确匹配与同家族共享池匹配）
     * 2. 次选回退到 ClientModelConfig.quotaInfo（遵守 Proto3 0 值与重置时间规则，完整保留 100% 与有效 0%）
     */
    fun resolveEffectiveQuota(
        opt: RemoteModelOption,
        quotaGroups: List<QuotaSummaryGroupInfo>,
        nowMs: Long = System.currentTimeMillis()
    ): Pair<Float?, Long> {
        fun evalBucket(b: QuotaSummaryBucketInfo): Pair<Float, Long> {
            if (b.resetTimeSec > 0L && b.resetTimeSec * 1000L <= nowMs) {
                return 1f to 0L
            }
            return (b.remainingFraction ?: 1f).coerceIn(0f, 1f) to b.resetTimeSec
        }

        val activeBuckets = mutableListOf<Pair<String, QuotaSummaryBucketInfo>>()
        for (grp in quotaGroups) {
            for (b in grp.buckets) {
                if (!b.disabled && b.remainingFraction != null) {
                    activeBuckets.add(grp.displayName to b)
                }
            }
        }

        if (activeBuckets.isNotEmpty()) {
            val baseLabel = extractBaseAndEffort(opt.label).first
            val candidateKeys = listOf(opt.label, baseLabel, opt.modelId)
                .map { it.trim().lowercase() }
                .filter { it.isNotEmpty() }
                .toSet()

            val exactMatched = activeBuckets.filter { (grpName, b) ->
                val names = listOf(grpName, b.displayName, b.bucketId)
                    .map { it.trim().lowercase() }
                    .filter { it.isNotEmpty() }
                names.any { it in candidateKeys }
            }
            if (exactMatched.isNotEmpty()) {
                return exactMatched
                    .map { evalBucket(it.second) }
                    .minByOrNull { it.first }!!
            }

            // 同家族共享池模糊匹配（如服务端将 Claude 配额汇总在 "Claude" 组下）
            val modelText = "${opt.label} ${opt.modelId}".lowercase()
            val fuzzyMatched = activeBuckets.filter { (grpName, b) ->
                val target = "${grpName} ${b.displayName} ${b.bucketId}".lowercase()
                when {
                    modelText.contains("claude") -> {
                        if (!target.contains("claude")) return@filter false
                        val subTokens = listOf("opus", "sonnet", "haiku")
                        val targetSubs = subTokens.filter { target.contains(it) }
                        if (targetSubs.isEmpty()) true else targetSubs.any { modelText.contains(it) }
                    }
                    modelText.contains("orchestrator") -> {
                        target.contains("orchestrator") ||
                            (target.contains("gemini") && (target.contains("pro") || target.contains("neon")))
                    }
                    modelText.contains("gemini") -> {
                        if (!target.contains("gemini")) return@filter false
                        val subTokens = listOf("neon", "carbon", "hydrogen", "argon", "flash", "pro")
                        val modelSubs = subTokens.filter { modelText.contains(it) }
                        val targetSubs = subTokens.filter { target.contains(it) }
                        if (targetSubs.isEmpty()) true else modelSubs.any { it in targetSubs }
                    }
                    modelText.contains("gpt") -> target.contains("gpt") || target.contains("openai")
                    else -> false
                }
            }
            if (fuzzyMatched.isNotEmpty()) {
                return fuzzyMatched
                    .map { evalBucket(it.second) }
                    .minByOrNull { it.first }!!
            }
        }

        // 回退至 ClientModelConfig.quotaInfo
        if (!opt.hasQuotaInfo) return null to 0L
        if (opt.remainingFraction <= 0f && opt.quotaResetTimeSec <= 0L) return null to 0L
        if (opt.quotaResetTimeSec > 0L && opt.quotaResetTimeSec * 1000L <= nowMs) {
            return 1f to 0L
        }
        return opt.remainingFraction.coerceIn(0f, 1f) to opt.quotaResetTimeSec
    }

    /**
     * 按 Antigravity 官方多级结构（Orchestrator 3 级规划菜单 + 模型家族思考深度 + 上下文窗口多级）构建通用模型树
     */
    fun buildModelMenuTree(
        models: List<RemoteModelOption>,
        sorts: List<ModelSortSection>,
        groupedModels: List<ModelVariantGroup>,
        quotaGroups: List<QuotaSummaryGroupInfo> = emptyList(),
        nowMs: Long = System.currentTimeMillis()
    ): List<ModelMenuNode> {
        val enabled = models.filter { !it.disabled }
        if (enabled.isEmpty()) return emptyList()

        // 计算推荐主分组顺序，过滤掉只属于内部排序的重复分节
        val primarySortLabels = LinkedHashMap<String, String>()
        val preferredSort = sorts.firstOrNull { it.name.equals("recommended", ignoreCase = true) }
        val activeSorts = if (preferredSort != null) listOf(preferredSort) else sorts
        for (sort in activeSorts) {
            val firstGroupOnly = if (sort === preferredSort && sort.groups.isNotEmpty()) {
                listOf(sort.groups.first())
            } else {
                sort.groups
            }
            for (grp in firstGroupOnly) {
                for (lbl in grp.modelLabels) {
                    if (!primarySortLabels.containsKey(lbl)) {
                        primarySortLabels[lbl] = grp.groupName
                    }
                }
            }
        }

        val orchestratorOpts = enabled.filter { isOrchestratorModel(it) }
        val regularOpts = enabled.filterNot { isOrchestratorModel(it) }
        val regularFamilies = buildModelFamilyCatalog(regularOpts, sorts, groupedModels)

        fun buildContextChildrenOrLeaf(
            nodeKey: String,
            title: String,
            subtitle: String,
            badgeText: String,
            badgeDescription: String,
            groupName: String,
            option: RemoteModelOption,
            displayPath: List<String>,
            compactBadge: String,
            isOrchestrator: Boolean,
            orchestratorPlanner: RemoteModelOption?,
            orchestratorExecutor: RemoteModelOption?
        ): ModelMenuNode {
            val (qFrac, qReset) = resolveEffectiveQuota(orchestratorPlanner ?: option, quotaGroups, nowMs)
            val baseSelection = ModelSelection(
                primaryModel = option,
                displayPath = displayPath,
                compactBadge = compactBadge,
                isOrchestrator = isOrchestrator,
                orchestratorPlanner = orchestratorPlanner,
                orchestratorExecutor = orchestratorExecutor,
                contextWindowName = ""
            )
            val cwOpts = option.contextWindowOptions
            if (cwOpts.isEmpty()) {
                return ModelMenuNode.Leaf(
                    nodeKey = nodeKey,
                    title = title,
                    subtitle = subtitle,
                    badgeText = badgeText,
                    badgeDescription = badgeDescription,
                    quotaFraction = qFrac,
                    quotaResetTimeSec = qReset,
                    groupName = groupName,
                    selection = baseSelection
                )
            }
            val cwChildren = buildList {
                add(
                    ModelMenuNode.Leaf(
                        nodeKey = "${nodeKey}__cw_default",
                        title = "默认窗口",
                        subtitle = "使用服务端默认上下文窗口",
                        quotaFraction = qFrac,
                        quotaResetTimeSec = qReset,
                        groupName = groupName,
                        selection = baseSelection
                    )
                )
                cwOpts.forEach { cw ->
                    add(
                        ModelMenuNode.Leaf(
                            nodeKey = "${nodeKey}__cw_${cw.name}",
                            title = cw.name,
                            subtitle = cw.description,
                            badgeText = if (cw.expensive) "高消耗" else "",
                            quotaFraction = qFrac,
                            quotaResetTimeSec = qReset,
                            groupName = groupName,
                            selection = baseSelection.copy(
                                displayPath = displayPath + cw.name,
                                compactBadge = "$compactBadge · ${cw.name}",
                                contextWindowName = cw.name
                            )
                        )
                    )
                }
            }
            return ModelMenuNode.Branch(
                nodeKey = nodeKey,
                title = title,
                subtitle = subtitle,
                badgeText = badgeText,
                badgeDescription = badgeDescription,
                quotaFraction = qFrac,
                quotaResetTimeSec = qReset,
                groupName = groupName,
                childSectionTitle = "上下文窗口",
                childLayout = ModelChildLayout.CHIPS,
                children = cwChildren,
                defaultSelection = baseSelection
            )
        }

        fun buildFamilyNode(family: ModelFamilyItem): ModelMenuNode {
            val hasMultipleEfforts = family.variants.size >= 2
            val anyContextWindows = family.variants.any { it.option.contextWindowOptions.isNotEmpty() }
            if (!hasMultipleEfforts) {
                val opt = family.defaultOption
                val grp = primarySortLabels[opt.label] ?: family.groupName.ifEmpty { "可用模型" }
                return buildContextChildrenOrLeaf(
                    nodeKey = "reg_${family.familyKey}",
                    title = family.displayName,
                    subtitle = opt.description,
                    badgeText = opt.tagTitle,
                    badgeDescription = opt.tagDescription,
                    groupName = grp,
                    option = opt,
                    displayPath = listOf(family.displayName),
                    compactBadge = family.displayName,
                    isOrchestrator = false,
                    orchestratorPlanner = null,
                    orchestratorExecutor = null
                )
            }

            val effortNodes = family.variants.map { variant ->
                val effLabel = variant.effortLabel.ifEmpty { "标准" }
                buildContextChildrenOrLeaf(
                    nodeKey = "reg_${family.familyKey}_${variant.effortKey.ifEmpty { effLabel }}",
                    title = effLabel,
                    subtitle = variant.option.description,
                    badgeText = variant.option.tagTitle,
                    badgeDescription = variant.option.tagDescription,
                    groupName = family.groupName,
                    option = variant.option,
                    displayPath = listOf(family.displayName, effLabel),
                    compactBadge = "${family.displayName} · $effLabel",
                    isOrchestrator = false,
                    orchestratorPlanner = null,
                    orchestratorExecutor = null
                )
            }
            val defChoice = family.variants.firstOrNull { it.option.label == family.defaultOption.label } ?: family.variants.first()
            val defEff = defChoice.effortLabel.ifEmpty { "标准" }
            val defSel = ModelSelection(
                primaryModel = defChoice.option,
                displayPath = listOf(family.displayName, defEff),
                compactBadge = "${family.displayName} · $defEff"
            )
            val repBadgeOpt = family.variants.firstOrNull { it.option.tagTitle.isNotEmpty() }?.option ?: family.defaultOption
            val grp = family.variants.firstNotNullOfOrNull { primarySortLabels[it.option.label] }
                ?: family.groupName.ifEmpty { "推荐模型" }
            val (defQuotaFrac, defQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups, nowMs)

            return ModelMenuNode.Branch(
                nodeKey = "reg_fam_${family.familyKey}",
                title = family.displayName,
                subtitle = family.defaultOption.description,
                badgeText = repBadgeOpt.tagTitle,
                badgeDescription = repBadgeOpt.tagDescription,
                quotaFraction = defQuotaFrac,
                quotaResetTimeSec = defQuotaReset,
                groupName = grp,
                childSectionTitle = "思考深度",
                childLayout = if (anyContextWindows) ModelChildLayout.LIST else ModelChildLayout.CHIPS,
                children = effortNodes,
                defaultSelection = defSel
            )
        }

        val regularNodesByFamily = LinkedHashMap<String, ModelMenuNode>()
        for (fam in regularFamilies) {
            regularNodesByFamily[fam.familyKey] = buildFamilyNode(fam)
        }

        // 若服务端存在 Orchestrator 条目，全部收敛为唯一的 1 级 Orchestrator 多级树节点
        var orchestratorRootNode: ModelMenuNode.Branch? = null
        var orchestratorSortRank = Int.MAX_VALUE
        var orchestratorGroupName = "推荐模型"

        if (orchestratorOpts.isNotEmpty()) {
            val keptOrch = orchestratorOpts.firstOrNull { isCoordinatorModel(it) } ?: orchestratorOpts.first()
            val orderedLabelsList = primarySortLabels.keys.toList()
            for (opt in orchestratorOpts) {
                val idx = orderedLabelsList.indexOf(opt.label)
                if (idx >= 0 && idx < orchestratorSortRank) {
                    orchestratorSortRank = idx
                }
                primarySortLabels[opt.label]?.let { orchestratorGroupName = it }
            }

            // 解析每个服务端 Orchestrator 条目的子名称/思考后缀，判断是否为直下发全量叶子变体
            val orchDirectFamilies = buildOrchestratorDirectFamilies(orchestratorOpts)
            val defaultExecutor = pickDefaultOrchestratorExecutor(regularFamilies)
            val orchChildren = mutableListOf<ModelMenuNode>()

            if (isCoordinatorModel(keptOrch) || (orchDirectFamilies.size <= 1 && regularFamilies.isNotEmpty())) {
                val (keptFrac, keptReset) = resolveEffectiveQuota(keptOrch, quotaGroups, nowMs)
                val defSel = ModelSelection(
                    primaryModel = keptOrch,
                    displayPath = listOf("Orchestrator", "默认"),
                    compactBadge = "Orchestrator · 默认",
                    isOrchestrator = true,
                    orchestratorPlanner = null,
                    orchestratorExecutor = null
                )
                orchChildren.add(
                    ModelMenuNode.Leaf(
                        nodeKey = "orch_default",
                        title = "默认 (Gemini Pro)",
                        subtitle = "由服务端协调器自动指派规划与执行模型",
                        badgeText = if (keptOrch.tagTitle.isNotEmpty()) keptOrch.tagTitle else "推荐",
                        quotaFraction = keptFrac,
                        quotaResetTimeSec = keptReset,
                        groupName = orchestratorGroupName,
                        selection = defSel
                    )
                )
            }

            val hasDirectMultiLevel = orchDirectFamilies.any { it.variants.size >= 2 }
            if (hasDirectMultiLevel) {
                for (df in orchDirectFamilies) {
                    if (df.variants.size >= 2) {
                        val subLeaves = df.variants.map { v ->
                            val effLabel = v.effortLabel.ifEmpty { "标准" }
                            val badge = "Orchestrator · ${df.displayName} $effLabel"
                            buildContextChildrenOrLeaf(
                                nodeKey = "orch_dir_${df.familyKey}_${v.effortKey.ifEmpty { effLabel }}",
                                title = effLabel,
                                subtitle = v.option.description,
                                badgeText = v.option.tagTitle,
                                badgeDescription = v.option.tagDescription,
                                groupName = orchestratorGroupName,
                                option = v.option,
                                displayPath = listOf("Orchestrator", df.displayName, effLabel),
                                compactBadge = badge,
                                isOrchestrator = true,
                                orchestratorPlanner = null,
                                orchestratorExecutor = null
                            )
                        }
                        val defChoice = df.variants.firstOrNull { it.option.label == df.defaultOption.label } ?: df.variants.first()
                        val defEff = defChoice.effortLabel.ifEmpty { "标准" }
                        val (dfQuotaFrac, dfQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups, nowMs)
                        orchChildren.add(
                            ModelMenuNode.Branch(
                                nodeKey = "orch_dir_fam_${df.familyKey}",
                                title = df.displayName,
                                subtitle = df.defaultOption.description,
                                badgeText = df.defaultOption.tagTitle,
                                badgeDescription = df.defaultOption.tagDescription,
                                quotaFraction = dfQuotaFrac,
                                quotaResetTimeSec = dfQuotaReset,
                                groupName = orchestratorGroupName,
                                childSectionTitle = "思考深度",
                                childLayout = if (df.variants.any { it.option.contextWindowOptions.isNotEmpty() }) {
                                    ModelChildLayout.LIST
                                } else {
                                    ModelChildLayout.CHIPS
                                },
                                children = subLeaves,
                                defaultSelection = ModelSelection(
                                    primaryModel = defChoice.option,
                                    displayPath = listOf("Orchestrator", df.displayName, defEff),
                                    compactBadge = "Orchestrator · ${df.displayName} $defEff",
                                    isOrchestrator = true
                                )
                            )
                        )
                    } else {
                        val opt = df.defaultOption
                        orchChildren.add(
                            buildContextChildrenOrLeaf(
                                nodeKey = "orch_dir_${df.familyKey}",
                                title = df.displayName,
                                subtitle = opt.description,
                                badgeText = opt.tagTitle,
                                badgeDescription = opt.tagDescription,
                                groupName = orchestratorGroupName,
                                option = opt,
                                displayPath = listOf("Orchestrator", df.displayName),
                                compactBadge = "Orchestrator · ${df.displayName}",
                                isOrchestrator = true,
                                orchestratorPlanner = null,
                                orchestratorExecutor = null
                            )
                        )
                    }
                }
            } else if (regularFamilies.isNotEmpty()) {
                // 对齐官方 aBc / SU / bBc 3 级机制：Orchestrator -> 主力规划模型家族 -> 思考深度（自动配套 PlanExecuteConfig）
                val plannerFamilies = regularFamilies.filter { isPlannerCandidateFamily(it) }.ifEmpty { regularFamilies }
                for (rf in plannerFamilies) {
                    val matchingOrchPrimary = orchestratorOpts.firstOrNull {
                        it.label.contains(rf.displayName, ignoreCase = true)
                    } ?: keptOrch
                    if (rf.variants.size >= 2) {
                        val subLeaves = rf.variants.map { v ->
                            val effLabel = v.effortLabel.ifEmpty { "标准" }
                            val badge = "Orchestrator · ${rf.displayName} $effLabel"
                            buildContextChildrenOrLeaf(
                                nodeKey = "orch_plan_${rf.familyKey}_${v.effortKey.ifEmpty { effLabel }}",
                                title = effLabel,
                                subtitle = v.option.description,
                                badgeText = v.option.tagTitle,
                                badgeDescription = v.option.tagDescription,
                                groupName = orchestratorGroupName,
                                option = v.option,
                                displayPath = listOf("Orchestrator", rf.displayName, effLabel),
                                compactBadge = badge,
                                isOrchestrator = true,
                                orchestratorPlanner = v.option,
                                orchestratorExecutor = defaultExecutor
                            ).let { childNode ->
                                if (childNode is ModelMenuNode.Leaf) {
                                    childNode.copy(selection = childNode.selection.copy(primaryModel = matchingOrchPrimary))
                                } else {
                                    childNode
                                }
                            }
                        }
                        val defChoice = rf.variants.firstOrNull { it.option.label == rf.defaultOption.label } ?: rf.variants.first()
                        val defEff = defChoice.effortLabel.ifEmpty { "标准" }
                        val (rfQuotaFrac, rfQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups, nowMs)
                        orchChildren.add(
                            ModelMenuNode.Branch(
                                nodeKey = "orch_plan_fam_${rf.familyKey}",
                                title = rf.displayName,
                                subtitle = rf.defaultOption.description,
                                badgeText = rf.variants.firstOrNull { it.option.tagTitle.isNotEmpty() }?.option?.tagTitle.orEmpty(),
                                quotaFraction = rfQuotaFrac,
                                quotaResetTimeSec = rfQuotaReset,
                                groupName = orchestratorGroupName,
                                childSectionTitle = "思考深度",
                                childLayout = if (rf.variants.any { it.option.contextWindowOptions.isNotEmpty() }) {
                                    ModelChildLayout.LIST
                                } else {
                                    ModelChildLayout.CHIPS
                                },
                                children = subLeaves,
                                defaultSelection = ModelSelection(
                                    primaryModel = matchingOrchPrimary,
                                    displayPath = listOf("Orchestrator", rf.displayName, defEff),
                                    compactBadge = "Orchestrator · ${rf.displayName} $defEff",
                                    isOrchestrator = true,
                                    orchestratorPlanner = defChoice.option,
                                    orchestratorExecutor = defaultExecutor
                                )
                            )
                        )
                    } else {
                        val opt = rf.defaultOption
                        val (optQuotaFrac, optQuotaReset) = resolveEffectiveQuota(opt, quotaGroups, nowMs)
                        orchChildren.add(
                            ModelMenuNode.Leaf(
                                nodeKey = "orch_plan_single_${rf.familyKey}",
                                title = rf.displayName,
                                subtitle = opt.description,
                                badgeText = opt.tagTitle,
                                badgeDescription = opt.tagDescription,
                                quotaFraction = optQuotaFrac,
                                quotaResetTimeSec = optQuotaReset,
                                groupName = orchestratorGroupName,
                                selection = ModelSelection(
                                    primaryModel = matchingOrchPrimary,
                                    displayPath = listOf("Orchestrator", rf.displayName),
                                    compactBadge = "Orchestrator · ${rf.displayName}",
                                    isOrchestrator = true,
                                    orchestratorPlanner = opt,
                                    orchestratorExecutor = defaultExecutor
                                )
                            )
                        )
                    }
                }
            }

            if (orchChildren.isNotEmpty()) {
                val orchDefault = orchChildren.firstNotNullOfOrNull { it.firstLeafSelection() }
                val badge = keptOrch.tagTitle.ifEmpty { "New" }
                val desc = keptOrch.tagDescription.ifEmpty {
                    "由规划模型拆解任务并调度快速执行器处理常规步骤，兼顾品质与效率"
                }
                val (keptFrac, keptReset) = resolveEffectiveQuota(keptOrch, quotaGroups, nowMs)
                val firstChildQuota = orchChildren.firstOrNull { it.quotaFraction != null }
                val rootQuotaFrac = keptFrac ?: firstChildQuota?.quotaFraction
                val rootQuotaReset = if (keptFrac != null) keptReset else (firstChildQuota?.quotaResetTimeSec ?: 0L)
                orchestratorRootNode = ModelMenuNode.Branch(
                    nodeKey = "__orchestrator_root__",
                    title = "Orchestrator",
                    subtitle = desc,
                    badgeText = badge,
                    badgeDescription = desc,
                    quotaFraction = rootQuotaFrac,
                    quotaResetTimeSec = rootQuotaReset,
                    groupName = orchestratorGroupName,
                    childSectionTitle = "选择规划模型（Planner）",
                    childLayout = ModelChildLayout.LIST,
                    children = orchChildren,
                    defaultSelection = orchDefault
                )
            }
        }

        // 将 Orchestrator 唯一节点插回 regularNodes 排序位置
        val orderedRoots = mutableListOf<ModelMenuNode>()
        var orchInserted = false
        val famList = regularFamilies
        val labelToSortIdx = LinkedHashMap<String, Int>()
        primarySortLabels.keys.forEachIndexed { idx, lbl -> labelToSortIdx[lbl] = idx }

        for (fam in famList) {
            val node = regularNodesByFamily[fam.familyKey] ?: continue
            val famMinIdx = fam.variants.mapNotNull { labelToSortIdx[it.option.label] }.minOrNull() ?: Int.MAX_VALUE
            if (orchestratorRootNode != null && !orchInserted && orchestratorSortRank <= famMinIdx) {
                orderedRoots.add(orchestratorRootNode)
                orchInserted = true
            }
            orderedRoots.add(node)
        }
        if (orchestratorRootNode != null && !orchInserted) {
            orderedRoots.add(orchestratorRootNode)
        }
        return orderedRoots
    }

    /**
     * 按官方前端逻辑（i_c + DCc）将轨迹状态观测到的模型配置精准映射为当前可选 ModelSelection（含 Orchestrator + Planner + 思考深度）
     */
    fun resolveObservedModelSelection(
        observed: ObservedModelConfig?,
        summaryPlanExecute: Boolean,
        models: List<RemoteModelOption>,
        roots: List<ModelMenuNode>,
        currentSelection: ModelSelection? = null
    ): ModelSelection? {
        if (models.isEmpty() || roots.isEmpty()) return null
        val enabledModels = models.filter { !it.disabled }.ifEmpty { models }

        fun findModelOption(modelEnum: Int, aliasEnum: Int, modelName: String): RemoteModelOption? {
            if (modelEnum > 0) {
                enabledModels.firstOrNull { it.modelEnum == modelEnum }?.let { return it }
            }
            if (aliasEnum > 0) {
                enabledModels.firstOrNull { it.aliasEnum == aliasEnum }?.let { return it }
            }
            val cleanedName = modelName.trim()
            if (cleanedName.isNotEmpty()) {
                enabledModels.firstOrNull {
                    it.modelId.equals(cleanedName, ignoreCase = true) ||
                        it.label.equals(cleanedName, ignoreCase = true)
                }?.let { return it }
            }
            return null
        }

        val obs = observed ?: ObservedModelConfig()
        val planOpt = findModelOption(obs.planModelEnum, 0, "")
        val reqOpt = findModelOption(obs.requestedModelEnum, obs.requestedAliasEnum, "")
        val nameOpt = findModelOption(0, 0, obs.modelName)
        val genOpt = findModelOption(obs.generatorModelEnum, 0, "")
        val primaryCandidate = planOpt ?: reqOpt ?: nameOpt ?: genOpt

        val isOrchestratorMode = obs.executionModelEnum > 0 ||
            summaryPlanExecute ||
            (primaryCandidate != null && isOrchestratorModel(primaryCandidate)) ||
            (reqOpt != null && isOrchestratorModel(reqOpt)) ||
            obs.modelName.contains("orchestrator", ignoreCase = true)

        if (!obs.hasAnySignal && !isOrchestratorMode) {
            return null
        }

        val allLeaves = collectAllMenuLeaves(roots)
        val targetCw = obs.contextWindow.trim()

        fun matchesOption(opt: RemoteModelOption?, target: RemoteModelOption): Boolean {
            if (opt == null) return false
            if (target.modelId.isNotEmpty() && opt.modelId.equals(target.modelId, ignoreCase = true)) return true
            if (target.modelEnum > 0 && opt.modelEnum == target.modelEnum) return true
            return opt.label.equals(target.label, ignoreCase = true)
        }

        if (isOrchestratorMode) {
            val orchLeaves = allLeaves.filter { it.selection.isOrchestrator }
            if (orchLeaves.isNotEmpty()) {
                // 优先找非 Orchestrator 本身的具体规划模型（如 Gemini 4 Neon Extra High）
                val plannerTarget = listOfNotNull(planOpt, reqOpt, nameOpt, genOpt)
                    .firstOrNull { !isOrchestratorModel(it) }

                if (plannerTarget != null) {
                    val matchedLeaf = orchLeaves.firstOrNull { leaf ->
                        val planner = leaf.selection.orchestratorPlanner
                        val cwMatches = targetCw.isEmpty() || leaf.selection.contextWindowName.equals(targetCw, ignoreCase = true)
                        cwMatches && (matchesOption(planner, plannerTarget) || matchesOption(leaf.selection.primaryModel, plannerTarget))
                    } ?: orchLeaves.firstOrNull { leaf ->
                        val planner = leaf.selection.orchestratorPlanner
                        matchesOption(planner, plannerTarget) || matchesOption(leaf.selection.primaryModel, plannerTarget)
                    }
                    if (matchedLeaf != null) {
                        return matchedLeaf.selection
                    }
                }

                // 若配置直指 Orchestrator 本体选项（如 gemini-pro-orchestrator-neon / gemini-pro-coordinator）
                val directOrchTarget = listOfNotNull(planOpt, reqOpt, nameOpt, genOpt)
                    .firstOrNull { isOrchestratorModel(it) }
                if (directOrchTarget != null) {
                    val directMatched = orchLeaves.firstOrNull { leaf ->
                        val cwMatches = targetCw.isEmpty() || leaf.selection.contextWindowName.equals(targetCw, ignoreCase = true)
                        cwMatches && matchesOption(leaf.selection.primaryModel, directOrchTarget)
                    } ?: orchLeaves.firstOrNull { leaf ->
                        matchesOption(leaf.selection.primaryModel, directOrchTarget)
                    }
                    if (directMatched != null) {
                        return directMatched.selection
                    }

                    // 从 Orchestrator 名称关键词匹配默认 Planner（如 Neon / Carbon / Argon）
                    val orchToken = directOrchTarget.modelId.ifEmpty { directOrchTarget.label }.lowercase()
                    val familyKeyword = listOf("neon", "carbon", "argon", "hydrogen", "opus", "sonnet")
                        .firstOrNull { orchToken.contains(it) }
                    if (familyKeyword != null) {
                        val famLeaves = orchLeaves.filter { leaf ->
                            val s = leaf.selection
                            val haystack = listOfNotNull(
                                s.orchestratorPlanner?.modelId,
                                s.orchestratorPlanner?.label,
                                s.primaryModel.modelId,
                                s.primaryModel.label
                            ).joinToString(" ").lowercase()
                            haystack.contains(familyKeyword)
                        }
                        val preferred = famLeaves.firstOrNull { leaf ->
                            val lbl = leaf.selection.orchestratorPlanner?.label ?: leaf.selection.compactBadge
                            lbl.contains("medium", ignoreCase = true) || leaf.selection.orchestratorPlanner?.isRecommended == true
                        } ?: famLeaves.firstOrNull()
                        if (preferred != null) {
                            return preferred.selection
                        }
                    }
                }

                // 若未能匹配到具体 Planner（常见于：1) 切回会话首帧空信号；2) 执行阶段临时覆写为底层执行器如 Hydrogen XHigh）
                // 优先保留当前已选中的 Orchestrator 模型与思考深度（如 Extra High），严禁无故降级回退为 Medium
                if (summaryPlanExecute || obs.executionModelEnum > 0) {
                    if (currentSelection != null &&
                        currentSelection.isOrchestrator &&
                        currentSelection.orchestratorPlanner != null
                    ) {
                        return currentSelection
                    }
                    if (!obs.hasAnySignal && currentSelection != null) {
                        return null
                    }
                    val nonDefaultOrch = orchLeaves.filterNot { it.nodeKey.equals("orch_default", ignoreCase = true) }
                    val preferredDefault = nonDefaultOrch.firstOrNull {
                        it.selection.compactBadge.contains("Medium", ignoreCase = true)
                    } ?: nonDefaultOrch.firstOrNull {
                        it.selection.orchestratorPlanner?.isRecommended == true
                    } ?: nonDefaultOrch.firstOrNull {
                        it.selection.primaryModel.isRecommended
                    } ?: orchLeaves.firstOrNull {
                        !it.nodeKey.equals("orch_default", ignoreCase = true)
                    } ?: orchLeaves.first()
                    return preferredDefault.selection
                }
            }
        }

        val targetStd = primaryCandidate ?: return null
        val stdLeaves = allLeaves.filterNot { it.selection.isOrchestrator }
        val matchedStd = stdLeaves.firstOrNull { leaf ->
            val cwMatches = targetCw.isEmpty() || leaf.selection.contextWindowName.equals(targetCw, ignoreCase = true)
            cwMatches && matchesOption(leaf.selection.primaryModel, targetStd)
        } ?: stdLeaves.firstOrNull { leaf ->
            matchesOption(leaf.selection.primaryModel, targetStd)
        }
        if (matchedStd != null) {
            return matchedStd.selection
        }

        val (baseName, eff) = extractBaseAndEffort(targetStd.label)
        val badge = if (eff.isNotEmpty()) "$baseName · $eff" else targetStd.label
        return ModelSelection(
            primaryModel = targetStd,
            displayPath = if (eff.isNotEmpty()) listOf(baseName, eff) else listOf(targetStd.label),
            compactBadge = badge
        )
    }

    private fun collectAllMenuLeaves(nodes: List<ModelMenuNode>): List<ModelMenuNode.Leaf> {
        val out = mutableListOf<ModelMenuNode.Leaf>()
        for (n in nodes) {
            when (n) {
                is ModelMenuNode.Leaf -> out.add(n)
                is ModelMenuNode.Branch -> out.addAll(collectAllMenuLeaves(n.children))
            }
        }
        return out
    }

    private fun buildOrchestratorDirectFamilies(orchestratorOpts: List<RemoteModelOption>): List<ModelFamilyItem> {
        val parsed = LinkedHashMap<String, MutableList<Pair<String, RemoteModelOption>>>()
        for (opt in orchestratorOpts) {
            if (isCoordinatorModel(opt)) continue
            var inner = opt.label.trim()
                .removePrefix("Orchestrator")
                .removePrefix("orchestrator")
                .trim()
            if (inner.startsWith("(") && inner.endsWith(")") && inner.length >= 2) {
                inner = inner.substring(1, inner.length - 1).trim()
            }
            if (inner.isEmpty()) continue
            val (base, eff) = extractBaseAndEffort(inner)
            if (base.isEmpty()) continue
            parsed.getOrPut(base) { mutableListOf() }.add(eff to opt)
        }
        return parsed.entries.map { (base, list) ->
            val variants = list.map { (eff, opt) ->
                ModelVariantChoice(
                    effortKey = eff.lowercase(),
                    effortLabel = eff.ifEmpty { "默认" },
                    option = opt
                )
            }
            val def = variants.firstOrNull { it.effortKey == "medium" || it.option.isRecommended }?.option
                ?: variants.first().option
            ModelFamilyItem(
                familyKey = "orch_${base.lowercase()}",
                displayName = base,
                groupName = "Orchestrator",
                defaultOption = def,
                variants = variants
            )
        }
    }

    private val EXECUTOR_TOKEN_REGEX =
        Regex("(^|[-_\\s(])(hydrogen|flash|mini|lite|sonnet|haiku)($|[-_\\s)])", RegexOption.IGNORE_CASE)

    private fun isPlannerCandidateFamily(family: ModelFamilyItem): Boolean {
        val text = "${family.familyKey} ${family.displayName}"
        return !EXECUTOR_TOKEN_REGEX.containsMatchIn(text)
    }

    private fun pickDefaultOrchestratorExecutor(families: List<ModelFamilyItem>): RemoteModelOption? {
        val preferredPatterns = listOf(
            Regex("(^|[-_\\s(])hydrogen($|[-_\\s)])", RegexOption.IGNORE_CASE),
            Regex("(^|[-_\\s(])flash($|[-_\\s)])", RegexOption.IGNORE_CASE),
            Regex("(^|[-_\\s(])mini($|[-_\\s)])", RegexOption.IGNORE_CASE),
            Regex("(^|[-_\\s(])lite($|[-_\\s)])", RegexOption.IGNORE_CASE),
            Regex("(^|[-_\\s(])sonnet($|[-_\\s)])", RegexOption.IGNORE_CASE),
            Regex("(^|[-_\\s(])haiku($|[-_\\s)])", RegexOption.IGNORE_CASE)
        )
        for (regex in preferredPatterns) {
            val fam = families.firstOrNull {
                regex.containsMatchIn(it.displayName) || regex.containsMatchIn(it.familyKey)
            }
            if (fam != null) {
                return fam.variants.firstOrNull { it.effortKey.equals("high", ignoreCase = true) }?.option
                    ?: fam.variants.lastOrNull()?.option
                    ?: fam.defaultOption
            }
        }
        return families.lastOrNull()?.let { fam ->
            fam.variants.firstOrNull { it.effortKey.equals("high", ignoreCase = true) }?.option ?: fam.defaultOption
        }
    }

    fun encodeSubscribeSummariesRequest(backend: Int = 0): ByteArray {
        val w = ProtoWriter()
        if (backend > 0) {
            w.writeInt32(2, backend)
        }
        return w.toBytes()
    }

    fun decodeSubscribeSummariesResponse(bytes: ByteArray): SummaryUpdatesBatch {
        val batch = SummaryUpdatesBatch()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                decodeSummaryMapEntry(r.readSubReader())?.let { batch.updates.add(it) }
            } else if (tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                batch.deletes.add(r.readString())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return batch
    }

    private fun decodeSummaryMapEntry(r: ProtoReader): ConversationSummary? {
        var key = ""
        var valueReader: ProtoReader? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1) {
                key = r.readString()
            } else if (tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                valueReader = r.readSubReader()
            } else {
                r.skipField(tag.wireType)
            }
        }
        if (key.isEmpty() || valueReader == null) return null
        return decodeTrajectorySummary(key, valueReader)
    }

    fun encodeUpdateConversationAnnotationsRequest(
        cascadeId: String,
        lastUserViewSec: Long,
        clearUnread: Boolean = true
    ): ByteArray {
        val annW = ProtoWriter()
        if (lastUserViewSec > 0L) {
            val tsW = ProtoWriter()
            tsW.writeVarint(1, lastUserViewSec, writeIfZero = true)
            annW.writeMessage(7, tsW.toBytes())
        }
        if (clearUnread) {
            annW.writeBool(8, false, writeIfFalse = true)
        }
        val reqW = ProtoWriter()
        reqW.writeString(1, cascadeId)
        reqW.writeMessage(2, annW.toBytes(), writeIfEmpty = true)
        reqW.writeBool(3, true)
        return reqW.toBytes()
    }

    private fun decodeTrajectorySummary(cascadeId: String, r: ProtoReader): ConversationSummary {
        val sum = ConversationSummary(cascadeId = cascadeId)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> sum.summary = r.readString()
                2 -> sum.stepCount = r.readRawVarintInt()
                3 -> sum.lastModifiedSec = decodeTimestampSec(r.readSubReader())
                4 -> sum.trajectoryId = r.readString()
                5 -> sum.status = r.readInt32()
                7 -> sum.createdSec = decodeTimestampSec(r.readSubReader())
                8 -> {
                    sum.waitingCount++
                    r.skipField(tag.wireType)
                }
                9 -> {
                    if (sum.workspaceUri.isEmpty()) {
                        val ws = decodeWorkspaceMetadata(r.readSubReader())
                        if (ws.first.isNotEmpty()) {
                            sum.workspaceUri = ws.first
                            sum.workspaceName = extractBasename(ws.first)
                            sum.branchName = ws.second
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                15 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        decodeConversationAnnotationsIntoSummary(r.readSubReader(), sum)
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                17 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        decodeTrajectoryMetadataIntoSummary(r.readSubReader(), sum)
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                18 -> sum.hasActiveChildren = r.readBool()
                20 -> sum.source = r.readInt32()
                21 -> sum.notFullyIdle = r.readBool()
                22 -> sum.trajectoryType = r.readInt32()
                23 -> sum.killed = r.readBool()
                29 -> sum.backgroundTaskCount = r.readRawVarintInt()
                30 -> sum.hasRunningSubagents = r.readBool()
                33 -> sum.offlineRemoteControlCache = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return sum
    }

    private fun decodeConversationAnnotationsIntoSummary(r: ProtoReader, sum: ConversationSummary) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> sum.annotationTitle = r.readString()
                4 -> sum.archived = r.readBool()
                7 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        sum.lastUserViewSec = decodeTimestampSec(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                8 -> sum.markedAsUnread = r.readBool()
                12 -> sum.pinned = r.readBool()
                21 -> sum.planExecute = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun decodeTrajectoryMetadataIntoSummary(r: ProtoReader, sum: ConversationSummary) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    if (sum.workspaceUri.isEmpty()) {
                        val ws = decodeWorkspaceMetadata(r.readSubReader())
                        if (ws.first.isNotEmpty()) {
                            sum.workspaceUri = ws.first
                            sum.workspaceName = extractBasename(ws.first)
                            if (sum.branchName.isEmpty()) sum.branchName = ws.second
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                tag.fieldNumber == 5 -> sum.parentConversationId = r.readString()
                tag.fieldNumber == 6 -> sum.rootConversationId = r.readString()
                tag.fieldNumber == 7 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val uri = r.readString()
                    if (sum.workspaceUri.isEmpty() && uri.isNotEmpty()) {
                        sum.workspaceUri = uri
                        sum.workspaceName = extractBasename(uri)
                    }
                }
                tag.fieldNumber == 8 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    sum.subagentSpec = decodeSubagentSpec(r.readSubReader())
                }
                tag.fieldNumber == 12 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    decodeSourceMetadataIntoSummary(r.readSubReader(), sum)
                }
                tag.fieldNumber == 16 -> sum.isBattleModeFork = r.readBool()
                tag.fieldNumber == 17 -> sum.nestingDepth = r.readInt32()
                tag.fieldNumber == 18 -> sum.projectId = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun decodeSubagentSpec(r: ProtoReader): SubagentSpecInfo {
        var typeName = ""
        var role = ""
        var initialPrompt = ""
        var modelEnum = 0
        var modelTier = 0
        var modelOption = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> typeName = r.readString()
                2 -> role = r.readString()
                3 -> initialPrompt = r.readString()
                7 -> modelEnum = r.readInt32()
                8 -> modelTier = r.readInt32()
                12 -> modelOption = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return SubagentSpecInfo(
            typeName = typeName,
            role = role,
            initialPrompt = initialPrompt,
            modelEnum = modelEnum,
            modelTier = modelTier,
            modelOption = modelOption
        )
    }

    private fun decodeSourceMetadataIntoSummary(r: ProtoReader, sum: ConversationSummary) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val tr = r.readSubReader()
                    while (tr.hasMore()) {
                        val tt = tr.readTag() ?: break
                        when (tt.fieldNumber) {
                            1 -> sum.sourceToolParentConversationId = tr.readString()
                            4 -> sum.sourceToolTitle = tr.readString()
                            else -> tr.skipField(tt.wireType)
                        }
                    }
                }
                tag.fieldNumber == 3 -> sum.hideFromConversationList = r.readBool()
                tag.fieldNumber == 4 -> {
                    val cid = r.readString()
                    if (sum.parentConversationId.isEmpty() && cid.isNotEmpty()) {
                        sum.parentConversationId = cid
                    }
                }
                tag.fieldNumber == 6 -> {
                    val rcid = r.readString()
                    if (sum.rootConversationId.isEmpty() && rcid.isNotEmpty()) {
                        sum.rootConversationId = rcid
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun encodeSlice(startIndex: Int, endIndexExclusive: Int): ByteArray {
        val w = ProtoWriter()
        w.writeInt32(1, startIndex, writeIfZero = true)
        w.writeInt32(2, endIndexExclusive, writeIfZero = true)
        return w.toBytes()
    }

    fun encodeStreamAgentStateRequest(
        conversationId: String,
        subscriberId: String,
        startIndex: Int = 0,
        endIndexExclusive: Int = 0
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeString(2, subscriberId)
        if (startIndex >= 0 && endIndexExclusive > startIndex) {
            w.writeMessage(3, encodeSlice(startIndex, endIndexExclusive), writeIfEmpty = true)
        }
        w.writeInt32(4, TRAJECTORY_VERBOSITY_PROD_UI, writeIfZero = true)
        val emptySlice = encodeSlice(0, 0)
        w.writeMessage(5, emptySlice, writeIfEmpty = true)
        w.writeMessage(6, emptySlice, writeIfEmpty = true)
        return w.toBytes()
    }

    fun encodeRequestAgentStatePageUpdate(
        conversationId: String,
        subscriberId: String,
        startIndex: Int,
        endIndexExclusive: Int
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeString(2, subscriberId)
        w.writeMessage(3, encodeSlice(startIndex, endIndexExclusive), writeIfEmpty = true)
        return w.toBytes()
    }

    fun decodeStreamAgentStateResponse(bytes: ByteArray): AgentStateUpdateData? {
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                return decodeAgentStateUpdate(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return null
    }

    private fun decodeAgentStateUpdate(r: ProtoReader): AgentStateUpdateData {
        val data = AgentStateUpdateData()
        var execCascadeObs: ObservedModelConfig? = null
        var execOverrideObs: ObservedModelConfig? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> data.conversationId = r.readString()
                2 -> data.trajectoryId = r.readString()
                3 -> data.status = r.readInt32()
                6 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val er = r.readSubReader()
                        while (er.hasMore()) {
                            val et = er.readTag() ?: break
                            when {
                                et.fieldNumber == 10 && et.wireType == WIRE_LENGTH_DELIMITED ->
                                    execCascadeObs = decodeCascadeConfigObservedModel(er.readSubReader())
                                et.fieldNumber == 17 && et.wireType == WIRE_LENGTH_DELIMITED ->
                                    execOverrideObs = decodeCascadeConfigObservedModel(er.readSubReader())
                                else -> er.skipField(et.wireType)
                            }
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                7 -> decodeTrajectoryUpdate(r.readSubReader(), data)
                17 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        data.backgroundTasks = decodeBackgroundTasksUpdate(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                18 -> data.fullyIdle = r.readBool()
                25 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        data.executionStatus = decodeExecutionStatus(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                27 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val turnsRes = decodeTurnsUpdate(r.readSubReader())
                        data.turns = turnsRes.first
                        data.turnsTotalLength = turnsRes.second
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                28 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        data.contextWindowUsage = decodeContextWindowUsage(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        // 执行阶段 override (field 17) 可能临时被覆写为底层执行模型（plan == exec，如 Hydrogen XHigh）；
        // 若会话配置 cascade (field 10) 保留了明确的独立 Planner（plan != exec），优先保留会话级 Planner 不被执行器顶掉
        val overrideIsPureExecutor = execOverrideObs != null &&
            execOverrideObs.planModelEnum > 0 &&
            execOverrideObs.executionModelEnum > 0 &&
            execOverrideObs.planModelEnum == execOverrideObs.executionModelEnum
        val cascadeHasDistinctPlanner = execCascadeObs != null &&
            execCascadeObs.planModelEnum > 0 &&
            execCascadeObs.planModelEnum != execOverrideObs?.executionModelEnum
        val preferredExec = when {
            overrideIsPureExecutor && cascadeHasDistinctPlanner -> execCascadeObs
            execOverrideObs != null && execOverrideObs.hasAnySignal -> execOverrideObs
            execCascadeObs != null && execCascadeObs.hasAnySignal -> execCascadeObs
            else -> null
        }
        if (preferredExec != null) {
            val prevGen = data.observedModelConfig?.generatorModelEnum ?: 0
            data.observedModelConfig = if (preferredExec.generatorModelEnum == 0 && prevGen > 0) {
                preferredExec.copy(generatorModelEnum = prevGen)
            } else {
                preferredExec
            }
        }
        return data
    }

    private fun decodeCascadeConfigObservedModel(r: ProtoReader): ObservedModelConfig {
        var plannerCfg = ObservedModelConfig()
        var contextWindow = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    plannerCfg = decodePlannerConfigObservedModel(r.readSubReader())
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val ckptR = r.readSubReader()
                    while (ckptR.hasMore()) {
                        val ct = ckptR.readTag() ?: break
                        if (ct.fieldNumber == 36) {
                            contextWindow = ckptR.readString()
                        } else {
                            ckptR.skipField(ct.wireType)
                        }
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return plannerCfg.copy(contextWindow = contextWindow)
    }

    private fun decodePlannerConfigObservedModel(r: ProtoReader): ObservedModelConfig {
        var planModelEnum = 0
        var reqModelEnum = 0
        var reqAliasEnum = 0
        var modelName = ""
        var execModelEnum = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> planModelEnum = r.readInt32()
                15 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val pair = decodeModelOrAlias(r.readSubReader())
                        reqModelEnum = pair.first
                        reqAliasEnum = pair.second
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                28 -> modelName = r.readString()
                60 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val pr = r.readSubReader()
                        while (pr.hasMore()) {
                            val pt = pr.readTag() ?: break
                            if (pt.fieldNumber == 1) {
                                execModelEnum = pr.readInt32()
                            } else {
                                pr.skipField(pt.wireType)
                            }
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return ObservedModelConfig(
            planModelEnum = planModelEnum,
            requestedModelEnum = reqModelEnum,
            requestedAliasEnum = reqAliasEnum,
            modelName = modelName,
            executionModelEnum = execModelEnum
        )
    }

    private fun decodeBackgroundTasksUpdate(r: ProtoReader): List<BackgroundTaskInfo> {
        val list = mutableListOf<BackgroundTaskInfo>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                decodeBackgroundTask(r.readSubReader())?.let { list.add(it) }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return list
    }

    private fun decodeBackgroundTask(r: ProtoReader): BackgroundTaskInfo? {
        var snapshot: BackgroundTaskInfo? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                snapshot = decodeTaskSnapshot(r.readSubReader())
            } else {
                r.skipField(tag.wireType)
            }
        }
        return snapshot
    }

    private fun decodeTaskSnapshot(r: ProtoReader): BackgroundTaskInfo {
        var taskId = ""
        var toolName = ""
        var toolSummary = ""
        var description = ""
        var stepIndex = 0
        var isDaemon = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> taskId = r.readString()
                2 -> toolName = r.readString()
                3 -> toolSummary = r.readString()
                4 -> description = r.readString()
                6 -> stepIndex = r.readRawVarintInt()
                8 -> isDaemon = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return BackgroundTaskInfo(
            taskId = taskId,
            toolName = toolName,
            toolSummary = toolSummary,
            description = description,
            stepIndex = stepIndex,
            isDaemon = isDaemon
        )
    }

    private fun decodeExecutionStatus(r: ProtoReader): ExecutionStatusInfo {
        var initText = ""
        var attempt = 0
        var maxAttempts = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> initText = r.readString()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val mr = r.readSubReader()
                        while (mr.hasMore()) {
                            val mt = mr.readTag() ?: break
                            when (mt.fieldNumber) {
                                1 -> attempt = mr.readInt32()
                                2 -> maxAttempts = mr.readInt32()
                                else -> mr.skipField(mt.wireType)
                            }
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return ExecutionStatusInfo(
            initialization = initText,
            modelAttempt = attempt,
            modelMaxAttempts = maxAttempts
        )
    }

    private fun decodeTurnsUpdate(r: ProtoReader): Pair<List<TurnHeaderInfo>, Int> {
        var totalLength = 0
        val turns = mutableListOf<TurnHeaderInfo>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 2 -> totalLength = r.readRawVarintInt()
                tag.fieldNumber == 4 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    turns.add(decodeTurnHeader(r.readSubReader()))
                else -> r.skipField(tag.wireType)
            }
        }
        return turns to totalLength
    }

    private fun decodeTurnHeader(r: ProtoReader): TurnHeaderInfo {
        var index = 0
        var startStepIndex = 0
        var startTimeSec = 0L
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> index = r.readRawVarintInt()
                2 -> startStepIndex = r.readRawVarintInt()
                3 -> startTimeSec = decodeTimestampSec(r.readSubReader())
                else -> r.skipField(tag.wireType)
            }
        }
        return TurnHeaderInfo(index = index, startStepIndex = startStepIndex, startTimeSec = startTimeSec)
    }

    private fun decodeContextWindowUsage(r: ProtoReader): ContextWindowUsageInfo {
        var used = 0
        var max = 0
        var afterCompaction = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                3 -> used = r.readInt32()
                4 -> max = r.readInt32()
                6 -> afterCompaction = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return ContextWindowUsageInfo(
            estimatedTokensUsed = used,
            maxContextTokens = max,
            estimatedAfterCompaction = afterCompaction
        )
    }

    private fun decodeTrajectoryUpdate(r: ProtoReader, out: AgentStateUpdateData) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> out.stepsUpdate = decodeStepsUpdate(r.readSubReader())
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val genObs = decodeGeneratorMetadatasObservedModel(r.readSubReader())
                        if (genObs != null && genObs.hasAnySignal) {
                            out.observedModelConfig = genObs
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                6 -> {
                    if (out.status == CascadeRunStatus.UNSPECIFIED) {
                        out.status = r.readInt32()
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                9 -> decodeWaitingStepWithIndex(r.readSubReader())?.let { out.waitingSteps.add(it) }
                10 -> out.fullyIdle = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun decodeGeneratorMetadatasObservedModel(r: ProtoReader): ObservedModelConfig? {
        var latestValid: ObservedModelConfig? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                val itemObs = decodeSingleGeneratorMetadata(r.readSubReader())
                if (itemObs.hasAnySignal) {
                    latestValid = itemObs
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return latestValid
    }

    private fun decodeSingleGeneratorMetadata(r: ProtoReader): ObservedModelConfig {
        var chatModelEnum = 0
        var plannerCfg = ObservedModelConfig()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val cr = r.readSubReader()
                    while (cr.hasMore()) {
                        val ct = cr.readTag() ?: break
                        if (ct.fieldNumber == 3) {
                            chatModelEnum = cr.readInt32()
                        } else {
                            cr.skipField(ct.wireType)
                        }
                    }
                }
                tag.fieldNumber == 3 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    plannerCfg = decodePlannerConfigObservedModel(r.readSubReader())
                else -> r.skipField(tag.wireType)
            }
        }
        return plannerCfg.copy(generatorModelEnum = chatModelEnum)
    }

    private fun decodeStepsUpdate(r: ProtoReader): StepsUpdateData {
        val data = StepsUpdateData()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> r.readPackedVarints(tag.wireType, data.indices)
                2 -> data.steps.add(decodeStep(r.readSubReader(), data.steps.size))
                3 -> data.totalLength = r.readRawVarintInt()
                4 -> {
                    val bounds = decodeSlice(r.readSubReader())
                    data.hasPageBounds = true
                    data.pageStart = bounds.first
                    data.pageEnd = bounds.second
                }
                else -> r.skipField(tag.wireType)
            }
        }
        for (i in 0 until data.steps.size) {
            if (i < data.indices.size) {
                syncStepIndex(data.steps[i], data.indices[i])
            }
        }
        return data
    }

    private fun syncStepIndex(step: ConversationStep, stepIndex: Int) {
        step.stepIndex = stepIndex
        step.pendingInteraction?.stepIndex = stepIndex
    }

    private fun decodeWaitingStepWithIndex(r: ProtoReader): WaitingStepEntry? {
        var step: ConversationStep? = null
        var stepIndex = -1
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    step = decodeStep(r.readSubReader(), 0)
                tag.fieldNumber == 2 -> stepIndex = r.readRawVarintInt()
                else -> r.skipField(tag.wireType)
            }
        }
        if (step == null || stepIndex < 0) return null
        syncStepIndex(step, stepIndex)
        return WaitingStepEntry(stepIndex = stepIndex, step = step)
    }

    fun decodeStep(r: ProtoReader, fallbackIndex: Int): ConversationStep {
        val step = ConversationStep(stepIndex = fallbackIndex)
        var toolArgsJson = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> step.stepType = r.readRawVarintInt()
                4 -> step.status = r.readInt32()
                5 -> {
                    val args = decodeStepMetadata(r.readSubReader(), step)
                    if (args.isNotEmpty()) toolArgsJson = args
                }
                10 -> {
                    step.kind = StepVisualKind.CODE_ACTION
                    decodeCodeActionStep(r.readSubReader(), step)
                }
                13 -> decodeGrepSearchStep(r.readSubReader(), step)
                14 -> decodeViewFileStep(r.readSubReader(), step)
                15 -> decodeListDirectoryStep(r.readSubReader(), step)
                19 -> {
                    step.kind = StepVisualKind.USER_INPUT
                    decodeUserInputStep(r.readSubReader(), step)
                }
                20 -> {
                    step.kind = StepVisualKind.PLANNER_RESPONSE
                    decodePlannerResponseStep(r.readSubReader(), step)
                }
                23 -> {
                    step.kind = StepVisualKind.CODE_ACTION
                    decodeWriteToFileStep(r.readSubReader(), step)
                }
                24 -> {
                    val errMsgText = extractReadableTextFromProto(r.readBytes(), 1)
                    if (errMsgText.isNotEmpty() && step.errorMessage.isEmpty()) {
                        step.errorMessage = errMsgText
                    }
                }
                28 -> {
                    step.kind = StepVisualKind.RUN_COMMAND
                    decodeRunCommandStep(r.readSubReader(), step)
                }
                31 -> step.errorMessage = extractReadableTextFromProto(r.readBytes(), 1)
                34 -> decodeFindStep(r.readSubReader(), step)
                42 -> decodeSearchWebStep(r.readSubReader(), step)
                56 -> step.pendingInteraction = decodeRequestedInteraction(r.readSubReader(), step.stepIndex)
                93 -> {
                    step.kind = StepVisualKind.TASK_BOUNDARY
                    decodeTaskBoundaryStep(r.readSubReader(), step)
                }
                94 -> decodeNotifyUserStep(r.readSubReader(), step)
                97 -> decodeBrowserSubagentStep(r.readSubReader(), step)
                67, 73, 74, 75, 76, 78, 79, 80, 86, 87, 88, 89, 90, 91, 92,
                101, 109, 110, 125, 134, 135, 137, 138, 139 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val hint = extractReadableTextFromProto(r.readBytes(), 1)
                        applyBrowserStepSummary(tag.fieldNumber, hint, step)
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                140 -> decodeGenericStep(r.readSubReader(), step, toolArgsJson)
                143 -> decodeInvokeSubagentStep(r.readSubReader(), step)
                154 -> decodeAskQuestionStep(r.readSubReader(), step)
                else -> r.skipField(tag.wireType)
            }
        }

        val pending = step.pendingInteraction
        if (pending != null) {
            pending.stepIndex = step.stepIndex
            if (pending.kind == InteractionKind.RUN_COMMAND && pending.proposedCommand.isEmpty()) {
                val cmd = step.proposedCommandLine.ifEmpty { step.commandLine }
                pending.proposedCommand = cmd
                pending.detail = cmd
            }
            if (pending.kind == InteractionKind.ASK_QUESTION && pending.askQuestions.isNotEmpty()) {
                step.askQuestions = pending.askQuestions
                if (step.kind == StepVisualKind.TOOL_GENERIC) {
                    step.kind = StepVisualKind.ASK_QUESTION
                }
            }
        }
        return step
    }

    private fun decodeStepMetadata(r: ProtoReader, step: ConversationStep): String {
        var lastToolArgsJson = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> step.createdAtSec = decodeTimestampSec(r.readSubReader())
                4 -> {
                    val tc = decodeChatToolCall(r.readSubReader())
                    if (tc.first.isNotEmpty()) {
                        step.toolCallNames.add(tc.first)
                    }
                    if (tc.second.isNotEmpty()) {
                        lastToolArgsJson = tc.second
                    }
                }
                11 -> step.stepGeneratorModelEnum = r.readInt32()
                13 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val moa = decodeModelOrAlias(r.readSubReader())
                        step.stepRequestedModelEnum = moa.first
                        step.stepRequestedAliasEnum = moa.second
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                30 -> step.toolSummary = r.readString()
                31 -> step.toolAction = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return lastToolArgsJson
    }

    private fun decodeChatToolCall(r: ProtoReader): Pair<String, String> {
        var name = ""
        var argsJson = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                2 -> name = r.readString()
                3 -> argsJson = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return name to argsJson
    }

    private fun decodeUserInputStep(r: ProtoReader, step: ConversationStep) {
        var query = ""
        var userResp = ""
        val itemTexts = mutableListOf<String>()
        val decodedMedia = mutableListOf<StepAttachmentInfo>()
        var cfg12: ObservedModelConfig? = null
        var cfg13: ObservedModelConfig? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> query = r.readString()
                2 -> userResp = r.readString()
                3 -> {
                    val t = decodeTextOrScopeItemText(r.readSubReader())
                    if (t.isNotEmpty()) itemTexts.add(t)
                }
                5 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        decodedMedia.add(decodeImageDataAttachment(r.readSubReader(), decodedMedia.size + 1))
                    } else {
                        r.skipField(tag.wireType)
                    }
                    step.attachmentCount++
                }
                9 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        decodedMedia.add(decodeMediaAttachment(r.readSubReader(), decodedMedia.size + 1))
                    } else {
                        r.skipField(tag.wireType)
                    }
                    step.attachmentCount++
                }
                12 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        cfg12 = decodeCascadeConfigObservedModel(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                13 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        cfg13 = decodeCascadeConfigObservedModel(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                19 -> step.clientMessageId = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        step.userModelConfig = when {
            cfg12 != null && cfg12.hasAnySignal -> cfg12
            cfg13 != null && cfg13.hasAnySignal -> cfg13
            else -> null
        }
        if (decodedMedia.isNotEmpty()) {
            step.attachments = decodedMedia
            step.attachmentCount = maxOf(step.attachmentCount, decodedMedia.size)
        }
        step.userText = when {
            userResp.isNotEmpty() -> userResp
            query.isNotEmpty() -> query
            itemTexts.isNotEmpty() -> itemTexts.joinToString("\n")
            step.attachmentCount > 0 -> "[发送了 ${step.attachmentCount} 个附件]"
            else -> ""
        }
    }

    private fun decodeImageDataAttachment(r: ProtoReader, fallbackIndex: Int): StepAttachmentInfo {
        var base64Data = ""
        var mimeType = ""
        var caption = ""
        var uri = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> base64Data = r.readString()
                2 -> mimeType = r.readString()
                3 -> caption = r.readString()
                4 -> uri = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        val finalName = caption.ifEmpty {
            if (uri.isNotEmpty()) extractBasename(uri) else "图片 $fallbackIndex"
        }
        val resolvedMime = mimeType.ifEmpty {
            guessMimeTypeByFileName(finalName).takeIf { it != "application/octet-stream" } ?: "image/png"
        }
        val thumbUrl = if (base64Data.isNotEmpty()) {
            if (base64Data.startsWith("data:")) base64Data else "data:$resolvedMime;base64,$base64Data"
        } else {
            ""
        }
        return StepAttachmentInfo(
            displayName = finalName,
            mimeType = resolvedMime,
            uri = uri,
            thumbnailDataURL = thumbUrl
        )
    }

    private fun decodeMediaAttachment(r: ProtoReader, fallbackIndex: Int): StepAttachmentInfo {
        var mimeType = ""
        var inlineData: ByteArray? = null
        var thumbnailBytes: ByteArray? = null
        var description = ""
        var uri = ""
        var sourceUri = ""
        var displayName = ""
        var durationSec = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> mimeType = r.readString()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val raw = r.readBytes()
                        if (raw.isNotEmpty() && raw.size <= 8 * 1024 * 1024) {
                            inlineData = raw
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                4 -> description = r.readString()
                5 -> uri = r.readString()
                6 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val raw = r.readBytes()
                        if (raw.isNotEmpty() && raw.size <= 4 * 1024 * 1024) {
                            thumbnailBytes = raw
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                7 -> durationSec = r.readFloat().roundToInt().coerceAtLeast(0)
                9 -> displayName = r.readString()
                25 -> sourceUri = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        val effectiveUri = uri.ifEmpty { sourceUri }
        val finalName = displayName.ifEmpty {
            description.takeIf { it.isNotEmpty() }?.let { extractBasename(it) }
                ?: if (effectiveUri.isNotEmpty()) extractBasename(effectiveUri) else "附件 $fallbackIndex"
        }
        val resolvedMime = mimeType.ifEmpty {
            inlineData?.let { sniffImageMime(it) }
                ?: guessMimeTypeByFileName(finalName)
        }
        val thumbUrl = when {
            inlineData != null && resolvedMime.startsWith("image/", ignoreCase = true) -> {
                "data:$resolvedMime;base64,${Base64.getEncoder().encodeToString(inlineData)}"
            }
            thumbnailBytes != null -> {
                val thumbMime = sniffImageMime(thumbnailBytes) ?: "image/png"
                "data:$thumbMime;base64,${Base64.getEncoder().encodeToString(thumbnailBytes)}"
            }
            else -> ""
        }
        return StepAttachmentInfo(
            displayName = finalName,
            mimeType = resolvedMime,
            uri = effectiveUri,
            thumbnailDataURL = thumbUrl,
            durationSec = durationSec
        )
    }

    private fun decodeTextOrScopeItemText(r: ProtoReader): String {
        var text = ""
        var scopeLabel = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> text = r.readString()
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val raw = extractReadableTextFromProto(r.readBytes(), 1)
                    if (raw.isNotEmpty()) {
                        scopeLabel = if (raw.contains("://") || raw.contains("/")) {
                            "@${extractBasename(raw)}"
                        } else {
                            "@$raw"
                        }
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return text.ifEmpty { scopeLabel }
    }

    private fun decodePlannerResponseStep(r: ProtoReader, step: ConversationStep) {
        var rawResp = ""
        var modifiedResp = ""
        var thinking = ""
        var rawThinking = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> rawResp = r.readString()
                3 -> thinking = r.readString()
                7 -> {
                    val tc = decodeChatToolCall(r.readSubReader())
                    if (tc.first.isNotEmpty()) step.toolCallNames.add(tc.first)
                }
                8 -> modifiedResp = r.readString()
                11 -> step.thinkingDurationSec = decodeDurationSec(r.readSubReader()).toInt()
                16 -> rawThinking = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        step.responseText = modifiedResp.ifEmpty { rawResp }
        step.thinkingText = thinking.ifEmpty { rawThinking }
    }

    private fun decodeNotifyUserStep(r: ProtoReader, step: ConversationStep) {
        var content = ""
        val reviewFiles = mutableListOf<String>()
        val reviewFileUris = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> {
                    val uri = r.readString()
                    if (uri.isNotEmpty()) {
                        reviewFiles.add(extractBasename(uri))
                        reviewFileUris.add(uri)
                    }
                }
                2 -> content = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        step.reviewFiles = reviewFiles
        step.reviewFileUris = reviewFileUris
        if (content.isNotEmpty()) {
            step.kind = StepVisualKind.PLANNER_RESPONSE
            step.responseText = content
        } else if (reviewFiles.isNotEmpty() && step.toolSummary.isEmpty()) {
            step.toolSummary = "通知审阅：${reviewFiles.joinToString(", ")}"
        }
    }

    private fun decodeTaskBoundaryStep(r: ProtoReader, step: ConversationStep) {
        var taskName = ""
        var taskStatus = ""
        var taskSummary = ""
        var mode = TaskBoundaryMode.UNSPECIFIED
        var deltaSummary = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> taskName = r.readString()
                2 -> taskStatus = r.readString()
                3 -> taskSummary = r.readString()
                5 -> mode = r.readInt32()
                6 -> deltaSummary = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        val info = TaskBoundaryInfo(
            taskName = taskName,
            taskStatus = taskStatus,
            taskSummary = taskSummary,
            mode = mode,
            deltaSummary = deltaSummary
        )
        step.taskBoundary = info
        if (step.toolSummary.isEmpty()) {
            step.toolSummary = taskName.ifEmpty { taskStatus }
        }
    }

    private fun decodeGenericStep(r: ProtoReader, step: ConversationStep, toolArgsJson: String) {
        val argsMap = LinkedHashMap<String, String>()
        var resultStr = ""
        var renderTitle = ""
        var renderMarkdown = ""
        var renderHidden = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val kv = decodeStringMapEntry(r.readSubReader())
                    if (kv.first.isNotEmpty()) argsMap[kv.first] = kv.second
                }
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val res = r.readSubReader()
                    while (res.hasMore()) {
                        val rt = res.readTag() ?: break
                        when {
                            rt.fieldNumber == 1 -> resultStr = res.readString()
                            rt.fieldNumber == 3 && rt.wireType == WIRE_LENGTH_DELIMITED -> {
                                val ri = res.readSubReader()
                                while (ri.hasMore()) {
                                    val rit = ri.readTag() ?: break
                                    when (rit.fieldNumber) {
                                        1 -> renderTitle = ri.readString()
                                        2 -> renderMarkdown = ri.readString()
                                        4 -> renderHidden = ri.readBool()
                                        else -> ri.skipField(rit.wireType)
                                    }
                                }
                            }
                            else -> res.skipField(rt.wireType)
                        }
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }

        val toolName = step.toolCallNames.lastOrNull() ?: ""
        step.genericToolName = toolName
        step.genericTitle = renderTitle
        step.genericMarkdown = renderMarkdown.ifEmpty { resultStr }
        step.genericHidden = renderHidden

        when (toolName) {
            "update_steps" -> {
                step.kind = StepVisualKind.CHECKLIST_UPDATE
                val items = parseChecklistItems(renderMarkdown, argsMap["steps"], toolArgsJson)
                step.checklistItems = items
                if (step.toolSummary.isEmpty()) {
                    val doneCnt = items.count { it.status == ChecklistStatus.DONE }
                    step.toolSummary = renderTitle.ifEmpty { "任务进度清单 ($doneCnt/${items.size})" }
                }
            }
            "update_focus" -> {
                step.kind = StepVisualKind.FOCUS_UPDATE
                val focus = renderTitle.ifEmpty { argsMap["focus"].orEmpty() }.trim()
                step.focusText = focus
                if (step.toolSummary.isEmpty() && focus.isNotEmpty()) {
                    step.toolSummary = focus
                }
            }
            "invoke_subagent", "browser_subagent" -> {
                val parsedCalls = parseGenericSubagentCalls(
                    toolName = toolName,
                    argsMap = argsMap,
                    toolArgsJson = toolArgsJson,
                    resultStr = resultStr,
                    renderTitle = renderTitle
                )
                if (parsedCalls.isNotEmpty()) {
                    step.subagentCalls = parsedCalls
                    step.kind = StepVisualKind.SUBAGENT_CALL
                    if (step.toolSummary.isEmpty()) {
                        val first = parsedCalls.first()
                        val display = first.role.ifEmpty { first.taskName }.ifEmpty { first.typeName }.ifEmpty { "子智能体" }
                        step.toolSummary = if (first.isBrowser) "浏览器子智能体：$display" else "调用子智能体：$display"
                    }
                } else if (step.toolSummary.isEmpty() && renderTitle.isNotEmpty()) {
                    step.toolSummary = renderTitle
                }
            }
            else -> {
                if (step.toolSummary.isEmpty() && renderTitle.isNotEmpty()) {
                    step.toolSummary = renderTitle
                }
            }
        }
    }

    private val UUID_REGEX =
        Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")

    private fun parseGenericSubagentCalls(
        toolName: String,
        argsMap: Map<String, String>,
        toolArgsJson: String,
        resultStr: String,
        renderTitle: String
    ): List<SubagentInvocationItem> {
        val argsObj = try {
            if (toolArgsJson.isNotBlank()) JSONObject(toolArgsJson) else null
        } catch (_: Throwable) {
            null
        }
        val resObj = try {
            val trim = resultStr.trim()
            if (trim.startsWith("{")) JSONObject(trim) else null
        } catch (_: Throwable) {
            null
        }

        val isBrowser = toolName == "browser_subagent"
        val role = argsMap["Role"].orEmpty()
            .ifEmpty { argsObj?.optString("Role", "").orEmpty() }
            .ifEmpty { argsMap["TaskName"].orEmpty() }
            .ifEmpty { argsObj?.optString("TaskName", "").orEmpty() }
            .ifEmpty { renderTitle }
        val typeName = argsMap["TypeName"].orEmpty()
            .ifEmpty { argsObj?.optString("TypeName", "").orEmpty() }
            .ifEmpty { if (isBrowser) "browser" else "" }
        val prompt = argsMap["Prompt"].orEmpty()
            .ifEmpty { argsObj?.optString("Prompt", "").orEmpty() }
            .ifEmpty { argsMap["Task"].orEmpty() }
            .ifEmpty { argsObj?.optString("Task", "").orEmpty() }
        val convId = resObj?.optString("conversationId", "").orEmpty()
            .ifEmpty { resObj?.optString("conversation_id", "").orEmpty() }
            .ifEmpty { resObj?.optString("subagentId", "").orEmpty() }
            .ifEmpty { argsMap["ConversationId"].orEmpty() }
            .ifEmpty { UUID_REGEX.find(resultStr)?.value.orEmpty() }

        if (convId.isEmpty() && role.isEmpty() && typeName.isEmpty() && prompt.isEmpty()) {
            return emptyList()
        }
        return listOf(
            SubagentInvocationItem(
                conversationId = convId,
                typeName = typeName,
                role = role.ifEmpty { if (isBrowser) "浏览器子智能体" else typeName },
                prompt = prompt,
                taskName = argsMap["TaskName"].orEmpty().ifEmpty { argsObj?.optString("TaskName", "").orEmpty() },
                isBrowser = isBrowser
            )
        )
    }

    private fun decodeStringMapEntry(r: ProtoReader): Pair<String, String> {
        var k = ""
        var v = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> k = r.readString()
                2 -> v = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return k to v
    }

    private fun parseChecklistItems(
        markdown: String,
        argStepsJson: String?,
        toolArgsJson: String
    ): List<ChecklistStepItem> {
        if (markdown.isNotBlank()) {
            val parsedFromMd = mutableListOf<ChecklistStepItem>()
            for (line in markdown.split(Regex("\\r?\\n"))) {
                val m = CHECKLIST_LINE_REGEX.find(line) ?: continue
                val marker = m.groupValues[1]
                val title = m.groupValues[2].trim()
                val st = when (marker) {
                    ">" -> ChecklistStatus.IN_PROGRESS
                    "x", "X" -> ChecklistStatus.DONE
                    "-" -> ChecklistStatus.SKIPPED
                    "!" -> ChecklistStatus.FAILED
                    else -> ChecklistStatus.PENDING
                }
                if (title.isNotEmpty()) {
                    parsedFromMd.add(ChecklistStepItem(title = title, status = st))
                }
            }
            if (parsedFromMd.isNotEmpty()) return parsedFromMd
        }

        // 回退至 JSON 解析 args.steps 或 metadata.toolCall.arguments_json
        val rawArr = try {
            when {
                !argStepsJson.isNullOrBlank() -> JSONArray(argStepsJson)
                toolArgsJson.isNotBlank() -> JSONObject(toolArgsJson).optJSONArray("steps")
                else -> null
            }
        } catch (_: Throwable) {
            null
        } ?: return emptyList()

        val out = mutableListOf<ChecklistStepItem>()
        for (i in 0 until rawArr.length()) {
            val obj = rawArr.optJSONObject(i) ?: continue
            val title = obj.optString("title", "").trim()
            if (title.isEmpty()) continue
            val st = when (obj.optString("status", "pending").lowercase()) {
                "in_progress" -> ChecklistStatus.IN_PROGRESS
                "done" -> ChecklistStatus.DONE
                "skipped" -> ChecklistStatus.SKIPPED
                "failed" -> ChecklistStatus.FAILED
                else -> ChecklistStatus.PENDING
            }
            out.add(ChecklistStepItem(title = title, status = st))
        }
        return out
    }

    private fun decodeGrepSearchStep(r: ProtoReader, step: ConversationStep) {
        var query = ""
        var total = 0
        var searchPath = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> query = r.readString()
                7 -> total = r.readRawVarintInt()
                11 -> searchPath = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        if (step.toolSummary.isEmpty() && query.isNotEmpty()) {
            step.toolSummary = if (total > 0) "代码检索 \"$query\" ($total 条)" else "代码检索 \"$query\""
        }
        if (searchPath.isNotEmpty()) {
            step.detailSubtitle = extractBasename(searchPath)
        }
    }

    private fun decodeViewFileStep(r: ProtoReader, step: ConversationStep) {
        var uri = ""
        var startLine = 0
        var endLine = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> uri = r.readString()
                2 -> startLine = r.readRawVarintInt()
                3 -> endLine = r.readRawVarintInt()
                else -> r.skipField(tag.wireType)
            }
        }
        if (uri.isNotEmpty()) {
            val base = extractBasename(uri)
            val range = if (startLine > 0 && endLine >= startLine) ":$startLine-$endLine" else ""
            if (step.toolSummary.isEmpty()) {
                step.toolSummary = "阅读文件 $base$range"
            }
            step.detailSubtitle = uri
        }
    }

    private fun decodeListDirectoryStep(r: ProtoReader, step: ConversationStep) {
        var uri = ""
        var count = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> uri = r.readString()
                2, 3 -> {
                    count++
                    r.skipField(tag.wireType)
                }
                else -> r.skipField(tag.wireType)
            }
        }
        if (uri.isNotEmpty() && step.toolSummary.isEmpty()) {
            val base = extractBasename(uri)
            step.toolSummary = if (count > 0) "浏览目录 $base ($count 项)" else "浏览目录 $base"
        }
    }

    private fun decodeWriteToFileStep(r: ProtoReader, step: ConversationStep) {
        var targetUri = ""
        var created = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> targetUri = r.readString()
                4 -> created = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        if (targetUri.isNotEmpty()) {
            step.editTargetUri = targetUri
            if (step.toolSummary.isEmpty()) {
                val base = extractBasename(targetUri)
                step.toolSummary = if (created) "新建文件 $base" else "写入文件 $base"
            }
        }
    }

    private fun decodeFindStep(r: ProtoReader, step: ConversationStep) {
        var pattern = ""
        var total = 0
        var dir = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> pattern = r.readString()
                7 -> total = r.readRawVarintInt()
                10 -> dir = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        if (step.toolSummary.isEmpty() && pattern.isNotEmpty()) {
            step.toolSummary = if (total > 0) "查找文件 $pattern ($total 项)" else "查找文件 $pattern"
        }
        if (dir.isNotEmpty()) {
            step.detailSubtitle = extractBasename(dir)
        }
    }

    private fun decodeSearchWebStep(r: ProtoReader, step: ConversationStep) {
        var query = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> query = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        if (step.toolSummary.isEmpty() && query.isNotEmpty()) {
            step.toolSummary = "网络检索：$query"
        }
    }

    private fun decodeInvokeSubagentStep(r: ProtoReader, step: ConversationStep) {
        var name = ""
        var prompt = ""
        var singleConvId = ""
        val specs = mutableListOf<SubagentSpecInfo>()
        val resultConvIds = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> name = r.readString()
                tag.fieldNumber == 2 -> prompt = r.readString()
                tag.fieldNumber == 5 -> singleConvId = r.readString()
                tag.fieldNumber == 9 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    specs.add(decodeSubagentSpec(r.readSubReader()))
                tag.fieldNumber == 10 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val rr = r.readSubReader()
                    var cid = ""
                    while (rr.hasMore()) {
                        val rt = rr.readTag() ?: break
                        if (rt.fieldNumber == 1) {
                            cid = rr.readString()
                        } else {
                            rr.skipField(rt.wireType)
                        }
                    }
                    resultConvIds.add(cid)
                }
                else -> r.skipField(tag.wireType)
            }
        }

        val calls = mutableListOf<SubagentInvocationItem>()
        if (specs.isNotEmpty() || resultConvIds.isNotEmpty()) {
            val count = maxOf(specs.size, resultConvIds.size)
            for (i in 0 until count) {
                val spec = specs.getOrNull(i)
                val cid = resultConvIds.getOrNull(i).orEmpty().ifEmpty {
                    if (i == 0) singleConvId else ""
                }
                val typeName = spec?.typeName.orEmpty().ifEmpty { name }
                val role = spec?.role.orEmpty().ifEmpty { name }
                calls.add(
                    SubagentInvocationItem(
                        conversationId = cid,
                        typeName = typeName,
                        role = role,
                        prompt = spec?.initialPrompt.orEmpty().ifEmpty { prompt },
                        modelEnum = spec?.modelEnum ?: 0,
                        modelTier = spec?.modelTier ?: 0,
                        modelOption = spec?.modelOption.orEmpty(),
                        isBrowser = typeName.equals("browser", ignoreCase = true)
                    )
                )
            }
        } else if (name.isNotEmpty() || prompt.isNotEmpty() || singleConvId.isNotEmpty()) {
            calls.add(
                SubagentInvocationItem(
                    conversationId = singleConvId,
                    typeName = name,
                    role = name,
                    prompt = prompt,
                    isBrowser = name.equals("browser", ignoreCase = true)
                )
            )
        }

        if (calls.isNotEmpty()) {
            step.subagentCalls = calls
            step.kind = StepVisualKind.SUBAGENT_CALL
            val first = calls.first()
            val label = first.role.ifEmpty { first.typeName }.ifEmpty { "子智能体" }
            if (step.toolSummary.isEmpty()) {
                step.toolSummary = if (calls.size > 1) {
                    "调用 ${calls.size} 个子智能体：$label 等"
                } else {
                    "调用子智能体：$label"
                }
            }
            if (first.prompt.isNotEmpty() && step.detailSubtitle.isEmpty()) {
                step.detailSubtitle = first.prompt.take(90)
            }
        } else {
            if (step.toolSummary.isEmpty()) {
                step.toolSummary = if (name.isNotEmpty()) "调用子智能体：$name" else "调用子智能体"
            }
            if (prompt.isNotEmpty() && step.detailSubtitle.isEmpty()) {
                step.detailSubtitle = prompt.take(80)
            }
        }
    }

    private fun decodeBrowserSubagentStep(r: ProtoReader, step: ConversationStep) {
        var task = ""
        var result = ""
        var taskName = ""
        var subagentId = ""
        var reusedId = ""
        var taskSummary = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> task = r.readString()
                2 -> result = r.readString()
                3 -> taskName = r.readString()
                8 -> subagentId = r.readString()
                9 -> reusedId = r.readString()
                13 -> taskSummary = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        val cid = subagentId.ifEmpty { reusedId }
        val displayRole = taskName.ifEmpty { "浏览器子智能体" }
        step.subagentCalls = listOf(
            SubagentInvocationItem(
                conversationId = cid,
                typeName = "browser",
                role = displayRole,
                prompt = task.ifEmpty { taskSummary },
                taskName = taskName,
                isBrowser = true
            )
        )
        step.kind = StepVisualKind.SUBAGENT_CALL
        if (step.toolSummary.isEmpty()) {
            step.toolSummary = taskName.ifEmpty { taskSummary.ifEmpty { "浏览器子智能体" } }
        }
        if (step.detailSubtitle.isEmpty()) {
            step.detailSubtitle = result.ifEmpty { task }.take(90)
        }
    }

    private fun applyBrowserStepSummary(fieldNumber: Int, hint: String, step: ConversationStep) {
        val actionLabel = when (fieldNumber) {
            67 -> "打开网页"
            73 -> "执行页面脚本"
            74 -> "列出浏览器标签页"
            75 -> "截取页面画面"
            76, 91 -> "点击页面元素"
            78 -> "捕获控制台日志"
            79, 80 -> "读取网页内容"
            86 -> "页面输入文本"
            87 -> "移动页面鼠标"
            88 -> "选择下拉选项"
            89 -> "向上滚动页面"
            90 -> "向下滚动页面"
            92 -> "模拟按键操作"
            101, 125 -> "滚动页面"
            109 -> "调整浏览器窗口"
            110 -> "拖拽页面元素"
            134 -> "释放鼠标按键"
            135 -> "按下鼠标按键"
            137, 138 -> "检查网络请求"
            139 -> "刷新网页"
            else -> "浏览器操作"
        }
        if (step.toolSummary.isEmpty()) {
            step.toolSummary = if (hint.isNotEmpty()) "$actionLabel：${hint.take(36)}" else actionLabel
        }
        if (hint.isNotEmpty() && step.detailSubtitle.isEmpty()) {
            step.detailSubtitle = hint.take(90)
        }
    }

    private fun decodeAskQuestionStep(r: ProtoReader, step: ConversationStep) {
        val qs = decodeAskQuestionEntries(r)
        if (qs.isNotEmpty()) {
            step.askQuestions = qs
            step.kind = StepVisualKind.ASK_QUESTION
            if (step.toolSummary.isEmpty()) {
                step.toolSummary = qs.first().question
            }
        }
    }

    private fun decodeAskQuestionEntries(r: ProtoReader): List<AskQuestionEntryInfo> {
        val out = mutableListOf<AskQuestionEntryInfo>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                val entry = decodeSingleAskQuestionEntry(r.readSubReader())
                if (entry.question.isNotEmpty()) out.add(entry)
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    private fun decodeSingleAskQuestionEntry(r: ProtoReader): AskQuestionEntryInfo {
        var question = ""
        val options = mutableListOf<AskQuestionOptionItem>()
        var multi = false
        val selectedIds = mutableListOf<String>()
        var writeIn = ""
        var skipped = false
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> question = r.readString()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        options.add(decodeAskQuestionOption(r.readSubReader()))
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                3 -> multi = r.readBool()
                4 -> {
                    val sid = r.readString()
                    if (sid.isNotEmpty()) selectedIds.add(sid)
                }
                5 -> writeIn = r.readString()
                6 -> skipped = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return AskQuestionEntryInfo(
            question = question,
            options = options,
            isMultiSelect = multi,
            selectedOptionIds = selectedIds,
            writeInResponse = writeIn,
            skipped = skipped
        )
    }

    private fun decodeAskQuestionOption(r: ProtoReader): AskQuestionOptionItem {
        var id = ""
        var text = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> id = r.readString()
                2 -> text = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return AskQuestionOptionItem(id = id, text = text.ifEmpty { id })
    }

    private fun decodeRunCommandStep(r: ProtoReader, step: ConversationStep) {
        var fullOut = ""
        var snapshotOut = ""
        var stdoutText = ""
        var stderrText = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                2 -> step.cwd = r.readString()
                4 -> stdoutText = r.readString()
                5 -> stderrText = r.readString()
                6 -> step.exitCode = r.readInt32()
                14 -> step.userRejected = r.readBool()
                21 -> fullOut = decodeRunCommandOutput(r.readSubReader())
                23 -> step.commandLine = r.readString()
                25 -> step.proposedCommandLine = r.readString()
                26 -> snapshotOut = decodeRunCommandOutput(r.readSubReader())
                else -> r.skipField(tag.wireType)
            }
        }
        step.commandOutput = when {
            fullOut.isNotEmpty() -> fullOut
            snapshotOut.isNotEmpty() -> snapshotOut
            else -> listOf(stdoutText, stderrText).filter { it.isNotEmpty() }.joinToString("\n")
        }
    }

    private fun decodeRunCommandOutput(r: ProtoReader): String {
        var full = ""
        var truncated = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> full = r.readString()
                2 -> truncated = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return full.ifEmpty { truncated }
    }

    private fun decodeCodeActionStep(r: ProtoReader, step: ConversationStep) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                8 -> step.editInstruction = r.readString()
                25 -> {
                    val perm = decodeFilePermissionSpec(r.readSubReader())
                    if (perm.path.isNotEmpty()) {
                        step.editTargetUri = perm.path
                    }
                }
                28 -> decodeDiffStats(r.readSubReader(), step)
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun decodeDiffStats(r: ProtoReader, step: ConversationStep) {
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> step.editAdditions = r.readInt32()
                2 -> step.editDeletions = r.readInt32()
                else -> r.skipField(tag.wireType)
            }
        }
    }

    private fun decodeRequestedInteraction(r: ProtoReader, stepIndex: Int): PendingInteractionInfo? {
        var info: PendingInteractionInfo? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                3 -> {
                    val cmd = extractReadableTextFromProto(r.readBytes(), 1)
                    info = PendingInteractionInfo(
                        kind = InteractionKind.RUN_COMMAND,
                        stepIndex = stepIndex,
                        title = "请求执行终端命令",
                        detail = cmd,
                        proposedCommand = cmd,
                        targetPath = "",
                        reason = "",
                        actionDescription = ""
                    )
                }
                16 -> {
                    r.skipField(tag.wireType)
                    info = PendingInteractionInfo(
                        kind = InteractionKind.SEND_COMMAND_INPUT,
                        stepIndex = stepIndex,
                        title = "请求向终端发送输入",
                        detail = "后台进程正等待输入确认",
                        proposedCommand = "",
                        targetPath = "",
                        reason = "",
                        actionDescription = ""
                    )
                }
                19 -> {
                    val fp = decodeFilePermissionSpec(r.readSubReader())
                    info = PendingInteractionInfo(
                        kind = InteractionKind.FILE_PERMISSION,
                        stepIndex = stepIndex,
                        title = if (fp.isDir) "请求目录访问权限" else "请求文件操作权限",
                        detail = fp.reason.ifEmpty { fp.path },
                        proposedCommand = "",
                        targetPath = fp.path,
                        reason = fp.reason,
                        actionDescription = ""
                    )
                }
                21 -> {
                    val perm = decodePermissionSpec(r.readSubReader())
                    val mainDetail = perm.actionDescription.ifEmpty {
                        perm.reason.ifEmpty { perm.target }
                    }
                    info = PendingInteractionInfo(
                        kind = InteractionKind.PERMISSION,
                        stepIndex = stepIndex,
                        title = if (perm.action.isNotEmpty()) "请求权限：${perm.action}" else "敏感操作审批",
                        detail = mainDetail,
                        proposedCommand = "",
                        targetPath = perm.target,
                        reason = perm.reason,
                        actionDescription = perm.actionDescription
                    )
                }
                22 -> {
                    val qs = decodeAskQuestionEntries(r.readSubReader())
                    info = PendingInteractionInfo(
                        kind = InteractionKind.ASK_QUESTION,
                        stepIndex = stepIndex,
                        title = "需要回答确认",
                        detail = qs.firstOrNull()?.question.orEmpty(),
                        proposedCommand = "",
                        targetPath = "",
                        reason = "",
                        actionDescription = "",
                        askQuestions = qs
                    )
                }
                23 -> {
                    r.skipField(tag.wireType)
                    info = PendingInteractionInfo(
                        kind = InteractionKind.APPROVAL,
                        stepIndex = stepIndex,
                        title = "等待操作审批",
                        detail = "需要确认是否继续执行当前步骤",
                        proposedCommand = "",
                        targetPath = "",
                        reason = "",
                        actionDescription = ""
                    )
                }
                else -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val desc = extractReadableTextFromProto(r.readBytes(), 1)
                        if (info == null) {
                            info = PendingInteractionInfo(
                                kind = InteractionKind.OTHER,
                                stepIndex = stepIndex,
                                title = "待处理交互确认",
                                detail = desc.ifEmpty { "该交互类型建议切回网页版或允许继续" },
                                proposedCommand = "",
                                targetPath = "",
                                reason = "",
                                actionDescription = ""
                            )
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
            }
        }
        return info
    }

    private fun decodeFilePermissionSpec(r: ProtoReader): FilePermissionParsed {
        val out = FilePermissionParsed()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> out.path = r.readString()
                2 -> out.isDir = r.readBool()
                3 -> out.reason = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return out
    }

    private fun decodePermissionSpec(r: ProtoReader): PermissionSpecParsed {
        val out = PermissionSpecParsed()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> {
                    val res = decodePermissionResource(r.readSubReader())
                    out.action = res.first
                    out.target = res.second
                }
                4 -> out.reason = r.readString()
                5 -> out.actionDescription = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return out
    }

    private fun decodePermissionResource(r: ProtoReader): Pair<String, String> {
        var action = ""
        var target = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> action = r.readString()
                2 -> target = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return action to target
    }

    fun encodeGetCascadeTrajectoryRequest(cascadeId: String): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(3, TRAJECTORY_VERBOSITY_PROD_UI, writeIfZero = true)
        return w.toBytes()
    }

    fun decodeGetCascadeTrajectoryResponse(bytes: ByteArray): AgentStateUpdateData {
        val stepsUpdate = StepsUpdateData()
        val out = AgentStateUpdateData(stepsUpdate = stepsUpdate)
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED -> {
                    val tr = r.readSubReader()
                    while (tr.hasMore()) {
                        val tt = tr.readTag() ?: break
                        when {
                            tt.fieldNumber == 1 -> out.trajectoryId = tr.readString()
                            tt.fieldNumber == 2 && tt.wireType == WIRE_LENGTH_DELIMITED -> {
                                val idx = stepsUpdate.steps.size
                                stepsUpdate.indices.add(idx)
                                stepsUpdate.steps.add(decodeStep(tr.readSubReader(), idx))
                            }
                            else -> tr.skipField(tt.wireType)
                        }
                    }
                }
                tag.fieldNumber == 2 -> out.status = r.readInt32()
                tag.fieldNumber == 3 -> stepsUpdate.totalLength = r.readRawVarintInt()
                else -> r.skipField(tag.wireType)
            }
        }
        return out
    }

    fun encodeStartCascadeRequest(workspaceUris: List<String>, requestedModelEnum: Int = 0): ByteArray {
        val w = ProtoWriter()
        w.writeMessage(1, encodeMetadata())
        for (uri in workspaceUris) {
            w.writeString(8, uri)
        }
        if (requestedModelEnum > 0) {
            w.writeInt32(14, requestedModelEnum)
        }
        return w.toBytes()
    }

    fun decodeStartCascadeResponse(bytes: ByteArray): String {
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1) {
                return r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    fun encodeSendUserMessageRequest(
        cascadeId: String,
        text: String,
        selectedModel: RemoteModelOption?,
        mediaRefs: List<UploadedMediaRef>,
        clientMessageId: String
    ): ByteArray {
        val selection = selectedModel?.let {
            ModelSelection(
                primaryModel = it,
                displayPath = listOf(it.label),
                compactBadge = it.label
            )
        }
        return encodeSendUserMessageRequest(cascadeId, text, selection, mediaRefs, clientMessageId)
    }

    fun encodeSendUserMessageRequest(
        cascadeId: String,
        text: String,
        selection: ModelSelection?,
        mediaRefs: List<UploadedMediaRef>,
        clientMessageId: String
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)

        if (text.isNotEmpty()) {
            val itemW = ProtoWriter()
            itemW.writeString(1, text)
            w.writeMessage(2, itemW.toBytes())
        }

        w.writeMessage(3, encodeMetadata())

        val planTarget = selection?.effectivePlanModel
        if (planTarget != null) {
            val plannerW = ProtoWriter()
            if (planTarget.modelEnum > 0) {
                plannerW.writeInt32(1, planTarget.modelEnum)
                val moaW = ProtoWriter()
                moaW.writeInt32(1, planTarget.modelEnum)
                plannerW.writeMessage(15, moaW.toBytes())
            } else if (planTarget.aliasEnum > 0) {
                val moaW = ProtoWriter()
                moaW.writeInt32(2, planTarget.aliasEnum)
                plannerW.writeMessage(15, moaW.toBytes())
            }
            val idOrLabel = planTarget.modelId.ifEmpty { planTarget.label }
            if (idOrLabel.isNotEmpty()) {
                plannerW.writeString(28, idOrLabel)
            }

            // Orchestrator 选定特定 Planner 且不同于默认 Executor 时写入 PlanExecuteConfig (field 60 -> 1: execution_model)
            val execTarget = selection.orchestratorExecutor
            if (selection.isOrchestrator &&
                selection.orchestratorPlanner != null &&
                execTarget != null &&
                execTarget.modelEnum > 0 &&
                execTarget.modelEnum != planTarget.modelEnum
            ) {
                val planExecW = ProtoWriter()
                planExecW.writeInt32(1, execTarget.modelEnum)
                plannerW.writeMessage(60, planExecW.toBytes())
            }

            val cfgW = ProtoWriter()
            cfgW.writeMessage(1, plannerW.toBytes())

            // 若选择非默认上下文窗口，写入 CheckpointConfig (field 2 -> 36: context_window)
            val cwName = selection.contextWindowName
            if (cwName.isNotEmpty() && !cwName.equals("Default", ignoreCase = true)) {
                val ckptW = ProtoWriter()
                ckptW.writeString(36, cwName)
                cfgW.writeMessage(2, ckptW.toBytes())
            }

            w.writeMessage(5, cfgW.toBytes())
        }

        for (ref in mediaRefs) {
            val mediaW = ProtoWriter()
            mediaW.writeString(1, ref.mimeType)
            mediaW.writeString(5, ref.uri)
            mediaW.writeString(9, ref.displayName)
            w.writeMessage(14, mediaW.toBytes())
        }

        if (clientMessageId.isNotEmpty()) {
            w.writeString(29, clientMessageId)
        }
        return w.toBytes()
    }

    fun encodeCancelCascadeRequest(cascadeId: String): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)
        return w.toBytes()
    }

    fun encodeHandleUserInteractionRequest(
        cascadeId: String,
        trajectoryId: String,
        stepIndex: Int,
        interaction: PendingInteractionInfo,
        allow: Boolean,
        editedCommand: String = ""
    ): ByteArray {
        val outer = ProtoWriter()
        outer.writeString(1, cascadeId)

        val inner = ProtoWriter()
        if (trajectoryId.isNotEmpty()) {
            inner.writeString(1, trajectoryId)
        }
        inner.writeUInt32(2, stepIndex.toLong(), writeIfZero = true)

        when (interaction.kind) {
            InteractionKind.RUN_COMMAND -> {
                val sub = ProtoWriter()
                sub.writeBool(1, allow, writeIfFalse = true)
                if (interaction.proposedCommand.isNotEmpty()) {
                    sub.writeString(2, interaction.proposedCommand)
                }
                val finalCmd = editedCommand.ifEmpty { interaction.proposedCommand }
                if (finalCmd.isNotEmpty()) {
                    sub.writeString(3, finalCmd)
                }
                inner.writeMessage(5, sub.toBytes(), writeIfEmpty = true)
            }
            InteractionKind.SEND_COMMAND_INPUT -> {
                val sub = ProtoWriter()
                sub.writeBool(1, allow, writeIfFalse = true)
                inner.writeMessage(16, sub.toBytes(), writeIfEmpty = true)
            }
            InteractionKind.FILE_PERMISSION -> {
                val sub = ProtoWriter()
                sub.writeBool(1, allow, writeIfFalse = true)
                sub.writeInt32(2, PermissionScope.ONCE, writeIfZero = true)
                if (interaction.targetPath.isNotEmpty()) {
                    sub.writeString(3, interaction.targetPath)
                }
                inner.writeMessage(19, sub.toBytes(), writeIfEmpty = true)
            }
            InteractionKind.PERMISSION -> {
                val sub = ProtoWriter()
                sub.writeBool(1, allow, writeIfFalse = true)
                sub.writeInt32(2, PermissionScope.ONCE, writeIfZero = true)
                inner.writeMessage(21, sub.toBytes(), writeIfEmpty = true)
            }
            else -> {
                val sub = ProtoWriter()
                sub.writeBool(1, allow, writeIfFalse = true)
                inner.writeMessage(23, sub.toBytes(), writeIfEmpty = true)
            }
        }

        outer.writeMessage(2, inner.toBytes(), writeIfEmpty = true)
        return outer.toBytes()
    }

    /**
     * 编码 AskQuestion 问答提交请求（CascadeUserInteraction.ask_question field 22）
     */
    fun encodeHandleAskQuestionRequest(
        cascadeId: String,
        trajectoryId: String,
        stepIndex: Int,
        questions: List<AskQuestionEntryInfo>,
        answers: List<AskQuestionAnswer>,
        cancelled: Boolean
    ): ByteArray {
        val outer = ProtoWriter()
        outer.writeString(1, cascadeId)

        val inner = ProtoWriter()
        if (trajectoryId.isNotEmpty()) {
            inner.writeString(1, trajectoryId)
        }
        inner.writeUInt32(2, stepIndex.toLong(), writeIfZero = true)

        val askW = ProtoWriter()
        questions.forEachIndexed { idx, q ->
            val ans = answers.getOrNull(idx) ?: AskQuestionAnswer(skipped = cancelled)
            val entryW = ProtoWriter()
            entryW.writeString(1, q.question)
            for (opt in q.options) {
                val optW = ProtoWriter()
                optW.writeString(1, opt.id)
                optW.writeString(2, opt.text)
                entryW.writeMessage(2, optW.toBytes())
            }
            entryW.writeBool(3, q.isMultiSelect, writeIfFalse = true)
            for (sid in ans.selectedOptionIds) {
                entryW.writeString(4, sid)
            }
            if (ans.writeInResponse.isNotEmpty()) {
                entryW.writeString(5, ans.writeInResponse)
            }
            entryW.writeBool(6, ans.skipped || cancelled, writeIfFalse = false)
            askW.writeMessage(1, entryW.toBytes())
        }
        askW.writeBool(2, cancelled, writeIfFalse = true)
        inner.writeMessage(22, askW.toBytes(), writeIfEmpty = true)

        outer.writeMessage(2, inner.toBytes(), writeIfEmpty = true)
        return outer.toBytes()
    }

    fun encodeGetTurnDiffRequest(conversationId: String, stepIndex: Int): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, conversationId)
        w.writeUInt32(2, stepIndex.toLong(), writeIfZero = true)
        return w.toBytes()
    }

    fun decodeGetTurnDiffResponse(bytes: ByteArray, stepIndex: Int): TurnDiffData {
        val diff = TurnDiffData(stepIndex = stepIndex)
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> decodeFileDiffEntry(r.readSubReader())?.let { diff.files.add(it) }
                2 -> diff.totalAdditions = r.readInt32()
                3 -> diff.totalDeletions = r.readInt32()
                else -> r.skipField(tag.wireType)
            }
        }
        return diff
    }

    private fun decodeFileDiffEntry(r: ProtoReader): TurnFileDiff? {
        var keyUri = ""
        var fileVal: TurnFileDiff? = null
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> keyUri = r.readString()
                tag.fieldNumber == 2 && tag.wireType == WIRE_LENGTH_DELIMITED ->
                    fileVal = decodeFileDiffData(r.readSubReader())
                else -> r.skipField(tag.wireType)
            }
        }
        if (keyUri.isEmpty()) return null
        val out = fileVal ?: TurnFileDiff()
        out.fileUri = keyUri
        out.displayPath = extractBasename(keyUri)
        return out
    }

    private fun decodeFileDiffData(r: ProtoReader): TurnFileDiff {
        val out = TurnFileDiff()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> out.additions = r.readInt32()
                2 -> out.deletions = r.readInt32()
                3 -> out.originalContents = r.readString()
                4 -> out.modifiedContents = r.readString()
                5 -> out.isArtifactFile = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return out
    }

    fun encodeSaveMediaAsArtifactRequest(
        mimeType: String,
        inlineData: ByteArray,
        displayName: String
    ): ByteArray {
        val mediaW = ProtoWriter()
        mediaW.writeString(1, mimeType)
        mediaW.writeBytes(2, inlineData)
        mediaW.writeString(9, displayName)

        val w = ProtoWriter()
        w.writeMessage(1, mediaW.toBytes())
        return w.toBytes()
    }

    fun decodeSaveMediaAsArtifactResponse(bytes: ByteArray): String {
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1) {
                return r.readString()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return ""
    }

    /**
     * 编码 StatUriRequest（exa.language_server_pb.StatUriRequest）
     */
    fun encodeStatUriRequest(
        uri: String,
        conversationId: String = "",
        userInitiated: Boolean = true,
        maxContentBytes: Long = 10L * 1024L * 1024L
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, uri)
        if (conversationId.isNotEmpty()) {
            w.writeString(2, conversationId)
        }
        w.writeBool(3, userInitiated, writeIfFalse = false)
        if (maxContentBytes > 0L) {
            w.writeVarint(4, maxContentBytes, writeIfZero = false)
        }
        return w.toBytes()
    }

    /**
     * 解码 StatUriResponse（exa.language_server_pb.StatUriResponse）
     */
    fun decodeStatUriResponse(bytes: ByteArray): StatUriResult {
        var fileType = RemoteFileType.UNSPECIFIED
        var modTimeSec = 0L
        var normalizedUri = ""
        var sizeBytes = 0L
        var inlineContent: ByteArray? = null
        var hasInline = false
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> fileType = r.readInt32()
                2 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        modTimeSec = decodeTimestampSec(r.readSubReader())
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                3 -> normalizedUri = r.readString()
                4 -> sizeBytes = r.readRawVarintLong()
                5 -> {
                    if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                        val raw = r.readBytes()
                        hasInline = true
                        if (raw.size <= 25 * 1024 * 1024) {
                            inlineContent = raw
                        }
                    } else {
                        r.skipField(tag.wireType)
                    }
                }
                else -> r.skipField(tag.wireType)
            }
        }
        return StatUriResult(
            fileType = fileType,
            modTimeSec = modTimeSec,
            normalizedUri = normalizedUri,
            sizeBytes = sizeBytes,
            inlineContent = inlineContent,
            hasInlineContent = hasInline
        )
    }

    /**
     * 编码 ReadFileRequest（exa.language_server_pb.ReadFileRequest）
     */
    fun encodeReadFileRequest(
        uri: String,
        conversationId: String = "",
        userInitiated: Boolean = true,
        offset: Long? = null
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, uri)
        if (conversationId.isNotEmpty()) {
            w.writeString(2, conversationId)
        }
        w.writeBool(3, userInitiated, writeIfFalse = false)
        if (offset != null && offset >= 0L) {
            w.writeVarint(4, offset, writeIfZero = true)
        }
        return w.toBytes()
    }

    /**
     * 解码 ReadFileResponse（exa.language_server_pb.ReadFileResponse）
     */
    fun decodeReadFileResponse(bytes: ByteArray): ReadFileResult {
        var content = ByteArray(0)
        var languageEnum = 0
        var truncated = false
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> content = if (tag.wireType == WIRE_LENGTH_DELIMITED) r.readBytes() else {
                    r.skipField(tag.wireType); content
                }
                2 -> languageEnum = r.readInt32()
                3 -> truncated = r.readBool()
                else -> r.skipField(tag.wireType)
            }
        }
        return ReadFileResult(
            content = content,
            languageEnum = languageEnum,
            truncated = truncated
        )
    }

    /**
     * 编码 GetRevertPreviewRequest（stepIndex 为保留截止索引，通常为 targetStepIndex - 1）
     */
    fun encodeGetRevertPreviewRequest(cascadeId: String, keepUpToStepIndex: Int): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, keepUpToStepIndex, writeIfZero = true)
        w.writeMessage(3, encodeMetadata())
        return w.toBytes()
    }

    /**
     * 解码 GetRevertPreviewResponse（提取将被回滚的文件变更列表）
     */
    fun decodeGetRevertPreviewResponse(bytes: ByteArray): List<RevertFilePreviewItem> {
        val out = mutableListOf<RevertFilePreviewItem>()
        val r = ProtoReader(bytes)
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1 && tag.wireType == WIRE_LENGTH_DELIMITED) {
                val sub = r.readSubReader()
                var uri = ""
                var actionType = 0
                while (sub.hasMore()) {
                    val st = sub.readTag() ?: break
                    when (st.fieldNumber) {
                        1 -> uri = sub.readString()
                        3 -> actionType = sub.readInt32()
                        else -> sub.skipField(st.wireType)
                    }
                }
                if (uri.isNotEmpty()) {
                    out.add(
                        RevertFilePreviewItem(
                            fileUri = uri,
                            displayPath = extractBasename(uri),
                            actionType = actionType
                        )
                    )
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return out
    }

    /**
     * 编码 RevertToCascadeStepRequest（stepIndex = targetStepIndex - 1，conversationOnly 控制是否仅撤回对话保留代码）
     */
    fun encodeRevertToCascadeStepRequest(
        cascadeId: String,
        keepUpToStepIndex: Int,
        conversationOnly: Boolean = false
    ): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, keepUpToStepIndex, writeIfZero = true)
        w.writeMessage(3, encodeMetadata())
        w.writeBool(6, conversationOnly, writeIfFalse = false)
        return w.toBytes()
    }

    /**
     * 编码 DeleteQueuedUserInputStepRequest
     */
    fun encodeDeleteQueuedUserInputStepRequest(cascadeId: String, stepIndex: Int): ByteArray {
        val w = ProtoWriter()
        w.writeString(1, cascadeId)
        w.writeInt32(2, stepIndex, writeIfZero = true)
        return w.toBytes()
    }

    private fun decodeTimestampSec(r: ProtoReader): Long {
        var sec = 0L
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.fieldNumber == 1) {
                sec = r.readRawVarintLong()
            } else {
                r.skipField(tag.wireType)
            }
        }
        return sec
    }

    private fun decodeDurationSec(r: ProtoReader): Long = decodeTimestampSec(r)

    private fun decodeSlice(r: ProtoReader): Pair<Int, Int> {
        var start = 0
        var end = 0
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when (tag.fieldNumber) {
                1 -> start = r.readInt32()
                2 -> end = r.readInt32()
                else -> r.skipField(tag.wireType)
            }
        }
        return start to end
    }

    private fun decodeWorkspaceMetadata(r: ProtoReader): Pair<String, String> {
        var uri = ""
        var branch = ""
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            when {
                tag.fieldNumber == 1 -> uri = r.readString()
                tag.fieldNumber == 2 && uri.isEmpty() -> uri = r.readString()
                tag.fieldNumber == 4 -> branch = r.readString()
                else -> r.skipField(tag.wireType)
            }
        }
        return uri to branch
    }

    private fun extractReadableTextFromProto(bytes: ByteArray, depth: Int): String {
        if (bytes.isEmpty() || depth > 3) return ""
        val r = ProtoReader(bytes)
        val candidates = mutableListOf<String>()
        while (r.hasMore()) {
            val tag = r.readTag() ?: break
            if (tag.wireType == WIRE_LENGTH_DELIMITED) {
                val raw = r.readBytes()
                if (raw.isEmpty()) continue
                val nested = if (depth < 3) extractReadableTextFromProto(raw, depth + 1) else ""
                if (nested.isNotEmpty() && looksLikeReadableText(nested)) {
                    candidates.add(nested)
                    continue
                }
                val str = utf8Decode(raw)
                if (looksLikeReadableText(str)) {
                    candidates.add(str.trim())
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return candidates.firstOrNull() ?: ""
    }

    private fun looksLikeReadableText(text: String): Boolean {
        val s = text.trim()
        if (s.length < 2 || s.contains('\uFFFD')) return false
        for (ch in s) {
            val c = ch.code
            if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
                return false
            }
        }
        return true
    }

    private fun extractBasename(uriOrPath: String): String {
        val clean = uriOrPath.trimEnd('/')
        val slashIdx = clean.lastIndexOf('/')
        val backIdx = clean.lastIndexOf('\\')
        val idx = maxOf(slashIdx, backIdx)
        val base = if (idx >= 0) clean.substring(idx + 1) else clean
        return try {
            URLDecoder.decode(base, "UTF-8")
        } catch (_: Throwable) {
            base
        }
    }

    private class CascadeModelConfigDataParsed {
        val models = mutableListOf<RemoteModelOption>()
        val sorts = mutableListOf<ModelSortSection>()
        val groupedModels = mutableListOf<ModelVariantGroup>()
    }

    private data class FilePermissionParsed(
        var path: String = "",
        var isDir: Boolean = false,
        var reason: String = ""
    )

    private data class PermissionSpecParsed(
        var action: String = "",
        var target: String = "",
        var reason: String = "",
        var actionDescription: String = ""
    )
}
