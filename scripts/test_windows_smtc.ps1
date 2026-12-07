param(
  [string]$AppUserModelId = "com.onas.onas_app",
  [int]$TimeoutSeconds = 8,
  [switch]$TestMediaKey
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq "AsTask" -and
  $_.GetParameters().Count -eq 1 -and
  $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await-WinRt {
  param($WinRtTask, [Type]$ResultType)
  $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
  $netTask = $asTask.Invoke($null, @($WinRtTask))
  $netTask.Wait(-1) | Out-Null
  return $netTask.Result
}

[Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null

$mgr = Await-WinRt ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
$current = $mgr.GetCurrentSession()
Write-Output ("CurrentSession: " + $(if ($current) { $current.SourceAppUserModelId } else { "<none>" }))

$session = $mgr.GetSessions() | Where-Object { $_.SourceAppUserModelId -eq $AppUserModelId } | Select-Object -First 1
if (-not $session) {
  throw "SMTC session '$AppUserModelId' not found. Launch OnasAudio.exe and open an audiobook chapter first."
}

$info = $session.GetPlaybackInfo()
$props = Await-WinRt ($session.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
$timeline = $session.GetTimelineProperties()
Write-Output ("Session: $AppUserModelId | Status=$($info.PlaybackStatus) | Play=$($info.Controls.IsPlayEnabled) | Pause=$($info.Controls.IsPauseEnabled)")
Write-Output ("Metadata: Title='$($props.Title)' | Album='$($props.AlbumTitle)' | Artist='$($props.Artist)'")
Write-Output ("Timeline: Position=$($timeline.Position) / EndTime=$($timeline.EndTime)")

function Wait-Status {
  param($TargetSession, [string]$ExpectedStatus, [int]$TimeoutSec)
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  while ((Get-Date) -lt $deadline) {
    $st = $TargetSession.GetPlaybackInfo().PlaybackStatus.ToString()
    if ($st -eq $ExpectedStatus) {
      return $true
    }
    Start-Sleep -Milliseconds 200
  }
  return $false
}

$initialStatus = $info.PlaybackStatus.ToString()
if ($initialStatus -eq "Playing") {
  Write-Output "Step 1: Calling TryPauseAsync()..."
  $ok = Await-WinRt ($session.TryPauseAsync()) ([bool])
  if (-not $ok -or -not (Wait-Status -TargetSession $session -ExpectedStatus "Paused" -TimeoutSec $TimeoutSeconds)) {
    throw "TryPauseAsync failed to transition '$AppUserModelId' to Paused (ok=$ok, status=$($session.GetPlaybackInfo().PlaybackStatus))."
  }
  Write-Output "PASS: Playing -> Paused via TryPauseAsync()"

  Write-Output "Step 2: Calling TryPlayAsync()..."
  $ok = Await-WinRt ($session.TryPlayAsync()) ([bool])
  if (-not $ok -or -not (Wait-Status -TargetSession $session -ExpectedStatus "Playing" -TimeoutSec $TimeoutSeconds)) {
    throw "TryPlayAsync failed to transition '$AppUserModelId' to Playing (ok=$ok, status=$($session.GetPlaybackInfo().PlaybackStatus))."
  }
  Write-Output "PASS: Paused -> Playing via TryPlayAsync()"
} else {
  Write-Output "Step 1: Calling TryPlayAsync()..."
  $ok = Await-WinRt ($session.TryPlayAsync()) ([bool])
  if (-not $ok -or -not (Wait-Status -TargetSession $session -ExpectedStatus "Playing" -TimeoutSec $TimeoutSeconds)) {
    throw "TryPlayAsync failed to transition '$AppUserModelId' to Playing (ok=$ok, status=$($session.GetPlaybackInfo().PlaybackStatus))."
  }
  Write-Output "PASS: $initialStatus -> Playing via TryPlayAsync()"

  Write-Output "Step 2: Calling TryPauseAsync()..."
  $ok = Await-WinRt ($session.TryPauseAsync()) ([bool])
  if (-not $ok -or -not (Wait-Status -TargetSession $session -ExpectedStatus "Paused" -TimeoutSec $TimeoutSeconds)) {
    throw "TryPauseAsync failed to transition '$AppUserModelId' to Paused (ok=$ok, status=$($session.GetPlaybackInfo().PlaybackStatus))."
  }
  Write-Output "PASS: Playing -> Paused via TryPauseAsync()"
}

if ($TestMediaKey) {
  $curId = if ($mgr.GetCurrentSession()) { $mgr.GetCurrentSession().SourceAppUserModelId } else { "<none>" }
  if ($curId -ne $AppUserModelId) {
    Write-Warning "Skipping VK_MEDIA_PLAY_PAUSE test: CurrentSession is '$curId', not '$AppUserModelId'."
  } else {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class MediaKeySender {
  [DllImport("user32.dll")]
  public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
  public static void SendPlayPause() {
    keybd_event(0xB3, 0, 1, UIntPtr.Zero);
    keybd_event(0xB3, 0, 3, UIntPtr.Zero);
  }
}
"@
    $before = $session.GetPlaybackInfo().PlaybackStatus.ToString()
    $expected = if ($before -eq "Playing") { "Paused" } else { "Playing" }
    Write-Output "Step 3: Sending VK_MEDIA_PLAY_PAUSE (0xB3)..."
    [MediaKeySender]::SendPlayPause()
    if (-not (Wait-Status -TargetSession $session -ExpectedStatus $expected -TimeoutSec $TimeoutSeconds)) {
      throw "VK_MEDIA_PLAY_PAUSE failed to transition '$AppUserModelId' from $before to $expected."
    }
    Write-Output "PASS: $before -> $expected via VK_MEDIA_PLAY_PAUSE"
  }
}

Write-Output "ALL WINDOWS SMTC CHECKS PASSED."
