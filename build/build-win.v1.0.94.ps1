$ErrorActionPreference = 'Continue'
$B = "C:\Users\王文杰\Doubao\chats\2026-11-29\new-chat-1\build"
$LLVM = "$B\clang+llvm-23.1.6-x86_64-pc-windows-msvc\bin"
$CLANG = "$LLVM\clang.exe"
$SDK = "$B\sdks2\iPhoneOS16.5.sdk"
$R = "C:\Users\王文杰\AppData\Local\Doubao\User Data\Default\.doubao\agent_mode\workspace\.sessions\38457259078240002\agents\m_0cwG9qCXpIO\repo\LC-SS-widget-export-lcss-original"
$OUT = "$R\dist"
New-Item -ItemType Directory -Force "$OUT" | Out-Null
$env:Path = "$LLVM;$env:Path"

if (-not (Test-Path "$SDK\System\Library\Frameworks\UIKit.framework\Headers\UIKit.h")) { Write-Host "SDK_MISSING"; exit 2 }

$names = @(
  "LCOrbitCore","LCOrbitHost","LCOrbitGuestUIKitDiagnostics","LCOrbitGuestService",
  "LCOrbitMultitask","LCOrbitAutomaticPiP","LCOrbitMultitaskUI","LCOrbitTaskSwitcher",
  "LCOrbitHostSettings","LCOrbitEventBus","LCOrbitOverlayManager","LCOrbitStorage",
  "LCOrbitGitHub","LCOrbitUpdateRelease","LCOrbitLog","LCOrbitTweakAudit",
  "LCOrbitTweakSync","LCOrbitTweakCenter","LCOrbitPluginUpdater","LCOrbitTweakCenterViews",
  "LCOrbitSharedTweaksViewController","LCOrbitLogViewer","LCOrbitKeepAlive","LCOrbitAudioGuard","LCOrbitWheel","LCOrbitPlatformShim"
)
$srcs = @()
foreach ($n in $names) { $srcs += "$R\LCOrbit\Core\$n.m" }
$srcs += "$R\LCFloatingMenu\LCFloatingMenu.m"
Write-Host ("sources: " + $srcs.Count)

$a = @(
  "-target","arm64-apple-ios16.0",
  "-isysroot",$SDK,
  "-miphoneos-version-min=16.0",
  "-fobjc-arc","-O2","-dynamiclib",
  "-install_name","@rpath/LCFloatingMenu.dylib",
  "-fuse-ld=lld","-Wl,-undefined,dynamic_lookup",
  "-framework","Foundation","-framework","UIKit","-framework","QuartzCore",
  "-framework","CoreGraphics","-framework","Security","-framework","AVFoundation"
)
$a += $srcs
$a += @("-o","$OUT\LCFloatingMenu.dylib")

& $CLANG @a 2>&1 | Tee-Object -FilePath "$B\build.log"
Write-Host ("clang exit=" + $LASTEXITCODE)
if (Test-Path "$OUT\LCFloatingMenu.dylib") {
  Write-Host ("out size: {0:N2} MB" -f ((Get-Item "$OUT\LCFloatingMenu.dylib").Length/1MB))
}

