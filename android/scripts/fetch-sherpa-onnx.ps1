<#
.SYNOPSIS
    拉取 Android 端所需的 Sherpa-ONNX 官方预编译静态运行时 AAR。
.DESCRIPTION
    从 k2-fsa/sherpa-onnx 官方 Releases 下载包含静态链接 onnxruntime 的预编译 AAR，
    保存至 android\app\libs\ 目录并校验文件尺寸与 ZIP(PK) 文件头魔数。
#>
param(
    [string]$Version = "1.13.8",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

function Assert-AarArchive {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath
    )
    if (-not (Test-Path $FilePath)) {
        return $false
    }
    $item = Get-Item $FilePath
    if ($item.Length -lt 20MB) {
        return $false
    }
    [byte[]]$hdr = New-Object byte[] 4
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        $read = $fs.Read($hdr, 0, 4)
        if ($read -lt 2) {
            return $false
        }
    } finally {
        $fs.Dispose()
    }
    # AAR 本质为 ZIP 归档，文件头前两字节必须为 'P' 'K' (0x50, 0x4B)
    return ($hdr[0] -eq 0x50 -and $hdr[1] -eq 0x4B)
}

$AndroidRoot = Split-Path -Parent ((Resolve-Path $PSScriptRoot).Path)
$LibsDir = Join-Path $AndroidRoot "app\libs"
New-Item -ItemType Directory -Force -Path $LibsDir | Out-Null

$FileName = "sherpa-onnx-static-link-onnxruntime-$Version.aar"
$TargetPath = Join-Path $LibsDir $FileName
$DownloadUrl = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$Version/$FileName"

if (-not $Force -and (Assert-AarArchive -FilePath $TargetPath)) {
    $sizeMB = [math]::Round((Get-Item $TargetPath).Length / 1MB, 2)
    Write-Host "[sherpa-onnx] 本地 AAR 校验通过，跳过下载 ($sizeMB MB): $TargetPath"
    exit 0
}

$TempPath = "$TargetPath.part"
if (Test-Path $TempPath) {
    Remove-Item -Force $TempPath
}

Write-Host "[sherpa-onnx] 正在下载 v$Version 官方运行时 AAR: $DownloadUrl ..."
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri $DownloadUrl -OutFile $TempPath -UseBasicParsing

if (-not (Assert-AarArchive -FilePath $TempPath)) {
    Remove-Item -Force $TempPath -ErrorAction SilentlyContinue
    throw "[sherpa-onnx] 下载文件校验失败（尺寸小于 20MB 或非有效 ZIP/AAR 格式）: $DownloadUrl"
}

if (Test-Path $TargetPath) {
    Remove-Item -Force $TargetPath
}
Move-Item -Path $TempPath -Destination $TargetPath

$finalMB = [math]::Round((Get-Item $TargetPath).Length / 1MB, 2)
Write-Host "[sherpa-onnx] AAR 下载并校验完成 ($finalMB MB): $TargetPath"
