#!/bin/zsh
set -euo pipefail

# 同步当前仓库 7 位 Git 短哈希至 BuildMetadata.swift

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$PROJECT_ROOT/.." && pwd)"

SHORT_HASH="$(git -C "$REPO_ROOT" rev-parse --short=7 HEAD 2>/dev/null || echo "local")"
if [[ ! "$SHORT_HASH" =~ ^[0-9a-fA-F]{7,12}$ ]]; then
    SHORT_HASH="local"
fi
SHORT_HASH="${SHORT_HASH:l}"

BUILD_META_FILE="$PROJECT_ROOT/antiproxy/Common/BuildMetadata.swift"

cat > "$BUILD_META_FILE" <<EOF
import Foundation

/// 构建元数据（由 \`scripts/sync_git_hash.sh\` 与当前 Git HEAD 保持同步）
nonisolated enum BuildMetadata {
    static let gitCommitHash = "$SHORT_HASH"
}
EOF

echo "已同步 Git 短哈希：$SHORT_HASH"
