<#
.SYNOPSIS
  微珠（LCFloatingMenu）警告对比：把当前 src 和某个基线提交逐文件编译，列出新增/消失的警告。

.DESCRIPTION
  build-win.ps1 只打印警告条数、不打印内容，所以"Select-String warning:"那种查法查不到东西。
  这个脚本用和 build-win.ps1 完全相同的编译参数，把 src\LCOrbit\Core\*.m 和 src\LCFloatingMenu\*.m
  分别在「当前工作区」和「基线提交（临时 git worktree）」各编一遍，只打印警告数不一样的文件，
  以及具体多出来/消失的那几条。用完自动删掉 worktree。

  背景噪音：这个代码库每个"在 FMInternal.h 里声明的分类方法"固定产生 2 条历史警告
  （LCFloatingMenu.m 的 -Wincomplete-implementation + 分类文件的 -Wobjc-protocol-method-implementation），
  所以新增一个声明的分类方法 = 总数 +2，属于正常。1.1.7 基线 = 382 条，1.1.8 = 384 条。

.EXAMPLE
  pwsh -NoProfile -File build\warn-diff.ps1                 # 和上一个提交比
  pwsh -NoProfile -File build\warn-diff.ps1 -Base 678db7c   # 和指定提交比（出 1.1.8 时就是这么比的）
  pwsh -NoProfile -File build\warn-diff.ps1 -Only LCOrbit\Core\LCOrbitWheel.m,LCFloatingMenu\FMKit.m
#>
param(
  [string]$Base = 'HEAD~1',
  [string[]]$Only = @(),
  [string]$Src = (Join-Path (Split-Path -Parent $PSScriptRoot) 'src'),
  [string]$Work = (Join-Path $PSScriptRoot 'wt-base'),
  [string]$LlvmDir = 'C:\Users\王文杰\Doubao\chats\2026-11-29\new-chat-1\build\clang+llvm-23.1.6-x86_64-pc-windows-msvc\bin',
  [string]$SdkDir   = 'C:\Users\王文杰\Doubao\chats\2026-11-29\new-chat-1\build\sdks2\iPhoneOS16.5.sdk',
  [string]$GitExe   = 'C:\Users\王文杰\Tools\PortableGit\cmd\git.exe'
)
$ErrorActionPreference = 'Continue'
$Clang = Join-Path $LlvmDir 'clang.exe'
$objDir = Join-Path $PSScriptRoot 'warn-obj'
if (Test-Path -LiteralPath $objDir) { Remove-Item -LiteralPath $objDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $objDir | Out-Null
$flags = @('-target','arm64-apple-ios16.0','-isysroot',$SdkDir,'-miphoneos-version-min=16.0','-fobjc-arc',
           '-fvisibility=hidden','-Os','-Wall','-Wno-unused-parameter','-Wno-deprecated-declarations',
           '-Wno-unused-variable','-Wno-unused-function','-Wno-unused-but-set-variable',
           '-DFM_BUILD_COMMIT=@"0000000"')
function Warn([string]$path, [string]$tag) {
  $o = Join-Path $objDir ($tag + '_' + [System.IO.Path]::GetFileName($path) + '.o')
  $t = (& $Clang ($flags + @('-c', $path, '-o', $o)) 2>&1 | Out-String)
  $lines = ($t -split "`n") | Where-Object { $_ -match 'warning:|error:' } | ForEach-Object {
    $_ -replace '^[^\s].*?\.m:\d+:\d+: ', '' -replace '^[^\s].*?\.h:\d+:\d+: ', 'H '
  }
  return @($lines)
}
if (Test-Path -LiteralPath $Work) { & $GitExe -C $Src worktree remove --force $Work 2>$null; if (Test-Path -LiteralPath $Work) { Remove-Item -LiteralPath $Work -Recurse -Force } }
& $GitExe -C $Src worktree add --detach $Work $Base 2>&1 | Out-Null
$WorkRoot = $Work
# 1.1.x 中期仓库改成了「源码在 src/ 下」：dbc0e9f 之后的提交检出出来的根目录里是 src\LCFloatingMenu，
# 老提交（01040fd…eac9172）直接是 LCFloatingMenu。两种布局都认，下面统一按 $Work\LCFloatingMenu\… 取文件。
if (-not (Test-Path -LiteralPath (Join-Path $Work 'LCFloatingMenu\FMKit.h')) -and
    (Test-Path -LiteralPath (Join-Path $Work 'src\LCFloatingMenu\FMKit.h'))) { $Work = Join-Path $Work 'src' }
if (-not (Test-Path -LiteralPath (Join-Path $Work 'LCFloatingMenu\FMKit.h'))) { Write-Host "[失败] worktree 检出 $Base 失败"; exit 1 }
$files = @()
$files += Get-ChildItem -LiteralPath (Join-Path $Src 'LCOrbit\Core') -Filter *.m | Sort-Object Name | ForEach-Object { 'LCOrbit\Core\' + $_.Name }
$files += Get-ChildItem -LiteralPath (Join-Path $Src 'LCFloatingMenu') -Filter *.m | Sort-Object Name | ForEach-Object { 'LCFloatingMenu\' + $_.Name }
# pwsh -File 传参时逗号列表会变成一个字符串，这里统一拆开
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($Only.Count -gt 0) { $files = @($files | Where-Object { $Only -contains $_ }) }
if ($Only.Count -gt 0 -and $files.Count -eq 0) { Write-Host "[失败] -Only 没匹配到任何文件（要用 'LCOrbit\Core\LCOrbitWheel.m' 这种相对 src 的路径）"; exit 1 }
$tn = 0; $to = 0; $shown = 0
foreach ($f in $files) {
  $new = Warn (Join-Path $Src $f) 'new'
  $old = Warn (Join-Path $Work $f) 'old'
  $tn += $new.Count; $to += $old.Count
  $errs = @($new | Where-Object { $_ -match 'error:' })
  if ($new.Count -ne $old.Count -or $errs.Count -gt 0) {
    $shown++
    Write-Host ("{0,-44} 基线={1,3}  现在={2,3}" -f $f, $old.Count, $new.Count)
    $diff = Compare-Object -ReferenceObject $old -DifferenceObject $new
    foreach ($d in $diff) { Write-Host ("    {0} {1}" -f $(if($d.SideIndicator -eq '=>'){'新增 '}else{'消失 '}), $d.InputObject) }
  }
}
if ($shown -eq 0) { Write-Host '所有文件警告数和基线一致' }
Write-Host ("合计  基线 {0}  现在 {1}  文件 {2} 个" -f $to, $tn, $files.Count)
& $GitExe -C $Src worktree remove --force $WorkRoot 2>&1 | Out-Null
& $GitExe -C $Src worktree prune 2>&1 | Out-Null
Remove-Item -LiteralPath $objDir -Recurse -Force -ErrorAction SilentlyContinue
