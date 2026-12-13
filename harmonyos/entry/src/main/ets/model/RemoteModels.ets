import { AppConstants } from '../common/Constants';

/**
 * 自动捕获并记忆的用户远程主机设备模型（面向大众通用，不含任何硬编码个人设备）
 */
export interface RememberedDevice {
  deviceSlug: string;
  displayName: string;
  lastProjectName: string;
  lastURLString: string;
  lastVisitedAt: number;
}

export function rootDeviceURL(device: RememberedDevice): string {
  return `${AppConstants.OFFICIAL_PORTAL_URL}/r/${device.deviceSlug}`;
}

export function deviceSubtitleText(device: RememberedDevice): string {
  if (device.lastProjectName.length > 0) {
    return `最近项目：${device.lastProjectName}`;
  }
  return `设备标识：${device.deviceSlug.slice(0, 12)}`;
}

/**
 * 网页输入区已选中的待发送附件（图片缩略图或文件）
 */
export interface RemoteAttachment {
  id: string;
  name: string;
  isImage: boolean;
  thumbnailDataURL: string;
}

/**
 * 底部快捷操作指令微标签定义
 */
export interface QuickSlashCommand {
  id: string;
  label: string;
  commandText: string;
  autoSubmit: boolean;
}

export const QUICK_SLASH_COMMANDS: QuickSlashCommand[] = [
  { id: 'plan', label: '/plan', commandText: '/plan ', autoSubmit: false },
  { id: 'boost', label: '/boost', commandText: '/boost ', autoSubmit: false },
  { id: 'compact', label: '/compact', commandText: '/compact', autoSubmit: true },
  { id: 'continue', label: '继续', commandText: '继续', autoSubmit: true },
  { id: 'status', label: '查看进度', commandText: '汇报一下当前任务进度和遇到的问题', autoSubmit: true }
];

/**
 * 全局外观模式（同时控制原生应用与内嵌网页的浅色 / 暗色 / 跟随系统）
 */
export enum AppColorScheme {
  System = '跟随系统',
  Light = '浅色',
  Dark = '暗色'
}

export const ALL_COLOR_SCHEMES: AppColorScheme[] = [
  AppColorScheme.System,
  AppColorScheme.Light,
  AppColorScheme.Dark
];

export function colorSchemeToWebValue(scheme: AppColorScheme): string {
  switch (scheme) {
    case AppColorScheme.System:
      return 'system';
    case AppColorScheme.Light:
      return 'light';
    case AppColorScheme.Dark:
      return 'dark';
  }
}
