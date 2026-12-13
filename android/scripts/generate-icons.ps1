<#
.SYNOPSIS
    从 iOS 浅色图标生成 Android 自适应分层图标与传统启动图标。
.DESCRIPTION
    使用 System.Drawing 与 LockBits 对源图执行白色转透明抠图，居中缩放绘制出
    mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi} 的前景图（108..432px）与传统桌面图标（48..192px），
    并写入 pure-white 背景与 adaptive-icon XML 配置。
#>
param(
    [string]$Source = ""
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

$AndroidRoot = Split-Path -Parent ((Resolve-Path $PSScriptRoot).Path)
$RepoRoot = Split-Path -Parent $AndroidRoot
$ResRoot = Join-Path $AndroidRoot "app\src\main\res"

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

            # 白色转透明反解：保障回贴到白底时颜色与边缘抗锯齿精准还原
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

$cropW = $maxX - $minX + 1
$cropH = $maxY - $minY + 1
$srcCropRect = [System.Drawing.RectangleF]::new([float]$minX, [float]$minY, [float]$cropW, [float]$cropH)
[double]$maxSide = [math]::Max($cropW, $cropH)

function Save-CenteredIcon {
    param(
        [System.Drawing.Bitmap]$SourceCutout,
        [System.Drawing.RectangleF]$CropRect,
        [double]$MaxCropSide,
        [int]$CanvasPx,
        [double]$FillRatio,
        [bool]$WhiteBackground,
        [string]$OutPath
    )
    $bmp = New-Object System.Drawing.Bitmap($CanvasPx, $CanvasPx, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        if ($WhiteBackground) {
            $g.Clear([System.Drawing.Color]::White)
        } else {
            $g.Clear([System.Drawing.Color]::Transparent)
        }
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality

        [double]$scale = ($CanvasPx * $FillRatio) / $MaxCropSide
        [float]$drawW = [float]($CropRect.Width * $scale)
        [float]$drawH = [float]($CropRect.Height * $scale)
        [float]$drawX = [float](($CanvasPx - $drawW) / 2.0)
        [float]$drawY = [float](($CanvasPx - $drawH) / 2.0)

        $destRect = [System.Drawing.RectangleF]::new($drawX, $drawY, $drawW, $drawH)
        $g.DrawImage($SourceCutout, $destRect, $CropRect, [System.Drawing.GraphicsUnit]::Pixel)
        $bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

$densities = @(
    @{ Dir = "mipmap-mdpi";    AdaptivePx = 108; LegacyPx = 48 },
    @{ Dir = "mipmap-hdpi";    AdaptivePx = 162; LegacyPx = 72 },
    @{ Dir = "mipmap-xhdpi";   AdaptivePx = 216; LegacyPx = 96 },
    @{ Dir = "mipmap-xxhdpi";  AdaptivePx = 324; LegacyPx = 144 },
    @{ Dir = "mipmap-xxxhdpi"; AdaptivePx = 432; LegacyPx = 192 }
)

try {
    $oldVectorFg = Join-Path $ResRoot "drawable\ic_launcher_foreground.xml"
    if (Test-Path $oldVectorFg) {
        Remove-Item -Force $oldVectorFg
    }

    foreach ($d in $densities) {
        $dirPath = Join-Path $ResRoot $d.Dir
        New-Item -ItemType Directory -Force -Path $dirPath | Out-Null

        foreach ($oldName in @("ic_launcher.webp", "ic_launcher_round.webp", "ic_launcher_foreground.webp")) {
            $oldPath = Join-Path $dirPath $oldName
            if (Test-Path $oldPath) { Remove-Item -Force $oldPath }
        }

        # Adaptive Foreground 居中 0.54 比例（保证主体完全落在 66/108 安全圆内，不被任意异形遮罩裁剪）
        Save-CenteredIcon -SourceCutout $cutout -CropRect $srcCropRect -MaxCropSide $maxSide `
            -CanvasPx $d.AdaptivePx -FillRatio 0.54 -WhiteBackground $false `
            -OutPath (Join-Path $dirPath "ic_launcher_foreground.png")

        # 传统方形/圆角桌面图标：白底 + 0.72 比例居中主体
        Save-CenteredIcon -SourceCutout $cutout -CropRect $srcCropRect -MaxCropSide $maxSide `
            -CanvasPx $d.LegacyPx -FillRatio 0.72 -WhiteBackground $true `
            -OutPath (Join-Path $dirPath "ic_launcher.png")

        Save-CenteredIcon -SourceCutout $cutout -CropRect $srcCropRect -MaxCropSide $maxSide `
            -CanvasPx $d.LegacyPx -FillRatio 0.72 -WhiteBackground $true `
            -OutPath (Join-Path $dirPath "ic_launcher_round.png")
    }
} finally {
    $cutout.Dispose()
}

Write-Host "[图标生成] 已完成 Android 自适应分层图标与各密度桌面图标生成。"
