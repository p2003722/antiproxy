import Foundation

/// 构建元数据（由 `scripts/sync_git_hash.sh` 与当前 Git HEAD 保持同步）
nonisolated enum BuildMetadata {
    static let gitCommitHash = "d7a6e64"
}
