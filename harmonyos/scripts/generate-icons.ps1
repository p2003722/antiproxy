<#
.SYNOPSIS
    从 iOS 浅色图标生成 HarmonyOS 分层应用图标与启动图标。
.DESCRIPTION
    使用 System.Drawing 与 LockBits 对源图执行白色转透明抠图，居中缩放绘制出
    1024x1024 前景/背景图以及 152x152 启动图标，分别写入 AppScope 与 entry 资源目录。
#>
param(
    [string]$Source = ""
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

$HarmonyRoot = Split-Path -Parent $PSScriptRoot
$RepoRoot = Split-Path -Parent $HarmonyRoot

if ([string]::IsNullOrWhiteSpace($Source)) {
    $Source = Join-Path $RepoRoot "antiproxy\antiproxy\Assets.xcassets\AppIcon.appiconset\AppIcon-Light.png"
}
if (-not (Test-Path $Source)) {
    throw "未找到源图标文件: $Source"
}

Write-Host "[图标生成] 正在读取源图标: $Source"

$srcBitmap = New-Object System.Drawing.Bitmap($Source)
$width = $srcBitmap.Width
$height = $srcBitmap.Height

# 统一转为 32bppArgb 便于 LockBits 直接读写 BGRA 字节序
$srcArgb = New-Object System.Drawing.Bitmap($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gTmp = [System.Drawing.Graphics]::FromImage($srcArgb)
try {
    $gTmp.DrawImage($srcBitmap, 0, 0, $width, $height)
} finally {
    $gTmp.Dispose()
    $srcBitmap.Dispose()
}

$cutout = New-Object System.Drawing.Bitmap($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$rect = New-Object System.Drawing.Rectangle(0, 0, $width, $height)

$srcData = $srcArgb.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$dstData = $cutout.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)

$minX = $width
$minY = $height
$maxX = -1
$maxY = -1

try {
    $byteCount = $srcData.Stride * $height
    $buf = New-Object byte[] $byteCount
    [System.Runtime.InteropServices.Marshal]::Copy($srcData.Scan0, $buf, 0, $byteCount)

    for ($y = 0; $y -lt $height; $y++) {
        $rowOff = $y * $srcData.Stride
        for ($x = 0; $x -lt $width; $x++) {
            $idx = $rowOff + ($x * 4)
            $b = [int]$buf[$idx]
            $g = [int]$buf[$idx + 1]
            $r = [int]$buf[$idx + 2]

            # 白色转透明反解：a = max(255-r, 255-g, 255-b) / 255，保证回帖到白底时像素精确还原
            $diffR = 255 - $r
            $diffG = 255 - $g
            $diffB = 255 - $b
            $maxDiff = $diffR
            if ($diffG -gt $maxDiff) { $maxDiff = $diffG }
            if ($diffB -gt $maxDiff) { $maxDiff = $diffB }

            if ($maxDiff -le 0) {
                $buf[$idx] = 0
                $buf[$idx + 1] = 0
                $buf[$idx + 2] = 0
                $buf[$idx + 3] = 0
            } else {
                $a = [double]$maxDiff / 255.0
                $newR = [int][math]::Round(255.0 - ([double]$diffR / $a))
                $newG = [int][math]::Round(255.0 - ([double]$diffG / $a))
                $newB = [int][math]::Round(255.0 - ([double]$diffB / $a))

                if ($newR -lt 0) { $newR = 0 } elseif ($newR -gt 255) { $newR = 255 }
                if ($newG -lt 0) { $newG = 0 } elseif ($newG -gt 255) { $newG = 255 }
                if ($newB -lt 0) { $newB = 0 } elseif ($newB -gt 255) { $newB = 255 }

                $alphaByte = [int][math]::Round($a * 255.0)
                if ($alphaByte -lt 0) { $alphaByte = 0 } elseif ($alphaByte -gt 255) { $alphaByte = 255 }

                $buf[$idx] = [byte]$newB
                $buf[$idx + 1] = [byte]$newG
                $buf[$idx + 2] = [byte]$newR
                $buf[$idx + 3] = [byte]$alphaByte

                if ($alphaByte -gt 4) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                    if ($y -lt $minY) { $minY = $y }
                    if ($y -gt $maxY) { $maxY = $y }
                }
            }
        }
    }

    [System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $dstData.Scan0, $byteCount)
} finally {
    $srcArgb.UnlockBits($srcData)
    $cutout.UnlockBits($dstData)
    $srcArgb.Dispose()
}

if ($maxX -lt $minX -or $maxY -lt $minY) {
    $cutout.Dispose()
    throw "源图标未检测到非白色主体像素"
}

# 1. 生成 1024x1024 分层前景图（按中心缩放到 0.82 倍，适配系统圆角/圆盘遮罩安全区）
$fgBitmap = New-Object System.Drawing.Bitmap(1024, 1024, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gFg = [System.Drawing.Graphics]::FromImage($fgBitmap)
try {
    $gFg.Clear([System.Drawing.Color]::Transparent)
    $gFg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gFg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $gFg.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $gFg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality

    [float]$fgSize = 1024.0 * 0.82
    [float]$fgOffset = (1024.0 - $fgSize) / 2.0
    $gFg.DrawImage($cutout, [System.Drawing.RectangleF]::new($fgOffset, $fgOffset, $fgSize, $fgSize))
} finally {
    $gFg.Dispose()
}

# 2. 生成 1024x1024 纯白分层背景图
$bgBitmap = New-Object System.Drawing.Bitmap(1024, 1024, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gBg = [System.Drawing.Graphics]::FromImage($bgBitmap)
try {
    $gBg.Clear([System.Drawing.Color]::White)
} finally {
    $gBg.Dispose()
}

# 3. 生成 152x152 启动图标（先裁剪主体包围盒，再等比缩放到最长边 152*0.84 居中绘制）
$cropW = $maxX - $minX + 1
$cropH = $maxY - $minY + 1
$startBitmap = New-Object System.Drawing.Bitmap(152, 152, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gStart = [System.Drawing.Graphics]::FromImage($startBitmap)
try {
    $gStart.Clear([System.Drawing.Color]::Transparent)
    $gStart.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gStart.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $gStart.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $gStart.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality

    [double]$maxSide = [math]::Max($cropW, $cropH)
    [double]$scale = (152.0 * 0.84) / $maxSide
    [float]$drawW = [float]($cropW * $scale)
    [float]$drawH = [float]($cropH * $scale)
    [float]$drawX = [float]((152.0 - $drawW) / 2.0)
    [float]$drawY = [float]((152.0 - $drawH) / 2.0)

    $destRect = [System.Drawing.RectangleF]::new($drawX, $drawY, $drawW, $drawH)
    $srcRect = [System.Drawing.RectangleF]::new([float]$minX, [float]$minY, [float]$cropW, [float]$cropH)
    $gStart.DrawImage($cutout, $destRect, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
} finally {
    $gStart.Dispose()
    $cutout.Dispose()
}

# 写入 AppScope 与 entry 资源目录
$appScopeMedia = Join-Path $HarmonyRoot "AppScope\resources\base\media"
$entryMedia = Join-Path $HarmonyRoot "entry\src\main\resources\base\media"

$fgBitmap.Save((Join-Path $appScopeMedia "foreground.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$bgBitmap.Save((Join-Path $appScopeMedia "background.png"), [System.Drawing.Imaging.ImageFormat]::Png)

$fgBitmap.Save((Join-Path $entryMedia "foreground.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$bgBitmap.Save((Join-Path $entryMedia "background.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$startBitmap.Save((Join-Path $entryMedia "startIcon.png"), [System.Drawing.Imaging.ImageFormat]::Png)

$fgBitmap.Dispose()
$bgBitmap.Dispose()
$startBitmap.Dispose()

Write-Host "[图标生成] 已生成并覆盖 AppScope 与 entry 图标资源（1024x1024 分层图标 + 152x152 启动图标）。"
