<#
.SYNOPSIS
    为 Android (arm64-v8a / x86_64) 纯静态交叉编译 xray-daemon 原生守护核心。
.DESCRIPTION
    从上游 XTLS/libXray 拉取指定提交（优先从同仓库 harmonyos/.libxray-src 同步），
    通过临时 go.work + CGO_ENABLED=0 GOOS=linux 编译零 libc/NDK 依赖的静态 ELF 可执行文件，
    按 Android APK jniLibs 打包规范输出为 libxraydaemon.so 并校验 ELF 魔数与目标机器架构。
#>
param(
    [string]$LibXrayRef = "69def19be2028c4f7f2b638dc46c359808bae525",
    [string[]]$Abis = @("arm64-v8a", "x86_64")
)

$ErrorActionPreference = "Stop"

function Assert-ElfBinary {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][int]$ExpectedMachine,
        [Parameter(Mandatory = $true)][string]$AbiName
    )
    if (-not (Test-Path $FilePath)) {
        throw "未找到编译输出文件: $FilePath"
    }
    $item = Get-Item $FilePath
    if ($item.Length -lt 5MB) {
        throw "编译产物尺寸异常过小 ($($item.Length) bytes): $FilePath"
    }
    [byte[]]$hdr = New-Object byte[] 64
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        $read = $fs.Read($hdr, 0, 64)
        if ($read -lt 20) {
            throw "ELF 文件头过短: $FilePath"
        }
    } finally {
        $fs.Dispose()
    }
    if ($hdr[0] -ne 0x7F -or $hdr[1] -ne 0x45 -or $hdr[2] -ne 0x4C -or $hdr[3] -ne 0x46) {
        throw "非法 ELF 魔数: $FilePath"
    }
    if ($hdr[4] -ne 2 -or $hdr[5] -ne 1) {
        throw "预期 64 位小端 ELF，实际 class=$($hdr[4]) data=$($hdr[5]): $FilePath"
    }
    [int]$machine = [int][BitConverter]::ToUInt16($hdr, 0x12)
    if ($machine -ne $ExpectedMachine) {
        throw "ABI [$AbiName] ELF e_machine 校验失败：期望 $ExpectedMachine，实际 $machine"
    }
    $sizeMB = [math]::Round($item.Length / 1MB, 2)
    Write-Host "[xray-daemon] $AbiName ELF 校验通过 (e_machine=$machine, $sizeMB MB): $FilePath"
}

$AndroidRoot = Split-Path -Parent ((Resolve-Path $PSScriptRoot).Path)
$RepoRoot = Split-Path -Parent $AndroidRoot
$SrcDir = Join-Path $AndroidRoot ".libxray-src"
$DaemonDir = Join-Path $AndroidRoot "xray-daemon"
$JniLibsRoot = Join-Path $AndroidRoot "app\src\main\jniLibs"
$HarmonySrcDir = Join-Path $RepoRoot "harmonyos\.libxray-src"

# 1. 准备上游 XTLS/libXray 源码（若 harmonyos/.libxray-src 已包含该提交则优先本地克隆，秒级完成）
if (-not (Test-Path (Join-Path $SrcDir ".git"))) {
    if (Test-Path (Join-Path $HarmonySrcDir ".git")) {
        Write-Host "[xray-daemon] 正在从本地 $HarmonySrcDir 复制 XTLS/libXray 到 $SrcDir ..."
        git clone --local $HarmonySrcDir $SrcDir
        if ($LASTEXITCODE -ne 0) { throw "本地克隆 XTLS/libXray 失败" }
        Push-Location $SrcDir
        try {
            git remote set-url origin https://github.com/XTLS/libXray
        } finally {
            Pop-Location
        }
    } else {
        Write-Host "[xray-daemon] 正在从 GitHub 克隆 XTLS/libXray 到 $SrcDir ..."
        git clone https://github.com/XTLS/libXray $SrcDir
        if ($LASTEXITCODE -ne 0) { throw "克隆 XTLS/libXray 失败" }
    }
}

Push-Location $SrcDir
try {
    $currentHead = (git rev-parse HEAD 2>$null)
    if ($currentHead -ne $LibXrayRef) {
        Write-Host "[xray-daemon] 正在切换到提交 $LibXrayRef ..."
        git checkout --force $LibXrayRef 2>$null
        if ($LASTEXITCODE -ne 0) {
            git fetch --depth 1 origin $LibXrayRef 2>&1 | Out-Host
            git checkout --force $LibXrayRef 2>&1 | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "无法切换到目标提交 $LibXrayRef" }
        }
    } else {
        Write-Host "[xray-daemon] libXray 源码已处于提交 $LibXrayRef"
    }
} finally {
    Pop-Location
}

# 解析支持逗号分隔的 ABI 列表
$TargetAbis = @()
foreach ($item in $Abis) {
    foreach ($part in ($item -split ',')) {
        $trimmed = $part.Trim()
        if ($trimmed) { $TargetAbis += $trimmed }
    }
}

$AbiMap = @{
    "arm64-v8a" = @{ GoArch = "arm64"; ElfMachine = 183 }
    "x86_64"    = @{ GoArch = "amd64"; ElfMachine = 62 }
}

$PrevCgo = $env:CGO_ENABLED
$PrevGoOs = $env:GOOS
$PrevGoArch = $env:GOARCH
$PrevGoWork = $env:GOWORK

Push-Location $DaemonDir
try {
    $env:CGO_ENABLED = "0"
    $env:GOOS = "linux"
    $env:GOWORK = "off"

    & go mod tidy
    if ($LASTEXITCODE -ne 0) {
        throw "执行 go mod tidy 失败，退出码 $LASTEXITCODE"
    }

    foreach ($abi in $TargetAbis) {
        if (-not $AbiMap.ContainsKey($abi)) {
            throw "不支持的 ABI: $abi（仅支持 arm64-v8a, x86_64）"
        }
        $meta = $AbiMap[$abi]
        $outDir = Join-Path $JniLibsRoot $abi
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $outBin = Join-Path $outDir "libxraydaemon.so"

        Write-Host "[xray-daemon] 正在为 $abi (GOARCH=$($meta.GoArch), CGO_ENABLED=0) 编译静态可执行核心 ..."
        $env:GOARCH = $meta.GoArch

        & go build -trimpath "-ldflags=-s -w -buildid=" -o $outBin .
        if ($LASTEXITCODE -ne 0) {
            throw "编译 $abi 失败，退出码 $LASTEXITCODE"
        }

        Assert-ElfBinary -FilePath $outBin -ExpectedMachine $meta.ElfMachine -AbiName $abi
    }
} finally {
    Pop-Location
    if ($null -eq $PrevCgo) { Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue } else { $env:CGO_ENABLED = $PrevCgo }
    if ($null -eq $PrevGoOs) { Remove-Item Env:GOOS -ErrorAction SilentlyContinue } else { $env:GOOS = $PrevGoOs }
    if ($null -eq $PrevGoArch) { Remove-Item Env:GOARCH -ErrorAction SilentlyContinue } else { $env:GOARCH = $PrevGoArch }
    if ($null -eq $PrevGoWork) { Remove-Item Env:GOWORK -ErrorAction SilentlyContinue } else { $env:GOWORK = $PrevGoWork }
}

Write-Host "[xray-daemon] 全部 Android ABI 构建与校验完成。"
