<#
.SYNOPSIS
  微珠（LCFloatingMenu）Windows 一键构建：源码 → arm64 dylib + 使用说明.txt

.DESCRIPTION
  1. 编译 src\LCOrbit\Core\*.m 和 src\LCFloatingMenu\*.m（-Os，隐藏可见性，去掉局部符号）
  2. 链接成一个 LCFloatingMenu.dylib（install name @rpath/LCFloatingMenu.dylib，iOS 16.0+）
  3. 自动读 FMKit.h 里的 FM_MENU_VERSION 当版本号，嵌入 git 提交哈希
  4. 输出到固定文件夹 D:\桌面\LCFloatingMenu\LCFloatingMenu-<版本>.dylib + 使用说明.txt（含 SHA256）；每版覆盖，不再按版本新建文件夹

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File build-win.ps1   # 正常出版本
  powershell -NoProfile -ExecutionPolicy Bypass -File build-win.ps1 -Version 1.1.1   # 临时指定版本号
  powershell -NoProfile -ExecutionPolicy Bypass -File build-win.ps1 -ReleaseNotes C:\a.txt   # 指定“本版改了什么”文本（默认找 build\release-notes-<版本>.txt）

.NOTES
  改功能流程：改 src\ 里的代码 → 改 FMKit.h 的 FM_MENU_VERSION → 写 build\release-notes-<版本>.txt
  → 先 git commit 再运行本脚本（提交号嵌进 dylib）→ 到固定文件夹 D:\桌面\LCFloatingMenu\ 取 dylib。
  输出文件夹固定，每版覆盖，不在桌面新建带版本号的文件夹（用户的硬性要求）。
  pwsh 7 和 Windows PowerShell 5.1 都能跑：原生命令的 stderr 警告放行，提交号参数按 PowerShell 版本转义。
  每次出完版本记得在 src\ 里 git commit，这样设置页“关于”显示的提交号才对得上。
#>
param(
  [string]$Version,
  [string]$OutDir,
  [string]$ReleaseNotes,
  [string]$LlvmDir = 'C:\Users\王文杰\Doubao\chats\2026-11-29\new-chat-1\build\clang+llvm-23.1.6-x86_64-pc-windows-msvc\bin',
  [string]$SdkDir   = 'C:\Users\王文杰\Doubao\chats\2026-11-29\new-chat-1\build\sdks2\iPhoneOS16.5.sdk',
  [string]$GitExe   = 'C:\Users\王文杰\Tools\PortableGit\cmd\git.exe',
  [switch]$SkipGit
)
# 5.1 的控制台默认按系统代码页（GBK）解码原生命令的输出，clang/git 的 UTF-8 内容会变乱码；pwsh 7 本来就是 UTF-8，这行无害
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'
$script:DevRoot = Split-Path -Parent $PSScriptRoot          # D:\桌面\LCFloatingMenu-Dev
$Src   = Join-Path $DevRoot 'src'
$ObjDir = Join-Path $PSScriptRoot 'obj'
$TmpOut = Join-Path $PSScriptRoot 'out'
$Clang = Join-Path $LlvmDir 'clang.exe'
$Nm    = Join-Path $LlvmDir 'llvm-nm.exe'
$Otool = Join-Path $LlvmDir 'llvm-otool.exe'
$env:Path = "$LlvmDir;$env:Path"

function Fail([string]$msg) { Write-Host "[失败] $msg" -ForegroundColor Red; exit 1 }

# Windows PowerShell 5.1 下原生命令写 stderr（clang 的警告、git 的提示）会顶撞 $ErrorActionPreference='Stop'，
# 变成致命错误；这个包装临时放行，只对本调用生效，cmdlet 依旧严格。pwsh 7 不需要，但两种环境都能跑。
function Invoke-Native([scriptblock]$sb) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & $sb } finally { $ErrorActionPreference = $old }
}

# ---------------------------------------------------------------- 0. 环境检查
foreach ($p in @($Clang, $Nm, $Otool, (Join-Path $SdkDir 'System\Library\Frameworks\UIKit.framework\Headers\UIKit.h'))) {
  if (-not (Test-Path -LiteralPath $p)) { Fail "找不到 $p" }
}
$KitH = Join-Path $Src 'LCFloatingMenu\FMKit.h'
if (-not (Test-Path -LiteralPath $KitH)) { Fail "找不到 $KitH" }

# ---------------------------------------------------------------- 1. 版本号
if (-not $Version) {
  $m = Select-String -LiteralPath $KitH -Pattern '#define\s+FM_MENU_VERSION\s+@"([0-9A-Za-z.\-]+)"' | Select-Object -First 1
  if (-not $m) { Fail "FMKit.h 里没有 #define FM_MENU_VERSION @\"x.y.z\"" }
  $Version = $m.Matches[0].Groups[1].Value
}
if (-not $OutDir) { $OutDir = "D:\桌面\LCFloatingMenu" }   # 固定文件夹：每版覆盖，不按版本新建

# ---------------------------------------------------------------- 2. git 提交号
$Commit = ''
$Dirty = $false
if (-not $SkipGit) {
  $git = $null
  if (Test-Path -LiteralPath $GitExe) { $git = $GitExe }
  elseif (Get-Command git -ErrorAction SilentlyContinue) { $git = (Get-Command git).Source }
  if ($git) {
    $Commit = (Invoke-Native { & $git -C $Src rev-parse HEAD 2>$null })
    if ($LASTEXITCODE -ne 0) { $Commit = '' }
    else {
      $status = (Invoke-Native { & $git -C $Src status --porcelain 2>$null })
      if ($status) { $Dirty = $true }
    }
  }
}
if ($Commit -and $Commit -notmatch '^[0-9a-f]{40}$') { $Commit = '' }
# pwsh 7 原样传引号；5.1 会吃掉参数里的双引号，得反斜杠转义 clang 才能收到完整的 @"提交号"
if ($PSVersionTable.PSVersion.Major -ge 7) {
  if ($Commit) { $CommitFlag = '-DFM_BUILD_COMMIT=@"' + $Commit + '"' }
  else         { $CommitFlag = '-DFM_BUILD_COMMIT=@"unknown"' }   # 设置页会显示“未标记构建”
} else {
  if ($Commit) { $CommitFlag = '-DFM_BUILD_COMMIT=@\"' + $Commit + '\"' }
  else         { $CommitFlag = '-DFM_BUILD_COMMIT=@\"unknown\"' }  # 设置页会显示“未标记构建”
}

# ---------------------------------------------------------------- 3. 收集源码
$sources = @()
$sources += Get-ChildItem -LiteralPath (Join-Path $Src 'LCOrbit\Core') -Filter *.m | Sort-Object Name | ForEach-Object { $_.FullName }
$sources += Get-ChildItem -LiteralPath (Join-Path $Src 'LCFloatingMenu')  -Filter *.m | Sort-Object Name | ForEach-Object { $_.FullName }
if ($sources.Count -lt 10) { Fail "源码数量不对（$($sources.Count) 个 .m），检查 src 目录" }

# ---------------------------------------------------------------- 4. 编译
if (Test-Path -LiteralPath $ObjDir) { Remove-Item -LiteralPath $ObjDir -Recurse -Force }
New-Item -ItemType Directory -Force $ObjDir | Out-Null
New-Item -ItemType Directory -Force $TmpOut | Out-Null
$common = @('-target','arm64-apple-ios16.0','-isysroot',$SdkDir,'-miphoneos-version-min=16.0',
            '-fobjc-arc','-fvisibility=hidden','-Os','-Wall','-Wno-unused-parameter',
            '-Wno-deprecated-declarations','-Wno-unused-variable','-Wno-unused-function',
            '-Wno-unused-but-set-variable',$CommitFlag)
Write-Host ("版本 {0}  提交 {1}{2}" -f $Version, ($(if($Commit){$Commit.Substring(0,7)}else{'(无)'})), ($(if($Dirty){'（有未提交改动）'}else{''})))
Write-Host ("编译 {0} 个文件 ..." -f $sources.Count)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$objs = @()
$warn = 0
foreach ($s in $sources) {
  $o = Join-Path $ObjDir ([System.IO.Path]::GetFileNameWithoutExtension($s) + '.o')
  $errs = Invoke-Native { & $Clang ($common + @('-c', $s, '-o', $o)) 2>&1 }
  if ($LASTEXITCODE -ne 0) { $errs | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; Fail "编译失败：$s" }
  $warn += @($errs | Where-Object { "$_" -match ' warning: ' }).Count
  $objs += $o
}
$sw.Stop()
Write-Host ("编译完成，用时 {0:n1} 秒，警告 {1} 条" -f $sw.Elapsed.TotalSeconds, $warn)

# ---------------------------------------------------------------- 5. 链接
$dll = Join-Path $TmpOut 'LCFloatingMenu.dylib'
if (Test-Path -LiteralPath $dll) { Remove-Item -LiteralPath $dll -Force }
$link = @('-target','arm64-apple-ios16.0','-isysroot',$SdkDir,'-miphoneos-version-min=16.0','-dynamiclib',
          '-install_name','@rpath/LCFloatingMenu.dylib','-fuse-ld=lld','-Wl,-undefined,dynamic_lookup','-Wl,-x',
          '-framework','Foundation','-framework','UIKit','-framework','QuartzCore','-framework','CoreGraphics',
          '-framework','Security','-framework','AVFoundation') + $objs + @('-o', $dll)
$ler = Invoke-Native { & $Clang $link 2>&1 }
if ($LASTEXITCODE -ne 0) { $ler | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; Fail '链接失败' }
$size = (Get-Item -LiteralPath $dll).Length

# ---------------------------------------------------------------- 6. 体检
$info = (Invoke-Native { & $Otool '-l' $dll 2>&1 }) | Out-String
$minos = if ($info -match 'minos\s+([0-9.]+)') { $Matches[1] } else { '?' }
$lcid  = (Invoke-Native { & $Otool '-D' $dll 2>&1 }) | Select-Object -Last 1
$undefined = @(Invoke-Native { & $Nm '-u' $dll 2>$null } | Where-Object { $_ -and $_ -notmatch '^$' })
$exported  = @(Invoke-Native { & $Nm '-gU' $dll 2>$null } | Where-Object { $_ -and $_ -notmatch '^$' })
$unknownAv = @($undefined | Where-Object { $_ -match '_OBJC_CLASS_\$_AV' })
if ($unknownAv.Count -gt 0) { Write-Host "  仍引用 AV 类：$($unknownAv -join ', ')（保活需要，正常）" }
Write-Host ("install name: {0}   minos: {1}   导出符号: {2}   未定义(系统)符号: {3}" -f $lcid, $minos, $exported.Count, $undefined.Count)
if ($lcid -notmatch 'LCFloatingMenu.dylib') { Fail 'install name 不对' }
if ($exported | Where-Object { $_ -match ' T (_Clamp|_RGBA|_SetPref|_BoolPref|_GuestID)$' }) { Fail 'C 助手被导出了，检查 -fvisibility=hidden' }

# ---------------------------------------------------------------- 7. 输出
New-Item -ItemType Directory -Force $OutDir | Out-Null
$dst = Join-Path $OutDir "LCFloatingMenu-$Version.dylib"
Copy-Item -LiteralPath $dll -Destination $dst -Force
$hash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
$bytes = (Get-Item -LiteralPath $dst).Length

# 本版改了什么
if (-not $ReleaseNotes) { $ReleaseNotes = Join-Path $PSScriptRoot "release-notes-$Version.txt" }
$notes = if (Test-Path -LiteralPath $ReleaseNotes) { Get-Content -LiteralPath $ReleaseNotes -Raw -Encoding UTF8 } else { "（没找到 $ReleaseNotes，补一个再出下一版）`n" }
$notes = $notes.TrimEnd()

$commitLine = if ($Commit) { $Commit.Substring(0,7) + $(if($Dirty){'（源码有未提交改动）'}else{''}) } else { '未标记构建（没拿到 git 提交号）' }
$readme = @"
LCFloatingMenu 微珠 v$Version 使用说明
======================================

【本版改了什么】
$notes


【装法】

1. 把 LCFloatingMenu-$Version.dylib 放进 LiveContainer 里放 dylib 的位置
   （Tweaks 文件夹，和以前同一个地方；或者用你以前的共享插件方式）。
   注意：Tweaks 里只能留这一个，装之前把旧的 LCFloatingMenu-*.dylib 删掉 ——
   TweakLoader 会把目录里每个 .dylib 都加载一遍，留两个就会打架。
   文件名带版本号不影响加载：里面的 install name 还是 @rpath/LCFloatingMenu.dylib。
2. 完全退出 LiveContainer（后台划掉）再打开，让新 dylib 重新加载。
3. 打开 微珠设置 → 关于，确认版本号是 v$Version，提交号是 $commitLine。


【构建信息】

版本：$Version
源码：D:\桌面\LCFloatingMenu-Dev\src
提交：$commitLine
编译：-Os，隐藏符号，去局部符号（比 1.0.94 的 -O2 小约 43%）
生成时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm')


【SHA256】

LCFloatingMenu-$Version.dylib
$hash
大小：$bytes 字节
"@
[System.IO.File]::WriteAllText((Join-Path $OutDir '使用说明.txt'), $readme, (New-Object System.Text.UTF8Encoding($true)))

Write-Host ''
Write-Host ("完成 → {0}" -f $dst) -ForegroundColor Green
Write-Host ("   {0:N0} 字节   SHA256 {1}" -f $bytes, $hash)
Write-Host ("   说明 → {0}" -f (Join-Path $OutDir '使用说明.txt'))
