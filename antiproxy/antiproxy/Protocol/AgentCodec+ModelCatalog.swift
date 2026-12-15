import Foundation

nonisolated extension AgentCodec {
    private static let modelEffortParenRegex = try! NSRegularExpression(
        pattern: "^(.+?)\\s*\\((Minimal|Low|Medium|High|Extra High|Fast|Thinking|Reasoning)\\)\\s*$",
        options: [.caseInsensitive]
    )
    private static let modelEffortSuffixRegex = try! NSRegularExpression(
        pattern: "^(.+?)\\s+(Minimal|Low|Medium|High|Extra High|Fast|Thinking|Reasoning)\\s*$",
        options: [.caseInsensitive]
    )
    private static let executorTokenRegex = try! NSRegularExpression(
        pattern: "(^|[-_\\s(])(hydrogen|flash|mini|lite|sonnet|haiku)($|[-_\\s)])",
        options: [.caseInsensitive]
    )

    nonisolated struct CascadeModelConfigDataParsed {
        var models: [RemoteModelOption] = []
        var sorts: [ModelSortSection] = []
        var groupedModels: [ModelVariantGroup] = []
    }

    private nonisolated struct DecodedQuotaInfo {
        let remainingFraction: Float
        let resetTimeSec: Int64
    }

    static func decodeCascadeModelConfigData(_ r: ProtoReader) -> CascadeModelConfigDataParsed {
        var parsed = CascadeModelConfigDataParsed()
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 && tag.wireType == ProtoWireType.lengthDelimited {
                let model = decodeClientModelConfig(r.readSubReader())
                if !model.label.isEmpty {
                    parsed.models.append(model)
                }
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                let sort = decodeClientModelSort(r.readSubReader())
                if !sort.groups.isEmpty {
                    parsed.sorts.append(sort)
                }
            } else if tag.fieldNumber == 7 && tag.wireType == ProtoWireType.lengthDelimited {
                if let entry = decodeGroupedModelEntry(r.readSubReader()) {
                    parsed.groupedModels.append(entry)
                }
            } else {
                r.skipField(tag.wireType)
            }
        }
        return parsed
    }

    private static func decodeClientModelSort(_ r: ProtoReader) -> ModelSortSection {
        var name = ""
        var groups: [ModelSortGroup] = []
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1:
                name = r.readString()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let grp = decodeClientModelGroup(r.readSubReader())
                    if !grp.modelLabels.isEmpty {
                        groups.append(grp)
                    }
                } else {
                    r.skipField(tag.wireType)
                }
            default:
                r.skipField(tag.wireType)
            }
        }
        return ModelSortSection(name: name, groups: groups)
    }

    private static func decodeClientModelGroup(_ r: ProtoReader) -> ModelSortGroup {
        var groupName = ""
        var labels: [String] = []
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: groupName = r.readString()
            case 2:
                let lbl = r.readString()
                if !lbl.isEmpty { labels.append(lbl) }
            default: r.skipField(tag.wireType)
            }
        }
        return ModelSortGroup(groupName: groupName, modelLabels: labels)
    }

    private static func decodeGroupedModelEntry(_ r: ProtoReader) -> ModelVariantGroup? {
        var key = ""
        var valueReader: ProtoReader? = nil
        while r.hasMore, let tag = r.readTag() {
            if tag.fieldNumber == 1 {
                key = r.readString()
            } else if tag.fieldNumber == 2 && tag.wireType == ProtoWireType.lengthDelimited {
                valueReader = r.readSubReader()
            } else {
                r.skipField(tag.wireType)
            }
        }
        guard !key.isEmpty, let valueReader else { return nil }
        return decodeModelVariantList(groupKey: key, r: valueReader)
    }

    private static func decodeModelVariantList(groupKey: String, r: ProtoReader) -> ModelVariantGroup {
        var displayName = ""
        var levels: [ThinkingLevelOption] = []
        var defaultSuffix = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: displayName = r.readString()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    levels.append(decodeSupportedThinkingLevel(r.readSubReader()))
                } else {
                    r.skipField(tag.wireType)
                }
            case 3: defaultSuffix = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return ModelVariantGroup(
            groupKey: groupKey,
            displayName: displayName,
            defaultThinkingSuffix: defaultSuffix,
            thinkingLevels: levels
        )
    }

    private static func decodeSupportedThinkingLevel(_ r: ProtoReader) -> ThinkingLevelOption {
        var suffix = ""
        var displayName = ""
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: suffix = r.readString()
            case 2: displayName = r.readString()
            default: r.skipField(tag.wireType)
            }
        }
        return ThinkingLevelOption(suffix: suffix, displayName: displayName.isEmpty ? suffix : displayName)
    }

    private static func decodeClientModelConfig(_ r: ProtoReader) -> RemoteModelOption {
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
        var remainingFraction: Float = 1.0
        var quotaResetTimeSec: Int64 = 0
        var description = ""
        var tagTitle = ""
        var tagDescription = ""
        var ctxOptions: [ContextWindowSpec] = []

        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: label = r.readString()
            case 2:
                let pair = decodeModelOrAlias(r.readSubReader())
                modelEnum = pair.modelEnum
                aliasEnum = pair.aliasEnum
            case 4: disabled = r.readBool()
            case 5: supportsImages = r.readBool()
            case 7: isPremium = r.readBool()
            case 10: provider = r.readInt32()
            case 11: isRecommended = r.readBool()
            case 14: description = r.readString()
            case 15:
                hasQuotaInfo = true
                let q = decodeQuotaInfo(r.readSubReader())
                remainingFraction = q.remainingFraction
                quotaResetTimeSec = q.resetTimeSec
            case 16: tagTitle = r.readString()
            case 17: tagDescription = r.readString()
            case 21: modelId = r.readString()
            case 22:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    let cw = decodeContextWindowOption(r.readSubReader())
                    if !cw.name.isEmpty { ctxOptions.append(cw) }
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }
        return RemoteModelOption(
            label: label,
            modelId: modelId,
            modelEnum: modelEnum,
            aliasEnum: aliasEnum,
            disabled: disabled,
            isRecommended: isRecommended,
            supportsImages: supportsImages,
            remainingFraction: remainingFraction,
            description: description,
            tagTitle: tagTitle,
            tagDescription: tagDescription,
            contextWindowOptions: ctxOptions,
            isPremium: isPremium,
            provider: provider,
            hasQuotaInfo: hasQuotaInfo,
            quotaResetTimeSec: quotaResetTimeSec
        )
    }

    private static func decodeContextWindowOption(_ r: ProtoReader) -> ContextWindowSpec {
        var name = ""
        var desc = ""
        var expensive = false
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: name = r.readString()
            case 2: desc = r.readString()
            case 3: expensive = r.readBool()
            default: r.skipField(tag.wireType)
            }
        }
        return ContextWindowSpec(name: name, description: desc, expensive: expensive)
    }

    private static func decodeQuotaInfo(_ r: ProtoReader) -> DecodedQuotaInfo {
        // Proto3 float 省略 0 值传输，默认必须为 0f 而非 1f，避免配额耗尽被误判为 100%
        var frac: Float = 0.0
        var resetSec: Int64 = 0
        while r.hasMore, let tag = r.readTag() {
            switch tag.fieldNumber {
            case 1: frac = r.readFloat()
            case 2:
                if tag.wireType == ProtoWireType.lengthDelimited {
                    resetSec = decodeTimestampSec(r.readSubReader())
                } else {
                    r.skipField(tag.wireType)
                }
            default: r.skipField(tag.wireType)
            }
        }
        return DecodedQuotaInfo(remainingFraction: frac, resetTimeSec: resetSec)
    }

    /// 按 Antigravity 官方 grouped_models + client_model_sorts 聚合成一/二级模型家族目录
    static func buildModelFamilyCatalog(
        models: [RemoteModelOption],
        sorts: [ModelSortSection],
        groupedModels: [ModelVariantGroup]
    ) -> [ModelFamilyItem] {
        let enabled = models.filter { !$0.disabled }
        guard !enabled.isEmpty else { return [] }

        var labelToGroup: [String: String] = [:]
        var orderedLabels: [String] = []
        for sort in sorts {
            for grp in sort.groups {
                for lbl in grp.modelLabels where labelToGroup[lbl] == nil {
                    labelToGroup[lbl] = grp.groupName
                    orderedLabels.append(lbl)
                }
            }
        }

        var optionByModelId: [String: RemoteModelOption] = [:]
        for opt in enabled where !opt.modelId.isEmpty {
            optionByModelId[opt.modelId.lowercased()] = opt
        }

        // 1. 优先通过后端 grouped_models 将同家族多个思考档位聚合为二级选项
        var labelToFamily: [String: ModelFamilyItem] = [:]
        var consumedLabels = Set<String>()

        for vg in groupedModels {
            var choices: [ModelVariantChoice] = []
            var defaultOpt: RemoteModelOption? = nil
            for lvl in vg.thinkingLevels {
                let candidateKeyA = lvl.suffix.isEmpty ? vg.groupKey : "\(vg.groupKey)-\(lvl.suffix)"
                let candidateKeyB = lvl.suffix.isEmpty ? vg.groupKey : "\(vg.groupKey)_\(lvl.suffix)"
                let matched = optionByModelId[candidateKeyA.lowercased()]
                    ?? optionByModelId[candidateKeyB.lowercased()]
                    ?? (vg.thinkingLevels.count == 1 ? optionByModelId[vg.groupKey.lowercased()] : nil)
                if let matched, !choices.contains(where: { $0.option.label == matched.label }) {
                    choices.append(
                        ModelVariantChoice(
                            effortKey: lvl.suffix,
                            effortLabel: lvl.displayName.isEmpty ? lvl.suffix : lvl.displayName,
                            option: matched
                        )
                    )
                    if lvl.suffix == vg.defaultThinkingSuffix || (defaultOpt == nil && matched.isRecommended) {
                        defaultOpt = matched
                    }
                }
            }
            if !choices.isEmpty {
                let fallbackDefault = defaultOpt
                    ?? choices.first { $0.effortKey.lowercased() == "medium" }?.option
                    ?? choices.first!.option
                let groupName = choices.compactMap { labelToGroup[$0.option.label] }.first ?? "推荐模型"
                let family = ModelFamilyItem(
                    familyKey: vg.groupKey,
                    displayName: vg.displayName.isEmpty ? stripEffortFromLabel(fallbackDefault.label) : vg.displayName,
                    groupName: groupName,
                    defaultOption: fallbackDefault,
                    variants: choices
                )
                for c in choices {
                    labelToFamily[c.option.label] = family
                    consumedLabels.insert(c.option.label)
                }
            }
        }

        // 2. 对未被 grouped_models 覆盖的选项，按 label 后缀二次聚合
        var fallbackOrder: [String] = []
        var fallbackGroups: [String: [(effort: String, option: RemoteModelOption)]] = [:]
        for opt in enabled where !consumedLabels.contains(opt.label) {
            let (baseName, effortName) = extractBaseAndEffort(opt.label)
            if fallbackGroups[baseName] == nil {
                fallbackOrder.append(baseName)
            }
            fallbackGroups[baseName, default: []].append((effortName, opt))
        }

        for baseName in fallbackOrder {
            guard let pairList = fallbackGroups[baseName] else { continue }
            if pairList.count >= 2 {
                let choices = pairList.map { pair in
                    ModelVariantChoice(
                        effortKey: pair.effort.lowercased(),
                        effortLabel: pair.effort.isEmpty ? "默认" : pair.effort,
                        option: pair.option
                    )
                }
                let defaultOpt = choices.first { $0.option.isRecommended }?.option
                    ?? choices.first { $0.effortKey == "medium" }?.option
                    ?? choices.first!.option
                let groupName = choices.compactMap { labelToGroup[$0.option.label] }.first ?? "全部模型"
                let family = ModelFamilyItem(
                    familyKey: "fallback_\(baseName.lowercased())",
                    displayName: baseName,
                    groupName: groupName,
                    defaultOption: defaultOpt,
                    variants: choices
                )
                for c in choices {
                    labelToFamily[c.option.label] = family
                    consumedLabels.insert(c.option.label)
                }
            } else if let singleOpt = pairList.first?.option {
                let groupName = labelToGroup[singleOpt.label] ?? "全部模型"
                let family = ModelFamilyItem(
                    familyKey: singleOpt.modelId.isEmpty ? singleOpt.label : singleOpt.modelId,
                    displayName: singleOpt.label,
                    groupName: groupName,
                    defaultOption: singleOpt,
                    variants: [ModelVariantChoice(effortKey: "", effortLabel: "标准", option: singleOpt)]
                )
                labelToFamily[singleOpt.label] = family
            }
        }

        // 3. 按服务端 sorts 顺序输出去重后的家族列表
        var optionByLabel: [String: RemoteModelOption] = [:]
        for opt in enabled { optionByLabel[opt.label] = opt }

        var result: [ModelFamilyItem] = []
        var emittedFamilies = Set<String>()
        for lbl in orderedLabels {
            guard optionByLabel[lbl] != nil, let fam = labelToFamily[lbl] else { continue }
            if emittedFamilies.insert(fam.familyKey).inserted {
                result.append(fam)
            }
        }
        for opt in enabled {
            guard let fam = labelToFamily[opt.label] else { continue }
            if emittedFamilies.insert(fam.familyKey).inserted {
                result.append(fam)
            }
        }
        return result
    }

    static func extractBaseAndEffort(_ label: String) -> (base: String, effort: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if let m1 = modelEffortParenRegex.firstMatch(in: trimmed, options: [], range: nsRange),
           let r1 = Range(m1.range(at: 1), in: trimmed),
           let r2 = Range(m1.range(at: 2), in: trimmed) {
            return (
                String(trimmed[r1]).trimmingCharacters(in: .whitespacesAndNewlines),
                String(trimmed[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        if let m2 = modelEffortSuffixRegex.firstMatch(in: trimmed, options: [], range: nsRange),
           let r1 = Range(m2.range(at: 1), in: trimmed),
           let r2 = Range(m2.range(at: 2), in: trimmed) {
            return (
                String(trimmed[r1]).trimmingCharacters(in: .whitespacesAndNewlines),
                String(trimmed[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return (trimmed, "")
    }

    private static func stripEffortFromLabel(_ label: String) -> String {
        extractBaseAndEffort(label).base
    }

    static func isCoordinatorModel(_ opt: RemoteModelOption) -> Bool {
        opt.modelId.lowercased() == "gemini-pro-coordinator"
    }

    static func isOrchestratorModel(_ opt: RemoteModelOption) -> Bool {
        let mid = opt.modelId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if mid == "gemini-pro-coordinator" ||
            mid == "gemini-pro-orchestrator" ||
            mid.hasPrefix("gemini-pro-orchestrator-") {
            return true
        }
        return opt.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("orchestrator")
    }

    /// 解析单个模型的有效剩余额度比例与重置时间戳（秒）
    static func resolveEffectiveQuota(
        _ opt: RemoteModelOption,
        quotaGroups: [QuotaSummaryGroupInfo],
        nowMs: Int64 = Int64(Date.now.timeIntervalSince1970 * 1000.0)
    ) -> (fraction: Float?, resetTimeSec: Int64) {
        func evalBucket(_ b: QuotaSummaryBucketInfo) -> (Float, Int64) {
            if b.resetTimeSec > 0 && b.resetTimeSec * 1000 <= nowMs {
                return (1.0, 0)
            }
            let clamped = min(1.0, max(0.0, b.remainingFraction ?? 1.0))
            return (clamped, b.resetTimeSec)
        }

        var activeBuckets: [(groupName: String, bucket: QuotaSummaryBucketInfo)] = []
        for grp in quotaGroups {
            for b in grp.buckets where !b.disabled && b.remainingFraction != nil {
                activeBuckets.append((grp.displayName, b))
            }
        }

        if !activeBuckets.isEmpty {
            let baseLabel = extractBaseAndEffort(opt.label).base
            let candidateKeys = Set(
                [opt.label, baseLabel, opt.modelId]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                    .filter { !$0.isEmpty }
            )

            let exactMatched = activeBuckets.filter { item in
                let names = [item.groupName, item.bucket.displayName, item.bucket.bucketId]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                    .filter { !$0.isEmpty }
                return names.contains { candidateKeys.contains($0) }
            }
            if !exactMatched.isEmpty {
                let evaluated = exactMatched.map { evalBucket($0.bucket) }
                if let minPair = evaluated.min(by: { $0.0 < $1.0 }) {
                    return (minPair.0, minPair.1)
                }
            }

            let modelText = "\(opt.label) \(opt.modelId)".lowercased()
            let fuzzyMatched = activeBuckets.filter { item in
                let target = "\(item.groupName) \(item.bucket.displayName) \(item.bucket.bucketId)".lowercased()
                if modelText.contains("claude") {
                    guard target.contains("claude") else { return false }
                    let subTokens = ["opus", "sonnet", "haiku"]
                    let targetSubs = subTokens.filter { target.contains($0) }
                    return targetSubs.isEmpty ? true : targetSubs.contains { modelText.contains($0) }
                } else if modelText.contains("orchestrator") {
                    return target.contains("orchestrator") ||
                        (target.contains("gemini") && (target.contains("pro") || target.contains("neon")))
                } else if modelText.contains("gemini") {
                    guard target.contains("gemini") else { return false }
                    let subTokens = ["neon", "carbon", "hydrogen", "argon", "flash", "pro"]
                    let modelSubs = subTokens.filter { modelText.contains($0) }
                    let targetSubs = subTokens.filter { target.contains($0) }
                    return targetSubs.isEmpty ? true : modelSubs.contains { targetSubs.contains($0) }
                } else if modelText.contains("gpt") {
                    return target.contains("gpt") || target.contains("openai")
                } else {
                    return false
                }
            }
            if !fuzzyMatched.isEmpty {
                let evaluated = fuzzyMatched.map { evalBucket($0.bucket) }
                if let minPair = evaluated.min(by: { $0.0 < $1.0 }) {
                    return (minPair.0, minPair.1)
                }
            }
        }

        if !opt.hasQuotaInfo { return (nil, 0) }
        if opt.remainingFraction <= 0 && opt.quotaResetTimeSec <= 0 { return (nil, 0) }
        if opt.quotaResetTimeSec > 0 && opt.quotaResetTimeSec * 1000 <= nowMs {
            return (1.0, 0)
        }
        return (min(1.0, max(0.0, opt.remainingFraction)), opt.quotaResetTimeSec)
    }

    /// 按 Antigravity 官方多级结构（Orchestrator 3 级规划菜单 + 模型家族思考深度 + 上下文窗口多级）构建通用模型树
    static func buildModelMenuTree(
        models: [RemoteModelOption],
        sorts: [ModelSortSection],
        groupedModels: [ModelVariantGroup],
        quotaGroups: [QuotaSummaryGroupInfo] = [],
        nowMs: Int64 = Int64(Date.now.timeIntervalSince1970 * 1000.0)
    ) -> [ModelMenuNode] {
        let enabled = models.filter { !$0.disabled }
        guard !enabled.isEmpty else { return [] }

        var primarySortLabels: [String: String] = [:]
        var orderedSortKeys: [String] = []
        let preferredSortIdx = sorts.firstIndex { $0.name.lowercased() == "recommended" }
        let activeSorts = preferredSortIdx.map { [sorts[$0]] } ?? sorts
        for (idx, sort) in activeSorts.enumerated() {
            let useFirstGroupOnly = (preferredSortIdx != nil && idx == 0 && !sort.groups.isEmpty)
            let groupsToScan = useFirstGroupOnly ? [sort.groups[0]] : sort.groups
            for grp in groupsToScan {
                for lbl in grp.modelLabels where primarySortLabels[lbl] == nil {
                    primarySortLabels[lbl] = grp.groupName
                    orderedSortKeys.append(lbl)
                }
            }
        }

        let orchestratorOpts = enabled.filter { isOrchestratorModel($0) }
        let regularOpts = enabled.filter { !isOrchestratorModel($0) }
        let regularFamilies = buildModelFamilyCatalog(models: regularOpts, sorts: sorts, groupedModels: groupedModels)

        func buildContextChildrenOrLeaf(
            nodeKey: String,
            title: String,
            subtitle: String,
            badgeText: String,
            badgeDescription: String,
            groupName: String,
            option: RemoteModelOption,
            displayPath: [String],
            compactBadge: String,
            isOrchestrator: Bool,
            orchestratorPlanner: RemoteModelOption?,
            orchestratorExecutor: RemoteModelOption?
        ) -> ModelMenuNode {
            let (qFrac, qReset) = resolveEffectiveQuota(orchestratorPlanner ?? option, quotaGroups: quotaGroups, nowMs: nowMs)
            let baseSelection = ModelSelection(
                primaryModel: option,
                displayPath: displayPath,
                compactBadge: compactBadge,
                isOrchestrator: isOrchestrator,
                orchestratorPlanner: orchestratorPlanner,
                orchestratorExecutor: orchestratorExecutor,
                contextWindowName: ""
            )
            let cwOpts = option.contextWindowOptions
            if cwOpts.isEmpty {
                return .leaf(ModelMenuNode.LeafData(
                    nodeKey: nodeKey,
                    title: title,
                    subtitle: subtitle,
                    badgeText: badgeText,
                    badgeDescription: badgeDescription,
                    quotaFraction: qFrac,
                    quotaResetTimeSec: qReset,
                    groupName: groupName,
                    selection: baseSelection
                ))
            }
            var cwChildren: [ModelMenuNode] = [
                .leaf(ModelMenuNode.LeafData(
                    nodeKey: "\(nodeKey)__cw_default",
                    title: "默认窗口",
                    subtitle: "使用服务端默认上下文窗口",
                    quotaFraction: qFrac,
                    quotaResetTimeSec: qReset,
                    groupName: groupName,
                    selection: baseSelection
                ))
            ]
            for cw in cwOpts {
                var cwSelection = baseSelection
                cwSelection = ModelSelection(
                    primaryModel: baseSelection.primaryModel,
                    displayPath: displayPath + [cw.name],
                    compactBadge: "\(compactBadge) · \(cw.name)",
                    isOrchestrator: baseSelection.isOrchestrator,
                    orchestratorPlanner: baseSelection.orchestratorPlanner,
                    orchestratorExecutor: baseSelection.orchestratorExecutor,
                    contextWindowName: cw.name
                )
                cwChildren.append(.leaf(ModelMenuNode.LeafData(
                    nodeKey: "\(nodeKey)__cw_\(cw.name)",
                    title: cw.name,
                    subtitle: cw.description,
                    badgeText: cw.expensive ? "高消耗" : "",
                    quotaFraction: qFrac,
                    quotaResetTimeSec: qReset,
                    groupName: groupName,
                    selection: cwSelection
                )))
            }
            return .branch(ModelMenuNode.BranchData(
                nodeKey: nodeKey,
                title: title,
                subtitle: subtitle,
                badgeText: badgeText,
                badgeDescription: badgeDescription,
                quotaFraction: qFrac,
                quotaResetTimeSec: qReset,
                groupName: groupName,
                childSectionTitle: "上下文窗口",
                childLayout: .chips,
                children: cwChildren,
                defaultSelection: baseSelection
            ))
        }

        func buildFamilyNode(_ family: ModelFamilyItem) -> ModelMenuNode {
            let hasMultipleEfforts = family.variants.count >= 2
            let anyContextWindows = family.variants.contains { !$0.option.contextWindowOptions.isEmpty }
            if !hasMultipleEfforts {
                let opt = family.defaultOption
                let grp = primarySortLabels[opt.label] ?? (family.groupName.isEmpty ? "可用模型" : family.groupName)
                return buildContextChildrenOrLeaf(
                    nodeKey: "reg_\(family.familyKey)",
                    title: family.displayName,
                    subtitle: opt.description,
                    badgeText: opt.tagTitle,
                    badgeDescription: opt.tagDescription,
                    groupName: grp,
                    option: opt,
                    displayPath: [family.displayName],
                    compactBadge: family.displayName,
                    isOrchestrator: false,
                    orchestratorPlanner: nil,
                    orchestratorExecutor: nil
                )
            }

            let effortNodes = family.variants.map { variant -> ModelMenuNode in
                let effLabel = variant.effortLabel.isEmpty ? "标准" : variant.effortLabel
                return buildContextChildrenOrLeaf(
                    nodeKey: "reg_\(family.familyKey)_\(variant.effortKey.isEmpty ? effLabel : variant.effortKey)",
                    title: effLabel,
                    subtitle: variant.option.description,
                    badgeText: variant.option.tagTitle,
                    badgeDescription: variant.option.tagDescription,
                    groupName: family.groupName,
                    option: variant.option,
                    displayPath: [family.displayName, effLabel],
                    compactBadge: "\(family.displayName) · \(effLabel)",
                    isOrchestrator: false,
                    orchestratorPlanner: nil,
                    orchestratorExecutor: nil
                )
            }
            let defChoice = family.variants.first { $0.option.label == family.defaultOption.label } ?? family.variants.first!
            let defEff = defChoice.effortLabel.isEmpty ? "标准" : defChoice.effortLabel
            let defSel = ModelSelection(
                primaryModel: defChoice.option,
                displayPath: [family.displayName, defEff],
                compactBadge: "\(family.displayName) · \(defEff)"
            )
            let repBadgeOpt = family.variants.first { !$0.option.tagTitle.isEmpty }?.option ?? family.defaultOption
            let grp = family.variants.compactMap { primarySortLabels[$0.option.label] }.first
                ?? (family.groupName.isEmpty ? "推荐模型" : family.groupName)
            let (defQuotaFrac, defQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups: quotaGroups, nowMs: nowMs)

            return .branch(ModelMenuNode.BranchData(
                nodeKey: "reg_fam_\(family.familyKey)",
                title: family.displayName,
                subtitle: family.defaultOption.description,
                badgeText: repBadgeOpt.tagTitle,
                badgeDescription: repBadgeOpt.tagDescription,
                quotaFraction: defQuotaFrac,
                quotaResetTimeSec: defQuotaReset,
                groupName: grp,
                childSectionTitle: "思考深度",
                childLayout: anyContextWindows ? .list : .chips,
                children: effortNodes,
                defaultSelection: defSel
            ))
        }

        var regularNodesByFamily: [String: ModelMenuNode] = [:]
        for fam in regularFamilies {
            regularNodesByFamily[fam.familyKey] = buildFamilyNode(fam)
        }

        var orchestratorRootNode: ModelMenuNode? = nil
        var orchestratorSortRank = Int.max
        var orchestratorGroupName = "推荐模型"

        if !orchestratorOpts.isEmpty {
            let keptOrch = orchestratorOpts.first { isCoordinatorModel($0) } ?? orchestratorOpts.first!
            for opt in orchestratorOpts {
                if let idx = orderedSortKeys.firstIndex(of: opt.label), idx < orchestratorSortRank {
                    orchestratorSortRank = idx
                }
                if let grp = primarySortLabels[opt.label] {
                    orchestratorGroupName = grp
                }
            }

            let orchDirectFamilies = buildOrchestratorDirectFamilies(orchestratorOpts)
            let defaultExecutor = pickDefaultOrchestratorExecutor(regularFamilies)
            var orchChildren: [ModelMenuNode] = []

            if isCoordinatorModel(keptOrch) || (orchDirectFamilies.count <= 1 && !regularFamilies.isEmpty) {
                let (keptFrac, keptReset) = resolveEffectiveQuota(keptOrch, quotaGroups: quotaGroups, nowMs: nowMs)
                let defSel = ModelSelection(
                    primaryModel: keptOrch,
                    displayPath: ["Orchestrator", "默认"],
                    compactBadge: "Orchestrator · 默认",
                    isOrchestrator: true,
                    orchestratorPlanner: nil,
                    orchestratorExecutor: nil
                )
                orchChildren.append(.leaf(ModelMenuNode.LeafData(
                    nodeKey: "orch_default",
                    title: "默认 (Gemini Pro)",
                    subtitle: "由服务端协调器自动指派规划与执行模型",
                    badgeText: keptOrch.tagTitle.isEmpty ? "推荐" : keptOrch.tagTitle,
                    quotaFraction: keptFrac,
                    quotaResetTimeSec: keptReset,
                    groupName: orchestratorGroupName,
                    selection: defSel
                )))
            }

            let hasDirectMultiLevel = orchDirectFamilies.contains { $0.variants.count >= 2 }
            if hasDirectMultiLevel {
                for df in orchDirectFamilies {
                    if df.variants.count >= 2 {
                        let subLeaves = df.variants.map { v -> ModelMenuNode in
                            let effLabel = v.effortLabel.isEmpty ? "标准" : v.effortLabel
                            let badge = "Orchestrator · \(df.displayName) \(effLabel)"
                            return buildContextChildrenOrLeaf(
                                nodeKey: "orch_dir_\(df.familyKey)_\(v.effortKey.isEmpty ? effLabel : v.effortKey)",
                                title: effLabel,
                                subtitle: v.option.description,
                                badgeText: v.option.tagTitle,
                                badgeDescription: v.option.tagDescription,
                                groupName: orchestratorGroupName,
                                option: v.option,
                                displayPath: ["Orchestrator", df.displayName, effLabel],
                                compactBadge: badge,
                                isOrchestrator: true,
                                orchestratorPlanner: nil,
                                orchestratorExecutor: nil
                            )
                        }
                        let defChoice = df.variants.first { $0.option.label == df.defaultOption.label } ?? df.variants.first!
                        let defEff = defChoice.effortLabel.isEmpty ? "标准" : defChoice.effortLabel
                        let (dfQuotaFrac, dfQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups: quotaGroups, nowMs: nowMs)
                        orchChildren.append(.branch(ModelMenuNode.BranchData(
                            nodeKey: "orch_dir_fam_\(df.familyKey)",
                            title: df.displayName,
                            subtitle: df.defaultOption.description,
                            badgeText: df.defaultOption.tagTitle,
                            badgeDescription: df.defaultOption.tagDescription,
                            quotaFraction: dfQuotaFrac,
                            quotaResetTimeSec: dfQuotaReset,
                            groupName: orchestratorGroupName,
                            childSectionTitle: "思考深度",
                            childLayout: df.variants.contains { !$0.option.contextWindowOptions.isEmpty } ? .list : .chips,
                            children: subLeaves,
                            defaultSelection: ModelSelection(
                                primaryModel: defChoice.option,
                                displayPath: ["Orchestrator", df.displayName, defEff],
                                compactBadge: "Orchestrator · \(df.displayName) \(defEff)",
                                isOrchestrator: true
                            )
                        )))
                    } else {
                        let opt = df.defaultOption
                        orchChildren.append(buildContextChildrenOrLeaf(
                            nodeKey: "orch_dir_\(df.familyKey)",
                            title: df.displayName,
                            subtitle: opt.description,
                            badgeText: opt.tagTitle,
                            badgeDescription: opt.tagDescription,
                            groupName: orchestratorGroupName,
                            option: opt,
                            displayPath: ["Orchestrator", df.displayName],
                            compactBadge: "Orchestrator · \(df.displayName)",
                            isOrchestrator: true,
                            orchestratorPlanner: nil,
                            orchestratorExecutor: nil
                        ))
                    }
                }
            } else if !regularFamilies.isEmpty {
                let candidatePlanners = regularFamilies.filter { isPlannerCandidateFamily($0) }
                let plannerFamilies = candidatePlanners.isEmpty ? regularFamilies : candidatePlanners
                for rf in plannerFamilies {
                    let matchingOrchPrimary = orchestratorOpts.first {
                        $0.label.localizedCaseInsensitiveContains(rf.displayName)
                    } ?? keptOrch
                    if rf.variants.count >= 2 {
                        let subLeaves = rf.variants.map { v -> ModelMenuNode in
                            let effLabel = v.effortLabel.isEmpty ? "标准" : v.effortLabel
                            let badge = "Orchestrator · \(rf.displayName) \(effLabel)"
                            let built = buildContextChildrenOrLeaf(
                                nodeKey: "orch_plan_\(rf.familyKey)_\(v.effortKey.isEmpty ? effLabel : v.effortKey)",
                                title: effLabel,
                                subtitle: v.option.description,
                                badgeText: v.option.tagTitle,
                                badgeDescription: v.option.tagDescription,
                                groupName: orchestratorGroupName,
                                option: v.option,
                                displayPath: ["Orchestrator", rf.displayName, effLabel],
                                compactBadge: badge,
                                isOrchestrator: true,
                                orchestratorPlanner: v.option,
                                orchestratorExecutor: defaultExecutor
                            )
                            if case .leaf(var leafData) = built {
                                let s = leafData.selection
                                leafData = ModelMenuNode.LeafData(
                                    nodeKey: leafData.nodeKey,
                                    title: leafData.title,
                                    subtitle: leafData.subtitle,
                                    badgeText: leafData.badgeText,
                                    badgeDescription: leafData.badgeDescription,
                                    quotaFraction: leafData.quotaFraction,
                                    quotaResetTimeSec: leafData.quotaResetTimeSec,
                                    groupName: leafData.groupName,
                                    selection: ModelSelection(
                                        primaryModel: matchingOrchPrimary,
                                        displayPath: s.displayPath,
                                        compactBadge: s.compactBadge,
                                        isOrchestrator: s.isOrchestrator,
                                        orchestratorPlanner: s.orchestratorPlanner,
                                        orchestratorExecutor: s.orchestratorExecutor,
                                        contextWindowName: s.contextWindowName
                                    )
                                )
                                return .leaf(leafData)
                            }
                            return built
                        }
                        let defChoice = rf.variants.first { $0.option.label == rf.defaultOption.label } ?? rf.variants.first!
                        let defEff = defChoice.effortLabel.isEmpty ? "标准" : defChoice.effortLabel
                        let (rfQuotaFrac, rfQuotaReset) = resolveEffectiveQuota(defChoice.option, quotaGroups: quotaGroups, nowMs: nowMs)
                        orchChildren.append(.branch(ModelMenuNode.BranchData(
                            nodeKey: "orch_plan_fam_\(rf.familyKey)",
                            title: rf.displayName,
                            subtitle: rf.defaultOption.description,
                            badgeText: rf.variants.first { !$0.option.tagTitle.isEmpty }?.option.tagTitle ?? "",
                            quotaFraction: rfQuotaFrac,
                            quotaResetTimeSec: rfQuotaReset,
                            groupName: orchestratorGroupName,
                            childSectionTitle: "思考深度",
                            childLayout: rf.variants.contains { !$0.option.contextWindowOptions.isEmpty } ? .list : .chips,
                            children: subLeaves,
                            defaultSelection: ModelSelection(
                                primaryModel: matchingOrchPrimary,
                                displayPath: ["Orchestrator", rf.displayName, defEff],
                                compactBadge: "Orchestrator · \(rf.displayName) \(defEff)",
                                isOrchestrator: true,
                                orchestratorPlanner: defChoice.option,
                                orchestratorExecutor: defaultExecutor
                            )
                        )))
                    } else {
                        let opt = rf.defaultOption
                        let (optQuotaFrac, optQuotaReset) = resolveEffectiveQuota(opt, quotaGroups: quotaGroups, nowMs: nowMs)
                        orchChildren.append(.leaf(ModelMenuNode.LeafData(
                            nodeKey: "orch_plan_single_\(rf.familyKey)",
                            title: rf.displayName,
                            subtitle: opt.description,
                            badgeText: opt.tagTitle,
                            badgeDescription: opt.tagDescription,
                            quotaFraction: optQuotaFrac,
                            quotaResetTimeSec: optQuotaReset,
                            groupName: orchestratorGroupName,
                            selection: ModelSelection(
                                primaryModel: matchingOrchPrimary,
                                displayPath: ["Orchestrator", rf.displayName],
                                compactBadge: "Orchestrator · \(rf.displayName)",
                                isOrchestrator: true,
                                orchestratorPlanner: opt,
                                orchestratorExecutor: defaultExecutor
                            )
                        )))
                    }
                }
            }

            if !orchChildren.isEmpty {
                let orchDefault = orchChildren.compactMap { $0.firstLeafSelection() }.first
                let badge = keptOrch.tagTitle.isEmpty ? "New" : keptOrch.tagTitle
                let desc = keptOrch.tagDescription.isEmpty
                    ? "由规划模型拆解任务并调度快速执行器处理常规步骤，兼顾品质与效率"
                    : keptOrch.tagDescription
                let (keptFrac, keptReset) = resolveEffectiveQuota(keptOrch, quotaGroups: quotaGroups, nowMs: nowMs)
                let firstChildQuota = orchChildren.first { $0.quotaFraction != nil }
                let rootQuotaFrac = keptFrac ?? firstChildQuota?.quotaFraction
                let rootQuotaReset = keptFrac != nil ? keptReset : (firstChildQuota?.quotaResetTimeSec ?? 0)
                orchestratorRootNode = .branch(ModelMenuNode.BranchData(
                    nodeKey: "__orchestrator_root__",
                    title: "Orchestrator",
                    subtitle: desc,
                    badgeText: badge,
                    badgeDescription: desc,
                    quotaFraction: rootQuotaFrac,
                    quotaResetTimeSec: rootQuotaReset,
                    groupName: orchestratorGroupName,
                    childSectionTitle: "选择规划模型（Planner）",
                    childLayout: .list,
                    children: orchChildren,
                    defaultSelection: orchDefault
                ))
            }
        }

        var orderedRoots: [ModelMenuNode] = []
        var orchInserted = false
        var labelToSortIdx: [String: Int] = [:]
        for (idx, lbl) in orderedSortKeys.enumerated() {
            labelToSortIdx[lbl] = idx
        }

        for fam in regularFamilies {
            guard let node = regularNodesByFamily[fam.familyKey] else { continue }
            let famMinIdx = fam.variants.compactMap { labelToSortIdx[$0.option.label] }.min() ?? Int.max
            if let orchestratorRootNode, !orchInserted, orchestratorSortRank <= famMinIdx {
                orderedRoots.append(orchestratorRootNode)
                orchInserted = true
            }
            orderedRoots.append(node)
        }
        if let orchestratorRootNode, !orchInserted {
            orderedRoots.append(orchestratorRootNode)
        }
        return orderedRoots
    }

    /// 将轨迹状态观测到的模型配置精准映射为当前可选 ModelSelection（含 Orchestrator + Planner + 思考深度）
    static func resolveObservedModelSelection(
        observed: ObservedModelConfig?,
        summaryPlanExecute: Bool,
        models: [RemoteModelOption],
        roots: [ModelMenuNode],
        currentSelection: ModelSelection? = nil
    ) -> ModelSelection? {
        guard !models.isEmpty, !roots.isEmpty else { return nil }
        let enabledList = models.filter { !$0.disabled }
        let enabledModels = enabledList.isEmpty ? models : enabledList

        func findModelOption(_ modelEnum: Int, _ aliasEnum: Int, _ modelName: String) -> RemoteModelOption? {
            if modelEnum > 0, let found = enabledModels.first(where: { $0.modelEnum == modelEnum }) {
                return found
            }
            if aliasEnum > 0, let found = enabledModels.first(where: { $0.aliasEnum == aliasEnum }) {
                return found
            }
            let cleanedName = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanedName.isEmpty {
                return enabledModels.first {
                    $0.modelId.lowercased() == cleanedName.lowercased() ||
                    $0.label.lowercased() == cleanedName.lowercased()
                }
            }
            return nil
        }

        let obs = observed ?? ObservedModelConfig()
        let planOpt = findModelOption(obs.planModelEnum, 0, "")
        let reqOpt = findModelOption(obs.requestedModelEnum, obs.requestedAliasEnum, "")
        let nameOpt = findModelOption(0, 0, obs.modelName)
        let genOpt = findModelOption(obs.generatorModelEnum, 0, "")
        let primaryCandidate = planOpt ?? reqOpt ?? nameOpt ?? genOpt

        let isOrchestratorMode = obs.executionModelEnum > 0 ||
            summaryPlanExecute ||
            (primaryCandidate.map { isOrchestratorModel($0) } ?? false) ||
            (reqOpt.map { isOrchestratorModel($0) } ?? false) ||
            obs.modelName.localizedCaseInsensitiveContains("orchestrator")

        if !obs.hasAnySignal && !isOrchestratorMode {
            return nil
        }

        let allLeaves = collectAllMenuLeaves(roots)
        let targetCw = obs.contextWindow.trimmingCharacters(in: .whitespacesAndNewlines)

        func matchesOption(_ opt: RemoteModelOption?, _ target: RemoteModelOption) -> Bool {
            guard let opt else { return false }
            if !target.modelId.isEmpty && opt.modelId.lowercased() == target.modelId.lowercased() { return true }
            if target.modelEnum > 0 && opt.modelEnum == target.modelEnum { return true }
            return opt.label.lowercased() == target.label.lowercased()
        }

        if isOrchestratorMode {
            let orchLeaves = allLeaves.filter { $0.selection.isOrchestrator }
            if !orchLeaves.isEmpty {
                let plannerTarget = [planOpt, reqOpt, nameOpt, genOpt]
                    .compactMap { $0 }
                    .first { !isOrchestratorModel($0) }

                if let plannerTarget {
                    let matchedLeaf = orchLeaves.first { leaf in
                        let cwMatches = targetCw.isEmpty || leaf.selection.contextWindowName.lowercased() == targetCw.lowercased()
                        return cwMatches && (matchesOption(leaf.selection.orchestratorPlanner, plannerTarget) || matchesOption(leaf.selection.primaryModel, plannerTarget))
                    } ?? orchLeaves.first { leaf in
                        matchesOption(leaf.selection.orchestratorPlanner, plannerTarget) || matchesOption(leaf.selection.primaryModel, plannerTarget)
                    }
                    if let matchedLeaf {
                        return matchedLeaf.selection
                    }
                }

                let directOrchTarget = [planOpt, reqOpt, nameOpt, genOpt]
                    .compactMap { $0 }
                    .first { isOrchestratorModel($0) }
                if let directOrchTarget {
                    let directMatched = orchLeaves.first { leaf in
                        let cwMatches = targetCw.isEmpty || leaf.selection.contextWindowName.lowercased() == targetCw.lowercased()
                        return cwMatches && matchesOption(leaf.selection.primaryModel, directOrchTarget)
                    } ?? orchLeaves.first { leaf in
                        matchesOption(leaf.selection.primaryModel, directOrchTarget)
                    }
                    if let directMatched {
                        return directMatched.selection
                    }

                    let orchToken = (directOrchTarget.modelId.isEmpty ? directOrchTarget.label : directOrchTarget.modelId).lowercased()
                    if let familyKeyword = ["neon", "carbon", "argon", "hydrogen", "opus", "sonnet"].first(where: { orchToken.contains($0) }) {
                        let famLeaves = orchLeaves.filter { leaf in
                            let s = leaf.selection
                            let haystack = [
                                s.orchestratorPlanner?.modelId,
                                s.orchestratorPlanner?.label,
                                s.primaryModel.modelId,
                                s.primaryModel.label
                            ].compactMap { $0 }.joined(separator: " ").lowercased()
                            return haystack.contains(familyKeyword)
                        }
                        let preferred = famLeaves.first { leaf in
                            let lbl = leaf.selection.orchestratorPlanner?.label ?? leaf.selection.compactBadge
                            return lbl.localizedCaseInsensitiveContains("medium") || (leaf.selection.orchestratorPlanner?.isRecommended == true)
                        } ?? famLeaves.first
                        if let preferred {
                            return preferred.selection
                        }
                    }
                }

                // 优先保留当前已选中的 Orchestrator 模型与思考深度，严禁无故降级回退为 Medium
                if summaryPlanExecute || obs.executionModelEnum > 0 {
                    if let currentSelection,
                       currentSelection.isOrchestrator,
                       currentSelection.orchestratorPlanner != nil {
                        return currentSelection
                    }
                    if !obs.hasAnySignal && currentSelection != nil {
                        return nil
                    }
                    let nonDefaultOrch = orchLeaves.filter { $0.nodeKey.lowercased() != "orch_default" }
                    let preferredDefault = nonDefaultOrch.first { $0.selection.compactBadge.localizedCaseInsensitiveContains("medium") }
                        ?? nonDefaultOrch.first { $0.selection.orchestratorPlanner?.isRecommended == true }
                        ?? nonDefaultOrch.first { $0.selection.primaryModel.isRecommended }
                        ?? nonDefaultOrch.first
                        ?? orchLeaves.first!
                    return preferredDefault.selection
                }
            }
        }

        guard let targetStd = primaryCandidate else { return nil }
        let stdLeaves = allLeaves.filter { !$0.selection.isOrchestrator }
        let matchedStd = stdLeaves.first { leaf in
            let cwMatches = targetCw.isEmpty || leaf.selection.contextWindowName.lowercased() == targetCw.lowercased()
            return cwMatches && matchesOption(leaf.selection.primaryModel, targetStd)
        } ?? stdLeaves.first { leaf in
            matchesOption(leaf.selection.primaryModel, targetStd)
        }
        if let matchedStd {
            return matchedStd.selection
        }

        let (baseName, eff) = extractBaseAndEffort(targetStd.label)
        let badge = eff.isEmpty ? targetStd.label : "\(baseName) · \(eff)"
        return ModelSelection(
            primaryModel: targetStd,
            displayPath: eff.isEmpty ? [targetStd.label] : [baseName, eff],
            compactBadge: badge
        )
    }

    private static func collectAllMenuLeaves(_ nodes: [ModelMenuNode]) -> [ModelMenuNode.LeafData] {
        var out: [ModelMenuNode.LeafData] = []
        for n in nodes {
            switch n {
            case .leaf(let l): out.append(l)
            case .branch(let b): out.append(contentsOf: collectAllMenuLeaves(b.children))
            }
        }
        return out
    }

    private static func buildOrchestratorDirectFamilies(_ orchestratorOpts: [RemoteModelOption]) -> [ModelFamilyItem] {
        var order: [String] = []
        var parsed: [String: [(effort: String, option: RemoteModelOption)]] = [:]
        for opt in orchestratorOpts where !isCoordinatorModel(opt) {
            var inner = opt.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if inner.lowercased().hasPrefix("orchestrator") {
                inner = String(inner.dropFirst("orchestrator".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if inner.hasPrefix("(") && inner.hasSuffix(")") && inner.count >= 2 {
                inner = String(inner.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !inner.isEmpty else { continue }
            let (base, eff) = extractBaseAndEffort(inner)
            guard !base.isEmpty else { continue }
            if parsed[base] == nil { order.append(base) }
            parsed[base, default: []].append((eff, opt))
        }
        return order.compactMap { base in
            guard let list = parsed[base] else { return nil }
            let variants = list.map { pair in
                ModelVariantChoice(
                    effortKey: pair.effort.lowercased(),
                    effortLabel: pair.effort.isEmpty ? "默认" : pair.effort,
                    option: pair.option
                )
            }
            let def = variants.first { $0.effortKey == "medium" || $0.option.isRecommended }?.option ?? variants.first!.option
            return ModelFamilyItem(
                familyKey: "orch_\(base.lowercased())",
                displayName: base,
                groupName: "Orchestrator",
                defaultOption: def,
                variants: variants
            )
        }
    }

    private static func isPlannerCandidateFamily(_ family: ModelFamilyItem) -> Bool {
        let text = "\(family.familyKey) \(family.displayName)"
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return executorTokenRegex.firstMatch(in: text, options: [], range: range) == nil
    }

    private static func pickDefaultOrchestratorExecutor(_ families: [ModelFamilyItem]) -> RemoteModelOption? {
        let patterns = [
            "(^|[-_\\s(])hydrogen($|[-_\\s)])",
            "(^|[-_\\s(])flash($|[-_\\s)])",
            "(^|[-_\\s(])mini($|[-_\\s)])",
            "(^|[-_\\s(])lite($|[-_\\s)])",
            "(^|[-_\\s(])sonnet($|[-_\\s)])",
            "(^|[-_\\s(])haiku($|[-_\\s)])"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            if let fam = families.first(where: { f in
                let r1 = NSRange(f.displayName.startIndex..<f.displayName.endIndex, in: f.displayName)
                let r2 = NSRange(f.familyKey.startIndex..<f.familyKey.endIndex, in: f.familyKey)
                return regex.firstMatch(in: f.displayName, options: [], range: r1) != nil ||
                    regex.firstMatch(in: f.familyKey, options: [], range: r2) != nil
            }) {
                return fam.variants.first { $0.effortKey.lowercased() == "high" }?.option
                    ?? fam.variants.last?.option
                    ?? fam.defaultOption
            }
        }
        if let fam = families.last {
            return fam.variants.first { $0.effortKey.lowercased() == "high" }?.option ?? fam.defaultOption
        }
        return nil
    }
}
