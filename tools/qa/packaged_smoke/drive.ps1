param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Slot,
  [Parameter(Mandatory=$true)][string]$Output
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class BDWindow {
 [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; }
 [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X,Y; }
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
 [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
}
"@
$script:trace = [System.Collections.Generic.List[object]]::new()
$script:p = $null
function Write-Trace([string]$Kind, [hashtable]$Details) {
  $entry = [ordered]@{kind=$Kind;utc=[DateTime]::UtcNow.ToString('o')}
  foreach($key in $Details.Keys) { $entry[$key]=$Details[$key] }
  $script:trace.Add($entry)
  Write-Host ('PACKAGE_UI ' + ($entry | ConvertTo-Json -Compress -Depth 6))
  $script:trace | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Output 'uia-trace.json') -Encoding utf8NoBOM
}
function Get-OwnRoot {
  if ($script:p.HasExited) { throw "Packaged process exited unexpectedly ($($script:p.ExitCode))" }
  $script:p.Refresh()
  $hwnd = $script:p.MainWindowHandle
  if ($hwnd -eq [IntPtr]::Zero) { return $null }
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
  if (!$root -or $root.Current.ProcessId -ne $script:p.Id) { return $null }
  return $root
}
function Get-OwnVisible {
  $root = Get-OwnRoot
  if (!$root) { return @() }
  $els = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
  $result = [System.Collections.Generic.List[object]]::new()
  foreach($el in $els) {
    try {
      $c=$el.Current
      if ($c.ProcessId -eq $script:p.Id -and !$c.IsOffscreen -and $c.IsEnabled -and $c.Name) {
        $result.Add($el)
      }
    } catch [System.Windows.Automation.ElementNotAvailableException] {}
  }
  return @($result.ToArray())
}
function Normalize([string]$name) { return (($name -replace '\s+',' ').Trim()) }
function Wait-Named([string]$Name, [bool]$Prefix=$false, [bool]$ButtonOnly=$true) {
  $deadline=[DateTime]::UtcNow.AddSeconds(80)
  do {
    $visible=Get-OwnVisible
    $hits=@($visible | Where-Object {
      $n=Normalize $_.Current.Name
      ((!$ButtonOnly -or $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button) -and
       $(if($Prefix){$n.StartsWith($Name,[StringComparison]::Ordinal)}else{$n -ceq $Name}))
    })
    if ($hits.Count -eq 1) {
      $c=$hits[0].Current
      Write-Trace 'observed' @{name=$c.Name;role=$c.ControlType.ProgrammaticName;pid=$c.ProcessId;bounds=$c.BoundingRectangle.ToString()}
      return $hits[0]
    }
    Start-Sleep -Milliseconds 700
  } while([DateTime]::UtcNow -lt $deadline)
  $names=@(Get-OwnVisible | ForEach-Object { "{0}: {1}" -f $_.Current.ControlType.ProgrammaticName,(Normalize $_.Current.Name) } | Select-Object -First 70)
  Write-Trace 'blocked_named_element' @{expected=$Name;visible=$names;hits=$hits.Count}
  throw "No unique enabled visible accessible element '$Name' (hits=$($hits.Count)); do not guess coordinates"
}
function Invoke-Named([string]$Name,[bool]$Prefix=$false) {
  $el=Wait-Named $Name $Prefix $true
  $pattern=$null
  if (!$el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern,[ref]$pattern)) {
    Write-Trace 'blocked_invoke_pattern' @{name=$el.Current.Name}
    throw "No InvokePattern for '$Name'; no blind clicks"
  }
  $actual=$el.Current.Name
  $pattern.Invoke()
  Write-Trace 'invoked' @{name=$actual}
  Start-Sleep -Milliseconds 400
}
function Hash-Slot { return (Get-FileHash -LiteralPath $Slot -Algorithm SHA256).Hash.ToLowerInvariant() }
function Wait-Changed([string]$Before) {
  $deadline=[DateTime]::UtcNow.AddSeconds(20)
  do {
    if(Test-Path -LiteralPath $Slot) {$now=Hash-Slot; if($now -ne $Before){return $now}}
    Start-Sleep -Milliseconds 400
  } while([DateTime]::UtcNow -lt $deadline)
  throw 'No signed slot change after a confirmed action'
}
function Capture-Client([string]$Label) {
  try {
    $root=Get-OwnRoot
    if(!$root -or [BDWindow]::GetForegroundWindow() -ne $script:p.MainWindowHandle) {
      Write-Trace 'screenshot_unavailable' @{label=$Label;why='exact package window not foreground'}
      return
    }
    $rect=[BDWindow+RECT]::new()
    $point=[BDWindow+POINT]::new()
    $hwnd=$script:p.MainWindowHandle
    if(![BDWindow]::GetClientRect($hwnd,[ref]$rect) -or ![BDWindow]::ClientToScreen($hwnd,[ref]$point)) { throw 'client bounds unavailable' }
    $w=$rect.Right-$rect.Left; $h=$rect.Bottom-$rect.Top
    if($w -lt 300 -or $h -lt 200) {throw 'client too small'}
    Add-Type -AssemblyName System.Windows.Forms
    $screen=[System.Windows.Forms.Screen]::FromHandle($hwnd).Bounds
    if($point.X -lt $screen.Left -or $point.Y -lt $screen.Top -or ($point.X+$w) -gt $screen.Right -or ($point.Y+$h) -gt $screen.Bottom){throw 'client not entirely contained on its screen'}
    $bitmap=[System.Drawing.Bitmap]::new($w,$h)
    $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
    try {
      $graphics.CopyFromScreen($point.X,$point.Y,0,0,[System.Drawing.Size]::new($w,$h))
      $colors=[System.Collections.Generic.HashSet[int]]::new()
      for($x=0;$x -lt $w;$x+=25){for($y=0;$y -lt $h;$y+=25){[void]$colors.Add($bitmap.GetPixel($x,$y).ToArgb())}}
      if($colors.Count -lt 32){throw 'client capture blank or uniform'}
      $path=Join-Path $Output "$Label.png"
      $bitmap.Save($path,[System.Drawing.Imaging.ImageFormat]::Png)
      Write-Trace 'screenshot' @{label=$Label;width=$w;height=$h;sample_colors=$colors.Count;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    } finally {$graphics.Dispose(); $bitmap.Dispose()}
  } catch { Write-Trace 'screenshot_unavailable' @{label=$Label;why=$_.Exception.Message} }
}
try {
  $before=Hash-Slot
  Write-Trace 'before' @{sha256=$before}
  $log=Join-Path $Output 'packaged.log'
  $argList=@('--windowed','--resolution','1000x700','--position','0,0','--rendering-method','gl_compatibility','--audio-driver','Dummy','--accessibility','always','--language','en','--log-file',('"' + $log + '"'))
  $script:p=Start-Process -FilePath $Exe -ArgumentList $argList -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
  Write-Trace 'normal_launch' @{pid=$script:p.Id;exe=(Split-Path -Leaf $Exe);debug=$false}
  Invoke-Named 'Expeditions (experimental)'
  Invoke-Named 'Expanded expedition · Original slot' $true
  [void](Wait-Named 'At the fork' $false $false)
  if((Hash-Slot) -ne $before){throw 'Opening signed road unexpectedly changed slot'}
  Capture-Client 'packaged-story'
  Invoke-Named "Value Bruno's judgement — Ferdinand's attitude: trust"
  [void](Wait-Named 'Confirm decision')
  if((Hash-Slot) -ne $before){throw 'Preview unexpectedly wrote signed slot'}
  Write-Trace 'choice_preview_read_only' @{sha256=$before}
  Invoke-Named 'Confirm decision'
  $decision=Wait-Changed $before
  [void](Wait-Named 'Decision recorded' $true $false)
  Write-Trace 'decision_committed' @{sha256=$decision}
  Invoke-Named 'Continue'
  [void](Wait-Named 'The column' $false $false)
  Invoke-Named 'Continue'
  # Single acknowledgement may show its own recorded receipt before the route.
  # Requery exact visible state, never press an ambiguous control.
  $deadline=[DateTime]::UtcNow.AddSeconds(30)
  do {
    $nodes=Get-OwnVisible
    $map=@($nodes | Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and (Normalize $_.Current.Name).StartsWith('The river post',[StringComparison]::Ordinal) })
    $recorded=@($nodes | Where-Object { (Normalize $_.Current.Name).StartsWith('Decision recorded',[StringComparison]::Ordinal) })
    if($map.Count -eq 1 -and $recorded.Count -eq 0){break}
    if($recorded.Count -eq 1){Invoke-Named 'Continue'}
    Start-Sleep -Milliseconds 500
  } while([DateTime]::UtcNow -lt $deadline)
  $ack=Wait-Changed $decision
  Invoke-Named 'The river post' $true
  [void](Wait-Named 'Confirm march')
  if((Hash-Slot) -ne $ack){throw 'Route preview unexpectedly wrote signed slot'}
  Write-Trace 'route_preview_read_only' @{sha256=$ack;route='The river post'}
  Capture-Client 'packaged-route'
  if(!$script:p.CloseMainWindow()){throw 'normal packaged close request not available'}
  if(!$script:p.WaitForExit(25000)){throw 'normal packaged close did not complete'}
  if($script:p.ExitCode -ne 0){throw "normal packaged close exit=$($script:p.ExitCode)"}
  Write-Trace 'normal_exit' @{exit=0;sha256=(Hash-Slot)}
} catch {
  Write-Trace 'blocked_or_failed' @{message=$_.Exception.Message}
  throw
} finally {
  if($script:p -and !$script:p.HasExited){
    # Only the launched QA package process; no other process/user session.
    [void]$script:p.CloseMainWindow()
    if(!$script:p.WaitForExit(10000)){Stop-Process -Id $script:p.Id -Force}
  }
}
