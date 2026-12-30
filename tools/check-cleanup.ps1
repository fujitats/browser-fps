# check.ps1 の後始末の回帰テスト。どう終わっても、起動したプロセスと一時フォルダーが残らず、呼び出したシェルで後から始めた作業は止まらないことを確かめる。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\check-cleanup.ps1   (Windows と Microsoft Edge が要る。約1分)
param([int]$Port = 8723)

$ErrorActionPreference = 'Stop'
$check = Join-Path $PSScriptRoot 'check.ps1'
$work = Join-Path $env:TEMP "check-cleanup-$PID"
New-Item -ItemType Directory $work | Out-Null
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
# $rootId の子孫と、その一時フォルダーを消す係
function Get-Started([int]$rootId) {
  $all = @(Get-CimInstance Win32_Process)
  $ids = @($rootId)
  do { $count = $ids.Count; $ids += @($all | Where-Object { $ids -contains $_.ParentProcessId -and $ids -notcontains $_.ProcessId } | ForEach-Object { $_.ProcessId }) } while ($ids.Count -ne $count)
  $all | Where-Object {
    ($ids -contains $_.ProcessId -and $_.ProcessId -ne $rootId -and $_.Name -ne 'conhost.exe') -or
    ("$($_.CommandLine)" -match '-EncodedCommand (\S+)$' -and [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1])) -like "*blockarena-edge-$rootId-*")
  }
}
function Get-Alive($started) { @($started | Where-Object { $p = Get-CimInstance Win32_Process -Filter "ProcessId=$($_.ProcessId)"; $p -and $p.CreationDate -eq $_.CreationDate }) }
function Get-Folders([int]$rootId) { @(Get-ChildItem $env:TEMP -Directory -Filter "blockarena-edge-$rootId-*") }

# シェルを1つ起動し、Edge が動き出したところで $stop を行う。消えるまで待って、残りを数える
function Test-Case([string]$name, [string]$script, [scriptblock]$stop) {
  Write-Host "--- $name ---"
  $file = Join-Path $work "$name.ps1"
  [IO.File]::WriteAllText($file, $script, (New-Object Text.UTF8Encoding $true))
  $shell = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$file`""
  $null = $shell.Handle
  $begun = Wait-Until { @(Get-Started $shell.Id | Where-Object Name -eq 'msedge.exe').Count -ge 3 } 60
  $started = @(Get-Started $shell.Id)
  Assert-That 'サーバーと Edge が動き、一時フォルダーがある' ($begun -and (Get-Folders $shell.Id).Count -eq 1) "$($started.Count) 個"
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
  # 途中で止めるので、いちばん長くかかる組を使う
  $run = "& '$check' -Part online -Shots '$work\shots'"

  Test-Case 'killed' "$run -Port $Port" { param($shell) Stop-Process -Id $shell.Id -Force } | Out-Null

  Test-Case 'killed-tree' "$run -Port $($Port + 1)" { param($shell) taskkill /PID $shell.Id /T /F | Out-Null } | Out-Null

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
  $script:others | Where-Object { $_ } | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Host "失敗 $($script:failed) 件"; exit 1 }
Write-Host 'すべて成功'
