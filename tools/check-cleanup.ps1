# check.ps1 の後始末の回帰テスト。どう終わっても、起動したプロセスと一時フォルダーが残らず、呼び出したシェルで後から始めた作業は止まらないことを確かめる。同時に1つしか動かないことも確かめる。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\check-cleanup.ps1   (Windows と Microsoft Edge が要る。約1分半)
# -Turn は、このテストが自分自身を起動して確かめるときだけ使う。
param([int]$Port = 8723, [string]$Turn)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'check-gate.ps1')
. (Join-Path $PSScriptRoot 'check-job.ps1')
$check = Join-Path $PSScriptRoot 'check.ps1'
$gate = "Global\blockarena-cleanup-$PID" # 本来の順番はこのテストが取るので、ここから起動する確認には別の順番を使わせる
$waiting = New-CheckGate $(if ($Turn) { $Turn } else { $checkGateName })
$shells = New-Object CheckJob '' # 起動するシェルはこのジョブに入れる。このテストだけが強制終了されても、順番の外で動き続けるものを残さない
$script:inside = $null # このプロセスの中で流している確認
$work = Join-Path $env:TEMP "check-cleanup-$PID"
New-Item -ItemType Directory $work, "$work\site" | Out-Null
Set-Content "$work\site\index.html" '<title>stub</title>' # ゲームの代わり。起動を待ち続けるので、途中で止められる。ゲームを作らずに確かめられる
$script:failed = 0
$script:others = @()

function Assert-That([string]$name, $ok, [string]$detail = '') {
  Write-Host "$(if ($ok) { 'OK ' } else { 'NG ' }) $name $detail"
  if (-not $ok) { $script:failed++ }
}
function Wait-Until([scriptblock]$test, [int]$seconds) {
  $end = (Get-Date).AddSeconds($seconds)
  do { if (& $test) { return $true }; Start-Sleep -Milliseconds 300 } while ((Get-Date) -lt $end)
  $false
}
# $rootId の子孫。Windows は終わったプロセスの PID を使い回すので、親の PID が同じでも、親より先に動いていたものは子ではない
function Get-Descendants($all, [int]$rootId) {
  $found = @($all | Where-Object { $_.ProcessId -eq $rootId })
  for ($i = 0; $i -lt $found.Count; $i++) {
    $parent = $found[$i]
    $found += @($all | Where-Object { $_.ParentProcessId -eq $parent.ProcessId -and $_.ProcessId -ne $parent.ProcessId -and $_.CreationDate -ge $parent.CreationDate })
  }
  $found | Select-Object -Skip 1
}
# $rootId の確認が使う、一時フォルダーを消す係
function Get-Sweeper($all, [int]$rootId) {
  $all | Where-Object { "$($_.CommandLine)" -match '-EncodedCommand (\S+)$' -and [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1])) -like "*blockarena-edge-$rootId-*" }
}
function Get-Started([int]$rootId) {
  $all = @(Get-CimInstance Win32_Process)
  Get-Descendants $all $rootId | Where-Object Name -ne 'conhost.exe'
  Get-Sweeper $all $rootId
}
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class UserDesktop {
  delegate bool Each(IntPtr window, IntPtr extra);
  [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr extra);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
  public static int[] Owners() { List<int> ids = new List<int>(); EnumWindows((w, e) => { int id; GetWindowThreadProcessId(w, out id); ids.Add(id); return true; }, IntPtr.Zero); return ids.ToArray(); }
}
'@
function Get-Alive($started) { @($started | Where-Object { $p = Get-CimInstance Win32_Process -Filter "ProcessId=$($_.ProcessId)"; $p -and $p.CreationDate -eq $_.CreationDate }) }
function Get-Folders([int]$rootId) { @(Get-ChildItem $env:TEMP -Directory -Filter "blockarena-edge-$rootId-*") }

function Start-Shell([string]$name, [string]$arguments) { $shells.Start("powershell -NoProfile -ExecutionPolicy Bypass $arguments", '', "$work\$name.txt", "$work\$name.err") }

# シェルを1つ起動し、Edge が動き出したところで $stop を行う。消えるまで待って、残りを数える
function Test-Case([string]$name, [string]$script, [scriptblock]$stop) {
  Write-Host "--- $name ---"
  $file = Join-Path $work "$name.ps1"
  [IO.File]::WriteAllText($file, $script, (New-Object Text.UTF8Encoding $true))
  $shell = Start-Shell $name "-File `"$file`""
  $begun = Wait-Until { @(Get-Started $shell.Id | Where-Object Name -eq 'msedge.exe').Count -ge 3 } 60
  $started = @(Get-Started $shell.Id)
  Assert-That 'サーバーと Edge が動き、一時フォルダーがある' ($begun -and (Get-Folders $shell.Id).Count -eq 1) "$($started.Count) 個"
  $owners = [UserDesktop]::Owners()
  Assert-That '使っている人のデスクトップに、見えないものも含めて Edge のウィンドウを作らない' (-not ($started | Where-Object { $_.Name -eq 'msedge.exe' -and $owners -contains $_.ProcessId }))
  & $stop $shell
  Assert-That '起動したプロセスが残らない' (Wait-Until { (Get-Alive $started).Count -eq 0 } 30) "残り $((Get-Alive $started | ForEach-Object Name) -join ', ')"
  Assert-That '一時フォルダーが残らない' (Wait-Until { (Get-Folders $shell.Id).Count -eq 0 } 30)
  $shell
}
# 確認の後に、同じシェルから別の作業を始めてシェルを閉じる
function Test-Other($shell, [string]$name) {
  $file = Join-Path $work "$name.pid"
  $closed = $shell.WaitForExit(60000)
  Start-Sleep 2
  $id = if (Test-Path $file) { [int](Get-Content $file) } else { 0 }
  $script:others += $id
  Assert-That 'シェルを閉じても、後から始めた別の作業は続く' ($closed -and $id -and (Get-Process -Id $id -ErrorAction SilentlyContinue))
}
function Get-OtherWork([string]$name) { "(Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile -Command Start-Sleep 120').Id | Set-Content '$work\$name.pid'" }

try {
  Wait-CheckGate $waiting
  Write-Host '--- 子孫の見分け方 ---'
  $t = Get-Date
  $table = @(@(100, 1, 10), @(200, 100, 11), @(201, 200, 12), @(300, 100, 0), @(301, 300, 20)) | ForEach-Object { [pscustomobject]@{ ProcessId = $_[0]; ParentProcessId = $_[1]; CreationDate = $t.AddSeconds($_[2]) } }
  $found = @(Get-Descendants $table 100 | ForEach-Object ProcessId) -join ','
  Assert-That 'PID を使い回した親の、前からいた子は数えない' ($found -eq '200,201') $found

  # Edge を2つ起動する組を使う
  $run = "& '$check' -Part online -Site '$work\site' -Shots '$work\shots' -Gate '$gate'"

  # 動いている間に2つ目を始め、待つことと、1つ目が強制終了されても順番が回ることも見る
  Test-Case 'killed' "$run -Port $Port" {
    param($shell)
    $second = Start-Shell 'second' "-Command $run -Port $($Port + 6)"
    $told = Wait-Until { (Get-Item "$work\second.txt").Length -gt 0 } 30
    Start-Sleep 2
    Assert-That '2つ目は、待っていると知らせて始めない' ($told -and -not $second.HasExited -and (Get-Folders $second.Id).Count -eq 0)
    Stop-Process -Id $shell.Id -Force
    Assert-That '1つ目が強制終了されたら、2つ目が始まる' (Wait-Until { (Get-Folders $second.Id).Count -eq 1 } 30)
    Stop-Process -Id $second.Id -Force
    Assert-That '2つ目の一時フォルダーも残らない' (Wait-Until { (Get-Folders $second.Id).Count -eq 0 } 30)
  } | Out-Null

  Test-Case 'killed-tree' "$run -Port $($Port + 1)" { param($shell) @(Get-Descendants @(Get-CimInstance Win32_Process) $shell.Id | ForEach-Object ProcessId) + $shell.Id | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue } } | Out-Null

  # 一時フォルダーができた直後、まだ何も起動していないところで止める
  Write-Host '--- killed-early ---'
  $shell = Start-Shell 'killed-early' "-File `"$check`" -Part online -Port $($Port + 4) -Site `"$work\site`" -Shots `"$work\shots`" -Gate `"$gate`""
  $end = (Get-Date).AddSeconds(60)
  while (-not [IO.Directory]::GetDirectories($env:TEMP, "blockarena-edge-$($shell.Id)-*") -and (Get-Date) -lt $end) { [Threading.Thread]::Sleep(2) }
  Stop-Process -Id $shell.Id -Force
  Assert-That '一時フォルダーができた' ((Get-Date) -lt $end)
  Assert-That '一時フォルダーが残らない' (Wait-Until { (Get-Folders $shell.Id).Count -eq 0 } 30)
  Assert-That '起動しかけた組が残らない' (Wait-Until { @(Get-CimInstance Win32_Process | Where-Object { "$($_.CommandLine)" -like "*blockarena-edge-$($shell.Id)-*" }).Count -eq 0 } 30)
  Assert-That '消す係も残らない' (Wait-Until { @(Get-Sweeper @(Get-CimInstance Win32_Process) $shell.Id).Count -eq 0 } 30)

  # 消す係が準備している間に中断する。呼び出し元(このプロセス)は終わらないので、係は合図だけで終わらなければならない。係の起動にかかる時間は毎回違うので、時点をずらして繰り返す
  Write-Host '--- ctrl-c-early ---'
  $seen = @()
  foreach ($delay in 0, 0, 0, 100, 200, 300, 400) {
    $script:inside = $p = [powershell]::Create().AddScript("$run -Port $($Port + 5)")
    $null = $p.BeginInvoke()
    $new = $null
    $end = (Get-Date).AddSeconds(30)
    while (-not $new -and (Get-Date) -lt $end) { $new = Get-Sweeper @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'") $PID | Where-Object { $seen -notcontains $_.ProcessId } | Select-Object -First 1 }
    Start-Sleep -Milliseconds $delay
    $p.Stop()
    $p.Dispose(); $script:inside = $null
    if ($new) { $seen += $new.ProcessId }
  }
  Assert-That '消す係が毎回動き出した' ($seen.Count -eq 7) "$($seen.Count) 回"
  Assert-That '準備の間に中断しても、消す係が残らない' (Wait-Until { @(Get-Sweeper @(Get-CimInstance Win32_Process) $PID).Count -eq 0 } 15) "残り $(@(Get-Sweeper @(Get-CimInstance Win32_Process) $PID).Count)"
  Assert-That '一時フォルダーが残らない' (Wait-Until { (Get-Folders $PID).Count -eq 0 } 30)

  # 順番が回ってくる瞬間に中断する。呼び出したシェルもスレッドも残るので、OS は Mutex を外さない
  Write-Host '--- ctrl-c-turn ---'
  $held = New-CheckGate "$gate-turn"
  $space = [runspacefactory]::CreateRunspace()
  $space.ThreadOptions = 'ReuseThread'
  $space.Open()
  $returned = 0
  foreach ($round in 1..3) {
    Wait-CheckGate $held
    $script:inside = $p = [powershell]::Create().AddScript("& '$check' -Part online -Site '$work\site' -Shots '$work\shots' -Gate '$gate-turn' -Port $($Port + 7)")
    $p.Runspace = $space
    $null = $p.BeginInvoke()
    $told = Wait-Until { $p.Streams.Information.Count -gt 0 } 30 # 待っていると知らせた
    $stopping = $p.BeginStop($null, $null)
    Start-Sleep -Milliseconds 50
    $held.ReleaseMutex()
    $p.EndStop($stopping)
    $back = $held.WaitOne(3000)
    if ($back) { $held.ReleaseMutex() }
    $p.Dispose(); $script:inside = $null
    if (-not $told -or -not $back) { break } # 戻らなければ、次の回で待ち続けてしまう
    $returned++
  }
  $space.Dispose(); $held.Dispose()
  Assert-That '順番が回る瞬間に中断しても、次に順番が回る' ($returned -eq 3) "$returned / 3 回"

  # このテスト自身を起動し、1つ目が動いて2つ目が待っているところで、テストだけを強制終了する
  if (-not $Turn) {
    Write-Host '--- killed-test ---'
    $self = Start-Shell 'self' "-File `"$PSCommandPath`" -Port $($Port + 20) -Turn `"$gate-self`""
    $selfWork = Join-Path $env:TEMP "check-cleanup-$($self.Id)"
    $begun = Wait-Until { (Get-Item "$selfWork\second.txt" -ErrorAction SilentlyContinue).Length -gt 0 } 60
    $started = @(Get-Descendants @(Get-CimInstance Win32_Process) $self.Id)
    Stop-Process -Id $self.Id -Force
    Assert-That 'テストの中で、1つ目の Edge が動き、2つ目が待っている' ($begun -and ($started | Where-Object Name -eq 'msedge.exe')) "$($started.Count) 個"
    Assert-That 'テストだけを強制終了しても、起動した確認が残らない' (Wait-Until { (Get-Alive $started).Count -eq 0 } 30) "残り $((Get-Alive $started | ForEach-Object Name) -join ', ')"
    Assert-That '一時フォルダーが残らない' (Wait-Until { -not ($started | Where-Object { Get-Folders $_.ProcessId }) } 30)
    Remove-Item -LiteralPath $selfWork -Recurse -Force -ErrorAction SilentlyContinue
  }

  # 別の作業は、確認が残したものがないと確かめた後で始める
  $shell = Test-Case 'timeout' "$run -Port $($Port + 2) -Limit 15; `$LASTEXITCODE | Set-Content '$work\exit'; while (-not (Test-Path '$work\go1')) { Start-Sleep -Milliseconds 200 }; $(Get-OtherWork 'timeout')" { param($shell) }
  Assert-That '時間切れは終了コード 1 になる' ((Wait-Until { (Get-Content "$work\exit" -ErrorAction SilentlyContinue) -eq '1' } 10))
  New-Item "$work\go1" | Out-Null
  Test-Other $shell 'timeout'

  # PowerShell の Stop() は Ctrl+C と同じ止め方。シェルは残る
  $shell = Test-Case 'ctrl-c' "`$p = [powershell]::Create().AddScript(`"$run -Port $($Port + 3)`"); `$null = `$p.BeginInvoke(); while (-not (Test-Path '$work\stop')) { Start-Sleep -Milliseconds 200 }; `$p.Stop(); while (-not (Test-Path '$work\go2')) { Start-Sleep -Milliseconds 200 }; $(Get-OtherWork 'ctrl-c')" { param($shell) New-Item "$work\stop" | Out-Null }
  Assert-That '中断した後もシェルは残る' (-not $shell.HasExited)
  New-Item "$work\go2" | Out-Null
  Test-Other $shell 'ctrl-c'
} finally {
  try {
    if ($script:inside) { $script:inside.Stop() } # 途中で中断されたときに、まだ流れているもの
    $shells.Dispose()
    $script:others | Where-Object { $_ } | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  } finally { Exit-CheckGate $waiting } # 動いているものを片付けてから、次へ回す
}
if ($script:failed) { Write-Host "失敗 $($script:failed) 件"; exit 1 }
Write-Host 'すべて成功'
