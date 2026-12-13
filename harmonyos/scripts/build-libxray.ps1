<#
.SYNOPSIS
    为 HarmonyOS NEXT (arm64-v8a / x86_64) 交叉编译 libXray 原生共享库。
.DESCRIPTION
    从上游 XTLS/libXray 拉取指定提交，利用 OpenHarmony NDK Clang 工具链以 c-shared 模式
    编译出带正确 SONAME 的 libxray.so。针对 arm64-v8a 真机，会在编译期通过 Go -overlay
    自动适配鸿蒙 musl：
      1. 覆盖 runtime/rt0_linux_arm64.s，传入静态伪 argv 表以适配 .init_array 无参调用，
         引导 runtime.sysargs 安全读取 /proc/self/auxv；
      2. 覆盖 runtime/cgo/gcc_unix.c、callbacks.go、cgo.go 与 runtime/tls_arm64.s，
         改用标准 POSIX pthread_key_create + pthread_getspecific/pthread_setspecific 动态 TLS
         存取 g，彻底消除 IE TLS 重定位并避免与鸿蒙 FFRT 线程占用的 TP 槽位冲突；
      3. 启用 -tags=netcgo 走鸿蒙系统 getaddrinfo DNS 解析，并覆盖 nodep/port.go
         （改用 127.0.0.1:0 规避真机无 /etc/hosts 时查找 localhost 失败）及
         crypto/x509/root_linux.go（补充 /etc/ssl/certs/cacert.pem 系统根证书路径）。
    编译后使用 llvm-readelf 与 llvm-objdump 执行 ELF 强校验。
#>
param(
    [string]$LibXrayRef = "69def19be2028c4f7f2b638dc46c359808bae525",
    [string[]]$Abis = @("arm64-v8a", "x86_64"),
    [string]$SdkHome = ""
)

$ErrorActionPreference = "Stop"

function New-OhosArm64GoOverlay {
    <#
    .SYNOPSIS
        为 arm64-v8a 构建期生成 Go -overlay 配置，覆盖启动入口、动态 POSIX TLS 及网络/证书适配。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$SrcDir
    )

    $goroot = (& go env GOROOT 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($goroot) -or -not (Test-Path $goroot)) {
        throw "无法获取有效的 Go GOROOT 路径: $goroot"
    }

    $rt0Orig = Join-Path $goroot "src\runtime\rt0_linux_arm64.s"
    $gccUnixOrig = Join-Path $goroot "src\runtime\cgo\gcc_unix.c"
    $callbacksOrig = Join-Path $goroot "src\runtime\cgo\callbacks.go"
    $cgoGoOrig = Join-Path $goroot "src\runtime\cgo.go"
    $tlsOrig = Join-Path $goroot "src\runtime\tls_arm64.s"
    $rootLinuxOrig = Join-Path $goroot "src\crypto\x509\root_linux.go"
    $portGoOrig = Join-Path $SrcDir "nodep\port.go"

    foreach ($origPath in @($rt0Orig, $gccUnixOrig, $callbacksOrig, $cgoGoOrig, $tlsOrig, $rootLinuxOrig, $portGoOrig)) {
        if (-not (Test-Path $origPath)) {
            throw "未找到需要覆盖的源文件: $origPath"
        }
    }

    $tempDir = Join-Path $env:TEMP ("ohos-go-overlay-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $rt0New = Join-Path $tempDir "rt0_linux_arm64.s"
        $gccUnixNew = Join-Path $tempDir "gcc_unix.c"
        $callbacksNew = Join-Path $tempDir "callbacks.go"
        $cgoGoNew = Join-Path $tempDir "cgo.go"
        $tlsNew = Join-Path $tempDir "tls_arm64.s"
        $rootLinuxNew = Join-Path $tempDir "root_linux.go"
        $portGoNew = Join-Path $tempDir "port.go"
        $overlayJson = Join-Path $tempDir "overlay.json"

        # 1. rt0_linux_arm64.s：静态伪 argv/envp/auxv 表，兼容 musl .init_array 无参调用
        $rt0Content = @'
// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

#include "textflag.h"

TEXT _rt0_arm64_linux(SB),NOSPLIT,$0
	JMP	_rt0_arm64(SB)

// 鸿蒙 musl 调用 dlopen 共享库的 .init_array 时不传 (argc, argv, envp)。
// 参照 Go 官方 rt0_android_arm64.s 传入静态伪 argv/envp/auxv 表，
// 使 runtime.sysargs 安全回退读取 /proc/self/auxv。
TEXT _rt0_arm64_linux_lib(SB),NOSPLIT,$0
	MOVW	$1, R0
	MOVD	$_rt0_arm64_ohos_argv(SB), R1
	JMP	_rt0_arm64_lib(SB)

DATA _rt0_arm64_ohos_argv+0x00(SB)/8, $_rt0_arm64_ohos_argv0(SB)
DATA _rt0_arm64_ohos_argv+0x08(SB)/8, $0 // end argv
DATA _rt0_arm64_ohos_argv+0x10(SB)/8, $0 // end envv
DATA _rt0_arm64_ohos_argv+0x18(SB)/8, $0 // end auxv (AT_NULL tag)
DATA _rt0_arm64_ohos_argv+0x20(SB)/8, $0 // end auxv (AT_NULL val)
GLOBL _rt0_arm64_ohos_argv(SB), NOPTR, $0x28

DATA _rt0_arm64_ohos_argv0(SB)/8, $"libxray"
GLOBL _rt0_arm64_ohos_argv0(SB), RODATA, $8

'@

        # 2. runtime/cgo/gcc_unix.c：在 x_cgo_init 申请 pthread_key_t 并暴露函数指针表（严格遵守 C89/gnu90）
        $gccUnixText = [System.IO.File]::ReadAllText($gccUnixOrig, [System.Text.Encoding]::UTF8)
        $includeAnchor = '(?m)^#include "libcgo_unix\.h"\r?$'
        if ($gccUnixText -notmatch $includeAnchor) {
            throw "在 $gccUnixOrig 中未匹配到 #include `"libcgo_unix.h`" 锚点"
        }
        $cStateDecl = @'
#include "libcgo_unix.h"
#include <pthread.h>
#include <stdint.h>

/* 鸿蒙 musl 动态 TLS 存取表：offset 0=get_fn, 8=set_fn, 16=key */
typedef struct {
	void *(*get_fn)(pthread_key_t);
	int (*set_fn)(pthread_key_t, const void *);
	uint64_t key;
} OhosTlsGState;

OhosTlsGState x_cgo_ohos_tls_state;
'@
        $gccUnixText = [System.Text.RegularExpressions.Regex]::Replace($gccUnixText, $includeAnchor, $cStateDecl, 1)

        $setgAnchor = '(?m)^\tsetg_gcc = setg;\r?$'
        if ($gccUnixText -notmatch $setgAnchor) {
            throw "在 $gccUnixOrig 中未匹配到 setg_gcc = setg; 锚点"
        }
        $cKeyInit = @'
	setg_gcc = setg;
	if (__atomic_load_n(&x_cgo_ohos_tls_state.get_fn, __ATOMIC_ACQUIRE) == NULL) {
		pthread_key_t k = 0;
		if (pthread_key_create(&k, NULL) != 0) {
			fatalf("ohos pthread_key_create failed");
		}
		x_cgo_ohos_tls_state.key = (uint64_t)k;
		__atomic_store_n(&x_cgo_ohos_tls_state.set_fn, pthread_setspecific, __ATOMIC_RELEASE);
		__atomic_store_n(&x_cgo_ohos_tls_state.get_fn, pthread_getspecific, __ATOMIC_RELEASE);
	}
'@
        $gccUnixText = [System.Text.RegularExpressions.Regex]::Replace($gccUnixText, $setgAnchor, $cKeyInit, 1)
        if (-not $gccUnixText.EndsWith("`n")) { $gccUnixText += "`n" }

        # 3. runtime/cgo/callbacks.go：将 x_cgo_ohos_tls_state 地址导出为 _cgo_ohos_tls_state
        $callbacksText = [System.IO.File]::ReadAllText($callbacksOrig, [System.Text.Encoding]::UTF8)
        $callbacksAppend = @'

// 导出鸿蒙动态 TLS 状态结构体地址给 runtime.load_g / runtime.save_g
//go:cgo_import_static x_cgo_ohos_tls_state
//go:linkname x_cgo_ohos_tls_state x_cgo_ohos_tls_state
//go:linkname _cgo_ohos_tls_state _cgo_ohos_tls_state
var x_cgo_ohos_tls_state byte
var _cgo_ohos_tls_state = &x_cgo_ohos_tls_state

'@
        $callbacksText = $callbacksText.TrimEnd("`r", "`n") + "`n" + $callbacksAppend

        # 4. runtime/cgo.go：声明并 linkname _cgo_ohos_tls_state
        $cgoGoText = [System.IO.File]::ReadAllText($cgoGoOrig, [System.Text.Encoding]::UTF8)
        $linknameAnchor = '(?m)^//go:linkname _cgo_getstackbound _cgo_getstackbound\r?$'
        $varAnchor = '(?m)^\t_cgo_getstackbound\s+unsafe\.Pointer\r?$'
        if ($cgoGoText -notmatch $linknameAnchor -or $cgoGoText -notmatch $varAnchor) {
            throw "在 $cgoGoOrig 中未匹配到 _cgo_getstackbound 声明锚点"
        }
        $cgoGoText = [System.Text.RegularExpressions.Regex]::Replace(
            $cgoGoText,
            $linknameAnchor,
            "//go:linkname _cgo_getstackbound _cgo_getstackbound`n//go:linkname _cgo_ohos_tls_state _cgo_ohos_tls_state",
            1
        )
        $cgoGoText = [System.Text.RegularExpressions.Regex]::Replace(
            $cgoGoText,
            $varAnchor,
            "`t_cgo_getstackbound            unsafe.Pointer`n`t_cgo_ohos_tls_state          unsafe.Pointer",
            1
        )
        if (-not $cgoGoText.EndsWith("`n")) { $cgoGoText += "`n" }

        # 5. runtime/tls_arm64.s：通过 pthread_getspecific / pthread_setspecific 存取 g，彻底消除 IE TLS 重定位
        $tlsContent = @'
#include "go_asm.h"
#include "go_tls.h"
#include "funcdata.h"
#include "textflag.h"
#include "tls_arm64.h"

// 鸿蒙 musl 动态 TLS 版 load_g：通过 pthread_getspecific(key) 读取当前线程的 g，
// 避免与 FFRT/musl 争抢 TP 固定偏移。仅修改 R0、R27 与 g(R28)，完整保护 R1..R18、R29、R30。
TEXT runtime·load_g(SB),NOSPLIT|NOFRAME,$0
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	MOVD	_cgo_ohos_tls_state(SB), R27
	CBZ	R27, nog
	LDAR	(R27), R0
	CBZ	R0, nog

	SUB	$160, RSP
	STP	(R1, R2), (8*0)(RSP)
	STP	(R3, R4), (8*2)(RSP)
	STP	(R5, R6), (8*4)(RSP)
	STP	(R7, R8), (8*6)(RSP)
	STP	(R9, R10), (8*8)(RSP)
	STP	(R11, R12), (8*10)(RSP)
	STP	(R13, R14), (8*12)(RSP)
	STP	(R15, R16), (8*14)(RSP)
	STP	(R17, R18_PLATFORM), (8*16)(RSP)
	STP	(R29, R30), (8*18)(RSP)

	MOVD	R0, R16
	MOVWU	16(R27), R0
	BL	(R16)
	MOVD	R0, g

	LDP	(8*0)(RSP), (R1, R2)
	LDP	(8*2)(RSP), (R3, R4)
	LDP	(8*4)(RSP), (R5, R6)
	LDP	(8*6)(RSP), (R7, R8)
	LDP	(8*8)(RSP), (R9, R10)
	LDP	(8*10)(RSP), (R11, R12)
	LDP	(8*12)(RSP), (R13, R14)
	LDP	(8*14)(RSP), (R15, R16)
	LDP	(8*16)(RSP), (R17, R18_PLATFORM)
	LDP	(8*18)(RSP), (R29, R30)
	ADD	$160, RSP
	RET

nog:
	MOVD	ZR, g
nocgo:
	RET

// 鸿蒙 musl 动态 TLS 版 save_g：通过 pthread_setspecific(key, g) 写入当前线程的 g。
// 仅修改 R0 与 R27，完整保护 R1..R18、g(R28)、R29、R30。
TEXT runtime·save_g(SB),NOSPLIT|NOFRAME,$0
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	MOVD	_cgo_ohos_tls_state(SB), R27
	CBZ	R27, nocgo
	ADD	$8, R27, R0
	LDAR	(R0), R0
	CBZ	R0, nocgo

	SUB	$160, RSP
	STP	(R1, R2), (8*0)(RSP)
	STP	(R3, R4), (8*2)(RSP)
	STP	(R5, R6), (8*4)(RSP)
	STP	(R7, R8), (8*6)(RSP)
	STP	(R9, R10), (8*8)(RSP)
	STP	(R11, R12), (8*10)(RSP)
	STP	(R13, R14), (8*12)(RSP)
	STP	(R15, R16), (8*14)(RSP)
	STP	(R17, R18_PLATFORM), (8*16)(RSP)
	STP	(R29, R30), (8*18)(RSP)

	MOVD	R0, R16
	MOVWU	16(R27), R0
	MOVD	g, R1
	BL	(R16)

	LDP	(8*0)(RSP), (R1, R2)
	LDP	(8*2)(RSP), (R3, R4)
	LDP	(8*4)(RSP), (R5, R6)
	LDP	(8*6)(RSP), (R7, R8)
	LDP	(8*8)(RSP), (R9, R10)
	LDP	(8*10)(RSP), (R11, R12)
	LDP	(8*12)(RSP), (R13, R14)
	LDP	(8*14)(RSP), (R15, R16)
	LDP	(8*16)(RSP), (R17, R18_PLATFORM)
	LDP	(8*18)(RSP), (R29, R30)
	ADD	$160, RSP
nocgo:
	RET

GLOBL runtime·tls_g+0(SB), NOPTR, $8

'@

        # 6. libXray nodep/port.go：直接绑定 tcp4 127.0.0.1:0，规避真机无 /etc/hosts 导致解析 localhost 失败
        $portGoText = [System.IO.File]::ReadAllText($portGoOrig, [System.Text.Encoding]::UTF8)
        $portAnchor = 'return net\.Listen\("tcp", "localhost:0"\)'
        if ($portGoText -notmatch $portAnchor) {
            throw "在 $portGoOrig 中未匹配到 return net.Listen(`"tcp`", `"localhost:0`") 锚点"
        }
        $portGoText = [System.Text.RegularExpressions.Regex]::Replace(
            $portGoText,
            $portAnchor,
            'return net.Listen("tcp4", "127.0.0.1:0")',
            1
        )
        if (-not $portGoText.EndsWith("`n")) { $portGoText += "`n" }

        # 7. crypto/x509/root_linux.go：追加鸿蒙系统根证书单文件 /etc/ssl/certs/cacert.pem
        $rootLinuxText = [System.IO.File]::ReadAllText($rootLinuxOrig, [System.Text.Encoding]::UTF8)
        $certFilesAnchor = '(?m)^var certFiles = \[\]string\{\r?$'
        if ($rootLinuxText -notmatch $certFilesAnchor) {
            throw "在 $rootLinuxOrig 中未匹配到 var certFiles = []string{ 锚点"
        }
        $rootLinuxText = [System.Text.RegularExpressions.Regex]::Replace(
            $rootLinuxText,
            $certFilesAnchor,
            "var certFiles = []string{`n`t`"/etc/ssl/certs/cacert.pem`",                         // HarmonyOS / OpenHarmony system CA bundle",
            1
        )
        if (-not $rootLinuxText.EndsWith("`n")) { $rootLinuxText += "`n" }

        $overlayObj = @{
            Replace = @{
                $rt0Orig       = $rt0New
                $gccUnixOrig   = $gccUnixNew
                $callbacksOrig = $callbacksNew
                $cgoGoOrig     = $cgoGoNew
                $tlsOrig       = $tlsNew
                $portGoOrig    = $portGoNew
                $rootLinuxOrig = $rootLinuxNew
            }
        }
        $overlayJsonText = $overlayObj | ConvertTo-Json -Depth 4

        # Go 解析 -overlay 配置文件严格要求无 UTF-8 BOM
        [System.IO.File]::WriteAllText($rt0New, $rt0Content, $utf8NoBom)
        [System.IO.File]::WriteAllText($gccUnixNew, $gccUnixText, $utf8NoBom)
        [System.IO.File]::WriteAllText($callbacksNew, $callbacksText, $utf8NoBom)
        [System.IO.File]::WriteAllText($cgoGoNew, $cgoGoText, $utf8NoBom)
        [System.IO.File]::WriteAllText($tlsNew, $tlsContent, $utf8NoBom)
        [System.IO.File]::WriteAllText($portGoNew, $portGoText, $utf8NoBom)
        [System.IO.File]::WriteAllText($rootLinuxNew, $rootLinuxText, $utf8NoBom)
        [System.IO.File]::WriteAllText($overlayJson, $overlayJsonText, $utf8NoBom)

        return [PSCustomObject]@{
            TempDir  = $tempDir
            JsonPath = $overlayJson
        }
    } catch {
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
        throw
    }
}

function Assert-OhosArm64Elf {
    <#
    .SYNOPSIS
        校验编译出的 arm64-v8a libxray.so 已消除 IE TLS 重定位、.init_array 已注入伪 argv，且已导入 POSIX 动态 TLS 函数。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$SoPath,
        [Parameter(Mandatory = $true)][string]$ReadElfPath,
        [Parameter(Mandatory = $true)][string]$ObjDumpPath
    )

    # 1. 检查不能残留任何 TLS_TPREL64 重定位
    $relocCheck = & $ReadElfPath -r --wide $SoPath 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "使用 llvm-readelf 检查重定位表失败: $SoPath"
    }
    if ($relocCheck -match "TLS_TPREL64") {
        throw "ELF 校验失败：$SoPath 仍包含 TLS_TPREL64 重定位，Go -overlay 未正确生效"
    }

    # 2. 解析 .init_array 节虚拟地址
    $secCheck = & $ReadElfPath -S --wide $SoPath 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "使用 llvm-readelf 读取节表失败: $SoPath"
    }
    $secMatch = [regex]::Match($secCheck, '\.init_array\s+INIT_ARRAY\s+([0-9a-fA-F]+)')
    if (-not $secMatch.Success) {
        throw "ELF 校验失败：未在 $SoPath 中找到 .init_array 节"
    }
    [uint64]$initArrAddr = [Convert]::ToUInt64($secMatch.Groups[1].Value, 16)
    [uint64]$libInitSlotAddr = $initArrAddr + 8
    $slotHex = ("{0:x}" -f $libInitSlotAddr)

    # 3. 从重定位表中找到指向 .init_array + 8 的 R_AARCH64_RELATIVE 加数（即 _rt0_arm64_linux_lib 的 PC）
    $relaPattern = "(?im)^\s*0*" + [regex]::Escape($slotHex) + "\s+[0-9a-fA-F]+\s+R_AARCH64_RELATIVE\s+([0-9a-fA-F]+)\s*$"
    $relaMatch = [regex]::Match($relocCheck, $relaPattern)
    if (-not $relaMatch.Success) {
        throw "ELF 校验失败：未找到指向 .init_array+8 (0x$slotHex) 的 R_AARCH64_RELATIVE 重定位"
    }

    [uint64]$entryPc = [Convert]::ToUInt64($relaMatch.Groups[1].Value, 16)
    [uint64]$stopPc = $entryPc + 32
    $startHex = "0x{0:x}" -f $entryPc
    $stopHex = "0x{0:x}" -f $stopPc

    $disasm = & $ObjDumpPath -d "--start-address=$startHex" "--stop-address=$stopHex" $SoPath 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "使用 llvm-objdump 反汇编 $startHex..$stopHex 失败"
    }

    $hasMovOne = ($disasm -match '(?im)\b(mov|orr)\s+w0\b.*#(0x)?1\b')
    $hasAdrpX1 = ($disasm -match '(?im)\badrp\s+x1\b')
    if (-not ($hasMovOne -and $hasAdrpX1)) {
        throw "ELF 校验失败：.init_array 入口 ($startHex) 反汇编未体现伪 argv 构造（Go -overlay 可能未生效）`n$disasm"
    }

    # 4. 校验动态符号表必须包含 POSIX 动态 TLS 与 netcgo 系统 DNS 符号
    $dynSyms = & $ReadElfPath --dyn-syms --wide $SoPath 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "使用 llvm-readelf 读取动态符号表失败: $SoPath"
    }
    foreach ($requiredSym in @("pthread_key_create", "pthread_getspecific", "pthread_setspecific", "getaddrinfo")) {
        if ($dynSyms -notmatch "\b$requiredSym\b") {
            throw "ELF 校验失败：$SoPath 动态符号表缺少必需的 $requiredSym"
        }
    }

    Write-Host "[libXray] arm64-v8a ELF 强校验通过：零 TLS_TPREL64、.init_array 入口 ($startHex) 伪 argv 已注入、POSIX pthread TLS 与 getaddrinfo 符号已导入"
}

# 解析 HarmonyOS SDK 根目录
if ([string]::IsNullOrWhiteSpace($SdkHome)) {
    if (-not [string]::IsNullOrWhiteSpace($env:DEVECO_SDK_HOME)) {
        $SdkHome = $env:DEVECO_SDK_HOME
    } else {
        $SdkHome = "C:\Program Files\Huawei\DevEco Studio\sdk"
    }
}

$NativeRoot = Join-Path $SdkHome "default\openharmony\native"
if (-not (Test-Path $NativeRoot)) {
    $NativeRoot = Join-Path $SdkHome "openharmony\native"
}
$ClangExe = Join-Path $NativeRoot "llvm\bin\clang.exe"
$ReadElfExe = Join-Path $NativeRoot "llvm\bin\llvm-readelf.exe"
$ObjDumpExe = Join-Path $NativeRoot "llvm\bin\llvm-objdump.exe"
$Sysroot = Join-Path $NativeRoot "sysroot"

if (-not (Test-Path $ClangExe)) { throw "未找到 OpenHarmony Clang 编译器: $ClangExe" }
if (-not (Test-Path $ReadElfExe)) { throw "未找到 llvm-readelf 工具: $ReadElfExe" }
if (-not (Test-Path $ObjDumpExe)) { throw "未找到 llvm-objdump 工具: $ObjDumpExe" }
if (-not (Test-Path $Sysroot)) { throw "未找到 OpenHarmony sysroot: $Sysroot" }

$HarmonyRoot = Split-Path -Parent ((Resolve-Path $PSScriptRoot).Path)
$SrcDir = Join-Path $HarmonyRoot ".libxray-src"
$LibsRoot = Join-Path $HarmonyRoot "entry\libs"

# 1. 准备上游 libXray 源码
if (-not (Test-Path (Join-Path $SrcDir ".git"))) {
    Write-Host "[libXray] 正在克隆 XTLS/libXray 到 $SrcDir ..."
    git clone https://github.com/XTLS/libXray $SrcDir
    if ($LASTEXITCODE -ne 0) { throw "克隆 XTLS/libXray 失败" }
}

Push-Location $SrcDir
try {
    $currentHead = (git rev-parse HEAD 2>$null)
    if ($currentHead -ne $LibXrayRef) {
        Write-Host "[libXray] 正在拉取提交 $LibXrayRef ..."
        git fetch --depth 1 origin $LibXrayRef 2>&1 | Out-Host
        $fetchOk = ($LASTEXITCODE -eq 0)
        git checkout --force $LibXrayRef 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) {
            if (-not $fetchOk) {
                $afterHead = (git rev-parse HEAD 2>$null)
                if ($afterHead -ne $LibXrayRef) {
                    throw "无法切换到指定提交 $LibXrayRef"
                }
            } else {
                throw "切换提交 $LibXrayRef 失败"
            }
        }
    } else {
        Write-Host "[libXray] 已处于目标提交 $LibXrayRef"
    }
} finally {
    Pop-Location
}

# 支持逗号分隔的单字符串参数传入
$TargetAbis = @()
foreach ($item in $Abis) {
    foreach ($part in ($item -split ',')) {
        $trimmed = $part.Trim()
        if ($trimmed) { $TargetAbis += $trimmed }
    }
}

$AbiMap = @{
    "arm64-v8a" = @{ GoArch = "arm64"; Target = "aarch64-linux-ohos" }
    "x86_64"    = @{ GoArch = "amd64"; Target = "x86_64-linux-ohos" }
}

# 保存原有 Go 环境变量以便恢复
$PrevCgo = $env:CGO_ENABLED
$PrevGoOs = $env:GOOS
$PrevGoArch = $env:GOARCH
$PrevCc = $env:CC

Push-Location $SrcDir
try {
    foreach ($abi in $TargetAbis) {
        if (-not $AbiMap.ContainsKey($abi)) {
            throw "不支持的 ABI: $abi（仅支持 arm64-v8a, x86_64）"
        }
        $meta = $AbiMap[$abi]
        $outDir = Join-Path $LibsRoot $abi
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $outSo = Join-Path $outDir "libxray.so"
        $outHeader = Join-Path $outDir "libxray.h"

        Write-Host "[libXray] 正在为 $abi (GOARCH=$($meta.GoArch), target=$($meta.Target)) 编译 libxray.so ..."
        $env:CGO_ENABLED = "1"
        $env:GOOS = "linux"
        $env:GOARCH = $meta.GoArch
        $env:CC = "`"$ClangExe`" --target=$($meta.Target) `"--sysroot=$Sysroot`""

        $overlayInfo = $null
        try {
            $buildArgs = @(
                "build",
                "-buildmode=c-shared",
                "-trimpath",
                "-ldflags=-s -w -buildid= -extldflags=-Wl,-soname=libxray.so"
            )
            if ($abi -eq "arm64-v8a") {
                $overlayInfo = New-OhosArm64GoOverlay -SrcDir $SrcDir
                $buildArgs += @("-tags=netcgo", "-overlay", $overlayInfo.JsonPath)
            }
            $buildArgs += @("-o", $outSo, "./cgo_bridge")

            & go @buildArgs
            if ($LASTEXITCODE -ne 0) {
                throw "为 $abi 编译 libxray.so 失败，退出码 $LASTEXITCODE"
            }
        } finally {
            if ($null -ne $overlayInfo -and (Test-Path $overlayInfo.TempDir)) {
                Remove-Item -Recurse -Force $overlayInfo.TempDir -ErrorAction SilentlyContinue
            }
        }

        if (Test-Path $outHeader) {
            Remove-Item -Force $outHeader
        }

        # 校验 SONAME 与导出符号
        $elfInfo = & $ReadElfExe -d --dyn-syms $outSo 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw "使用 llvm-readelf 检查 $outSo 失败"
        }
        if ($elfInfo -notmatch "Library soname:\s*\[libxray\.so\]") {
            throw "$outSo 缺少正确的 SONAME [libxray.so]"
        }
        if ($elfInfo -notmatch "\bCGoInvoke\b" -or $elfInfo -notmatch "\bCGoFree\b") {
            throw "$outSo 缺少必需的导出符号 CGoInvoke / CGoFree"
        }

        if ($abi -eq "arm64-v8a") {
            Assert-OhosArm64Elf -SoPath $outSo -ReadElfPath $ReadElfExe -ObjDumpPath $ObjDumpExe
        } elseif ($abi -eq "x86_64") {
            Write-Host "[libXray] 警告：x86_64 模拟器的 musl 不支持 Go 的 IE TLS，该架构下内置代理核心无法加载，请使用 arm64 真机"
        }

        $sizeMB = [math]::Round((Get-Item $outSo).Length / 1MB, 2)
        Write-Host "[libXray] $abi 编译并校验成功：$outSo ($sizeMB MB)"
    }
} finally {
    Pop-Location
    if ($null -eq $PrevCgo) { Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue } else { $env:CGO_ENABLED = $PrevCgo }
    if ($null -eq $PrevGoOs) { Remove-Item Env:GOOS -ErrorAction SilentlyContinue } else { $env:GOOS = $PrevGoOs }
    if ($null -eq $PrevGoArch) { Remove-Item Env:GOARCH -ErrorAction SilentlyContinue } else { $env:GOARCH = $PrevGoArch }
    if ($null -eq $PrevCc) { Remove-Item Env:CC -ErrorAction SilentlyContinue } else { $env:CC = $PrevCc }
}

Write-Host "[libXray] 全部 ABI 构建完成。"
