import { util } from '@kit.ArkTS';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppConstants } from '../common/Constants';
import { appState } from '../state/AppState';

export interface PickedImagePayload {
  name: string;
  mime: string;
  b64: string;
}

/**
 * 原生媒体图库与文档选择器封装（用于 "+" 悬浮按钮直接注入网页附件及兜底 onShowFileSelector）
 */
export class AttachmentPicker {
  private static readonly base64Helper: util.Base64Helper = new util.Base64Helper();

  /**
   * 调起系统图库选图并读取为 Base64 列表，供网页端构造 File/DataTransfer 注入
   */
  static async pickImagesForInjection(): Promise<PickedImagePayload[]> {
    const payloads: PickedImagePayload[] = [];
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = AppConstants.MAX_ATTACHMENT_COUNT;

      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const result = await photoPicker.select(options);
      const uris = result.photoUris;
      if (!uris || uris.length === 0) {
        return payloads;
      }

      for (let i = 0; i < uris.length; i++) {
        const uri = uris[i];
        let opened: fileIo.File | null = null;
        try {
          opened = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
          const stat = fileIo.statSync(opened.fd);
          if (stat.size <= 0) {
            continue;
          }
          if (stat.size > AppConstants.MAX_ATTACHMENT_BYTES) {
            appState.showToast('图片过大，已跳过');
            continue;
          }
          const buffer = new ArrayBuffer(stat.size);
          const readLen = fileIo.readSync(opened.fd, buffer);
          if (readLen <= 0) {
            continue;
          }
          const uint8 = new Uint8Array(buffer, 0, readLen);
          const b64 = AttachmentPicker.base64Helper.encodeToStringSync(uint8);
          const name = AttachmentPicker.extractFileName(uri, i);
          const mime = AttachmentPicker.guessMimeType(name);
          payloads.push({
            name: name,
            mime: mime,
            b64: b64
          });
        } catch (_) {
          // 单张读取失败时跳过继续处理其余图片
        } finally {
          if (opened !== null) {
            try {
              fileIo.closeSync(opened);
            } catch (_) {
              // 忽略关闭异常
            }
          }
        }
      }
    } catch (_) {
      // 用户取消或选择器拉起异常
    }
    return payloads;
  }

  /**
   * 兜底响应 ArkWeb <input type="file"> 原生选择请求
   */
  static async pickFilesForWebSelector(acceptTypes: string[], allowMultiple: boolean): Promise<string[]> {
    const maxCount = allowMultiple ? AppConstants.MAX_ATTACHMENT_COUNT : 1;
    const isImageOnly = AttachmentPicker.isImageAcceptTypes(acceptTypes);

    if (isImageOnly) {
      try {
        const options = new photoAccessHelper.PhotoSelectOptions();
        options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
        options.maxSelectNumber = maxCount;
        const photoPicker = new photoAccessHelper.PhotoViewPicker();
        const result = await photoPicker.select(options);
        return result.photoUris ? result.photoUris : [];
      } catch (_) {
        return [];
      }
    }

    try {
      const docOptions = new picker.DocumentSelectOptions();
      docOptions.maxSelectNumber = maxCount;
      const docPicker = new picker.DocumentViewPicker();
      const uris = await docPicker.select(docOptions);
      return uris ? uris : [];
    } catch (_) {
      return [];
    }
  }

  private static isImageAcceptTypes(acceptTypes: string[]): boolean {
    if (!acceptTypes || acceptTypes.length === 0) {
      return false;
    }
    for (let i = 0; i < acceptTypes.length; i++) {
      const t = acceptTypes[i].toLowerCase().trim();
      if (t.length === 0) {
        continue;
      }
      if (!t.includes('image') && t !== '.png' && t !== '.jpg' && t !== '.jpeg' && t !== '.webp' && t !== '.gif') {
        return false;
      }
    }
    return true;
  }

  private static extractFileName(uri: string, index: number): string {
    const slashIdx = uri.lastIndexOf('/');
    const rawName = slashIdx >= 0 ? uri.slice(slashIdx + 1) : '';
    const qIdx = rawName.indexOf('?');
    const clean = qIdx >= 0 ? rawName.slice(0, qIdx) : rawName;
    if (clean.length > 0) {
      try {
        return decodeURIComponent(clean);
      } catch (_) {
        return clean;
      }
    }
    return `image_${index + 1}.jpg`;
  }

  private static guessMimeType(fileName: string): string {
    const lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.gif')) {
      return 'image/gif';
    }
    return 'image/jpeg';
  }
}
