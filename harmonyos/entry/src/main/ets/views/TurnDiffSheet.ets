import { TurnDiffData, TurnFileDiff } from '../protocol/AgentModels';
import { RemoteWorkspaceController } from '../protocol/RemoteWorkspaceController';

interface DiffRenderLine {
  prefix: string;
  text: string;
  kind: 'same' | 'add' | 'del' | 'info';
}

/**
 * 原生代码变更 Diff 抽屉（展示 GetTurnDiff 返回的增删统计与行级对比）
 */
@ComponentV2
export struct TurnDiffSheet {
  @Param controller: RemoteWorkspaceController = new RemoteWorkspaceController(() => null);
  @Event onDismiss: () => void = () => {};

  @Local expandedPaths: Record<string, boolean> = {};

  private isExpanded(fileUri: string, index: number): boolean {
    if (Object.keys(this.expandedPaths).indexOf(fileUri) >= 0) {
      return this.expandedPaths[fileUri];
    }
    return index === 0;
  }

  private toggleExpanded(fileUri: string, index: number): void {
    const next: Record<string, boolean> = {};
    const keys = Object.keys(this.expandedPaths);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      next[k] = this.expandedPaths[k];
    }
    next[fileUri] = !this.isExpanded(fileUri, index);
    this.expandedPaths = next;
  }

  /**
   * 轻量级逐行差异计算（文件规模过大时自动降级展示摘要避免主线程卡顿）
   */
  private computeDiffLines(file: TurnFileDiff): DiffRenderLine[] {
    const oldLines = file.originalContents.length > 0 ? file.originalContents.split(/\r?\n/) : [];
    const newLines = file.modifiedContents.length > 0 ? file.modifiedContents.split(/\r?\n/) : [];

    if (oldLines.length * newLines.length > 60000) {
      const fallback: DiffRenderLine[] = [
        { prefix: '!', text: `文件较大（原 ${oldLines.length} 行 -> 新 ${newLines.length} 行），展示修改后前 80 行预览：`, kind: 'info' }
      ];
      const limit = Math.min(80, newLines.length);
      for (let i = 0; i < limit; i++) {
        fallback.push({ prefix: '+', text: newLines[i], kind: 'add' });
      }
      return fallback;
    }

    const m = oldLines.length;
    const n = newLines.length;
    const cols = n + 1;
    const dp = new Int32Array((m + 1) * cols);

    for (let i = m - 1; i >= 0; i--) {
      for (let j = n - 1; j >= 0; j--) {
        if (oldLines[i] === newLines[j]) {
          dp[i * cols + j] = dp[(i + 1) * cols + (j + 1)] + 1;
        } else {
          const down = dp[(i + 1) * cols + j];
          const right = dp[i * cols + (j + 1)];
          dp[i * cols + j] = down >= right ? down : right;
        }
      }
    }

    const raw: DiffRenderLine[] = [];
    let i = 0;
    let j = 0;
    while (i < m && j < n) {
      if (oldLines[i] === newLines[j]) {
        raw.push({ prefix: ' ', text: oldLines[i], kind: 'same' });
        i++;
        j++;
      } else if (dp[(i + 1) * cols + j] >= dp[i * cols + (j + 1)]) {
        raw.push({ prefix: '-', text: oldLines[i], kind: 'del' });
        i++;
      } else {
        raw.push({ prefix: '+', text: newLines[j], kind: 'add' });
        j++;
      }
    }
    while (i < m) {
      raw.push({ prefix: '-', text: oldLines[i], kind: 'del' });
      i++;
    }
    while (j < n) {
      raw.push({ prefix: '+', text: newLines[j], kind: 'add' });
      j++;
    }

    // 仅保留变更行及前后各 2 行上下文，让移动端阅读紧凑聚焦
    const keep = new Uint8Array(raw.length);
    for (let k = 0; k < raw.length; k++) {
      if (raw[k].kind === 'add' || raw[k].kind === 'del') {
        const s = Math.max(0, k - 2);
        const e = Math.min(raw.length - 1, k + 2);
        for (let p = s; p <= e; p++) {
          keep[p] = 1;
        }
      }
    }

    const compact: DiffRenderLine[] = [];
    let skipping = false;
    for (let k = 0; k < raw.length; k++) {
      if (keep[k] === 1) {
        skipping = false;
        compact.push(raw[k]);
      } else if (!skipping) {
        skipping = true;
        compact.push({ prefix: '...', text: '（省略未变更行）', kind: 'info' });
      }
    }
    return compact;
  }

  private lineBgColor(kind: 'same' | 'add' | 'del' | 'info'): string {
    switch (kind) {
      case 'add':
        return '#1F34C759';
      case 'del':
        return '#1FFF3B30';
      default:
        return '#00000000';
    }
  }

  private lineTextColor(kind: 'same' | 'add' | 'del' | 'info'): Resource {
    switch (kind) {
      case 'add':
        return $r('app.color.agy_green');
      case 'del':
        return $r('app.color.agy_red');
      case 'info':
        return $r('app.color.agy_text_tertiary');
      default:
        return $r('app.color.agy_primary');
    }
  }

  build() {
    Column() {
      // 顶栏
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('代码变更详情')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.agy_primary'))
          if (this.controller.activeDiffData !== null) {
            Text(this.diffHeaderSubtitle(this.controller.activeDiffData))
              .fontSize(11.5)
              .fontColor($r('app.color.agy_text_secondary'))
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('关闭')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.agy_text_secondary'))
          .backgroundColor($r('app.color.agy_fill_weak'))
          .height(32)
          .padding({ left: 14, right: 14 })
          .borderRadius(999)
          .onClick(() => {
            this.onDismiss();
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 12 })

      Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))

      if (this.controller.isLoadingDiff) {
        Column({ space: 10 }) {
          LoadingProgress().width(28).height(28).color($r('app.color.agy_primary'))
          Text('正在从远程计算机拉取 Diff 数据...')
            .fontSize(13)
            .fontColor($r('app.color.agy_text_secondary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.controller.activeDiffData === null || this.controller.activeDiffData.files.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.doc'))
            .fontSize(26)
            .fontColor([$r('app.color.agy_text_tertiary')])
          Text('当前步骤未包含可展示的文件变更')
            .fontSize(13.5)
            .fontColor($r('app.color.agy_text_secondary'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12 }) {
          ForEach(this.controller.activeDiffData.files, (file: TurnFileDiff, idx: number) => {
            ListItem() {
              Column({ space: 0 }) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.doc'))
                    .fontSize(14)
                    .fontColor([$r('app.color.agy_text_secondary')])
                  Text(file.displayPath)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  Text(`+${file.additions}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_green'))
                  Text(`-${file.deletions}`)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.agy_red'))

                  SymbolGlyph($r('sys.symbol.chevron_down'))
                    .fontSize(11)
                    .fontColor([$r('app.color.agy_text_tertiary')])
                    .rotate({ angle: this.isExpanded(file.fileUri, idx) ? 180 : 0 })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .onClick(() => {
                  this.toggleExpanded(file.fileUri, idx);
                })

                if (this.isExpanded(file.fileUri, idx)) {
                  Divider().strokeWidth(0.5).color($r('app.color.agy_hairline'))
                  Scroll() {
                    Column({ space: 0 }) {
                      ForEach(this.computeDiffLines(file), (line: DiffRenderLine, lIdx: number) => {
                        Text(`${line.prefix} ${line.text}`)
                          .fontSize(11.5)
                          .fontFamily('monospace')
                          .fontColor(this.lineTextColor(line.kind))
                          .backgroundColor(this.lineBgColor(line.kind))
                          .padding({ left: 10, right: 14, top: 2, bottom: 2 })
                          .width('100%')
                          .copyOption(CopyOptions.LocalDevice)
                      }, (_line: DiffRenderLine, lIdx: number) => `${file.fileUri}_${lIdx}`)
                    }
                    .constraintSize({ minWidth: '100%' })
                    .alignItems(HorizontalAlign.Start)
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .width('100%')
                  .padding({ top: 6, bottom: 8 })
                }
              }
              .width('100%')
              .backgroundColor($r('app.color.agy_fill_faint'))
              .borderRadius(14)
              .border({ width: 0.5, color: $r('app.color.agy_hairline') })
              .clip(true)
            }
          }, (file: TurnFileDiff) => `${file.fileUri}_${file.additions}_${file.deletions}`)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 14, right: 14, top: 12, bottom: 24 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.agy_background'))
  }

  private diffHeaderSubtitle(diff: TurnDiffData): string {
    return `${diff.files.length} 个文件 · 新增 +${diff.totalAdditions} · 删除 -${diff.totalDeletions}`;
  }
}
