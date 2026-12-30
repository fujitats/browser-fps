# 開発用の通し確認。Edge を画面なしで起動し、キーとマウスの入力を送って確かめる。
# 何も付けないと、独立した10組(basic / height / chase / map / move / sound / solo / online / room / relay)を同時に走らせる。-Part で1組だけにできる。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\check.ps1
# オンラインの確認には、インターネットと PeerJS の公開サーバーが要る。
# 1組が -Limit 秒で終わらなければ、時間切れとして止める。
# -Profiles は、このスクリプトが組のプロセスを起動するときだけ使う。
param([ValidateSet('all', 'basic', 'height', 'chase', 'map', 'move', 'sound', 'solo', 'online', 'room', 'relay')][string]$Part = 'all', [int]$Port = 8123, [string]$Shots = (Join-Path $env:TEMP 'blockarena-check'), [int]$Limit = 300, [string]$Profiles)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base = "http://localhost:$Port/"
$Shots = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Shots).TrimEnd('\') # 組のプロセスに渡すので、絶対パスにする
New-Item -ItemType Directory -Force $Shots | Out-Null

# ---- 組を起動して見守る側 ----
# 組は1つずつ別のプロセスで動かし、それぞれを Windows のジョブに入れる。組が起動したサーバーと Edge も同じジョブに入り、ジョブを閉じるとまとめて止まる。
# 見守る側が強制終了されて finally が動かなくても、OS がジョブを閉じる。見守る側はジョブに入らないので、呼び出したシェルとその後の作業は巻き込まない。
# 画面なしの Edge も、見えないウィンドウを作る。使っている人のウィンドウの一覧に混ざらないように、組は別のデスクトップで動かす。
if (-not $Profiles) {
  if (-not ('CheckJob' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
public sealed class CheckJob : IDisposable {
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateJobObject(IntPtr security, string name);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Extended info, int size);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returned);
  [DllImport("kernel32.dll")] static extern void DeleteProcThreadAttributeList(IntPtr list);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcess(string file, string command, IntPtr process, IntPtr thread, bool inherit, uint flags, IntPtr environment, string directory, ref Startup startup, out Created created);
  [StructLayout(LayoutKind.Sequential)] struct Basic { public long ProcessTime, JobTime; public uint Flags; public UIntPtr MinSet, MaxSet; public uint ActiveProcesses; public UIntPtr Affinity; public uint Priority, Scheduling; }
  [StructLayout(LayoutKind.Sequential)] struct Extended { public Basic Basic; public ulong Io1, Io2, Io3, Io4, Io5, Io6; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup { public int Size; public string Reserved, Desktop, Title; public int X, Y, Width, Height, Columns, Rows, Fill, Flags; public short Show, Reserved2; public IntPtr Reserved3, Input, Output, Error, Attributes; }
  [StructLayout(LayoutKind.Sequential)] struct Created { public IntPtr Process, Thread; public int ProcessId, ThreadId; }

  IntPtr job, desktop;
  public CheckJob(string desktopName) {
    desktop = CreateDesktop(desktopName, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero); // GENERIC_ALL。同じ名前があれば、それを開く
    if (desktop == IntPtr.Zero) throw new Win32Exception();
    job = CreateJobObject(IntPtr.Zero, null);
    if (job == IntPtr.Zero) throw new Win32Exception();
    Extended limit = new Extended();
    limit.Basic.Flags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if (!SetInformationJobObject(job, 9, ref limit, Marshal.SizeOf(limit))) throw new Win32Exception(); // 9 = JobObjectExtendedLimitInformation
  }

  // 作る瞬間からジョブに入れて起動する。起動してから入れると、その間に見守る側が消えたときに残る
  public Process Start(string command, string desktopName, string outputPath, string errorPath) {
    IntPtr size = IntPtr.Zero;
    InitializeProcThreadAttributeList(IntPtr.Zero, 2, 0, ref size);
    IntPtr list = Marshal.AllocHGlobal(size), values = Marshal.AllocHGlobal(IntPtr.Size * 3);
    try {
      using (FileStream output = Open(outputPath), error = Open(errorPath)) {
        Startup startup = new Startup();
        startup.Size = Marshal.SizeOf(startup);
        startup.Desktop = desktopName;
        startup.Flags = 0x100; // STARTF_USESTDHANDLES
        startup.Output = output.SafeFileHandle.DangerousGetHandle();
        startup.Error = error.SafeFileHandle.DangerousGetHandle();
        startup.Attributes = list;
        Marshal.WriteIntPtr(values, 0, job);
        Marshal.WriteIntPtr(values, IntPtr.Size, startup.Output);
        Marshal.WriteIntPtr(values, IntPtr.Size * 2, startup.Error);
        if (!InitializeProcThreadAttributeList(list, 2, 0, ref size)) throw new Win32Exception();
        try {
          Set(list, 0x2000D, values, 1); // PROC_THREAD_ATTRIBUTE_JOB_LIST
          Set(list, 0x20002, IntPtr.Add(values, IntPtr.Size), 2); // PROC_THREAD_ATTRIBUTE_HANDLE_LIST。受け継がせるのは記録のファイルだけ
          Created created;
          if (!CreateProcess(null, command, IntPtr.Zero, IntPtr.Zero, true, 0x08080000, IntPtr.Zero, null, ref startup, out created)) throw new Win32Exception(); // CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT
          try {
            Process process = Process.GetProcessById(created.ProcessId);
            IntPtr keep = process.Handle; // 開いておくと、終わった後に終了コードを読める
            return process;
          } finally { CloseHandle(created.Thread); CloseHandle(created.Process); }
        } finally { DeleteProcThreadAttributeList(list); }
      }
    } finally { Marshal.FreeHGlobal(list); Marshal.FreeHGlobal(values); }
  }
  static FileStream Open(string path) { return new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.ReadWrite | FileShare.Inheritable); }
  static void Set(IntPtr list, int attribute, IntPtr value, int count) {
    if (!UpdateProcThreadAttribute(list, 0, (IntPtr)attribute, value, (IntPtr)(IntPtr.Size * count), IntPtr.Zero, IntPtr.Zero)) throw new Win32Exception();
  }

  public void Dispose() {
    if (job != IntPtr.Zero) { CloseHandle(job); job = IntPtr.Zero; }
    if (desktop != IntPtr.Zero) { CloseDesktop(desktop); desktop = IntPtr.Zero; }
  }
}
'@
  }

  $names = if ($Part -eq 'all') { 'basic', 'height', 'chase', 'map', 'move', 'sound', 'solo', 'online', 'room', 'relay' } else { $Part }
  $id = "$PID-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
  $profileRoot = Join-Path $env:TEMP "blockarena-edge-$id" # この回の Edge の一時フォルダーは、すべてこの中に作る
  $jobs = @()
  $failed = @()
  $ready = New-Object Threading.EventWaitHandle $false, 'ManualReset', "blockarena-ready-$id"
  $finished = New-Object Threading.EventWaitHandle $false, 'ManualReset', "blockarena-finished-$id"
  try {
    # 強制終了されると、一時フォルダーは自分では消せない。代わりに消す係を、一緒に止められないように自分の子ではない所(WMI)から起動する。
    # 係は、見守る側が終わるか、終わりの合図を受けるまで待つ。いつ強制終了されても残らないように、フォルダーは係の準備ができてから作る。
    # 係は合図を開くだけで、作らない。もうなければ、準備の間に見守る側が終わっていて、フォルダーもない
    $quoted = $profileRoot.Replace("'", "''")
    $sweeper = @"
`$owner = Get-Process -Id $PID -ErrorAction SilentlyContinue | Where-Object { `$_.StartTime.Ticks -eq $((Get-Process -Id $PID).StartTime.Ticks) }
`$finished = `$null; `$ready = `$null
if (-not [Threading.EventWaitHandle]::TryOpenExisting('blockarena-finished-$id', [ref]`$finished)) { exit }
if ([Threading.EventWaitHandle]::TryOpenExisting('blockarena-ready-$id', [ref]`$ready)) { [void]`$ready.Set() }
while (`$owner -and -not `$owner.HasExited -and -not `$finished.WaitOne(500)) { }
for (`$i = 0; `$i -lt 60 -and (Test-Path -LiteralPath '$quoted'); `$i++) { Remove-Item -LiteralPath '$quoted' -Recurse -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
"@
    $hidden = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]0 }
    $made = Invoke-CimMethod Win32_Process Create -Arguments @{ CommandLine = "powershell -NoProfile -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($sweeper)))"; ProcessStartupInformation = $hidden }
    if ($made.ReturnValue) { throw "一時フォルダーを消す係を起動できません ($($made.ReturnValue))" }
    for ($i = 0; -not $ready.WaitOne(200); $i++) { if ($i -ge 150) { throw '一時フォルダーを消す係の準備ができません' } }
    New-Item -ItemType Directory $profileRoot | Out-Null

    $n = 0
    foreach ($name in $names) {
      $partPort = if ($Part -eq 'all') { $n++; $Port + $n } else { $Port }
      $log = Join-Path $Shots "$name.log"
      $job = New-Object CheckJob "blockarena-$id"
      $entry = [pscustomobject]@{ name = $name; process = $null; job = $job; log = $log }
      $jobs += $entry
      $entry.process = $job.Start("powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Part $name -Port $partPort -Shots `"$Shots`" -Profiles `"$profileRoot`"", "blockarena-$id", $log, "$log.err")
    }
    $end = (Get-Date).AddSeconds($Limit)
    foreach ($job in $jobs) {
      while (-not $job.process.HasExited -and (Get-Date) -lt $end) { Start-Sleep -Milliseconds 200 } # WaitForExit で長く待つと、その間 Ctrl+C が効かない
      if (-not $job.process.HasExited) { $failed += "$($job.name)(時間切れ)" }
      elseif ($job.process.ExitCode -ne 0) { $failed += $job.name }
      $job.job.Dispose() # 残っているサーバーと Edge を止める
      Write-Host "===== $($job.name) ====="
      Get-Content $job.log, "$($job.log).err" | ForEach-Object { Write-Host $_ }
    }
  } finally {
    foreach ($job in $jobs) { $job.job.Dispose() }
    # 止めた直後は Edge がファイルをつかんでいることがあるので、消えるまで少し待つ
    for ($i = 0; $i -lt 50 -and (Test-Path -LiteralPath $profileRoot); $i++) {
      Remove-Item -LiteralPath $profileRoot -Recurse -Force -ErrorAction SilentlyContinue
      if (Test-Path -LiteralPath $profileRoot) { Start-Sleep -Milliseconds 200 }
    }
    $finished.Set() | Out-Null
    $ready.Dispose(); $finished.Dispose()
  }
  if ($failed) { Write-Host "失敗した組: $($failed -join ', ')"; exit 1 }
  if ($Part -eq 'all') { Write-Host "10組すべて成功 / 画面の写し: $Shots" }
  exit 0
}

# ---- 1組を確かめる側 ----
$script:results = @()
$script:problems = @()
$script:dialogs = @()

function Assert-That([string]$name, $ok, [string]$detail = '') {
  $mark = if ($ok) { 'OK ' } else { 'NG ' }
  $script:results += [pscustomobject]@{ ok = [bool]$ok; name = $name }
  Write-Host "$mark $name $detail"
}

# ---- Edge の操作 (DevTools Protocol) ----
function Start-Edge([int]$debugPort, [string]$label) {
  $exe = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
  $userData = Join-Path $Profiles "$Part-$label"
  # 拡張機能と同期を止める。止めないと、このPCの Edge の拡張機能が後から入り、その案内のタブが前面に開いて、ゲームの代わりに Ctrl+W などを受けてしまう
  Start-Process $exe -ArgumentList "--headless=new --disable-extensions --disable-sync --remote-debugging-port=$debugPort --user-data-dir=`"$userData`" --no-first-run --mute-audio --window-size=1280,720 about:blank"
  for ($i = 0; $i -lt 50; $i++) {
    try { Invoke-RestMethod "http://127.0.0.1:$debugPort/json/version" | Out-Null; break } catch { Start-Sleep -Milliseconds 200 }
  }
  [pscustomobject]@{ port = $debugPort }
}

function New-Page($edge, [string]$label) {
  $target = Invoke-RestMethod -Method Put "http://127.0.0.1:$($edge.port)/json/new?about:blank"
  $socket = New-Object System.Net.WebSockets.ClientWebSocket
  $socket.ConnectAsync([Uri]$target.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $page = [pscustomobject]@{ socket = $socket; id = 0; label = $label }
  foreach ($domain in 'Runtime', 'Log', 'Page', 'Network') { Send-Cdp $page "$domain.enable" | Out-Null }
  Send-Cdp $page 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = 720; deviceScaleFactor = 1; mobile = $false } | Out-Null
  # 前面にないタブは描画とマウスの固定が止まるので、前面にあるものとして動かす
  Send-Cdp $page 'Page.bringToFront' | Out-Null
  Send-Cdp $page 'Emulation.setFocusEmulationEnabled' @{ enabled = $true } | Out-Null
  $page
}

function Send-Cdp($page, [string]$method, $params = @{}) {
  $page.id++
  $json = @{ id = $page.id; method = $method; params = $params } | ConvertTo-Json -Depth 10 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $page.socket.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $bytes)), 'Text', $true, [Threading.CancellationToken]::None).Wait()
  $buffer = New-Object byte[] 65536
  while ($true) {
    $stream = New-Object IO.MemoryStream
    do {
      $task = $page.socket.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList @(, $buffer)), [Threading.CancellationToken]::None)
      if (-not $task.Wait(30000)) { throw "$method の応答がありません ($($page.label))" }
      $stream.Write($buffer, 0, $task.Result.Count)
    } while (-not $task.Result.EndOfMessage)
    $message = [Text.Encoding]::UTF8.GetString($stream.ToArray()) | ConvertFrom-Json
    if ($message.method -eq 'Page.javascriptDialogOpening') {
      # 開いたままだと次の命令が返ってこないので、すぐ「キャンセル」で閉じる
      $script:dialogs += $message.params.type
      $cancel = [Text.Encoding]::UTF8.GetBytes('{"id":999999,"method":"Page.handleJavaScriptDialog","params":{"accept":false}}')
      $page.socket.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $cancel)), 'Text', $true, [Threading.CancellationToken]::None).Wait()
    }
    if ($message.method -eq 'Runtime.exceptionThrown') {
      $d = $message.params.exceptionDetails
      $script:problems += "[$($page.label)] 例外: $($d.text) $($d.exception.description)"
    } elseif ($message.method -eq 'Runtime.consoleAPICalled' -and $message.params.type -in 'error', 'warning', 'assert') {
      $script:problems += "[$($page.label)] console.$($message.params.type): $(($message.params.args | ForEach-Object { "$($_.value)$($_.description)" }) -join ' ')"
    } elseif ($message.method -eq 'Runtime.consoleAPICalled' -and "$($message.params.args[0].value)" -like 'PeerJS*') {
      Write-Host "  [$($page.label)] $(($message.params.args | ForEach-Object { $_.value }) -join ' ')"
    } elseif ($message.method -eq 'Log.entryAdded' -and $message.params.entry.level -in 'error', 'warning') {
      $script:problems += "[$($page.label)] $($message.params.entry.level): $($message.params.entry.text) $($message.params.entry.url)"
    }
    if ($message.id -eq $page.id) {
      if ($message.error) { throw "$method : $($message.error.message)" }
      return $message.result
    }
  }
}

function Invoke-Js($page, [string]$expression) {
  $r = Send-Cdp $page 'Runtime.evaluate' @{ expression = $expression; returnByValue = $true; awaitPromise = $true }
  if ($r.exceptionDetails) { throw "JS: $($r.exceptionDetails.exception.description)" }
  $r.result.value
}

function Wait-Js($page, [string]$expression, [int]$seconds = 20) {
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) {
    if (Invoke-Js $page $expression) { return $true }
    Start-Sleep -Milliseconds 100
  }
  $false
}

# ページを閉じるかの確認が合わせて $count 回になり、ゲームが続いているか。知らせは命令の応答を読むときにだけ数えられるので、読みながら待つ
function Wait-LeaveDialog($page, [int]$count, [int]$seconds = 5) {
  $end = (Get-Date).AddSeconds($seconds)
  do {
    $playing = Invoke-Js $page '!!window.__debug.state()'
    $seen = @($script:dialogs | Where-Object { $_ -eq 'beforeunload' }).Count
    if ($seen -ge $count) { return $playing -and $seen -eq $count }
    Start-Sleep -Milliseconds 100
  } while ((Get-Date) -lt $end)
  $false
}

# -public を付けると PeerJS の公開サーバーを使う。付けなければこのPCの中の接続サーバーを使う
function Open-Game($page, [string]$query = '?debug=1', [switch]$public) {
  if (-not $public) { $query += "&signal=$($Port + 500)" }
  Invoke-Js $page 'window.__booted = false; 1' | Out-Null # 移動が終わる前に、古いページを「起動済み」と見ないようにする
  Send-Cdp $page 'Page.navigate' @{ url = "$base$query" } | Out-Null
  if (-not (Wait-Js $page 'window.__booted === true')) { throw "ページが起動しません ($($page.label))" }
}

# 画面なしの Edge は、何もしなくても数秒でマウスの固定を外す(空のページでも同じ)。
# 途中でメニューが開いて結果がぶれるのを防ぐため、固定を断るブラウザとして動かす。固定そのものは solo の最初で確かめる。
function Disable-PointerLock($page) {
  Invoke-Js $page "Element.prototype.requestPointerLock = () => Promise.reject(new Error('locked off')); document.exitPointerLock(); 1" | Out-Null
  Start-Sleep -Milliseconds 200
  if (Invoke-Js $page "!document.querySelector('#pause').hidden && !!window.__debug.state()") { Invoke-Click $page '#resume' }
}

# 画面に出た「倒した相手」「倒された相手」と、届いた撃破の知らせを、この後の分だけ並べて残す
function Watch-Kills($page) {
  Invoke-Js $page @'
(() => {
  const el = (id) => document.getElementById(id), seen = window.__kills = { from: window.__debug.events.length, killed: [], by: [] };
  new MutationObserver((list) => { for (const m of list) for (const n of m.addedNodes) seen.killed.push(n.textContent); }).observe(el('kills'), { childList: true });
  new MutationObserver(() => { if (!el('dead').hidden) seen.by.push(el('dead').innerText); }).observe(el('dead'), { attributes: true, attributeFilter: ['hidden'] });
  // 知らせのうち自分に関わるものから、出るはずの文字を作って比べる。復活までの秒数は毎コマ変わるので比べない
  window.__killsMatch = () => {
    const me = window.__debug.state().myId, kills = window.__debug.events.slice(seen.from).filter((e) => e.type === 'kill');
    const killed = kills.filter((e) => e.by === me).map((e) => `${e.targetName} を撃破`), by = kills.filter((e) => e.target === me).map((e) => `${e.byName} に倒されました。`);
    return { ok: killed.join() === seen.killed.join() && by.length === seen.by.length && by.every((t, i) => seen.by[i].startsWith(t)), killed: killed.length, by: by.length, text: [...seen.killed, ...seen.by].join(' / ') };
  };
  return 1;
})()
'@ | Out-Null
}

function Get-State($page) { Invoke-Js $page 'window.__debug.state()' }

function Send-Mouse($page, [string]$type, $x, $y, [string]$button = 'left') {
  Send-Cdp $page 'Input.dispatchMouseEvent' @{ type = $type; x = $x; y = $y; button = $button; clickCount = 1 } | Out-Null
}

function Invoke-Click($page, [string]$selector = '#view') {
  if ($selector -eq '#view') { $x = 640; $y = 360 } else {
    $p = Invoke-Js $page "(() => { const e = document.querySelector('$selector'); e.scrollIntoView({block:'nearest'}); const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()"
    $x = $p[0]; $y = $p[1]
  }
  Send-Mouse $page 'mousePressed' $x $y
  Start-Sleep -Milliseconds 60
  Send-Mouse $page 'mouseReleased' $x $y
}

$keyInfo = @{ KeyW = @('w', 87); KeyA = @('a', 65); KeyS = @('s', 83); KeyD = @('d', 68); KeyR = @('r', 82); Space = @(' ', 32); Escape = @('Escape', 27)
  KeyC = @('c', 67); ShiftLeft = @('Shift', 16); ControlLeft = @('Control', 17) }
$keyInfo.KeyE = @('e', 69)
function Send-Key($page, [string]$code, [string]$type, [int]$modifiers = 0) {
  Send-Cdp $page 'Input.dispatchKeyEvent' @{ type = $type; code = $code; key = $keyInfo[$code][0]; windowsVirtualKeyCode = $keyInfo[$code][1]; modifiers = $modifiers } | Out-Null
}
function Invoke-Hold($page, [string]$code, [int]$ms) {
  Send-Key $page $code 'keyDown'; Start-Sleep -Milliseconds $ms; Send-Key $page $code 'keyUp'
}

# 実際に進む速さ(m/秒)
function Get-Speed($page) {
  Invoke-Js $page "(async () => { const at = () => ({ ...window.__debug.state().body, t: performance.now() }); const a = at(); await new Promise((r) => setTimeout(r, 400)); const b = at(); return Math.hypot(b.x - a.x, b.z - a.z) / (b.t - a.t) * 1000; })()"
}

function Save-Shot($page, [string]$name) {
  Send-Cdp $page 'Page.bringToFront' | Out-Null
  $r = Send-Cdp $page 'Page.captureScreenshot' @{ format = 'png' }
  [IO.File]::WriteAllBytes((Join-Path $Shots "$name.png"), [Convert]::FromBase64String($r.data))
}

# 向きを合わせて W を押し、指定の地点まで歩く
function Move-To($page, [double]$x, [double]$z) {
  Send-Key $page 'KeyW' 'keyDown'
  $end = (Get-Date).AddSeconds(15)
  try {
    while ((Get-Date) -lt $end) {
      $s = Get-State $page
      $dx = $x - $s.body.x; $dz = $z - $s.body.z
      if ([Math]::Sqrt($dx * $dx + $dz * $dz) -lt 0.6) { return }
      Invoke-Js $page "window.__debug.aim($([Math]::Atan2(-$dx, -$dz)), 0)" | Out-Null
      Start-Sleep -Milliseconds 30
    }
    throw "($x, $z) まで歩けません ($($page.label)) 今=($($s.body.x), $($s.body.z)) 生存=$($s.alive) メニュー=$(Invoke-Js $page "!document.querySelector('#pause').hidden")"
  } finally { Send-Key $page 'KeyW' 'keyUp' }
}

# 出現地点はすべて外周の四角(±18)の上にある。外周をたどって手前側(z=-18)の辺へ行く
function Move-ToFrontSide($page, [double]$x) {
  $b = (Get-State $page).body
  if ([Math]::Abs($b.z + 18) -gt 1) {
    if ([Math]::Abs($b.z - 18) -lt 1) { Move-To $page 18 18; Move-To $page 18 -18 }
    else { Move-To $page ([Math]::Sign($b.x) * 18) -18 }
  }
  Move-To $page $x -18
}

# 新しいコマが描かれるまで待つ。PC が混んでいると描画が一時的に止まり、古い画面を読んでしまうため
function Wait-Frame($page) {
  Invoke-Js $page 'new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() => r(1))))' | Out-Null
}

# 画面に映っている相手の胴を狙う
function Set-AimAt($page, [int]$targetId, [double]$height = 0.9) {
  Wait-Frame $page
  Invoke-Js $page "(() => { const s = window.__debug.state(); const t = s.shown.find(p => p.id === $targetId); const dx = t.x - s.body.x, dz = t.z - s.body.z; window.__debug.aim(Math.atan2(-dx, -dz), Math.atan2(t.y + $height - (s.body.y + 1.6), Math.hypot(dx, dz))); })()" | Out-Null
}

# 復活後の無敵が終わるまで待つ。$page の画面に届いている状態で見る
function Wait-Unguarded($page, [int]$id) {
  if (-not (Wait-Js $page "(() => { const p = window.__debug.state().latest.players.find((p) => p.id === $id); return p.alive && p.guard === 0; })()" 10)) { throw "無敵が終わりません ($($page.label))" }
}

# ここで起動したサーバーと Edge は、見守る側がジョブごと止める
try {
  Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\serve.ps1`" -Port $Port"
  if ($Part -in 'online', 'room', 'relay') { Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\signal.ps1`" -Port $($Port + 500)" }
  for ($i = 0; $i -lt 50; $i++) { try { Invoke-WebRequest $base -UseBasicParsing | Out-Null; break } catch { Start-Sleep -Milliseconds 200 } }
  $edgeA = Start-Edge ($Port + 1000) 'a'
  $a = New-Page $edgeA 'A'
  $b = $a
  if ($Part -eq 'online') { $edgeB = Start-Edge ($Port + 1100) 'b'; $b = New-Page $edgeB 'B' } # 描画まで比べるので別のブラウザにする
  elseif ($Part -in 'room', 'relay') { $b = New-Page $edgeA 'B' }

  if ($Part -eq 'basic') {
  Write-Host '--- 部品の分け方(依存の向き) ---'
  $violations = @()
  Get-ChildItem "$root\js" -Recurse -Filter *.js | ForEach-Object {
    $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
    $text = [IO.File]::ReadAllText($_.FullName)
    if ($rel -like 'js/core/*' -and $text -match "(?m)^\s*import[^;]*from\s+'(?!\./)") { $violations += "$rel : core は core の外を読み込まない" }
    if ($rel -notlike 'js/view/*' -and $text -match "from\s+'three'") { $violations += "$rel : three は js/view だけが読み込む" }
    if ($rel -notlike 'js/net/*' -and $text -match 'window\.Peer|new Peer|peerjs@') { $violations += "$rel : PeerJS は js/net だけが使う" }
  }
  Assert-That 'ルール部分は描画と通信を知らない' ($violations.Count -eq 0) ($violations -join ' / ')

  Write-Host '--- ルール ---'
  Open-Game $a
  $rules = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { parseGuestMessage } = await import('./js/core/protocol.js');
  const out = {};
  const setup = () => {
    const w = new World({ random: () => 0.5 });
    const a = w.add('a'), b = w.add('b');
    Object.assign(a, { x: -5, y: 0, z: -18 }); Object.assign(b, { x: 5, y: 0, z: -18 });
    w.update(0.2);
    return { w, a, b };
  };
  const east = { yaw: -Math.PI / 2, pitch: 0 };
  const level = { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 10) };
  let { w, a, b } = setup();
  w.fire(a.id, level); out.body = b.hp === 75;
  w.update(0.2); w.fire(a.id, east); out.head = b.hp === 25;
  w.update(0.2); w.fire(a.id, level);
  out.kill = !b.alive && a.kills === 1 && b.deaths === 1;
  for (let i = 0; i < 200; i++) w.update(1 / 60);
  out.respawn = b.alive && b.hp === 100 && b.life === 2;
  ({ w, a, b } = setup());
  Object.assign(a, { x: -8, z: 0 }); Object.assign(b, { x: 8, z: 0 }); w.update(0.2);
  w.fire(a.id, level); out.wall = b.hp === 100;
  ({ w, a, b } = setup());
  a.weapon = new (await import('./js/core/rules.js')).Weapon(1);
  let shots = 0;
  for (let i = 0; i < 20; i++) { if (w.fire(a.id, { yaw: 0, pitch: 1 })) shots++; w.update(0.2); }
  out.magazine = shots === 12;
  w.reload(a.id, a.life); for (let i = 0; i < 90; i++) w.update(1 / 60);
  out.reload = a.weapon.ammo === 12;
  ({ w, a, b } = setup());
  const then = w.time;
  w.update(0.1); b.z = -15; w.update(0.1);
  w.fire(a.id, { ...level, viewTime: then }); out.rewind = b.hp === 75;
  // 位置の知らせが届いていなくても、射撃に付いた位置から判定する(前の位置からは壁で当たらない)
  ({ w, a, b } = setup());
  Object.assign(a, { x: -8, z: 0 });
  w.shootFrom(a.id, { ...level, x: -5, y: 0, z: -18, crouch: 0, sliding: false, life: a.life, viewTime: w.time });
  out.shotPosition = b.hp === 75 && a.x === -5 && a.z === -18;
  // 倒される前の入力が復活の後に届いても、何も変わらない
  ({ w, a, b } = setup());
  const old = { ...level, x: -5, y: 0, z: -18, crouch: 0, sliding: false, life: a.life };
  w.damage(b, a, true, 50); w.damage(b, a, true, 50);
  for (let i = 0; i < 200; i++) w.update(1 / 60);
  Object.assign(a, { x: -5, z: -18 }); w.update(0.2);
  const fresh = { ...old, life: a.life };
  w.shootFrom(a.id, { ...fresh, yaw: 0, viewTime: w.time }); w.update(0.2);
  const fired = w.shootFrom(a.id, { ...old, viewTime: w.time });
  w.reload(a.id, old.life);
  out.oldLife = a.life === old.life + 1 && !fired && a.weapon.ammo === 11 && !a.weapon.reloading && b.hp === 100;
  w.shootFrom(a.id, { ...fresh, viewTime: w.time }); w.reload(a.id, fresh.life);
  out.newLife = b.hp === 75 && a.weapon.ammo === 10 && a.weapon.reloading;
  const pose = { x: 1, y: 0, z: 1, yaw: 0, pitch: 0, crouch: 0, sliding: false, viewTime: 1, scoped: false };
  out.needLife = parseGuestMessage({ type: 'fire', ...pose }) === null && parseGuestMessage({ type: 'reload' }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1, x: 999 }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1 })?.life === 1 && parseGuestMessage({ type: 'reload', life: 1 })?.life === 1;
  out.reject = parseGuestMessage({ type: 'state', x: 999, y: 0, z: 0, yaw: 0, pitch: 0, life: 1 }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1, yaw: NaN }) === null && parseGuestMessage('x') === null;
  out.badStance = parseGuestMessage({ type: 'state', ...pose, life: 1 })?.crouch === 0
    && [{ crouch: 2 }, { crouch: -1 }, { crouch: undefined }, { sliding: 1 }].every((bad) => parseGuestMessage({ type: 'state', ...pose, life: 1, ...bad }) === null);

  // 姿勢と当たり判定。a から見て、立った人の頭の高さ・しゃがんだ人の頭と胴の高さを撃つ
  const at = (y, eye = 1.6) => ({ yaw: -Math.PI / 2, pitch: Math.atan2(y - eye, 10) });
  ({ w, a, b } = setup());
  b.crouch = 1; w.update(0.2);
  w.fire(a.id, at(1.6)); const over = b.hp === 100;
  w.update(0.2); w.fire(a.id, at(0.5)); const body = b.hp === 75;
  w.update(0.2); w.fire(a.id, at(1.0)); out.crouchHit = over && body && b.hp === 25;
  ({ w, a, b } = setup());
  const stood = w.time;
  b.crouch = 1; w.update(0.2); w.fire(a.id, { ...at(1.6), viewTime: stood }); out.crouchRewind = b.hp === 50;
  ({ w, a, b } = setup());
  a.crouch = 1; w.fire(a.id, at(0.9, 1.1)); out.crouchShoot = w.takeEvents()[0].from[1] === 1.1 && b.hp === 75;

  // ボット: しゃがんだ人も低い高さを狙って当てる。高さ1の木箱の陰で頭だけ出ている人は頭を狙う
  const { thinkBot } = await import('./js/core/bots.js');
  const botShoots = (px, pz, bx, bz) => {
    let seed = 7; const w = new World({ random: () => (seed = (seed * 16807) % 2147483647) / 2147483647 });
    const p = w.add('p'), bot = w.add('bot', { bot: true });
    Object.assign(p, { x: px, y: 0, z: pz, crouch: 1 }); Object.assign(bot, { x: bx, y: 0, z: bz });
    let aimed = null;
    for (let i = 0; i < 1200 && p.hp === 100; i++) { w.update(1 / 60); aimed ??= bot.brain.targetId && bot.pitch; }
    return { hit: p.hp < 100, aimed, dist: Math.hypot(px - bx, pz - bz) };
  };
  const open = botShoots(5, -18, -5, -18), peek = botShoots(-3, -2, -3, 4);
  const aimY = (r) => 1.6 + Math.tan(r.aimed) * r.dist;
  out.botLow = open.hit && Math.abs(aimY(open) - 0.5) < 0.1;
  out.botPeek = Math.abs(aimY(peek) - 1.0) < 0.1;

  // 連射の拡散。撃った向きは、弾道の知らせ(shot)と狙いの角度の差で測る
  const { RULES, Weapon, bulletDamage } = await import('./js/core/rules.js');
  const { spreadAngle } = await import('./js/core/spread.js');
  const { lookDir, rayPlayer: rayAt } = await import('./js/core/physics.js');
  const seeded = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const off = (e, aim) => { // 狙いからのずれ(ラジアン)
    const v = e.to.map((n, i) => n - e.from[i]), d = Math.hypot(...v), l = lookDir(aim.yaw, aim.pitch);
    return Math.asin(Math.min(1, Math.hypot(v[1] * l[2] - v[2] * l[1], v[2] * l[0] - v[0] * l[2], v[0] * l[1] - v[1] * l[0]) / d));
  };
  // 12発を押しっぱなしの間隔で撃つ。1発ごとの、撃つ前の広がりと実際のずれ
  const spray = (seed, aim, pose = {}) => {
    const w = new World({ random: seeded(seed) }), a = w.add('a'), list = [];
    for (let i = 0; i < 12; i++) {
      Object.assign(a, { x: 0, y: 0, z: -18, ...pose });
      const allowed = spreadAngle(a.weapon.heat, a);
      w.fire(a.id, aim);
      list.push({ allowed, off: off(w.takeEvents()[0], aim) });
      w.update(0.2);
    }
    return { list, w, a };
  };
  const sprays = Array.from({ length: 60 }, (_, i) => spray(i + 1, { yaw: i, pitch: (i % 5) * 0.35 - 0.7 }).list);
  const average = (n) => sprays.reduce((sum, list) => sum + list[n].off, 0) / sprays.length;
  out.spreadGrow = sprays.every((list) => list[0].off < 1e-6 && list.every((s) => s.off <= s.allowed + 1e-6))
    && average(2) > 0.003 && average(5) > average(2) * 1.5 && average(10) > average(5) * 1.2 && Math.abs(average(10) - RULES.spreadMax * 2 / 3) < 0.006;
  const rested = spray(3, east);
  const hot = rested.a.weapon.heat === 1;
  for (let i = 0; i < 31; i++) rested.w.update(1 / 60); // 最後の1発から計0.72秒
  rested.a.weapon.ammo = 1; rested.w.fire(rested.a.id, east);
  out.spreadRecover = hot && off(rested.w.takeEvents()[0], east) < 1e-6;
  const pose0 = { x: -18, y: 0, z: -18, crouch: 0, sliding: false }, full = (p) => Math.round((spreadAngle(1, { ...pose0, ...p }) / RULES.spreadMax) * 1e6) / 1e6;
  const crate = (await import('./js/core/map.js')).BOXES.find((b) => b.max[1] === 1);
  const onCrate = { x: crate.min[0], y: 1, z: crate.min[2] };
  out.spreadStance = full({}) === 1 && full({ crouch: 1 }) === 0.6 && full({ crouch: 1, sliding: true }) === 1
    && full({ y: 0.5 }) === 1.5 && full({ y: 0.5, crouch: 1 }) === 1.5 && full(onCrate) === 1 && full({ ...onCrate, y: 1.2 }) === 1.5
    && spreadAngle(0, { ...pose0, y: 0.5 }) === 0;
  // 命中は、知らせた撃った位置と着弾点を結ぶ線と必ず一致する。散って外れた弾も、散って当たった弾もある
  let agree = true, hits = 0, misses = 0;
  for (let seed = 1; seed <= 40; seed++) {
    const w = new World({ random: seeded(seed) }), a = w.add('a'), b = w.add('b');
    for (let i = 0; i < 12; i++) {
      Object.assign(a, { x: -9, y: 0, z: -18 }); Object.assign(b, { x: 9, y: 0, z: -18, hp: 100 });
      w.update(0.2); w.takeEvents();
      w.fire(a.id, { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 18) });
      const events = w.takeEvents(), { from, to } = events[0], v = to.map((n, j) => n - from[j]), d = Math.hypot(...v);
      const crossed = rayAt(from, v.map((n) => n / d), b).dist <= d + 1e-6, hit = events.some((e) => e.type === 'hit');
      if (crossed !== hit) agree = false;
      if (hit) hits++; else misses++;
    }
  }
  out.spreadSame = agree && hits > 100 && misses > 50;
  // 射撃の届く間隔が最大0.1秒揺れても、撃った人の画面の広がりと、判定する側の広がりが同じになる
  const jitter = seeded(11), mine = new Weapon(), judge = new Weapon(4), sent = [], arrive = [];
  let equal = true, shotsSeen = 0;
  for (let i = 0; i < 60 * 12; i++) {
    mine.update(1 / 60); judge.update(1 / 60);
    if (i % 240 < 130) { const before = mine.heat; if (mine.tryFire()) { sent.push(before); arrive.push(Math.max(arrive[arrive.length - 1] ?? 0, i + 3 + Math.floor(jitter() * 7))); } }
    if (i % 240 === 135) { mine.startReload(); }
    if (i % 240 === 145) { judge.startReload(); }
    while (arrive[shotsSeen] <= i) { const before = judge.heat; if (!judge.tryFire(0.25) || Math.abs(before - sent[shotsSeen]) > 1e-9) equal = false; shotsSeen++; }
  }
  out.spreadJitter = equal && shotsSeen >= 30;
  // スコープの一発も、連射の直後は散り、休んだ後はまっすぐ飛ぶ
  const scopedOff = (heat) => {
    const w = new World({ random: () => 0.5 }), a = w.add('a');
    Object.assign(a, { x: -5, y: 0, z: -18 }); a.weapon.heat = heat;
    w.fire(a.id, { ...east, scoped: true });
    return off(w.takeEvents()[0], east);
  };
  out.spreadScoped = scopedOff(1) > 0.01 && scopedOff(0) < 1e-6;
  // ボットも同じ決まりで散る
  ({ w, a, b } = setup());
  const gunner = w.add('bot', { bot: true });
  gunner.weapon.heat = 1; gunner.weapon.sinceShot = 0;
  Object.assign(gunner, { x: -8, y: 0, z: -15 }); w.takeEvents(); w.fire(gunner.id, east);
  out.spreadBot = off(w.takeEvents()[0], east) > 0.01;

  // 動き。東(+x)へ、z=-18 の何もない通り道を進む
  const { stepPlayer, newMotion } = await import('./js/core/movement.js');
  const { BOXES } = await import('./js/core/map.js');
  const start = () => ({ x: -18, y: 0, z: -18, ...newMotion() });
  const run = (m, seconds, keys, each) => {
    for (let i = 0; i < Math.round(seconds * 60); i++) {
      stepPlayer(m, { forward: 1, side: 0, yaw: -Math.PI / 2, jump: false, sprint: false, crouch: false, ...keys }, 1 / 60);
      each?.(m, i);
    }
    return m;
  };
  const near = (a, b, e = 0.1) => Math.abs(a - b) < e;
  out.speeds = near(run(start(), 1, {}).x, -12) && near(run(start(), 1, { sprint: true }).x, -9) && near(run(start(), 1, { crouch: true }).x, -15);
  out.forwardOnly = near(run(start(), 1, { sprint: true, forward: 0, side: -1, yaw: Math.PI }).x, -12);
  let m = run(start(), 0.5, { sprint: true }), last = Infinity, slowing = true, slid = 0, from = m.x;
  run(m, 2, { sprint: true, crouch: true }, (m) => { if (!m.sliding) return; slid++; if (m.slideSpeed >= last) slowing = false; last = m.slideSpeed; if (slid === 6) out.fast = near((m.x - from) * 10, 10.5, 0.6); });
  out.slide = out.fast && slowing && slid > 45 && slid < 90 && !m.sliding && m.crouch === 1;
  delete out.fast;
  run(m, 0.3, {}); out.standAfter = m.crouch === 0;
  m = run(start(), 0.3, {}); let any = false; run(m, 0.5, { crouch: true }, (m) => { any ||= m.sliding; }); out.crouchOnly = !any && m.crouch === 1;
  // 続けて押しても、走るより目立って速くはならない
  m = start(); for (let i = 0; i < 18; i++) { run(m, 0.05, { sprint: true, crouch: true }); run(m, 0.1, { sprint: true }); } out.noSpam = (m.x + 18) / 2.7 < 9.5;
  // 空中
  m = run(start(), 0.3, { sprint: true }); run(m, 0.1, { sprint: true, jump: true });
  let airSlide = false; const x0 = m.x; run(m, 0.3, { sprint: true, crouch: true }, (m) => { airSlide ||= m.sliding; });
  const kept = near(m.x - x0, 2.7) && !m.onGround && m.crouch === 1 && !airSlide;
  let landed = false; run(m, 0.6, { sprint: true, crouch: true }, (m) => { landed ||= m.sliding && m.onGround; });
  out.air = kept && landed;
  // 空中で Shift だけ離しても、勢いと着地の滑りは残る。前進を離すと消える。空中でダッシュは始まらない
  const airborne = () => run(run(start(), 0.3, { sprint: true }), 0.1, { sprint: true, jump: true });
  m = airborne(); run(m, 0.1, { sprint: true, crouch: true });
  const x1 = m.x; run(m, 0.2, { crouch: true }); const keeps = near(m.x - x1, 1.8) && !m.onGround;
  landed = false; run(m, 0.6, { crouch: true }, (m) => { landed ||= m.sliding && m.onGround; });
  out.airShift = keeps && landed;
  m = airborne(); run(m, 0.1, { sprint: true, crouch: true }); run(m, 0.05, { sprint: true, crouch: true, forward: 0 });
  let cancelled = true; run(m, 0.8, { crouch: true }, (m) => { cancelled &&= !m.sliding; });
  m = run(start(), 0.1, {}); run(m, 0.1, { jump: true }); const x2 = m.x; run(m, 0.2, { sprint: true });
  out.airCancel = cancelled && near(m.x - x2, 1.2) && !m.onGround;
  // 壁に当たった滑り。北(-z)の外壁か西(-x)の外壁へ、壁との角度を決めて滑る
  const crash = (degrees, axis = 'z') => {
    const angle = (degrees * Math.PI) / 180, near = degrees < 45 ? -21.4 : -19.5;
    const yaw = axis === 'z' ? -Math.PI / 2 + angle : Math.PI - angle;
    const m = { x: axis === 'z' ? -15 : near, y: 0, z: axis === 'z' ? near : -15, ...newMotion(), sprinting: true };
    let touched = -1, after = 0;
    run(m, 1.2, { yaw, sprint: true, crouch: true }, (m, i) => { if (touched < 0 && m[axis] < -21.59) touched = i; else if (touched >= 0 && m.sliding) after++; });
    return { touched: touched >= 0, after };
  };
  const front = crash(90), diagonal = crash(45), graze = crash(10);
  out.crash = front.touched && front.after === 0 && diagonal.touched && diagonal.after === 0;
  out.graze = graze.touched && graze.after > 20;
  // 境目。30度ちょうどは終わり、直前は続く。どちらの向きの壁でも同じ
  out.crashEdge = ['z', 'x'].every((axis) => {
    const exact = crash(30, axis), below = crash(29.9, axis);
    return exact.touched && exact.after === 0 && below.touched && below.after > 20;
  });
  // 滑っている途中のジャンプ
  m = run(start(), 0.3, { sprint: true }); run(m, 0.2, { sprint: true, crouch: true }); run(m, 0.1, { sprint: true, jump: true });
  out.slideJump = !m.sliding && m.y > 0.3 && m.sprinting;
  // 低い天井の下
  const roof = { min: [-14, 1.3, -20], max: [-10, 3, -16] };
  BOXES.push(roof);
  m = run(start(), 0.5, {}); run(m, 2, {}); const wall = near(m.x, -14.4);
  run(m, 1, { crouch: true }); const under = m.x > -13 && m.x < -11;
  run(m, 0.3, { forward: 0, jump: true }); const low = m.crouch === 1 && m.y === 0;
  run(m, 2, {}); out.ceiling = wall && under && low && m.x > -9 && m.crouch === 0;
  m = run({ ...start(), x: -17.6 }, 0.2, { sprint: true }); run(m, 0.25, { sprint: true, crouch: true }); let through = false;
  run(m, 1.2, {}, (m) => { through ||= m.sliding && m.x > -13; }); out.slideUnder = through;
  BOXES.splice(BOXES.indexOf(roof), 1);

  // ブリンク
  const up = (keys = {}) => { const m = { ...start(), x: 0 }; run(m, 0.1, { forward: 0, jump: true }); run(m, 0.05, { forward: 0, ...keys }); return m; };
  m = up(); let bx = m.x; run(m, 0.15, { forward: 0, jump: true }); const ahead = near(m.x - bx, 3.6, 0.01) && !m.onGround;
  bx = m.x; run(m, 0.05, { forward: 0 }); run(m, 0.05, { forward: 0, jump: true }); const once = near(m.x, bx, 0.01);
  m = up(); let bz = m.z; bx = m.x; run(m, 0.15, { forward: 0, side: 1, jump: true }); const sideways = near(Math.abs(m.z - bz), 3.6, 0.01) && near(m.x, bx, 0.01);
  m = start(); m.x = 0; run(m, 0.3, { forward: 0, jump: true }); const holding = near(m.x, 0, 0.01); // 押しっぱなしでは出ない
  out.blink = ahead && once && sideways && holding;
  // 同じ体で続けて試す: 1回目は出る、1.9秒後は出ない、2.1秒後はまた出る
  const press = (m) => { const x = m.x; run(m, 0.05, { forward: 0, jump: true }); run(m, 0.15, { forward: 0 }); return m.x - x; };
  m = up(); const first = press(m); run(m, 1.55, { forward: 0 }); run(m, 0.1, { forward: 0, jump: true }); run(m, 0.05, { forward: 0 });
  const early = press(m), flying = !m.onGround, second = press(m); out.blinkAgain = near(first, 3.6, 0.01) && early === 0 && flying && near(second, 3.6, 0.01);
  // 更新の間隔が違っても、進む距離と終わり方は同じ。終わった後は歩きの速さに戻る
  const step = (m, dt, keys) => stepPlayer(m, { forward: 0, side: 0, yaw: -Math.PI / 2, jump: false, sprint: false, crouch: false, ...keys }, dt);
  out.blinkSteps = [[1 / 60], [0.016], [0.0165], [0.005], [0.001], [1 / 60, 0.0004, 0.011]].every((steps) => [0, 1].every((forward) => {
    const m = up(), x = m.x; let t = 0;
    for (let i = 0; t < 0.2; i++) { const dt = steps[i % steps.length]; step(m, dt, { forward, jump: true }); t += dt; }
    return near(m.x - x, 3.6 + forward * RULES.walkSpeed * (t - RULES.blinkTime), 0.001) && m.blinkLeft === 0;
  }));
  // 内側の遮蔽物・塔・離れの壁に向けても、手前の面で止まる。[x, z, 向き, 止まる軸, 止まる位置]
  out.blinkBlocks = [[2, -13, Math.PI, 'z', -11.8], [-16.5, 4, -Math.PI / 2, 'x', -15.4], [0, 3, 0, 'z', 1.65], [-16.5, -13, -Math.PI / 2, 'x', -14.4]].every(([x, z, yaw, axis, stop]) => {
    const m = { ...start(), x, z }; run(m, 0.1, { forward: 0, yaw, jump: true }); run(m, 0.05, { forward: 0, yaw });
    const y = m.y; run(m, 0.2, { forward: 0, yaw, jump: true }); return y > 0.5 && m.blinkWait > 0 && near(m[axis], stop, 0.001);
  });
  // 上下: 見ている角度のとおりに進み、終わった後は少しだけ勢いが残る。更新の間隔にもよらない
  out.blinkPitch = [-0.12, 0.6, 1.2, 1.5].every((pitch) => [[1 / 60], [0.0165], [0.005], [1 / 60, 0.0004, 0.011]].every((steps) => {
    const m = { ...up(), y: 3 }, { x, y } = m; let t = 0;
    for (let i = 0; t < 0.2; i++) { const dt = steps[i % steps.length]; step(m, dt, { pitch, jump: true }); t += dt; }
    const rest = t - RULES.blinkTime, carry = Math.max(-RULES.blinkCarry, Math.min(RULES.blinkCarry, Math.sin(pitch) * 24));
    return near(m.x - x, 3.6 * Math.cos(pitch), 0.001) && near(m.y - y, 3.6 * Math.sin(pitch) + carry * rest - 10 * rest * rest, 0.02);
  }));
  // 移動キーで前後左右、視線で上下の角度が決まる。東を向いているので、前は +x、右は +z。後ろや横でも、上を向けば上がる
  out.blinkKeys = [[1, 0, 1, 0], [-1, 0, -1, 0], [0, 1, 0, 1], [0, -1, 0, -1], [-1, 1, -Math.SQRT1_2, Math.SQRT1_2]].every(([forward, side, dx, dz]) => [0, 0.8, -0.5].every((pitch) => {
    const m = { ...up(), y: 3 }, { x, y, z } = m; for (let i = 0; i < 9; i++) step(m, 1 / 60, { forward, side, pitch, jump: true });
    const flat = 3.6 * Math.cos(pitch);
    return near(m.x - x, dx * flat, 0.001) && near(m.z - z, dz * flat, 0.001) && near(m.y - y, 3.6 * Math.sin(pitch), 0.001);
  }));
  // 上昇の上限: 地面から真上に使っても、更新の間隔と押す時機によらず5m未満。着地まで連打しても1度しか使えない
  const tops = [];
  for (const steps of [[1 / 60], [0.0165], [0.016], [0.0125], [0.01], [0.005], [0.001], [1 / 60, 0.0004, 0.011], [0.0165, 0.003]]) for (const wait of [0.25, 0.3, 0.33, 0.35, 0.37, 0.4]) {
    m = start(); let t = 0, top = 0, count = 0, left = 0, n = 0; const tick = (jump) => { const dt = steps[n++ % steps.length]; step(m, dt, { pitch: 1.5, jump }); t += dt; top = Math.max(top, m.y); if (m.blinkWait > left) count++; left = m.blinkWait; };
    while (t < wait) tick(true);
    for (let i = 0; !m.onGround && t < 5; i++) tick(i % 2 === 1);
    tops.push(count === 1 && m.onGround && m.blinkWait > 0.3 ? top : Infinity);
  }
  out.blinkOnce = Math.max(...tops) < 5 && Math.min(...tops) > 4.6; out.blinkTop = [Math.min(...tops), Math.max(...tops)].map((v) => v.toFixed(3)).join('~');
  // 下: 床に当たると止まり、埋まらず、残りは床に沿う
  m = up(); bx = m.x; run(m, 0.15, { forward: 0, pitch: -0.8, jump: true }); out.blinkDown = m.y === 0 && m.onGround && m.vy === 0 && near(m.x - bx, 3.6 * Math.cos(0.8), 0.01);
  m = up(); run(m, 0.15, { forward: 0, pitch: -1.5, jump: true }); out.blinkDown &&= m.y === 0 && m.onGround;
  const { fits } = await import('./js/core/physics.js');
  // 建物(屋上の高さ3.3、継ぎ目のある2枚の屋根)。壁の前で上を向くと壁を伝って屋上に乗れ、中からは天井で止まる
  const slab = (x0, x1, y0, y1) => ({ min: [x0, y0, -20], max: [x1, y1, -16] });
  const house = [slab(-12, -11.6, 0, 3), slab(-12, -9, 3, 3.3), slab(-9, -5, 3, 3.3)]; BOXES.push(...house);
  out.blinkClimb = [0.9, 1.2, 1.5].every((pitch) => { const m = { ...start(), x: -12.6 }; run(m, 0.3, { forward: 0, jump: true }); run(m, 1 / 60, { forward: 0 });
    run(m, 0.15, { forward: 0, pitch, jump: true }); run(m, 0.7, { pitch }); return near(m.y, 3.3, 0.001) && m.onGround && m.x > -12; });
  out.blinkCeiling = [0.3, 0.8, 1.2, 1.5].every((pitch) => [0, 0.3, 0.5, 1].every((crouch) => [-9, -9.3, -8.7].every((x) => { // 継ぎ目の下でも、しゃがみかけの姿勢でも抜けない
    const m = { ...start(), x, y: 0.5, onGround: false, crouch }; let inside = true;
    run(m, 0.6, { forward: 0, pitch, jump: true, crouch: crouch > 0 }, (m) => { inside &&= fits(m, m.crouch) && (m.y < 2 || m.x > -4.7); });
    return inside && m.blinkWait > 0;
  })));
  BOXES.splice(BOXES.length - house.length, house.length);
  // 実際のマップのどこで、どの向きに使っても、物に埋まらず外にも出ない
  let seed4 = 9; const rnd = () => (seed4 = (seed4 * 16807) % 2147483647) / 2147483647; let used = 0; out.blinkAnywhere = true;
  for (let i = 0; i < 4000; i++) {
    const m = { ...start(), x: rnd() * 43 - 21.5, y: rnd() * 9, z: rnd() * 43 - 21.5, onGround: false }; if (!fits(m, 0)) continue; used++;
    run(m, 0.4, { yaw: rnd() * 6.3, pitch: rnd() * 3 - 1.5, jump: true }, (m) => { if (!fits(m, m.crouch) || m.y < 0 || m.y > 13.5 || Math.abs(m.x) > 21.6001 || Math.abs(m.z) > 21.6001) out.blinkAnywhere = false; });
  }
  out.blinkAnywhere &&= used > 2000;
  m = { ...start(), x: 19.5 }; run(m, 0.1, { forward: 0, jump: true }); run(m, 0.05, { forward: 0 }); run(m, 0.3, { forward: 0, jump: true }); out.blinkWall = m.x < 21.61 && m.x > 21.5;

  // 距離減衰
  const falls = [0, 15, 27.5, 40, 90].map((d) => bulletDamage(false, d));
  ({ w, a, b } = setup());
  Object.assign(a, { x: -15 }); Object.assign(b, { x: 15 }); w.update(0.2);
  w.fire(a.id, { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 30) });
  out.falloff = falls.join() === '25,25,18,10,10' && bulletDamage(true, 5) === 50 && b.hp === 100 - bulletDamage(false, 29.6);

  // スコープの一発: 残弾の威力を合わせる。1発分の弾数だけでは撃てない
  ({ w, a, b } = setup());
  a.weapon.ammo = 3;
  w.fire(a.id, { ...level, scoped: true });
  const three = b.hp === 25 && a.weapon.ammo === 0, shotEvent = w.takeEvents().find((e) => e.type === 'shot');
  w.update(0.3); const emptyShot = w.fire(a.id, { ...level, scoped: true });
  ({ w, a, b } = setup()); w.fire(a.id, { ...level, scoped: true });
  out.scoped = three && shotEvent.scoped && shotEvent.bullets === 3 && !emptyShot && !b.alive && w.takeEvents().find((e) => e.type === 'hit').amount === 300
    && parseGuestMessage({ type: 'fire', ...pose, life: 1, scoped: 'yes' }) === null;

  // 見た目の頭の前・後ろ・中心を真横から撃つと、どの姿勢でも頭に当たる
  const THREE = await import('three');
  const { Scene } = await import('./js/view/scene.js');
  const { rayPlayer } = await import('./js/core/physics.js');
  const view = new Scene(document.createElement('canvas'));
  // マップは面と輪郭の1つずつにまとめて描く。箱が増えても、描く命令は増えない。まとめた面は、当たり判定の箱と同じ場所と色
  {
    const maps = await import('./js/core/map.js'), solid = view.scene.children.find((o) => o.isMesh && o.geometry.attributes.color), { position, color } = solid.geometry.attributes;
    view.render([-18, 1.6, 18], -Math.PI / 4, 0, 1 / 60, { showGun: false }); out.drawCalls = view.renderer.info.render.calls;
    out.mapDraw = out.drawCalls <= 10 && position.count === maps.BOXES.length * 24 && maps.BOXES.every((b, n) => { const want = new THREE.Color(b.color);
      return [0, 1, 2].every((axis) => { const v = Array.from({ length: 24 }, (_, i) => position.getComponent(n * 24 + i, axis)); return Math.abs(Math.min(...v) - b.min[axis]) < 1e-5 && Math.abs(Math.max(...v) - b.max[axis]) < 1e-5; })
        && [want.r, want.g, want.b].every((c, i) => Math.abs(color.getComponent(n * 24, i) - c) < 1e-6); });
  }
  out.headMatches = true;
  for (const [crouch, sliding] of [[0, false], [1, false], [0.5, true], [1, true]]) {
    const p = { id: 1, name: 'a', color: 0, alive: true, x: 0, y: 0, z: 0, yaw: 0, pitch: 0, crouch, sliding };
    view.setPlayers([p], 0);
    view.scene.updateMatrixWorld(true);
    const skull = new THREE.Box3().setFromObject(view.avatars.get(1).userData.head.children[0]);
    const c = skull.getCenter(new THREE.Vector3());
    for (const z of [skull.min.z + 0.01, c.z, skull.max.z - 0.01]) {
      const hit = rayPlayer([-5, c.y, z], [1, 0, 0], p);
      if (!hit.head || !Number.isFinite(hit.dist)) out.headMatches = false;
    }
  }
  view.clear(); view.renderer.dispose();
  return out;
})()
'@
  $labels = @{ body = '胴に当たると体力が25減る'; head = '頭に当たると50減る'; kill = '体力0で撃破と被撃破が1増える'; respawn = '3秒後に復活する'
    wall = '壁の向こうには当たらない'; magazine = '弾は12発で尽きる'; reload = 'リロードで12発に戻る'; rewind = '撃った人に見えていた位置で当たる'; reject = 'おかしな通信内容は捨てる'
    shotPosition = '射撃に付いた位置から判定する'; oldLife = '復活前の射撃とリロードは捨てる'; newLife = '復活後の射撃とリロードは効く'; needLife = '命の番号や位置がおかしい射撃とリロードは捨てる'
    badStance = 'おかしな姿勢の知らせは捨てる'; crouchHit = 'しゃがむと当たり判定が下がる'; crouchRewind = '姿勢も撃った人に見えていた時点で判定する'; crouchShoot = 'しゃがむと低い位置から撃つ'
    botLow = 'ボットはしゃがんだ人を低く狙って当てる'; botPeek = 'ボットは木箱から出た頭を狙う'
    mapDraw = 'マップの箱をまとめて描き、描く命令が10回以下で、場所と色が当たり判定の箱と同じ'
    spreadGrow = '1発目はまっすぐ飛び、撃ち続けると決まった範囲の中で散り方が増える'; spreadRecover = '撃つのをやめると、0.7秒ほどで元に戻る'
    spreadStance = 'しゃがみで狭く空中で広く散り、滑りと箱の上は立ちと同じ'; spreadSame = '散った弾の命中と、画面に知らせる着弾点が一致する'
    spreadJitter = '射撃の届く間隔が揺れても、撃つ人の画面と判定する側の広がりが同じ'; spreadScoped = 'スコープの一発も、連射の直後だけ散る'; spreadBot =  'ボットの弾も同じ決まりで散る'
    speeds = '歩き6・ダッシュ9・しゃがみ3の速さ'; forwardOnly = '横だけの移動ではダッシュしない'; slide = 'ダッシュ中は滑り出し、減速して終わり、しゃがみになる'; standAfter = '離すと立ち上がる'; crouchOnly = 'ダッシュしていなければ滑らない'
    noSpam = '連打しても走るより速くならない'; air = '空中では勢いを保ち、着地で滑り出す'; slideJump = '滑っている途中で跳べる'; ceiling = '低い天井の下では立てず跳べず、出たら立つ'; slideUnder = '天井の下では離しても滑り続ける'
    airShift = '空中でShiftを離しても、勢いと着地の滑りが残る'; airCancel = '空中で前進を離すと滑らず、空中でダッシュは始まらない'
    crash = '壁に正面や斜め45度で当たると滑りが終わる'; graze = '壁を浅くこすったときは滑り続ける'; crashEdge = '壁に30度ちょうどで終わり、29.9度では続く(両方の軸)'; blink = '空中でスペースを押し直すと、移動キーの向きか正面へ一瞬加速する'; blinkPitch = 'ブリンクは見ている角度のとおりに上下へも進む'; blinkKeys = '前後左右と斜めへブリンクでき、どの向きでも視線の角度だけ上下する'; blinkOnce = '真上へのブリンクは更新の間隔によらず5m未満で、1回の空中で1度だけ'; blinkDown = '下へのブリンクは床で止まり、埋まらない'; blinkClimb = '壁の前で上を向いてブリンクすると、高さ3.3mの屋上に乗れる'; blinkCeiling = '天井の下から上へブリンクしても抜けない'; blinkAnywhere = 'マップのどこで使っても、物に埋まらず外に出ない'; blinkAgain = '同じ体で、2秒たつまではブリンクできず、過ぎればまたできる'; blinkSteps = '更新の間隔が変わっても、ブリンクの距離と終わり方は同じ'; blinkBlocks = '内側の壁や塔や木箱もブリンクで抜けない'; blinkWall = 'ブリンクで壁を抜けない'
    falloff = '遠いほど威力が下がる'; scoped = 'スコープの一発は残弾の威力を合わせ、弾を使い切る'
    headMatches = '見た目の頭と頭の当たり判定が、どの姿勢でも合う'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $rules.$k $(if ($k -eq 'blinkOnce') { "最高点=$($rules.blinkTop)m" }) }

  Write-Host '--- サーチの決まり ---'
  $scan = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { SCAN } = await import('./js/core/scan.js');
  const { parseGuestMessage } = await import('./js/core/protocol.js');
  const out = {}, keys = (o) => Object.keys(o).sort().join();
  // 使う人は原点。12m先の人、ちょうど届く距離のボット、わずかに届かない人、倒れている人、真上の遠い人
  const setup = () => {
    const w = new World({ random: () => 0.5 }), me = w.add('me'), near = w.add('near'), edge = w.add('edge', { bot: true });
    const far = w.add('far'), dead = w.add('dead'), above = w.add('above');
    const put = (p, x, y, z) => Object.assign(p, { x, y, z });
    put(me, 0, 0, 0); put(near, 0, 0, 12); put(edge, -SCAN.range, 0, 0); put(far, SCAN.range + 0.01, 0, 0); put(dead, 3, 0, 0); put(above, 0, SCAN.range + 1, 0);
    dead.alive = false; near.crouch = 1;
    w.takeEvents();
    return { w, me, near, edge };
  };
  let { w, me, near, edge } = setup();
  const use = (p, more = {}) => w.scanFrom(p.id, { x: p.x, y: p.y, z: p.z, yaw: 0, pitch: 0, crouch: 0, sliding: false, life: p.life, ...more });
  use(me);
  let events = w.takeEvents(), [result] = events;
  out.range = result.type === 'scan' && result.marks.map((m) => m.id).join() === [near.id, edge.id].join();
  // 使った人への答えに、位置と姿勢のほかは入れない。見られた人への知らせに、誰が見たかを入れない。どちらも宛先は1人
  out.secret = events.every((e) => e.only) && result.only === me.id && keys(result.marks[0]) === 'crouch,id,life,x,y,z'
    && JSON.stringify(events.slice(1)) === JSON.stringify([{ type: 'scanned', only: near.id }]);
  near.z = 5; out.frozen = result.marks[0].z === 12 && result.marks[0].crouch === 1;
  // 待ち時間。すぐには使えず、位置も渡さない。使った時点から数える。倒されて復活しても戻らない
  const wait = (seconds) => { w.time += seconds; };
  use(me); events = w.takeEvents();
  const refused = events.length === 1 && events[0].marks === null && events[0].wait === SCAN.interval;
  wait(SCAN.interval - 0.1); w.spawn(me); use(me); events = w.takeEvents();
  const still = events.length === 1 && events[0].marks === null && Math.abs(events[0].wait - 0.1) < 1e-6;
  wait(0.11); use(me); out.interval = refused && still && w.takeEvents()[0].marks !== null;
  ({ w, me } = setup());
  use(me, { life: me.life - 1, x: 9 }); me.alive = false; use(me, { x: 9 }); use({ ...me, id: 999 });
  const pose = { x: 1, y: 0, z: 1, yaw: 0, pitch: 0, crouch: 0, sliding: false, life: 1 };
  out.dead = w.takeEvents().length === 0 && me.x === 0 && [{ x: 999 }, { z: NaN }, { life: '1' }, { life: undefined }].every((bad) => parseGuestMessage({ type: 'scan', ...pose, ...bad }) === null)
    && parseGuestMessage({ type: 'scan', ...pose, wait: 0 }).type === 'scan'
    && keys(parseGuestMessage({ type: 'scan', ...pose, wait: 0 })) === keys(parseGuestMessage({ type: 'state', ...pose })); // 姿勢の項目は位置の知らせと同じで、余計な項目は残らない
  // 位置の知らせより先に使っても、使った位置から25mで決める。境目を内へも外へも越える。[知らせてある位置, 使った位置, 見つかるか]
  out.moved = [[-0.4, 0, true], [0, -0.4, false]].every(([told, now, found]) => {
    w = new World({ random: () => 0.5 }); const user = w.add('user'), other = w.add('other');
    Object.assign(user, { x: told, y: 0, z: 0 }); Object.assign(other, { x: SCAN.range, y: 0, z: 0 }); w.takeEvents();
    use(user, { x: now });
    const list = w.takeEvents();
    return list[0].marks.length === (found ? 1 : 0) && list.length === (found ? 2 : 1);
  });
  // 版。同じ番号を選んでも、地形か機能が違えば違う版になる。単独の番号(3〜6)とも重ならない
  const { VERSION, PROTOCOL, versionOf } = await import('./js/core/protocol.js');
  const { BOXES } = await import('./js/core/map.js');
  const higher = BOXES.map((b, i) => (i === 5 ? { ...b, max: [b.max[0], b.max[1] + 0.45, b.max[2]] } : b));
  // 地形・番号・機能を1つずつだけ変えて比べる。2つ以上変えると、片方が版に入っていなくても気づけない
  const now = ['scan', 'hitfrom', 'guard'], versions = [VERSION, versionOf(PROTOCOL, now, higher), versionOf(PROTOCOL + 1, now, BOXES), versionOf(PROTOCOL, ['scan', 'guard'], BOXES), versionOf(PROTOCOL, ['scan', 'hitfrom'], BOXES), versionOf(PROTOCOL, ['scan'], BOXES), versionOf(PROTOCOL, [], BOXES), 3, 4, 5, 6];
  out.version = new Set(versions).size === versions.length && VERSION === versionOf(PROTOCOL, now, BOXES.map((b) => ({ ...b })));
  // 壁の向こうの影が、実際に描いた画素に出る。消すと元の絵に戻る。マップに左右されないよう、上空に壁を1枚置いて試す
  const { Scene } = await import('./js/view/scene.js');
  const screen = { min: [-5, 95, -5], max: [5, 110, -4], color: 0x46536e };
  BOXES.push(screen);
  const view = new Scene(document.createElement('canvas'));
  BOXES.splice(BOXES.indexOf(screen), 1);
  const shot = (marks, opacity) => {
    view.setMarks(marks, opacity);
    view.render([0, 101, 0], 0, 0, 1 / 60, { showGun: false });
    const gl = view.renderer.getContext(), px = new Uint8Array(4);
    gl.readPixels(gl.drawingBufferWidth >> 1, gl.drawingBufferHeight >> 1, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px);
    return [...px];
  };
  const mark = { id: 1, life: 1, x: 0, y: 100, z: -12, crouch: 0 };
  const plain = shot([]), seen = shot([mark], 1), faded = shot([mark], 0), gone = shot([]);
  out.through = seen[0] - plain[0] > 30 && faded.join() === plain.join() && gone.join() === plain.join();
  view.clear(); view.renderer.dispose();
  return out;
})()
'@
  $labels = [ordered]@{ range = '25m以内で生きている相手だけを、向きと高さに関係なく見つける'; secret = '結果は使った人だけに、見られた知らせは見られた人だけに届き、余計な情報を含まない'
    frozen = '見せる位置は押した瞬間のまま動かない'; interval = '12秒たつまで使えず、位置も渡さない。復活しても待ち時間は戻らない'
    moved = '動いた直後でも、使った位置から25mで決める(境目を内へも外へも)'; version = '番号が同じでも、地形か機能が違えば違う版になる'
    dead = '倒れている間・復活前・おかしな知らせのサーチは捨てる'; through = '影が壁の向こうでも描かれ、時間が過ぎると消える' }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $scan.$k }

  Write-Host '--- 撃たれた向き ---'
  $hurt = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { HurtFrom } = await import('./js/view/hurtfrom.js');
  const out = {}, near = (a, b, by = 0.01) => Math.abs(Math.atan2(Math.sin(a - b), Math.cos(a - b))) < by;
  // 知らせに載る位置: 親が知る位置が古くても撃った位置になり、撃った後に動いても変わらない。ボットの弾も同じ
  {
    const w = new World({ random: () => 0.5 }), a = w.add('a'), b = w.add('b');
    Object.assign(a, { x: -15, y: 0, z: 0 }); Object.assign(b, { x: 5, y: 0, z: -18 }); w.update(0.2); w.takeEvents();
    w.shootFrom(a.id, { x: -5, y: 0, z: -18, yaw: -Math.PI / 2, pitch: Math.atan2(-0.4, 10), crouch: 1, sliding: false, life: a.life, viewTime: w.time });
    a.x = 12;
    const hit = w.takeEvents().find((e) => e.type === 'hit');
    out.fired = hit?.target === b.id && hit.from.join() === '-5,1.1,-18';
    let seed = 7; const v = new World({ random: () => (seed = (seed * 16807) % 2147483647) / 2147483647 }), p = v.add('p'), bot = v.add('bot', { bot: true }), events = [];
    Object.assign(p, { x: 5, y: 0, z: -18 }); Object.assign(bot, { x: -5, y: 0, z: -18 });
    for (let i = 0; i < 1200 && p.alive; i++) { v.update(1 / 60); events.push(...v.takeEvents()); }
    const hits = events.filter((e) => e.type === 'hit');
    out.bot = hits.length > 1 && hits.every((h) => events[events.indexOf(h) - 1].type === 'shot' && events[events.indexOf(h) - 1].from.join() === h.from.join());
  }
  // 画面に出た弧の向き。0 = 上、時計回り
  const hud = document.querySelector('#hud'), root = document.querySelector('#hurtFrom'), marks = new HurtFrom(root);
  hud.hidden = false;
  const look = (i = 0) => { const r = root.querySelectorAll('path.main')[i].getBoundingClientRect(); return Math.atan2(r.x + r.width / 2 - innerWidth / 2, innerHeight / 2 - r.y - r.height / 2); };
  const eye = [3, 1.6, -4], ways = [[[3, 1.6, -14], 0], [[13, 1.6, -4], Math.PI / 2], [[3, 1.6, 6], Math.PI], [[-7, 1.6, -4], -Math.PI / 2]]; // yaw 0 は -z を向く
  out.ways = ways.every(([from, angle]) => { marks.clear(); marks.add(1, from, 25); marks.update(eye, 0, 0); return near(look(), angle); });
  // 左へ90度向くと、正面にあった弧は右へ回る。自分が動いても、撃たれた場所を指し続ける
  marks.clear(); marks.add(1, ways[0][0], 25);
  out.follow = [0, 0.5, Math.PI / 2, Math.PI, -Math.PI / 2, 20].every((yaw) => { marks.update(eye, yaw, 0); return near(look(), yaw); });
  marks.update([13, 1.6, -14], 0, 0); out.follow &&= near(look(), -Math.PI / 2);
  // 4人から同時に撃たれたら4つ。同じ人に続けて撃たれたら1つのまま、新しい位置へ移る
  marks.clear(); ways.forEach(([from], i) => marks.add(i, from, 25)); marks.update(eye, 0, 0);
  out.many = root.children.length === 4 && ways.every(([, angle], i) => near(look(i), angle));
  const css = (i) => { const el = root.children[i]; return [Number(el.style.opacity), parseFloat(getComputedStyle(el.querySelector('path.main')).strokeWidth)]; };
  const one = css(0); marks.add(0, ways[2][0], 25); marks.update(eye, 0, 0); const two = css(0);
  out.many &&= root.children.length === 4 && near(look(0), Math.PI) && two[0] > one[0] && two[1] > one[1];
  // 強いほど濃く・太く・長い
  const lasts = (amount) => { marks.clear(); marks.add(1, ways[0][0], amount); marks.update(eye, 0, 0); const [opacity, width] = css(0); let time = 0; while (root.children.length && time < 10) { marks.update(eye, 0, 0.05); time += 0.05; } return [opacity, width, time]; };
  const power = [10, 25, 50, 300].map(lasts);
  out.power = power.every((p, i) => i === 0 || p.every((v, k) => v > power[i - 1][k])) && power[0][0] >= 0.5 && power[0][2] >= 1 && power[3][2] < 2.2;
  // 上下の差は、足した細い弧の内外で分かる
  const side = (y) => { marks.clear(); marks.add(1, [3, y, -14], 25); marks.update(eye, 0, 0); return ['above', 'below'].filter((k) => getComputedStyle(root.querySelector('path.' + k)).visibility === 'visible').join(); };
  out.height = side(4.9) === 'above' && side(1.6) === '' && side(-1.7) === 'below';
  // 真上・真下(水平の差がほぼない)では、どちらを向いても同じ輪を出し、上下だけを伝える。撃たれた場所を通り過ぎる間も同じ
  const seen = () => [...root.firstChild.children].filter((el) => { const c = getComputedStyle(el); return c.display !== 'none' && c.visibility === 'visible'; }).map((el) => `${el.tagName}.${el.getAttribute('class')}`).join();
  const ring = (at, from, want) => { marks.clear(); marks.add(1, from, 25); return [0, Math.PI / 2, Math.PI, 5].every((yaw) => { marks.update(at, yaw, 0); return seen() === want && getComputedStyle(root.firstChild).transform === 'none'; }); };
  out.overhead = ring([0, 0, 0], [0, 4, 0], 'circle.main,circle.above') && ring([0, 4, 0], [0.3, 0, 0.3], 'circle.main,circle.below') && ring([0, 1.6, 0], [0, 1.6, 0], 'circle.main');
  marks.update([0, 1.6, 0.6], 0, 0); out.overhead &&= seen() === 'path.main' && near(look(), 0); // 少し離れれば、また向きを指す
  marks.clear(); hud.hidden = true;
  return out;
})()
'@
  $labels = [ordered]@{ fired = 'ダメージの知らせに、撃った時点の位置が載る'; bot = 'ボットの弾のダメージにも、撃った位置が載る'; ways = '前・右・後ろ・左から撃たれると、弧がその向きに出る'
    follow = '自分が向きや場所を変えると、弧が撃たれた場所を指し続ける'; many = '複数の相手から撃たれるとそれぞれの向きに出て、同じ相手の分は1つにまとまる'
    power = 'ダメージが大きいほど、濃く・太く・長く出る'; height = '高い所と低い所から撃たれたことが、弧の形で分かる'; overhead = '真上や真下から撃たれると、向きを指さずに輪で上下だけを伝える' }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $hurt.$k }
  # 低い窓でも、サーチの知らせ2行と、正面の高い所からの弧が重ならない。弧の枠(線の太さを含む)の上端と比べる
  $rows = foreach ($height in 360, 400, 450, 480, 720, 1080) {
    Send-Cdp $a 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = $height; deviceScaleFactor = 1; mobile = $false } | Out-Null
    Wait-Frame $a
    Invoke-Js $a @'
(async () => {
  const { HurtFrom } = await import('./js/view/hurtfrom.js'), $ = (id) => document.getElementById(id), marks = new HurtFrom($('hurtFrom'));
  $('hud').hidden = $('seen').hidden = $('found').hidden = false;
  $('seen').textContent = '位置を見られました'; $('found').textContent = '3人見つけました(近いのは後ろ 25m)';
  marks.add(1, [0, 4.9, -10], 300); marks.update([0, 1.6, 0], 0, 0);
  const found = $('found').getBoundingClientRect(), seen = $('seen').getBoundingClientRect(), box = $('hurtFrom').firstChild.getBoundingClientRect(), arc = $('hurtFrom').querySelector('path.above').getBoundingClientRect();
  const row = { size: innerHeight, gap: Math.round((box.top - found.bottom) * 10) / 10, half: Math.round(box.height / 2), ok: seen.height > 0 && seen.bottom <= found.top + 0.01 && found.bottom <= box.top && arc.height > 0 && box.top <= arc.top };
  marks.clear(); $('hud').hidden = $('seen').hidden = $('found').hidden = true;
  return row;
})()
'@
  }
  Send-Cdp $a 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = 720; deviceScaleFactor = 1; mobile = $false } | Out-Null
  Assert-That '低い窓でも、サーチの知らせ2行と正面の弧が重ならない' (@($rows).Count -eq 6 -and -not @($rows | Where-Object { -not $_.ok })) (($rows | ForEach-Object { "$($_.size)px:間$($_.gap) 半径$($_.half)" }) -join ' / ')

  Write-Host '--- 復活後の無敵 ---'
  $guard = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { RULES } = await import('./js/core/rules.js');
  const { parseGuestMessage } = await import('./js/core/protocol.js');
  const { Scene } = await import('./js/view/scene.js');
  const { Hud } = await import('./js/view/hud.js');
  const out = {}, level = { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 10) };
  // a が b を倒し、復活した b を a の10m先に置いたところから始める
  const setup = () => {
    const w = new World({ random: () => 0.5 }), a = w.add('a'), b = w.add('b');
    const first = w.guardLeft(a) === 0 && w.guardLeft(b) === 0;
    Object.assign(a, { x: -5, y: 0, z: -18 });
    w.damage(a, b, false, 100);
    while (!b.alive) w.update(1 / 60);
    Object.assign(b, { x: 5, y: 0, z: -18 });
    w.history = []; w.takeEvents(); // 出現した場所の記録が残っていると、そこに戻して判定される
    return { w, a, b, first };
  };
  const pass = (w, seconds) => { for (let i = 0; i < Math.round(seconds * 60); i++) w.update(1 / 60); };
  const pose = (p) => ({ x: p.x, y: p.y, z: p.z, yaw: 0, pitch: 1, crouch: 0, sliding: false, life: p.life });
  const shown = (w, p) => w.snapshot().players.find((q) => q.id === p.id).guard;
  let { w, a, b, first } = setup();
  out.first = first && RULES.guardTime === 5 && shown(w, b) === 5 && shown(w, a) === 0;
  w.fire(a.id, level); w.update(0.2); w.fire(a.id, { ...level, scoped: true });
  const list = w.takeEvents();
  out.safe = b.hp === 100 && b.alive && a.kills === 1 && list.length === 2 && list.every((e) => e.type === 'shot' && Math.abs(e.to[0] - 5) < 1);
  // 5秒の境目。直前は当たらず、過ぎれば当たる
  ({ w, a, b } = setup());
  pass(w, 4.9); w.fire(a.id, level); const before = b.hp === 100 && shown(w, b) > 0;
  pass(w, 0.2); w.fire(a.id, level); out.expire = before && b.hp === 75 && shown(w, b) === 0;
  // いつ倒されても、残りはちょうど5から始まり、復活から299回目の更新までは防ぎ、300回目では当たる。時刻は足し算でずれるので、倒す時をずらして試す
  const { Hud: Face } = await import('./js/view/hud.js'), face = new Face(), wrong = [], late = [];
  for (let frames = 0; frames <= 240; frames++) {
    w = new World({ random: () => 0.5 }); a = w.add('a'); b = w.add('b');
    for (let i = 0; i < frames; i++) w.update(1 / 60);
    w.damage(a, b, false, 100);
    const wait = w.snapshot().players[1].respawnIn;
    face.update({ id: 1, hp: 0, alive: false, guard: 0, respawnIn: wait }, { ammo: 12, reloading: false }, [], 0, { scoped: false, blinkWait: 0 });
    const notice = document.getElementById('respawnIn').textContent;
    if (Math.abs(wait - 3) > 1e-6 || wait > 3 || notice !== '3秒後に復活します。') late.push(`${frames}回目: ${wait} ${notice}`);
    while (!b.alive) w.update(1 / 60);
    const start = shown(w, b);
    face.update({ id: 1, hp: 100, alive: true, guard: start }, { ammo: 12, reloading: false }, [], 0, { scoped: false, blinkWait: 0 });
    const text = document.getElementById('guardLeft').textContent;
    for (let i = 0; i < 299; i++) w.update(1 / 60);
    w.damage(a, b, false, 25); const last = b.hp;
    w.update(1 / 60); w.damage(a, b, false, 25);
    if (Math.abs(start - 5) > 1e-6 || start > 5 || text !== '無敵 5' || last !== 100 || b.hp !== 75 || shown(w, b) !== 0) wrong.push(`${frames}回目: ${start} ${text} ${last} ${b.hp}`);
  }
  out.wait = late.length === 0; out.waitNote = `${late.length}通りが違う ${late.slice(0, 2).join(' / ')}`;
  out.exact = wrong.length === 0; out.exactNote = `${wrong.length}通りが違う ${wrong.slice(0, 2).join(' / ')}`;
  // クリックの知らせで終わる。前の命の知らせでは終わらない
  ({ w, a, b } = setup());
  w.dropGuard(b.id, b.life - 1); const kept = w.guardLeft(b) === 5;
  w.dropGuard(b.id, b.life); w.fire(a.id, level); out.click = kept && b.hp === 75;
  // クリックの知らせを送らない参加者も、撃てば終わる。弾がなくて撃てなくても終わる
  out.shoot = [12, 0].every((ammo) => {
    ({ w, a, b } = setup()); b.weapon.ammo = ammo;
    w.shootFrom(b.id, { ...pose(b), life: b.life - 1, viewTime: w.time, scoped: false }); const old = w.guardLeft(b) === 5;
    w.shootFrom(b.id, { ...pose(b), viewTime: w.time, scoped: false }); return old && w.guardLeft(b) === 0;
  });
  ({ w, a, b } = setup());
  w.move(b.id, pose(b)); b.weapon.ammo = 1; w.reload(b.id, b.life); w.scanFrom(b.id, pose(b)); out.others = w.guardLeft(b) === 5;
  // ボットも復活後は無敵で、自分から撃つと終わる
  let seed = 7; w = new World({ random: () => (seed = (seed * 16807) % 2147483647) / 2147483647 });
  const p = w.add('p'), bot = w.add('bot', { bot: true });
  w.damage(p, bot, false, 100); while (!bot.alive) w.update(1 / 60);
  Object.assign(p, { x: -5, y: 0, z: -18 }); Object.assign(bot, { x: 5, y: 0, z: -18 }); w.history = []; w.takeEvents();
  w.fire(p.id, level); const botSafe = bot.hp === 100 && w.guardLeft(bot) === 5 && Math.abs(w.takeEvents()[0].to[0] - 5) < 1;
  let ended = null;
  for (let i = 0; i < 290 && ended === null; i++) { w.update(1 / 60); if (w.takeEvents().some((e) => e.type === 'shot' && e.by === bot.id)) ended = w.guardLeft(bot); else if (w.guardLeft(bot) === 0) ended = -1; }
  out.bot = botSafe && ended === 0;
  out.message = parseGuestMessage({ type: 'unguard', life: 2, x: 1 }) && Object.keys(parseGuestMessage({ type: 'unguard', life: 2, x: 1 })).join() === 'type,life'
    && [undefined, '2', 1.5].every((life) => parseGuestMessage({ type: 'unguard', life }) === null);
  // 見た目: 体のすべての部品が半透明になって光り、終わると元に戻る
  const view = new Scene(document.createElement('canvas')), body = { id: 1, name: 'a', color: 0x123456, alive: true, x: 0, y: 0, z: 0, yaw: 0, pitch: 0, crouch: 0, sliding: false };
  const look = (guard) => { view.setPlayers([{ ...body, guard }], 0); const all = []; view.avatars.get(1).traverse((o) => { if (o.material?.emissive) all.push(o.material); }); return all; };
  const plain = (m) => !m.transparent && m.opacity === 1 && m.emissive.getHex() === 0;
  const off = look(0).every(plain), on = look(3).every((m) => m.transparent && m.opacity < 0.7 && m.opacity > 0.3 && m.emissive.getHex() !== 0);
  out.look = look(0).length >= 6 && off && on && look(0).every(plain);
  view.clear(); view.renderer.dispose();
  // 自分の画面: 残り秒数が照準に重ならない所に出て、終わると消える
  const hud = new Hud(), el = (id) => document.getElementById(id), menu = el('hud').hidden; el('hud').hidden = false;
  const self = (guard) => hud.update({ id: 1, hp: 100, alive: true, guard }, { ammo: 12, reloading: false }, [], 0, { scoped: false, blinkWait: 0 });
  self(3.2); const text = el('guardLeft').getBoundingClientRect();
  out.hud = !el('guard').hidden && el('guardLeft').textContent === '無敵 4' && text.height > 0 && text.top > el('crosshair').getBoundingClientRect().bottom + 10 && text.bottom < el('kills').getBoundingClientRect().top;
  self(0); out.hud &&= el('guard').hidden; el('hud').hidden = menu; hud.reset();
  return out;
})()
'@
  $labels = [ordered]@{ first = '復活すると5秒の無敵になり、最初の出現ではならない'; safe = '無敵の間は、撃たれてもスコープの一発でも体力が減らず倒れない'; expire = '5秒たつまでは当たらず、過ぎると当たる'; wait = 'いつ倒されても、復活までの表示は「3秒後」から始まる'; exact = 'いつ復活しても、残りは5から始まり、ちょうど5秒で終わる'
    click = 'クリックの知らせで無敵が終わり、前の命の知らせでは終わらない'; shoot = 'クリックの知らせを送らずに撃っても、無敵は終わる'; others = '移動・リロード・サーチでは終わらない'
    bot = 'ボットも復活後は無敵で、自分から撃つと終わる'; message = 'おかしなクリックの知らせは捨てる'; look = '無敵の相手は体が半透明に光り、終わると元に戻る'; hud = '自分の無敵の残り秒数が照準の下に出て、照準と撃破の名前に重ならず、終わると消える' }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $guard.$k $(if ($k -in 'exact', 'wait') { $guard."${k}Note" }) }

  }
  if ($Part -eq 'height') {
  Write-Host '--- 高低差のあるマップ ---'
  Open-Game $a
  $rules = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { BOXES, SPAWNS, WAYPOINTS } = await import('./js/core/map.js');
  const { eyeHeight, fits, heights } = await import('./js/core/physics.js');
  const { parseGuestMessage } = await import('./js/core/protocol.js');
  const { stepPlayer, newMotion } = await import('./js/core/movement.js');
  const { findPath } = await import('./js/core/nav.js');
  const out = { notes: {} }, note = (k, v) => { out.notes[k] = v; };
  const randomFrom = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const EAST = -Math.PI / 2, WEST = Math.PI / 2, NORTH = 0, SOUTH = Math.PI, ROOF = 3.3; // ROOF は2階・橋・離れの上。いちばん高い屋上はその倍。 進む向き +x -x -z +z
  const at = (x, y, z) => ({ x, y, z, ...newMotion() });
  const run = (m, seconds, keys, each) => {
    for (let i = 0; i < Math.round(seconds * 60); i++) {
      stepPlayer(m, { forward: 1, side: 0, yaw: 0, jump: false, sprint: false, crouch: false, ...keys }, 1 / 60);
      each?.(m, i);
    }
    return m;
  };
  const near = (a, b, e = 0.05) => Math.abs(a - b) < e;

  // 西の階段(x -10〜-8、z 11 から 5 へ上る)。どの速さでも足が離れず、遅くもならない
  out.stairs = true;
  for (const [keys, speed] of [[{}, 6], [{ sprint: true }, 9], [{ crouch: true }, 3]]) {
    const m = at(-9, 0, 12); let grounded = true, count = 0; const each = () => { grounded &&= m.onGround; count++; };
    run(m, 8 / speed, { yaw: NORTH, ...keys }, each); const up = near(m.y, ROOF, 0.01) && near(12 - m.z, count / 60 * speed, 0.01);
    const z = m.z; count = 0; run(m, 8 / speed, { yaw: SOUTH, ...keys }, each);
    if (!up || !grounded || m.y !== 0 || !near(m.z - z, count / 60 * speed, 0.01)) { out.stairs = false; note('stairs', [speed, up, grounded, m.y, m.z]); }
  }
  const slideOn = (z, yaw, y) => {
    const m = at(-9, y, z); run(m, 0.2, { yaw, sprint: true });
    let slid = 0, air = 0; run(m, 0.5, { yaw, sprint: true, crouch: true }, (m) => { slid += m.sliding; air += !m.onGround; });
    return slid >= 29 && air === 0 && !near(m.y, y, 1);
  };
  out.stairSlide = slideOn(12.5, NORTH, 0) && slideOn(3.5, SOUTH, ROOF);
  let m = run(at(-9, 0, 11.5), 0.5, { yaw: NORTH }); const y0 = m.y; run(m, 0.15, { forward: 0, jump: true }); const flew = m.y > y0 + 0.6 && !m.onGround;
  run(m, 0.8, { forward: 0 }); out.stairJump = flew && m.onGround && near(m.y, y0, 0.01) && y0 > 1;
  m = run(at(-6.5, 0, 7.5), 0.5, { yaw: WEST }); const side = near(m.x, -7.6) && m.y === 0;
  m = run(at(-9, 0, 11.5), 0.6, { yaw: NORTH }); const high = m.y; run(m, 1, { yaw: EAST }); out.stairSide = side && high > 1 && m.y === 0 && m.onGround && m.x > -7.6;
  const low = { min: [-11, 3.1, 6.5], max: [-7, 3.6, 8] }; BOXES.push(low); // 階段の途中で頭がつかえる
  m = run(at(-9, 0, 12), 2, { yaw: NORTH }); out.stairRoof = m.z > 8 && m.z < 10 && m.onGround && fits(m, 0);
  BOXES.splice(BOXES.indexOf(low), 1);

  // 低い通路は立っては入れず、しゃがみか滑りで通る。木箱から通路の上へ跳び乗れる
  m = run(at(-6.5, 0, -10), 1, { yaw: EAST }); const shut = near(m.x, -4.4); run(m, 4, { yaw: EAST, crouch: true }); const crept = m.x > 4.5;
  m = run(at(-6.5, 0, -10), 0.15, { yaw: EAST, sprint: true }); let slid = false; run(m, 0.8, { yaw: EAST, sprint: true, crouch: true }, (m) => { slid ||= m.sliding && m.x > -2; });
  out.tunnel = shut && crept && slid;
  m = run(at(0, 0, -5.5), 0.6, { yaw: NORTH }); const stopped = near(m.z, -6.6) && m.y === 0;
  run(m, 0.35, { yaw: NORTH, jump: true }); run(m, 0.5, { forward: 0 }); const first = near(m.y, 0.9);
  run(m, 0.35, { yaw: NORTH, jump: true }); run(m, 0.5, { forward: 0 }); out.crates = stopped && first && near(m.y, 1.7);
  m = run(at(-9.5, ROOF, 0), 3.2, { yaw: EAST }); const crossed = m.x > 8.5 && near(m.y, ROOF, 0.01);
  m = run(at(-6, 0, -1.8), 2, { yaw: EAST }); out.bridge = crossed && m.x > 5 && m.y === 0;

  // でたらめに動き続けても、どこにもめり込まず、瞬間移動しない
  {
    const random = randomFrom(11), starts = [...SPAWNS.map(([x, z]) => [x, z, 0]), ...WAYPOINTS]; let inside = 0, leaps = 0, highest = 0, upstairs = 0, steps = 0;
    for (let k = 0; k < 40; k++) {
      const [x, z, y] = starts[Math.floor(random() * starts.length)], m = at(x, y, z); let last = { ...m };
      for (let i = 0; i < 60; i++) {
        const keys = { yaw: random() * 7, forward: random() < 0.9 ? 1 : -1, side: Math.floor(random() * 3) - 1, jump: random() < 0.5, sprint: random() < 0.6, crouch: random() < 0.3 };
        run(m, 1, keys, () => {
          steps++;
          if (!fits(m, m.crouch) || !(m.y >= 0)) inside++;
          if (Math.hypot(m.x - last.x, m.z - last.z) > 0.42 || Math.abs(m.y - last.y) > 0.5) leaps++;
          highest = Math.max(highest, m.y); if (m.onGround && m.y > 3) upstairs++;
          last = { ...m };
        });
      }
    }
    out.fuzz = inside === 0 && leaps === 0 && highest > ROOF * 2 && upstairs > 500; note('でたらめ', { steps, inside, leaps, highest, upstairs });
  }

  // 射撃。屋上と地面の間で当たり、床はさえぎる。高さも、撃った人に見えていた時点で判定する
  const duel = (from, to) => {
    const w = new World({ random: () => 0.5 }), a = w.add('a'), b = w.add('b');
    Object.assign(a, from); Object.assign(b, to); w.update(0.2);
    return { w, a, b, aim: (y) => ({ yaw: Math.atan2(-(b.x - a.x), -(b.z - a.z)), pitch: Math.atan2(y - (a.y + 1.6), Math.hypot(b.x - a.x, b.z - a.z)) }) };
  };
  const hits = (from, to) => { const { w, a, b, aim } = duel(from, to); w.fire(a.id, aim(b.y + 0.9)); return b.hp < 100; };
  const roofEdge = { x: -9, y: ROOF, z: 3.5 }, yard = { x: -9, y: 0, z: 15 };
  out.shootFloors = hits(roofEdge, yard) && hits(yard, roofEdge) && !hits({ x: -10, y: ROOF, z: 0 }, { x: -11, y: 0, z: -2 }) && !hits({ x: -4, y: ROOF, z: 0 }, { x: -4, y: 0, z: 3 });
  // いちばん高い屋上(6.6m)の縁と、その上の箱(8.4m)。低い壁に隠れない胸の高さを狙う
  const TOP = ROOF * 2, roofTop = { x: -9, y: TOP, z: 4.3 }, summit = { x: -11.2, y: 8.4, z: 0 }, far = { x: -9, y: 0, z: 18 };
  const chest = (from, to) => { const { w, a, b, aim } = duel(from, to); w.fire(a.id, aim(b.y + 1.3)); return b.hp < 100; };
  out.shootRoof = [roofTop, summit].every((high) => fits({ ...high }, 0) && chest(high, far) && chest(far, high)) && !chest({ x: -10, y: TOP, z: 2.5 }, { x: -10.5, y: ROOF, z: 0 }) && !chest({ x: -10.5, y: ROOF, z: 0 }, { x: -10, y: TOP, z: 2.5 });
  const r = duel({ x: -5, y: 0, z: -18 }, { x: 5, y: 1, z: -18 }), then = r.w.time, high2 = r.aim(1.9);
  r.b.y = 0; r.w.update(0.2); r.w.fire(r.a.id, { ...high2, viewTime: then }); out.rewindHeight = r.b.hp < 100;

  // 階段の上り下りの途中、どの瞬間に撃っても、視点の中央に見えている頭に当たる。画面から届く知らせと同じ形で渡す
  {
    let shots = 0, missed = 0, largest = 0, outside = 0;
    for (const [z, yaw, y] of [[11.8, NORTH, 0], [4.2, SOUTH, ROOF]]) for (const keys of [{}, { sprint: true }, { crouch: true }]) {
      run(at(-9, y, z), 2.2, { yaw, ...keys }, (m) => {
        if (m.z > 4.4 && m.z < 5.2) return; // 2階の出入り口をくぐる間は、横が壁なので相手を置けない
        const w = new World({ random: () => 0.5 }), a = w.add('a'), b = w.add('b'), eye = eyeHeight(m);
        if (eye > m.y + heights(m.crouch).top || eye < m.y) outside++;
        largest = Math.max(largest, Math.abs(m.stepOffset));
        // 頭の中心がちょうど視点と同じ高さに来る相手を、真西の木箱より手前に置く。頭の高さは0.5なので、0.33 ずれれば外れる
        Object.assign(b, { x: -11, y: eye - 1.65, z: m.z }); w.update(0.2);
        const shot = parseGuestMessage({ type: 'fire', x: m.x, y: m.y, z: m.z, yaw: WEST, pitch: 0, crouch: m.crouch, sliding: m.sliding, stepOffset: m.stepOffset, life: a.life, viewTime: w.time, scoped: false });
        w.shootFrom(a.id, shot); shots++; if (!w.takeEvents().some((e) => e.type === 'hit' && e.head)) missed++;
      });
    }
    const bad = parseGuestMessage({ type: 'state', x: 0, y: 0, z: 0, yaw: 0, pitch: 0, crouch: 0, sliding: false, life: 1, stepOffset: 5 }) === null;
    out.stairAim = missed === 0 && outside === 0 && largest > 0.3 && bad; note('階段での照準', { shots, missed, largest: largest.toFixed(2), outside });
  }

  // 道。どの出現地点・巡回地点の間も行き来できる
  const points = [...SPAWNS, ...WAYPOINTS].map(([x, z, y = 0]) => ({ x, y, z }));
  const t0 = performance.now(); findPath(points[0], points[1]); const built = performance.now() - t0; out.buildTime = built < 2000; note('道を作る時間(ms)', Math.round(built)); // 始まるときに固まらない。混んだ PC での余裕をみる
  const t1 = performance.now(), broken = []; let n = 0;
  for (const p of points) for (const q of points) {
    const end = findPath(p, q)?.at(-1); n++;
    if (!end || Math.hypot(end.x - q.x, end.z - q.z) > 1 || Math.abs(end.y - q.y) > 0.3) broken.push([p, q]);
  }
  note('道を1本引く時間(ms)', ((performance.now() - t1) / n).toFixed(2));
  out.paths = broken.length === 0; note('道', { n, broken: broken.slice(0, 3) });

  return out;
})()
'@
  Write-Host "  実測: $($rules.notes | ConvertTo-Json -Depth 6 -Compress)"
  $labels = [ordered]@{
    stairs = '階段を歩き・ダッシュ・しゃがみで、足を離さず同じ速さで上り下りできる'
    stairSlide = '階段の上りでも下りでも滑れる'
    stairJump = '階段の途中で跳んで着地する'
    stairSide = '階段の横は壁になり、上からは横へ飛び降りられる'
    stairRoof = '階段の途中で頭がつかえたら、その場で止まる'
    tunnel = '低い通路は、しゃがみか滑りでだけ通れる'
    crates = '木箱から通路の上へ跳び継げる'
    bridge = '橋を渡れ、下もくぐれる'
    fuzz = 'でたらめに動いてもめり込まず、瞬間移動しない'
    shootRoof = 'いちばん高い屋上(6.6m)とその箱の上(8.4m)から地面と撃ち合え、屋上の床はさえぎる'
    shootFloors = '2階と地面の間で撃ち合え、床はさえぎる'
    rewindHeight = '高さも撃った人に見えていた時点で判定する'
    paths = 'ボットの道がすべての地点の間でつながる'
    buildTime = 'ボットの道を2秒以内に作れる'
    stairAim = '階段の途中のどの瞬間に撃っても、照準の中央の頭に当たる'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $rules.$k }

  }
  if ($Part -eq 'chase') {
  Write-Host '--- ボットの追跡と巡回 ---'
  Open-Game $a
  $bots = Invoke-Js $a @'
(async () => {
  const begun = performance.now();
  const { World } = await import('./js/core/world.js');
  const { fits } = await import('./js/core/physics.js');
  const { findPath } = await import('./js/core/nav.js');
  const out = { notes: {} }, note = (k, v) => { out.notes[k] = v; };
  const randomFrom = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const ROOF = 3.3, TOP = ROOF * 2; // ROOF は2階・橋・離れの上、TOP はいちばん高い屋上
  const roofEdge = { x: -9, y: ROOF, z: 3.5 }, yard = { x: -9, y: 0, z: 15 };
  const roofTop = { x: -9, y: TOP, z: 4.3 }, summit = { x: -11.2, y: 8.4, z: 0 }, far = { x: -9, y: 0, z: 18 };

  // 高さの違う相手を追う。相手は倒れないようにしておく
  const chase = (spot, start, seconds) => {
    const w = new World({ random: randomFrom(5) }), p = w.add('p'), bot = w.add('bot', { bot: true });
    Object.assign(p, spot); Object.assign(bot, start); let jumped = 0;
    for (let i = 0; i < seconds * 60; i++) {
      p.hp = 100; const vy = bot.vy; w.update(1 / 60);
      if (bot.vy > 6 && vy < 1) jumped++;
      if (Math.abs(bot.y - spot.y) < 0.2 && bot.onGround && Math.hypot(bot.x - spot.x, bot.z - spot.z) < 4) return { time: +(i / 60).toFixed(1), jumped };
    }
    return null;
  };
  const chases = [[-9, 15], [-4, 14], [-16, 18], [0, 18]].map(([x, z]) => chase(roofEdge, { x, y: 0, z }, 20));
  out.chaseUp = chases.every(Boolean); note('2階まで', chases);
  const roofChases = [[-9, 15], [-4, 14], [-16, 18], [0, 18]].map(([x, z]) => chase(roofTop, { x, y: 0, z }, 90)); // 撃ち合いながら上がるので、長くかかることがある
  out.chaseRoof = roofChases.every(Boolean); note('いちばん高い屋上まで', roofChases);
  out.chaseRoofDown = Boolean(chase({ x: -9, y: 0, z: 14 }, { x: -9, y: TOP, z: 1 }, 20));
  const viaCrate = chase({ x: 3, y: 1.7, z: -9.3 }, { x: 0, y: 0, z: -4 }, 15); out.chaseCrates = viaCrate?.jumped >= 2; note('木箱の道', viaCrate);
  out.chaseDown = Boolean(chase({ x: -9, y: 0, z: 14 }, { x: -9, y: ROOF, z: 1 }, 15));
  {
    // 立っているときと、跳んでいる途中に見失ったときの両方
    const reached = (bot, spot) => bot.onGround && Math.abs(bot.y - spot.y) < 0.2 && Math.hypot(bot.x - spot.x, bot.z - spot.z) < 1.5; // 真上や真下の階は数えない
    const chaseGone = (spot, from, seeds, seconds) => { const lost = { ground: [0, 0], air: [0, 0] };
    for (let s = 1; s <= seeds; s++) {
      const w = new World({ random: randomFrom(s) }), p = w.add('p'), bot = w.add('bot', { bot: true });
      Object.assign(p, spot); Object.assign(bot, from);
      for (let i = 0; i < 30; i++) w.update(1 / 60);
      if (bot.brain.targetId !== p.id) continue;
      const tally = bot.onGround ? lost.ground : lost.air; w.remove(p.id); tally[1]++;
      for (let i = 0; i < seconds * 60; i++) { w.update(1 / 60); if (reached(bot, spot)) { tally[0]++; break; } }
    }
    return lost; };
    const lost = chaseGone(roofEdge, yard, 240, 15), high = chaseGone(roofTop, far, 60, 25);
    out.chaseLostRoof = high.ground[1] >= 5 && high.ground[0] === high.ground[1] && high.air[0] === high.air[1]; note('屋上で見失った後', high);
    out.chaseLost = lost.ground[1] >= 5 && lost.ground[0] === lost.ground[1]; out.chaseLostAir = lost.air[1] >= 5 && lost.air[0] === lost.air[1]; note('見失った後に着いた回数/試した回数', lost);
  }
  // ボットには登れない所(高さ1.8の木箱の上と、屋上の箱の上)に見える相手がいても、棒立ちにならない
  for (const [name, spot, starts, seeds] of [['unreachable', { x: -13, y: 1.8, z: 14.5 }, [[-18, 0, 18], [-18, 0, 0], [0, 0, 18], [-9, 0, 18]], 60], ['unreachableTop', summit, [[-9, 0, 18], [-9, TOP, 3.5], [-13.5, TOP, -2]], 20]]) {
    let worst = 0, fewest = Infinity;
    for (const [x, y, z] of starts) for (let s = 1; s <= seeds; s++) {
      let shots = 0; const w = new World({ random: randomFrom(s) }), p = w.add('p'), bot = w.add('bot', { bot: true }); let from = { x, z }, idle = 0;
      Object.assign(p, spot); Object.assign(bot, { x, y, z });
      for (let i = 0; i < 1200; i++) {
        p.hp = 100; w.update(1 / 60); shots += w.takeEvents().filter((e) => e.type === 'shot').length;
        if (Math.hypot(bot.x - from.x, bot.z - from.z) > 0.5) { from = { x: bot.x, z: bot.z }; idle = 0; } else worst = Math.max(worst, ++idle / 60);
      }
      fewest = Math.min(fewest, shots);
    }
    const end = findPath({ x: 0, y: 0, z: 18 }, spot).at(-1);
    out[name] = worst < 3 && fewest > 0 && spot.y - end.y > 1 && spot.y - end.y < 2 && Math.hypot(end.x - spot.x, end.z - spot.z) < 4; note(`登れない相手の前(${starts.length * seeds}回、高さ${spot.y})`, { 止まった最長秒: worst.toFixed(2), 最も少ない発砲: fewest });
  }
  // 建物や通路の中でじっとしている相手へ、角で見え隠れしても撃ち続ける
  {
    const fights = [[[-12, 0, 0], [-6, 2]], [[-2, 0, -10], [-18, -18]]].map(([[px, py, pz], [x, z]]) => Array.from({ length: 12 }, (_, s) => {
      const w = new World({ random: randomFrom(101 + s * 37) }), p = w.add('p'), bot = w.add('bot', { bot: true }); let shots = 0, blinks = 0, seen = 0, saw = false;
      Object.assign(p, { x: px, y: py, z: pz, crouch: pz === -10 ? 1 : 0 }); Object.assign(bot, { x, y: 0, z });
      for (let i = 0; i < 1200; i++) {
        p.hp = 100; w.update(1 / 60); shots += w.takeEvents().filter((e) => e.type === 'shot').length;
        const sees = bot.brain.targetId !== null && !bot.brain.hidden; if (saw && !sees) blinks++; saw = sees; seen += sees / 60;
      }
      return { shots, blinks, seen };
    }));
    const all = fights.flat(); note('角での撃ち合い(20秒)', fights.map((f) => ({ 撃った数: f.map((r) => r.shots).join(), 見え隠れ: f.map((r) => r.blinks).join(), 見えた秒: f.map((r) => r.seen.toFixed(0)).join() })));
    out.corner = all.every((r) => r.seen > 0.5 && r.shots >= 1 && r.shots >= (r.seen - 2) * 0.8 && r.blinks < 60); // 見つけてからの反応に2秒の余裕をみる
  }
  // 巡回。めり込まず、立ち止まり続けず、屋上にも建物の中にも行く
  {
    let inside = 0, idle = 0, worst = 0, up = 0, top = 0, indoors = 0, hops = 0, cost = 0;
    for (let s = 1; s <= 4; s++) {
      const w = new World({ random: randomFrom(s * 97) }), bot = w.add('bot', { bot: true }); let from = { ...bot };
      for (let i = 0; i < 60 * 120; i++) {
        const vy = bot.vy, t = performance.now(); w.update(1 / 60); cost = Math.max(cost, performance.now() - t);
        if (!fits(bot, 0)) inside++;
        if (bot.y > 6.5) top++; else if (bot.y > 3.2) up++; else if (Math.abs(bot.x) > 8.4 && Math.abs(bot.x) < 14.6 && Math.abs(bot.z) < 4.6) indoors++;
        if (bot.vy > 6 && vy < 1) hops++;
        if (Math.hypot(bot.x - from.x, bot.z - from.z) > 0.5) { from = { x: bot.x, z: bot.z }; idle = 0; } else worst = Math.max(worst, ++idle / 60);
      }
    }
    out.patrol = inside === 0 && worst < 3 && up > 600 && top > 600 && indoors > 600; note('巡回(480秒)', { inside, 止まった最長秒: worst.toFixed(1), 二階と橋の秒: Math.round(up / 60), 屋上の秒: Math.round(top / 60), 屋内の秒: Math.round(indoors / 60), hops, 一番重い1コマms: cost.toFixed(1) });
  }
  {
    const w = new World({ random: randomFrom(3) }), p = w.add('p'), bot = w.add('bot', { bot: true }); let hops = 0;
    Object.assign(p, { x: 5, y: 0, z: -18 }); Object.assign(bot, { x: -5, y: 0, z: -18 });
    for (let i = 0; i < 1200; i++) { p.hp = 100; const vy = bot.vy; w.update(1 / 60); if (bot.vy > 6 && vy < 1) hops++; }
    note('かかった秒', ((performance.now() - begun) / 1000).toFixed(1));
    out.combatHop = hops >= 2 && hops < 20; note('撃ち合いで跳んだ回数(20秒)', hops);
  }
  return out;
})()
'@
  Write-Host "  実測: $($bots.notes | ConvertTo-Json -Depth 6 -Compress)"
  $labels = [ordered]@{
    chaseRoof = 'ボットが、いちばん高い屋上(6.6m)の相手に追いつく'
    chaseRoofDown = 'ボットが、いちばん高い屋上から下りて追う'
    chaseLostRoof = 'ボットが見失った相手を、最後に見たいちばん高い屋上まで追う'
    unreachableTop = 'いちばん高い所(8.4m)の、登れない相手の前でも、ボットが棒立ちにならない'
    chaseUp = 'ボットが階段で2階の相手に追いつく'
    chaseCrates = 'ボットが木箱を跳び継いで追う'
    chaseDown = 'ボットが2階から下りて追う'
    chaseLost = 'ボットが見失った相手を最後に見た2階まで追う'
    chaseLostAir = 'ボットが跳んでいる途中に見失っても、最後に見た2階まで追う'
    unreachable = '登れない所に相手がいても、ボットが棒立ちにならない'
    corner = '建物や通路の角で相手が見え隠れしても、ボットが震えずに撃つ'
    patrol = 'ボットが止まり続けずに巡回し、2階・いちばん高い屋上・屋内にも行く'
    combatHop = 'ボットが撃ち合いの最中にも跳ぶ'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $bots.$k }

  }
  if ($Part -eq 'map') {
  Write-Host '--- マップの形(高さ・階段と橋・はまる場所・上り口) ---'
  Open-Game $a
  $map = Invoke-Js $a @'
(async () => {
  const { BOXES } = await import('./js/core/map.js');
  const { fits, rayMap, stepBody } = await import('./js/core/physics.js');
  const { VERSION } = await import('./js/core/protocol.js');
  const { stepPlayer, newMotion } = await import('./js/core/movement.js');
  const { TRAVEL_SPEED, arrived, network, toward } = await import('./js/core/nav.js');
  const out = { notes: {} }, note = (k, v) => { out.notes[k] = v; }, begun = performance.now();
  const randomFrom = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const EAST = -Math.PI / 2, WEST = Math.PI / 2, NORTH = 0, SOUTH = Math.PI; // 進む向き +x -x -z +z
  const ROOF = 3.3, TOP = 6.6; // ROOF は2階・橋・離れの上、TOP はいちばん高い屋上
  const at = (x, y, z) => ({ x, y, z, ...newMotion() });
  const run = (m, seconds, keys, each) => {
    for (let i = 0; i < Math.round(seconds * 60); i++) {
      stepPlayer(m, { forward: 1, side: 0, yaw: 0, jump: false, sprint: false, crouch: false, ...keys }, 1 / 60);
      each?.(m, i);
    }
    return m;
  };
  const near = (a, b, e = 0.05) => Math.abs(a - b) < e;

  // 建物の高さ。前のマップの屋上(3.3)と、いちばん高い物(4.2)の倍
  out.taller = TOP === 3.3 * 2 && BOXES.some((b) => b.max[1] === TOP && b.max[0] - b.min[0] === 7) && near(Math.max(...BOXES.map((b) => b.max[1])), 4.2 * 2, 1e-9);
  // 新しい階段と橋。[始まり, 進む向き, 秒, 着く高さ]。跳ばずに歩くだけで着く
  {
    const walks = { 踊り場から屋上: [[-15.75, ROOF, 3.6], NORTH, 1.3, TOP], 地上から離れの上: [[-5, 0, -15.2], WEST, 1.3, ROOF], 離れの上から屋上: [[-13.2, ROOF, -11.8], SOUTH, 1.4, TOP],
      通路の上から離れ: [[0, 1.7, -10.7], WEST, 1.1, ROOF], 通路の上から見張り台: [[0, 1.7, -10.7], EAST, 1.9, ROOF], 地上から橋: [[-4.75, 0, 8], NORTH, 1.3, ROOF],
      建物と離れの橋: [[-10.25, ROOF, -2.5], NORTH, 1.4, ROOF], 建物と見張り台の橋: [[-12.75, ROOF, 3], SOUTH, 1.1, ROOF], 上の橋: [[-9, TOP, 3.4], EAST, 1.5, TOP] };
    const failed = Object.entries(walks).filter(([, [[x, y, z], yaw, seconds, goal]]) => [1, -1].some((s) => { // 回した側でも同じ
      const m = at(x * s, y, z * s), far = seconds * 6 - 0.3; let feet = true; run(m, seconds, { yaw: s > 0 ? yaw : yaw + Math.PI }, (m) => { feet &&= m.onGround; });
      return !feet || !near(m.y, goal, 0.01) || Math.hypot(m.x - x * s, m.z - z * s) < far;
    })).map(([k]) => k);
    out.routes = failed.length === 0; note('歩けない階段と橋', failed);
  }
  // ブリンク。地上からは2階の高さまで、2階の橋からは屋上の高さまで。地上から一度で屋上には届かない
  {
    const best = (x, y, z, yaw) => { let top = 0; for (const wait of [0.2, 0.28, 0.35, 0.42]) for (const pitch of [0.8, 1.1, 1.3, 1.5]) {
      const m = at(x, y, z); run(m, wait, { forward: 0, yaw, jump: true }); run(m, 1 / 60, { forward: 0, yaw }); run(m, 0.15, { forward: 0, yaw, pitch, jump: true }); run(m, 1.2, { yaw, pitch }, (m) => { if (m.onGround) top = Math.max(top, m.y); });
    } return top; };
    const low = [[-6.5, 0, 2.2, NORTH], [-7.4, 0, -4.4, WEST], [-10, 0, -8, NORTH], [-12.7, 0, 6, SOUTH], [0, 0, 5, NORTH], [-17.2, 0, -4.2, EAST], [-15.9, 1.8, -8.1, SOUTH], [-15.9, 1.8, -7.5, SOUTH]].map((p) => best(...p)), high = best(-7, ROOF, 0, SOUTH);
    out.blinkFloors = Math.max(...low) >= ROOF && Math.max(...low) < TOP && near(high, TOP, 0.7) && high >= TOP; note('ブリンクで乗れた高さ', { 地上と箱の上から: low.map((v) => +v.toFixed(1)), 橋から: +high.toFixed(1) });
  }

  // はまる場所。体の入るすべての床(しゃがんでしか入れない所も)から、歩く・跳ぶだけで、出現地点へ戻れる道に乗れる
  const nodes = network(), home = nodes.filter((n) => n.y === 0 && Math.abs(n.x) === 17.5 && Math.abs(n.z) === 17.5);
  {
    const into = new Map(nodes.map((n) => [n, []])); for (const n of nodes) for (const { to } of n.links) into.get(to).push(n);
    const back = new Set(home), queue = [...home]; while (queue.length) for (const n of into.get(queue.pop())) if (!back.has(n)) { back.add(n); queue.push(n); }
    const goals = new Map(); for (const n of back) { const k = `${n.x},${n.z}`; goals.set(k, [...(goals.get(k) ?? []), n]); }
    const safe = (m, boxes) => m.onGround && fits(m, 0, boxes) && (goals.get(`${Math.floor(m.x) + 0.5},${Math.floor(m.z) + 0.5}`) ?? []).some((n) => Math.abs(n.y - m.y) < 0.02 && Math.hypot(n.x - m.x, n.z - m.z) < 0.45);
    const trapped = (x, z) => { // 1つの場所の、すべての床を調べる。6m 離れるまでは、まわり7mの箱だけで足りる
      const boxes = BOXES.filter(({ min, max }) => min[0] < x + 7 && max[0] > x - 7 && min[2] < z + 7 && max[2] > z - 7);
      const near = boxes.filter((b) => x + 0.4 > b.min[0] && x - 0.4 < b.max[0] && z + 0.4 > b.min[2] && z - 0.4 < b.max[2]), bad = [];
      for (const y of new Set([0, ...near.map((b) => b.max[1])])) {
        const crouch = fits({ x, y, z }, 0, near) ? 0 : 1; if (crouch && !fits({ x, y, z }, 1, near)) continue;
        spots++; let free = false;
        for (let k = 0; k < 20 && !free; k++) { // 8方向へ歩き、だめなら跳びながら向きを変えて探す
          const m = { ...at(x, y, z), crouch }; let yaw = k * Math.PI / 4;
          for (let i = 0; i < 180 && !free && Math.hypot(m.x - x, m.z - z) < 6; i++) { if (k >= 8 && i % 20 === 0) yaw = random() * 7; const speed = crouch ? 3 : 6; stepBody(m, { x: -Math.sin(yaw) * speed, z: -Math.cos(yaw) * speed }, k >= 8 && i % 20 < 2, 1 / 60, boxes); free = safe(m, boxes); }
        }
        if (!free) bad.push([x, y, z].map((v) => +v.toFixed(2)));
      }
      return bad;
    };
    const random = randomFrom(21); let spots = 0; const stuck = [];
    for (let x = -21.6; x <= 21.6; x += 0.3) for (let z = -21.6; z <= 0; z += 0.3) stuck.push(...trapped(x, z)); // 反対側は同じ形
    const all = spots, pit = [[-1, -0.5, -1, 1], [0.5, 1, -1, 1], [-0.5, 0.5, -1, -0.5], [-0.5, 0.5, 0.5, 1]].map(([x0, x1, z0, z1]) => ({ min: [x0, 0, z0 - 18], max: [x1, 3, z1 - 18] }));
    BOXES.push(...pit); const caught = trapped(0, -18).length === 1; BOXES.splice(BOXES.length - pit.length, pit.length); // わざと作った穴は見つかる
    out.noTraps = back.size === nodes.length && stuck.length === 0 && all > 10000 && caught; note('はまる場所', { 調べた床: all, はまった所: stuck.slice(0, 5), 戻れない地点: nodes.length - back.size, わざと作った穴を見つけた: caught });
  }
  // ボットの道は、少しずれた所から歩き出しても、箱の角に引っかからない。斜めに段へ乗る所は、follow があきらめて引き直すので除く
  {
    const snags = (list) => { const bad = []; for (const a of list) {
      const boxes = BOXES.filter(({ min, max }) => min[0] < a.x + 2.2 && max[0] > a.x - 2.2 && min[2] < a.z + 2.2 && max[2] > a.z - 2.2);
      for (const { to, jump } of a.links) for (const [dx, dz] of [[0.13, 0.13], [-0.13, 0.13], [0.13, -0.13], [-0.13, -0.13]]) {
        if (a.x !== to.x && a.z !== to.z && a.y !== to.y) continue;
        const m = { ...at(a.x + dx, a.y, a.z + dz) }; if (!fits(m, 0, boxes)) continue; let done = false;
        for (let i = 0; i < 90 && !done; i++) { stepBody(m, toward(m, to, TRAVEL_SPEED, 1 / 60), jump && to.y - m.y > 0.45, 1 / 60, boxes); done = arrived(m, to); }
        if (!done && Math.abs(m.y - a.y) < 0.1) bad.push([a.x, a.y, a.z, to.x, to.y, to.z]);
      }
    } return bad; };
    const found = snags(nodes), corner = { min: [0.1, 0, -20], max: [0.9, 3, -17.9] }; BOXES.push(corner); // 線にちょうど接する角
    const caught = snags(nodes.filter((n) => n.y === 0 && Math.abs(n.x) < 3 && n.z === -17.5)).length > 0; BOXES.splice(BOXES.indexOf(corner), 1);
    out.noSnags = found.length === 0 && caught; note('ボットが引っかかる道', { found: found.slice(0, 5), わざと置いた角を見つけた: caught });
  }
  // 高い所が強すぎない。前のマップの屋上からは地面の39%が見えた。上り口は、どの高い床にも2つ以上ある
  {
    const random = randomFrom(3), stand = (y) => nodes.filter((n) => Math.abs(n.y - y) < 0.01), ground = stand(0), seen = {};
    for (const [name, y] of [['2階', ROOF], ['屋上', TOP]]) { const list = stand(y); let n = 0; for (let i = 0; i < 4000; i++) {
      const a = list[Math.floor(random() * list.length)], b = ground[Math.floor(random() * ground.length)], v = [b.x - a.x, b.y + 1.1 - a.y - 1.6, b.z - a.z], d = Math.hypot(...v);
      if (rayMap([a.x, a.y + 1.6, a.z], v.map((c) => c / d)) >= d) n++;
    } seen[name] = Math.round(n / 40); }
    // 歩き(段差)だけの入り口を1つずつふさいでも、ほかから建物の屋上・離れの上・見張り台に着ける
    const reach = (block) => { const done = new Set(home), queue = [...home]; while (queue.length) for (const { to, jump } of queue.pop().links) if (!jump && !done.has(to) && !block(to)) { done.add(to); queue.push(to); } return done; };
    const within = (x0, x1, z0, z1, y0, y1) => (n) => n.x > x0 && n.x < x1 && n.z > z0 && n.z < z1 && n.y > y0 && n.y < y1;
    const roof = nodes.find((n) => n.x === -9.5 && n.z === 1.5 && n.y === TOP), annex = nodes.find((n) => n.x === -10.5 && n.z === -11.5 && n.y === ROOF), lookout = nodes.find((n) => n.x === -12.5 && n.z === 9.5 && n.y === ROOF);
    const ways = [['屋上', roof, [within(-17, -15, -3, 2.5, 3.4, 6.5), within(-14.2, -12.4, -11, -5, 3.4, 6.5), within(-8, -1.5, 2.4, 4.4, 6, 7)]],
      ['離れの上', annex, [within(-12, -6, -16, -14.3, 0.1, 3.2), within(-11.2, -9.2, -9, -5, 3, 4), within(-7, -4, -11.5, -9.9, 3, 4)]],
      ['見張り台', lookout, [within(-13.7, -11.8, 5, 8, 3, 4), within(-11, -4, 10.2, 11.8, 3, 4)]]];
    const alone = ways.flatMap(([name, goal, doors]) => doors.filter((door) => !goal || !reach(door).has(goal)).map(() => name));
    out.fairHeights = seen['2階'] < 25 && seen['屋上'] < 25 && alone.length === 0 && !reach((n) => ways[0][2].some((d) => d(n))).has(roof); // 全部ふさぐと着けない(数え落としがない)
    note('高い所', { 地面が見える割合: seen, 上り口が足りない: alone });
  }
  out.oldVersion = VERSION !== VERSION.split('+map')[0] + '+map8xvw92' && VERSION.includes('+map'); note('版', VERSION); // 右は、建物が1階建てだったときの版

  note('かかった秒', ((performance.now() - begun) / 1000).toFixed(1));
  return out;
})()
'@
  Write-Host "  実測: $($map.notes | ConvertTo-Json -Depth 6 -Compress)"
  $labels = [ordered]@{
    taller = '建物の屋上も、いちばん高い物も、前のマップの倍の高さになっている'; routes = '増やした階段と橋を、どちらの側でも跳ばずに歩いて渡れる'
    blinkFloors = 'ブリンクで地上から2階、2階から屋上へは上がれ、地上やそばの箱の上から屋上へは一度で届かない'; noTraps = 'どの床からも、歩く・跳ぶだけで出現地点へ戻れる(はまる場所がない)'
    noSnags = 'ボットの道に、箱の角へ引っかかる所がない'; fairHeights = '高い所から見える地面が前より狭く、どの上り口をふさいでもほかから上がれる'; oldVersion = '通信の版が、前のマップの版と違う'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $map.$k }

  }
  if ($Part -eq 'move') {
  Write-Host '--- ダッシュ・しゃがみ・スライディングの操作 ---'
  Open-Game $a '?debug=1&bots=0' # ボットのいない1人用で試す
  Disable-PointerLock $a
  Invoke-Click $a '#menu .fullscreen'
  $full = Wait-Js $a "!!document.fullscreenElement && document.querySelector('#menu .fullscreen').textContent === '全画面をやめる'" 3
  Start-Sleep -Milliseconds 300
  Invoke-Click $a '#menu .fullscreen'
  Assert-That '全画面の切り替えができる' ($full -and (Wait-Js $a "!document.fullscreenElement && document.querySelector('#menu .fullscreen').textContent === '全画面にする'" 3))
  Invoke-Click $a '#solo'
  if (-not (Wait-Js $a '!!window.__debug.state()?.latest' 10)) { throw '始まりません' }
  Move-ToFrontSide $a -17
  $east = 'window.__debug.aim(-Math.PI / 2, 0)'; $west = 'window.__debug.aim(Math.PI / 2, 0)'
  Invoke-Js $a $east | Out-Null
  Send-Key $a 'KeyW' 'keyDown'; $walk = Get-Speed $a
  Send-Key $a 'ShiftLeft' 'keyDown' 8; Start-Sleep -Milliseconds 50; $sprint = Get-Speed $a
  Assert-That 'Shiftでダッシュする' ($walk -gt 5 -and $walk -lt 7 -and $sprint -gt 8 -and $sprint -lt 10) "歩き=$([Math]::Round($walk, 1)) ダッシュ=$([Math]::Round($sprint, 1))"
  $before = (Get-State $a).body
  Send-Key $a 'ControlLeft' 'keyDown' 10; Start-Sleep -Milliseconds 250
  $s = (Get-State $a).body
  Save-Shot $a '7-slide'
  Assert-That 'ダッシュ中のCtrlで滑る' ($s.sliding -and $s.crouch -eq 1 -and $s.x - $before.x -gt 1.5)
  Assert-That '滑りは減速して終わり、しゃがみになる' (Wait-Js $a '!window.__debug.state().body.sliding && window.__debug.state().body.crouch === 1' 3)
  Send-Key $a 'KeyW' 'keyUp'; Send-Key $a 'ShiftLeft' 'keyUp'; Send-Key $a 'ControlLeft' 'keyUp'
  Assert-That 'Ctrlを離すと立つ' (Wait-Js $a 'window.__debug.state().body.crouch === 0' 2)
  Invoke-Js $a $west | Out-Null
  foreach ($key in 'ControlLeft', 'KeyC') {
    Send-Key $a $key 'keyDown'
    $down = Wait-Js $a 'window.__debug.state().body.crouch === 1 && !window.__debug.state().body.sliding' 2
    if ($key -eq 'KeyC') {
      Send-Key $a 'KeyW' 'keyDown'; $slow = Get-Speed $a; Send-Key $a 'KeyW' 'keyUp'
      Assert-That 'Cを押しながら前へゆっくり進める' ($slow -gt 2 -and $slow -lt 4) "速さ=$([Math]::Round($slow, 1))"
      Save-Shot $a '8-crouch'
    }
    Send-Key $a $key 'keyUp'
    Assert-That "$key でしゃがみ、離すと立つ" ($down -and (Wait-Js $a 'window.__debug.state().body.crouch === 0' 2))
  }
  # ダッシュしながら撃つと歩きに戻り、リロードはダッシュのままできる
  Send-Key $a 'KeyW' 'keyDown'; Send-Key $a 'ShiftLeft' 'keyDown' 8; Start-Sleep -Milliseconds 100
  Send-Mouse $a 'mousePressed' 640 360; Start-Sleep -Milliseconds 50; $firing = Get-Speed $a; $ammo = (Get-State $a).ammo; Send-Mouse $a 'mouseReleased' 640 360
  Send-Key $a 'KeyR' 'keyDown'; Start-Sleep -Milliseconds 50; $speed = Get-Speed $a; $reloading = (Get-State $a).reloading; Send-Key $a 'KeyR' 'keyUp'
  Send-Key $a 'KeyW' 'keyUp'; Send-Key $a 'ShiftLeft' 'keyUp'
  Assert-That '撃っている間は歩きの速さになる' ($ammo -lt 12 -and $firing -lt 7) "速さ=$([Math]::Round($firing, 1))"
  Assert-That 'ダッシュしながらリロードできる' ($reloading -and $speed -gt 8) "速さ=$([Math]::Round($speed, 1))"
  # スコープ
  Send-Key $a 'KeyR' 'keyDown'; Send-Key $a 'KeyR' 'keyUp'; Wait-Js $a 'window.__debug.state().ammo === 12' 4 | Out-Null
  Invoke-Js $a "(async () => { const { sounds } = await import('./js/view/audio.js'); window.__heard = []; for (const k of ['shot', 'heavyShot', 'blink']) { const play = sounds[k]; sounds[k] = (v) => { window.__heard.push(k); play(v); }; } return 1; })()" | Out-Null
  Send-Mouse $a 'mousePressed' 640 360 'right'
  Assert-That '右クリックの間スコープを覗く' (Wait-Js $a "window.__debug.state().fov < 26 && !document.querySelector('#scope').hidden" 2)
  Save-Shot $a '12-scope'
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Click $a; Start-Sleep -Milliseconds 200
  $fired = Invoke-Js $a "JSON.stringify(window.__debug.events.slice($from).filter(e => e.type === 'shot').map(e => [e.scoped, e.bullets]))"
  $s = Get-State $a
  Assert-That '覗いて撃つと12発を1発にまとめ、専用の音が鳴る' ($fired -eq '[[true,12]]' -and $s.ammo -eq 0 -and $s.reloading -and (Invoke-Js $a "window.__heard.join()") -eq 'heavyShot') $fired
  Send-Mouse $a 'mouseReleased' 640 360 'right'
  # 続けて4人倒したとき: 新しい3人が下に積まれ、スコープの文字・体力・弾数に重ならず、しばらくで消える
  $stackJs = @'
(async () => {
  const { Hud } = await import('./js/view/hud.js'), hud = new Hud();
  document.querySelector('#scope').hidden = false;
  for (let i = 1; i <= 5; i++) hud.feed(`ながいなまえのプレイヤー → ながいなまえのプレイヤー${i}`);
  const line = () => document.querySelector('#scope i').getBoundingClientRect().bottom / innerHeight, full = line(); // スコープの縦線の下端
  hud.killed('1人目');
  const one = document.querySelector('#kills li').getBoundingClientRect(), bottom = 1 - one.bottom / innerHeight; // 1人だけのとき、画面の下から空いた割合
  for (const name of ['<i>2</i>', 'ながいなまえのプレイヤー', '4人目']) hud.killed(name);
  const rect = (s) => document.querySelector(s).getBoundingClientRect(), k = rect('#kills');
  const apart = ['#crosshair', '#scope i', '#scopeText', '#health', '#ammo', '#blink', '#scan', '#feed'].every((s) => { const r = rect(s); return r.right <= k.left || r.left >= k.right || r.bottom <= k.top || r.top >= k.bottom; });
  return { text: [...document.querySelectorAll('#kills li')].map((li) => li.textContent).join(), apart, center: Math.abs((k.left + k.right) / 2 - innerWidth / 2) < 1 && k.top > innerHeight * 0.8 && k.bottom <= innerHeight && bottom > 0.1 && bottom < 0.15, bottom: Math.round(bottom * 1000) / 10, line: full > 0.91 && line() > 0.8, size: `${innerWidth}x${innerHeight}`, gap: Math.round(k.top - rect('#scopeText').bottom) };
})()
'@
  # 低い画面でも重ならないことを、最後に元の大きさに戻しながら確かめる
  $stacks = foreach ($size in @(@(800, 240), @(800, 320), @(800, 450), @(1280, 400), @(1280, 720))) {
    Send-Cdp $a 'Emulation.setDeviceMetricsOverride' @{ width = $size[0]; height = $size[1]; deviceScaleFactor = 1; mobile = $false } | Out-Null
    Wait-Frame $a
    Invoke-Js $a $stackJs
    Save-Shot $a "13-kills-$($size[1])"
  }
  foreach ($stack in $stacks) {
    Assert-That "続けて倒すと、名前が中央の下に3人まで積まれ、ほかの表示に重ならない($($stack.size))" ($stack.text -eq '<i>2</i> を撃破,ながいなまえのプレイヤー を撃破,4人目 を撃破' -and $stack.apart -and $stack.center -and $stack.line) "スコープの文字との間=$($stack.gap)px 1人のときの下の空き=$($stack.bottom)%"
  }
  # new Hud() と reset() は表示を消すので、ほかの確認より先に、3行ある状態から自然に0行になるのを見る
  $gone = Invoke-Js $a "new Promise((done) => { const rows = document.querySelector('#kills').children, from = rows.length, start = performance.now(); (function look() { const time = performance.now() - start; if (rows.length === 0 || time > 5000) done({ from, left: rows.length, ms: Math.round(time) }); else requestAnimationFrame(look); })(); })"
  Assert-That '倒した相手の名前は、3人分が出ている状態から、しばらくで自然に消える' ($gone.from -eq 3 -and $gone.left -eq 0 -and $gone.ms -gt 500) "$($gone.from)行 -> $($gone.left)行 $($gone.ms)ms"
  $unknown = Invoke-Js $a "(async () => { const { Hud } = await import('./js/view/hud.js'), dead = document.querySelector('#dead'); new Hud(); dead.hidden = false; const text = dead.innerText; dead.hidden = true; return text; })()"
  Assert-That '相手の名前がまだ分からないときは「倒されました。」だけを出す' ($unknown -like '倒されました。*') $unknown
  # 能力のアイコン: 状態の計算、光る瞬間、ほかの表示と重ならないこと。ゲームの描画が上書きしないよう、待たずに読み切る
  $abilityJs = @'
(async () => {
  const { Hud } = await import('./js/view/hud.js'), { scanAbility, blinkAbility } = await import('./js/view/ability.js');
  const { SCAN } = await import('./js/core/scan.js'), { RULES } = await import('./js/core/rules.js');
  const hud = new Hud(), $ = (s) => document.querySelector(s), out = {}, same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  const scan = (wait, effect = 0, alive = true) => scanAbility({ alive, wait, effect }), blink = (wait, alive = true) => blinkAbility({ alive, wait });
  out.calc = same(scan(0), { state: 'ready', fill: 1, seconds: 0 }) && same(scan(SCAN.interval), { state: 'cooling', fill: 0, seconds: 12 })
    && same(scan(SCAN.interval / 4), { state: 'cooling', fill: 0.75, seconds: 3 }) && same(scan(10.5, SCAN.showTime / 2), { state: 'active', fill: 0.5, seconds: 0 })
    && same(scan(6, 1, false), { state: 'off', fill: 0.5, seconds: 6 }) && same(blink(0), { state: 'ready', fill: 1, seconds: 0, uses: 1 })
    && same(blink(RULES.blinkInterval / 2), { state: 'cooling', fill: 0.5, seconds: 1, uses: 0 }) && same(blink(1, false), { state: 'off', fill: 1, seconds: 0, uses: 0 });
  const box = $('#blink'), show = (s) => { hud.ability('blink', s); return box.classList.contains('flash'); };
  const look = () => { const css = (s) => getComputedStyle(box.querySelector(s)); return { art: +css('.art').opacity, dash: parseFloat(css('.rim').strokeDasharray), text: box.querySelector('.seconds').textContent, spent: !!box.querySelector('.use.spent') }; };
  const first = show(blink(0)), ready = look(), waiting = show(blink(0.5)), cooling = look();
  out.look = same(ready, { art: 1, dash: 1, text: '', spent: false }) && same(cooling, { art: 0.25, dash: 0.75, text: '1', spent: true });
  const flashed = show(blink(0)), moving = getComputedStyle(box.querySelector('svg')).animationName;
  out.flash = !first && !waiting && flashed && moving === 'ability-ready' && !show(blink(2)); // 光っている途中で使ったら、すぐ止める
  // いちばん場所を取る形で比べる: 見出しと8人分の得点(人6とボット2)、名前3つ、リロード中、倒された表示、スコープ
  hud.ability('scan', scan(12));
  for (let i = 0; i < 3; i++) hud.killed('ながいなまえのプレイヤー');
  for (let i = 0; i < 5; i++) hud.feed('ながいなまえのプレイヤー が ながいなまえのプレイヤー を倒しました');
  const players = Array.from({ length: RULES.maxHumans + RULES.roomBots }, (_, id) => ({ id, name: 'ながいなまえのプレイヤー', kills: 10, deaths: 10 }));
  hud.update({ id: 0, hp: 100, alive: false, respawnIn: 3 }, { ammo: 12, reloading: true }, players, 0, { scoped: true });
  hud.killedBy('ながいなまえのプレイヤー'); hud.alert('found', '3人見つけました(近いのは後ろ 25m)'); $('#found').hidden = $('#crosshair').hidden = false;
  const rect = (e) => { const r = document.createRange(); r.selectNodeContents(e); return (e.id === 'scopeText' ? r : e).getBoundingClientRect(); }; // #scopeText の箱は画面の幅いっぱいなので、文字で測る
  const icons = [...document.querySelectorAll('#abilities, .ability, .ability kbd')].map(rect);
  const others = ['#crosshair', '#scope i', '#scopeText', '#health', '#ammo', '#kills', '#feed', '#scores', '#dead', '#alerts'];
  const hits = (s) => { const r = rect($(s)); return icons.some((k) => r.width > 0 && r.right > k.left && r.left < k.right && r.bottom > k.top && r.top < k.bottom); };
  out.empty = others.filter((s) => rect($(s)).height === 0).join(); out.over = others.filter(hits).join();
  out.inside = icons.every((k) => k.left > innerWidth / 2 && k.right <= innerWidth && k.top > innerHeight / 2 && k.bottom <= innerHeight);
  out.rows = document.querySelectorAll('#scores tr').length; out.scoreGap = Math.round(rect($('#abilities')).top - rect($('#scores')).bottom);
  out.gap = Math.round(rect($('#ammo')).left - rect($('#abilities')).right); out.size = `${innerWidth}x${innerHeight}`;
  hud.reset(); $('#found').hidden = $('#dead').hidden = true;
  return out;
})()
'@
  $icons = foreach ($size in @(@(800, 240), @(800, 320), @(800, 450), @(1280, 400), @(1280, 720))) {
    Send-Cdp $a 'Emulation.setDeviceMetricsOverride' @{ width = $size[0]; height = $size[1]; deviceScaleFactor = 1; mobile = $false } | Out-Null
    Wait-Frame $a
    Invoke-Js $a $abilityJs
  }
  Assert-That '能力の残り時間の割合・秒数・使える回数を、状態ごとに計算する' $icons[0].calc
  Assert-That '待ち時間中は暗くなり、縁が戻った分だけ塗られ、残り秒数が出る' $icons[0].look
  Assert-That '使えるようになった瞬間だけアイコンが光る' $icons[0].flash
  foreach ($icon in $icons) {
    Assert-That "能力のアイコンが右下に収まり、ほかの表示に重ならない($($icon.size))" ($icon.inside -and -not $icon.over -and -not $icon.empty -and $icon.rows -eq 9) "得点表=$($icon.rows)行 その下の空き=$($icon.scoreGap)px 弾数との間=$($icon.gap)px 重なり=[$($icon.over)] 測れない=[$($icon.empty)]"
  }
  Assert-That '右クリックを離すと戻る' (Wait-Js $a "window.__debug.state().fov > 74 && document.querySelector('#scope').hidden" 2)
  # 連射の直後に覗いて戻す。視野が変わる途中のどのコマでも、輪の幅がそのコマの視野に合う
  if (-not (Wait-Js $a 'window.__debug.state().ammo === 12' 4)) { throw 'リロードが終わりません' }
  $zoom = Invoke-Js $a @'
(async () => {
  const frame = () => new Promise((r) => requestAnimationFrame(r)), send = (type, button) => document.dispatchEvent(new MouseEvent(type, { button, bubbles: true }));
  let worst = 0, moving = 0, widest = 0;
  const watch = async (until) => {
    for (let i = 0; i < 180; i++) {
      await frame(); // ゲームの描画の後に呼ばれる
      const { spread, fov } = window.__debug.state(), width = document.querySelector('#spread').offsetWidth;
      const expected = (Math.tan(spread) / Math.tan((fov * Math.PI) / 360)) * innerHeight;
      if (spread > 0.01) { // offsetWidth は整数に丸まる
        worst = Math.max(worst, Math.abs(width - expected)); widest = Math.max(widest, width);
        if (fov > 26 && fov < 74) moving++;
      }
      if (until(fov)) return;
    }
  };
  await frame();
  send('mousedown', 0); await new Promise((r) => setTimeout(r, 1300));
  send('mousedown', 2); await watch((fov) => fov < 25.5);
  send('mouseup', 2); send('mouseup', 0); await watch((fov) => fov > 74.5);
  return { worst, moving, widest };
})()
'@
  # PC が混んでいるとコマが減るので、途中のコマは1つあればよいことにする
  Assert-That '連射の直後に覗いても、輪がそのコマの視野に合う' ($zoom.moving -ge 1 -and $zoom.widest -gt 60 -and $zoom.worst -lt 1) "途中=$($zoom.moving)コマ 最大の幅=$($zoom.widest)px 最大の差=$([Math]::Round($zoom.worst, 2))px"
  # 照準の形: 一時停止の画面で十字に替える。腕の内側の端が散る範囲に合い、覗いている間は今までの輪だけを出す
  $shapeOf = "(() => { const c = document.querySelector('#crosshair'); return [c.className, localStorage.getItem('reticle'), [...document.querySelectorAll('.reticle')].map(b => b.innerText.replace(/\s+/g, '')).join()].join(); })()"
  $first = Invoke-Js $a $shapeOf
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Invoke-Click $a '#pause .reticle'
  $picked = Invoke-Js $a $shapeOf
  Save-Shot $a '14-reticle-pause'
  Invoke-Click $a '#resume'
  Assert-That '照準を点から十字に切り替えられる' ($first -eq 'dot,,照準:点,照準:点' -and $picked -eq 'cross,cross,照準:十字,照準:十字') "$first -> $picked"
  if (-not (Wait-Js $a 'window.__debug.state().ammo === 12 && window.__debug.state().spread === 0' 4)) { Invoke-Hold $a 'KeyR' 80; Wait-Js $a 'window.__debug.state().ammo === 12 && window.__debug.state().spread === 0' 4 | Out-Null }
  Save-Shot $a '15-cross'
  $cross = Invoke-Js $a @'
(async () => {
  const frame = () => new Promise((r) => requestAnimationFrame(r)), send = (type, button) => document.dispatchEvent(new MouseEvent(type, { button, bubbles: true }));
  const c = document.querySelector('#crosshair'), ring = document.querySelector('#spread');
  const read = () => {
    const { spread, fov } = window.__debug.state(), r = c.getBoundingClientRect();
    return { gap: r.width / 2 - 7, expected: Math.max(4, (Math.tan(spread) / Math.tan((fov * Math.PI) / 360)) * innerHeight / 2),
      center: Math.hypot(r.x + r.width / 2 - innerWidth / 2, r.y + r.height / 2 - innerHeight / 2), ring: getComputedStyle(ring).visibility };
  };
  await frame();
  const rest = read(); let worst = 0, widest = 0, off = 0, ringSeen = false;
  send('mousedown', 0);
  for (const end = performance.now() + 1300; performance.now() < end;) {
    await frame(); const s = read();
    worst = Math.max(worst, Math.abs(s.gap - s.expected)); widest = Math.max(widest, s.gap); off = Math.max(off, s.center); ringSeen ||= s.ring !== 'hidden';
  }
  send('mousedown', 2); await frame(); await frame();
  const scoped = c.hidden && getComputedStyle(ring).visibility === 'visible' && ring.offsetWidth > 20;
  send('mouseup', 2); send('mouseup', 0);
  return { rest: rest.gap, worst, widest, off, ringSeen, scoped };
})()
'@
  Assert-That '十字の腕が、連射で散る範囲に合わせて開く' ($cross.rest -eq 4 -and $cross.widest -gt 15 -and $cross.worst -lt 0.5 -and $cross.off -lt 0.5 -and -not $cross.ringSeen) "開き=$($cross.rest)px -> $([Math]::Round($cross.widest, 1))px 最大の差=$([Math]::Round($cross.worst, 2))px"
  Assert-That '十字でも、覗いている間は十字を隠して輪を出す' $cross.scoped
  Assert-That '撃つのをやめると十字が閉じる' (Wait-Js $a "document.querySelector('#crosshair').offsetWidth === 22" 2)
  # 空中でもう一度スペース
  Move-To $a 0 -18
  Invoke-Js $a $east | Out-Null
  $x0 = (Get-State $a).body.x
  Invoke-Hold $a 'Space' 80; Start-Sleep -Milliseconds 80; Invoke-Hold $a 'Space' 80; Start-Sleep -Milliseconds 200
  $s = Get-State $a
  Assert-That '空中のスペースでブリンクする' ($s.body.x - $x0 -gt 3 -and (Invoke-Js $a "window.__heard.includes('blink')")) "移動=$([Math]::Round($s.body.x - $x0, 1))m"
  Assert-That 'ブリンクの後、アイコンが待ち時間になり、使えるようになった瞬間に光る' ((Invoke-Js $a "document.querySelector('#blink').classList.contains('cooling') && document.querySelector('#blink .seconds').textContent !== ''") -and
    (Invoke-Js $a "new Promise((done) => { const end = performance.now() + 4000, box = document.querySelector('#blink'); (function look() { if (box.classList.contains('flash')) done(box.classList.contains('ready')); else if (performance.now() > end) done(false); else requestAnimationFrame(look); })(); })"))
  # 見上げて(上)・S(後ろ)・A(左)。進んだ向きと、画面に残った最高の高さを見る
  Invoke-Js $a "(() => { const top = () => { const s = window.__debug.state(); if (s) window.__top = Math.max(window.__top ?? 0, s.body.y); setTimeout(top, 5); }; top(); return 1; })()" | Out-Null
  $tries = @{}
  foreach ($t in @(@('up', '', 1.3), @('back', 'KeyS', 0), @('left', 'KeyA', 0), @('backUp', 'KeyS', 0.8))) {
    if (-not (Wait-Js $a 'window.__debug.state().body.blinkWait === 0 && window.__debug.state().body.onGround' 4)) { throw 'ブリンクが使えるようになりません' }
    Invoke-Js $a "window.__debug.aim(-Math.PI / 2, $($t[2])); window.__top = 0" | Out-Null
    $p = (Get-State $a).body
    Invoke-Hold $a 'Space' 80; Start-Sleep -Milliseconds 60
    if ($t[1]) { Send-Key $a $t[1] 'keyDown' }
    Invoke-Hold $a 'Space' 80; Start-Sleep -Milliseconds 80
    if ($t[1]) { Send-Key $a $t[1] 'keyUp' }
    Start-Sleep -Milliseconds 200
    if ($t[0] -eq 'up') { Save-Shot $a '13-blink-up' }
    $q = (Get-State $a).body
    $tries[$t[0]] = @{ x = $q.x - $p.x; z = $q.z - $p.z; top = (Invoke-Js $a 'window.__top') }
  }
  $say = { param($k) "x=$([Math]::Round($tries[$k].x, 1)) z=$([Math]::Round($tries[$k].z, 1)) 高さ=$([Math]::Round($tries[$k].top, 1))" }
  Assert-That '上を向くとブリンクで高く上がる' ($tries.up.top -gt 3.4 -and $tries.up.top -lt 5) (& $say 'up')
  Assert-That 'Sで後ろへブリンクする' ($tries.back.x -lt -3 -and [Math]::Abs($tries.back.z) -lt 0.1 -and $tries.back.top -lt 1.3) (& $say 'back')
  Assert-That 'Aで左へブリンクする' ($tries.left.z -lt -3 -and [Math]::Abs($tries.left.x) -lt 0.1) (& $say 'left')
  Assert-That '上を向いてSを押すと、後ろへ上がる' ($tries.backUp.x -lt -2 -and $tries.backUp.top -gt 2.4) (& $say 'backUp')
  Assert-That 'ブリンクの後は視野が元に戻る' (Wait-Js $a 'window.__debug.state().body.blinkLeft === 0 && Math.abs(window.__debug.state().fov - 75) < 0.1' 2)

  # Ctrl+W: 画面なしの Edge でも本当にタブを閉じようとする。確認が出て、キャンセルすれば続けられる
  $asked = @($script:dialogs | Where-Object { $_ -eq 'beforeunload' }).Count
  Send-Cdp $a 'Page.bringToFront' | Out-Null # 閉じられるのは前面のタブ
  Send-Key $a 'ControlLeft' 'keyDown' 2
  Send-Cdp $a 'Input.dispatchKeyEvent' @{ type = 'rawKeyDown'; code = 'KeyW'; key = 'w'; windowsVirtualKeyCode = 87; nativeVirtualKeyCode = 87; modifiers = 2 } | Out-Null
  Assert-That 'Ctrl+Wで閉じかけると確認が出て、続けられる' (Wait-LeaveDialog $a ($asked + 1))
  # Ctrl を押し続けたまま、もう一度 W
  Send-Key $a 'KeyW' 'keyUp' 2
  Send-Cdp $a 'Input.dispatchKeyEvent' @{ type = 'rawKeyDown'; code = 'KeyW'; key = 'w'; windowsVirtualKeyCode = 87; nativeVirtualKeyCode = 87; modifiers = 2 } | Out-Null
  Assert-That 'Ctrlを押したままもう一度Wを押しても確認が出る' (Wait-LeaveDialog $a ($asked + 2))
  $asks = "(() => { const e = new Event('beforeunload', { cancelable: true }); dispatchEvent(e); return e.defaultPrevented; })()"
  Invoke-Js $a "dispatchEvent(new Event('blur')); 1" | Out-Null
  $kept = Invoke-Js $a $asks
  Send-Key $a 'KeyW' 'keyUp' 2; Send-Key $a 'ControlLeft' 'keyUp'
  # ショートカットの直後は、ブラウザが keyup をページに渡さない。次のマウスの動きで、離したことが分かる
  Send-Cdp $a 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = 600; y = 300 } | Out-Null
  Assert-That 'Ctrlを離した後は確認を出さない' ($kept -and -not (Invoke-Js $a $asks))

  # 選んだ照準は開き直しても残る。保存を禁じたブラウザでも切り替えはできる
  Open-Game $a '?debug=1&bots=0'
  $kept = Invoke-Js $a $shapeOf
  Save-Shot $a '16-reticle-title'
  Invoke-Js $a "Storage.prototype.setItem = () => { throw new Error('blocked'); }; 1" | Out-Null
  Invoke-Click $a '#menu .reticle'
  $back = Invoke-Js $a $shapeOf
  Assert-That '選んだ照準は開き直しても残り、保存できなくても切り替えられる' ($kept -eq 'cross,cross,照準:十字,照準:十字' -and $back -eq 'dot,cross,照準:点,照準:点') "$kept -> $back"

  }
  if ($Part -eq 'sound') {
  Write-Host '--- 音の作り方(画面の外で書き出して測る) ---'
  Open-Game $a '?debug=1&bots=0'
  $made = Invoke-Js $a @'
(async () => {
  const { Mixer } = await import('./js/view/mixer.js'), { recipes } = await import('./js/view/audio.js');
  const RATE = 44100;
  // 音を1つ書き出し、左右の大きさと、中心の高さの目安(ゼロを横切る回数)を測る
  const render = async (name, options, ear = [0, 0, 0], yaw = 0) => {
    const context = new OfflineAudioContext(2, RATE * 2, RATE), mixer = new Mixer(context);
    mixer.listen(ear, yaw);
    recipes[name](mixer, options);
    const buffer = await context.startRendering(), [l, r] = [buffer.getChannelData(0), buffer.getChannelData(1)];
    let peak = 0, left = 0, right = 0, cross = 0, bad = false;
    for (let i = 0; i < l.length; i++) {
      peak = Math.max(peak, Math.abs(l[i]), Math.abs(r[i])); left += l[i] ** 2; right += r[i] ** 2;
      if (!Number.isFinite(l[i])) bad = true;
      if (i && l[i] * l[i - 1] < 0) cross += l[i] ** 2 > 1e-8 ? 1 : 0;
    }
    return { peak, left: Math.sqrt(left), right: Math.sqrt(right), cross, bad, tail: Math.max(...l.slice(-2000).map(Math.abs)) };
  };
  const out = { peaks: {}, wrong: [] };
  for (const name of Object.keys(recipes)) {
    const m = await render(name);
    out.peaks[name] = Number(m.peak.toFixed(3));
    if (m.bad || m.peak < 0.015 || m.peak > 0.95 || m.tail > 0.01) out.wrong.push(name);
  }
  const side = { shot: 8, stepSprint: 4, blink: 6, impactWall: 5, slide: 4 };
  out.side = [];
  for (const [name, d] of Object.entries(side)) {
    const right = await render(name, { at: [d, 0, 0] }), left = await render(name, { at: [-d, 0, 0] }), turned = await render(name, { at: [d, 0, 0] }, [0, 0, 0], Math.PI);
    if (right.right < right.left * 1.5 || left.left < left.right * 1.5 || turned.left < turned.right * 1.5) out.side.push(name);
  }
  const level = async (name, d) => { const m = await render(name, { at: [0, 0, -d] }); return m.left + m.right; };
  out.far = [await level('shot', 5), await level('shot', 15), await level('shot', 40), await level('stepWalk', 3), await level('stepWalk', 12), await level('stepWalk', 30)].map((v) => Number(v.toFixed(3)));
  // 足音。届く距離の差、上下の階、間の壁、床の材質
  const ground = { at: [0, 0, -4] }, rms = (m) => m.left + m.right;
  out.steps = Object.fromEntries(await Promise.all(['stepCrouch', 'stepWalk', 'stepSprint'].map(async (name) => [name,
    await Promise.all([4, 10, 20, 30].map(async (d) => Number((await level(name, d)).toFixed(4))))])));
  out.soft = [await level('land', 20), rms(await render('land', { at: [0, 0, -20], strength: 0.1 })), rms(await render('land', { at: [0, 0, -20], strength: 1 }))].map((v) => Number(v.toFixed(4)));
  // 高さの目安は、ゼロを横切る回数ではなく、低い成分(150Hz 以下)の割合で測る。ゆらぎを除くため、乱数を固定する
  const low = async (options) => {
    const context = new OfflineAudioContext(2, RATE, RATE), mixer = new Mixer(context, { random: (() => { let n = 1; return () => (n = (n * 16807) % 2147483647) / 2147483647; })() });
    recipes.stepWalk(mixer, { ...ground, ...options });
    const x = (await context.startRendering()).getChannelData(0); let y = 0, all = 0, bass = 0;
    for (const s of x) { y += (s - y) * (1 - Math.exp(-2 * Math.PI * 150 / RATE)); all += s * s; bass += y * y; }
    return { bass: bass / all, power: Math.sqrt(all) };
  };
  const [same, up, down, wall, block, deck] = [await low({}), await low({ level: 1 }), await low({ level: -1 }), await low({ blocked: true }), await low({ floor: 'block' }), await low({ floor: 'deck' })];
  out.storey = [down.bass, same.bass, up.bass].map((v) => Number(v.toFixed(3)));
  out.wallPower = [wall.power, same.power].map((v) => Number(v.toFixed(3)));
  out.floors = [block.bass, same.bass, deck.bass].map((v) => Number(v.toFixed(3)));
  out.vary = new Set(await Promise.all([1, 2, 3, 4].map(async () => (await render('shot')).peak.toFixed(5)))).size;
  // 上限。大事な音は残り、弱い音は断られ、鳴り終わるか消した音は残らない
  const context = new OfflineAudioContext(2, RATE * 2, RATE), mixer = new Mixer(context), at = [2, 0, 0];
  for (let i = 0; i < 100; i++) recipes.stepWalk(mixer, { at });
  out.cap = [mixer.voices.size];
  for (let i = 0; i < 24; i++) recipes.shot(mixer);
  out.cap.push(mixer.voices.size, [...mixer.voices].filter((v) => v.priority === 2).length);
  out.refused = recipes.stepWalk(mixer, { at }) === null;
  const kept = [...mixer.voices];
  await context.startRendering();
  await new Promise((r) => setTimeout(r, 200));
  out.left = [mixer.voices.size, kept.filter((v) => !v.done).length];
  // 入れ替えで消えかけている音も数える。返ってきた音を全部持っておき、片付いていないものを直接数える
  const crowd = new Mixer(new OfflineAudioContext(2, RATE, RATE)), asked = [], open = () => asked.filter((v) => !v.done).length;
  let most = 0;
  for (let i = 0; i < 300; i++) { asked.push(recipes.shot(crowd)); most = Math.max(most, open()); }
  await new Promise((r) => setTimeout(r, 100)); // 消えかけの音は、鳴り終わるのを待たずに片付く
  const faded = open();
  for (const v of asked) v.stop();
  await new Promise((r) => setTimeout(r, 200));
  // 上限を小さくしても、例外にならず、上限まで鳴らして入れ替える
  out.small = [1, 2, 4, 5].map((maxVoices) => {
    const few = new Mixer(new OfflineAudioContext(2, RATE, RATE), { maxVoices }), held = [];
    let peak = 0;
    try {
      for (let i = 0; i < 20; i++) { held.push(recipes.shot(few)); peak = Math.max(peak, held.filter((v) => !v.done).length); }
      return `${maxVoices}:${peak}${held.at(-1).stopping ? ' 新しい音が鳴らない' : ''}`;
    } catch (e) { return `${maxVoices}:${e.name}`; }
  }).join(' ');
  out.crowd = [most, faded < most, open(), crowd.voices.size].join(' ');
  return out;
})()
'@
  Write-Host "  最大の振れ: $($made.peaks | ConvertTo-Json -Compress)"
  Assert-That 'どの音も鳴り、音割れせず、鳴り終わる' ($made.wrong.Count -eq 0) ($made.wrong -join ' ')
  Assert-That '相手の音は、鳴った側から大きく聞こえ、振り向くと左右が入れ替わる' ($made.side.Count -eq 0) ($made.side -join ' ')
  $f = $made.far
  Assert-That '遠い音ほど小さく、足音は遠くでは鳴らない' ($f[0] -gt $f[1] * 1.3 -and $f[1] -gt $f[2] * 1.3 -and $f[2] -gt 0 -and $f[3] -gt $f[4] * 1.5 -and $f[4] -gt 0 -and $f[5] -eq 0) ($f -join ' ')
  $st = $made.steps; $text = $st | ConvertTo-Json -Compress
  Assert-That 'しゃがみ歩きは10mで聞こえず、歩きは20mで聞こえず、ダッシュは20mでも聞こえて30mで消える' ($st.stepCrouch[0] -gt 0 -and $st.stepCrouch[1] -eq 0 -and $st.stepWalk[1] -gt 0 -and $st.stepWalk[2] -eq 0 -and $st.stepSprint[2] -gt 0 -and $st.stepSprint[3] -eq 0) "4/10/20/30m=$text"
  Assert-That '同じ距離なら、しゃがみ・歩き・ダッシュの順に大きい' ($st.stepWalk[0] -gt $st.stepCrouch[0] * 3 -and $st.stepSprint[0] -gt $st.stepWalk[0] * 1.3)
  Assert-That '着地は、高い所から落ちたほど大きく遠くまで聞こえる' ($made.soft[1] -eq 0 -and $made.soft[0] -gt 0 -and $made.soft[2] -gt $made.soft[0] * 1.5) "20m先で 普通=$($made.soft[0]) 弱=$($made.soft[1]) 強=$($made.soft[2])"
  Assert-That '上の階の足音は低く響き、下の階の足音は軽くなる' ($made.storey[0] -lt $made.storey[1] - 0.05 -and $made.storey[2] -gt $made.storey[1] + 0.05) "低い成分の割合: 下=$($made.storey[0]) 同じ階=$($made.storey[1]) 上=$($made.storey[2])"
  Assert-That '壁や床の向こうの足音は小さくなる' ($made.wallPower[0] -lt $made.wallPower[1] * 0.8) ($made.wallPower -join ' ')
  Assert-That '床の材質で足音が変わる' ([Math]::Abs($made.floors[0] - $made.floors[1]) -gt 0.03 -and [Math]::Abs($made.floors[2] - $made.floors[1]) -gt 0.03) "低い成分の割合: 箱=$($made.floors[0]) 地面=$($made.floors[1]) 板=$($made.floors[2])"
  Assert-That '同じ音でも、毎回少しずつ違う' ($made.vary -ge 3)
  Assert-That '同時に鳴る数は24までで、自分の音を優先する' (($made.cap -join ',') -eq '24,24,24' -and $made.refused) ($made.cap -join ',')
  Assert-That '300音を続けて求めても、消えかけの音を含めて24までで、止めれば全部片付く' ($made.crowd -eq '24 True 0 0') $made.crowd
  Assert-That '上限を1〜5にしても、例外にならず上限を守る' ($made.small -eq '1:1 2:2 4:4 5:5') $made.small
  Assert-That '鳴り終わった音は片付く' (($made.left -join ',') -eq '0,0') ($made.left -join ',')

  Write-Host '--- 音のきっかけ ---'
  # 本物の音を鳴らしながら、名前と渡した値を記録する
  $listen = "(async () => { const { sounds } = await import('./js/view/audio.js'); window.__heard = []; window.__played = {}; for (const k of Object.keys(sounds)) { const play = sounds[k]; sounds[k] = (o) => { const v = play(o); window.__heard.push(k); if (v) window.__played[k] = (window.__played[k] ?? 0) + 1; return v; }; } return 1; })()"
  $heard = "window.__heard.join(' ')"
  function Reset-Heard { Invoke-Js $a 'window.__heard.length = 0; 1' | Out-Null }
  function Test-Heard([string]$name) { Wait-Js $a "window.__heard.includes('$name')" 3 }
  Invoke-Js $a $listen | Out-Null
  $synthetic = Invoke-Js $a @'
(async () => {
  const { Soundscape } = await import('./js/view/soundscape.js'), { sounds } = await import('./js/view/audio.js');
  const calls = [], real = { ...sounds };
  for (const k of Object.keys(sounds)) sounds[k] = (o) => { calls.push([k, o]); return { move() {}, stop() { calls.push(['stop:' + k]); } }; };
  const names = () => calls.splice(0).map(([k]) => k).join(' '), out = {};
  try {
    const s = new Soundscape(), shot = (by, to = [0, 1, -9]) => ({ type: 'shot', by, from: [0, 1, 0], to, scoped: false });
    const play = async (...events) => { events.forEach((e) => s.event(e, 1)); await null; await null; return names(); };
    out.wall = await play(shot(1));
    out.body = await play(shot(1), { type: 'hit', by: 1, target: 2, head: false });
    out.head = await play(shot(1), { type: 'hit', by: 1, target: 2, head: true }, { type: 'kill', by: 1, target: 2 });
    out.sky = await play(shot(1, [0, 101, 0]));
    out.taken = await play(shot(2), { type: 'hit', by: 2, target: 1, head: true });
    out.batch = await play(shot(3), { type: 'hit', by: 3, target: 2, head: false }, shot(3));
    out.scan = await play({ type: 'scan', marks: [] }, { type: 'scan', marks: null }, { type: 'scanned' });
    for (let i = 0; i < 4; i++) s.event(shot(5), 1);
    out.heat = calls.filter(([k]) => k === 'shot').map(([, o]) => o.heat).join(' ');
    await null; await null; names();
    // 自分: 撃たれる、倒される、復活する
    const body = { x: 0, y: 0, z: 0, vy: 0, onGround: true, crouch: 0, sliding: false, blinkWait: 0 }, status = { life: 1, alive: true, hp: 100, scoping: false, scanWait: 0 };
    const own = (b, st) => { s.own({ ...body, ...b }, { ...status, ...st }, 1 / 60); return names(); };
    out.own = [own(), own({}, { hp: 75 }), own({}, { hp: 0, alive: false }), own({}, { hp: 0, alive: false }), own({}, { life: 2 })].join('|');
    // 相手: 歩く、走る、跳ぶ、着地する、滑る、ブリンク
    let t = 0; const p = { id: 2, alive: true, life: 1, x: -20, y: 0, z: -20, crouch: 0, sliding: false };
    const go = (seconds, vx, more = () => {}) => { for (let i = 0; i < seconds * 60; i++) { t += 1 / 60; p.x += vx / 60; more(i / 60); s.others([{ ...p }], 1, t); } const at = calls.every(([k, o]) => k.startsWith('stop') || Array.isArray(o?.at)); return (at ? '' : '位置なし ') + names(); };
    go(0.1, 0);
    out.walk = go(1, 6); out.sprint = go(1, 9); out.creep = go(1, 3, () => { p.crouch = 1; }); p.crouch = 0; go(0.1, 0);
    out.still = go(1, 0);
    out.jump = go(0.8, 0, (s) => { p.y = Math.max(0, 7 * s - 10 * s * s); });
    out.slide = go(0.5, 9, () => { p.sliding = true; p.crouch = 1; }) + '|' + go(0.05, 3, () => { p.sliding = false; });
    p.crouch = 0; p.y = 8; go(0.1, 0);
    out.drop = go(1, 0, (s) => { p.y = Math.max(0, 8 - 10 * s * s); }); // 8m 落ちる。速くてもブリンクとは取り違えない
    out.blink = go(0.15, -24);
    // 相手のいる場所と自分の位置から、階・壁・床を読む。床は、今のマップから条件に合う箱を探して使う
    const { BOXES } = await import('./js/core/map.js'), { footing } = await import('./js/view/footing.js');
    const top = (b) => ({ x: (b.min[0] + b.max[0]) / 2, y: b.max[1], z: (b.min[2] + b.max[2]) / 2 });
    const slab = top(BOXES.filter((b) => b.min[1] > 2.5).sort((a, b) => (b.max[0] - b.min[0]) * (b.max[2] - b.min[2]) - (a.max[0] - a.min[0]) * (a.max[2] - a.min[2]))[0]); // いちばん広い屋根
    const under = { ...slab, y: 0, crouch: 0 }, look = (me, other) => { const o = new Soundscape(); o.own({ ...body, ...me }, status, 1 / 60); names(); return o.from({ crouch: 0, ...other }); };
    const over = look(under, slab), below = look(slab, under), open = look({ x: -14, y: 0, z: -18 }, { x: -6, y: 0, z: -18 });
    out.place = [over.level, over.blocked, over.floor, below.level, below.blocked, below.indoor, open.level, open.blocked, open.floor, open.indoor].join(' ');
    // 落ちた勢いで、着地の強さが変わる。しゃがんで受けると弱まる
    const fell = (vy, crouch = 0) => { own({}, {}); s.own({ ...body, vy, onGround: false, crouch }, status, 1 / 60); calls.length = 0; s.own({ ...body, crouch }, status, 1 / 60); const hit = calls.find(([k]) => k === 'land'); calls.length = 0; return hit[1].strength.toFixed(2); };
    out.fall = [fell(-7), fell(-12), fell(-12, 1)].join(' ');
    // 届く位置が揺れても、進んだ距離ぶんの足音が鳴る。位置の知らせは30Hz、画面は60Hz で、実物と同じ補間を通す
    const { SnapshotBuffer } = await import('./js/core/interpolation.js');
    const travel = (seconds, position) => {
      const o = new Soundscape(), buffer = new SnapshotBuffer();
      calls.length = 0;
      for (let i = 0; i <= seconds * 60; i++) {
        if (i % 2 === 0) buffer.push({ time: i / 60, players: [{ id: 2, alive: true, life: 1, y: 0, z: -18, yaw: 0, pitch: 0, crouch: 0, sliding: false, x: -20 + position(i / 60, i / 2) }] }, i / 60);
        o.others(buffer.sample(i / 60), 1, i / 60);
      }
      const kinds = calls.splice(0).map(([k]) => k);
      return `${kinds.length}${kinds.every((k) => k === 'stepWalk') ? '' : ' ' + [...new Set(kinds)].join()}`;
    };
    const burst = 0.8 / 6, stops = (rest) => (s) => { const n = Math.floor(s / (burst + rest)); return Math.min(10, n + Math.min(1, (s - n * (burst + rest)) / burst)) * 0.8; };
    out.travel = [travel(2.2, (s) => Math.min(12, s * 6)), travel(3, stops(0.1)), travel(9, stops(0.7)), travel(2.2, (s, n) => Math.min(12, Math.floor(n / 2) * 0.4)), travel(3, () => 0)];
    // 範囲の外から滑ってくる相手。本物の音の部品につなぎ、範囲に入ったところから鳴って、相手について動くことを見る
    const { Mixer } = await import('./js/view/mixer.js'), { recipes } = await import('./js/view/audio.js');
    const slideIn = (from, to) => {
      const mixer = new Mixer(new OfflineAudioContext(2, 44100, 44100)), o = new Soundscape(), made = [], mock = sounds.slide;
      sounds.slide = (options) => { const v = recipes.slide(mixer, options); if (v) made.push([v, Math.round(options.at[0])]); return v; };
      for (let i = 0; i <= 60; i++) o.others([{ id: 2, alive: true, life: 1, x: from + (to - from) * i / 60, y: 0, z: 0, crouch: 1, sliding: i > 0 }], 1, 10 + i / 60);
      sounds.slide = mock; calls.length = 0;
      const [v, start] = made[0] ?? [];
      return made.length ? `${made.length}回 ${start}m から ${v.panner.positionX.value.toFixed(0)}m 音量${v.out.gain.value > 0.1 ? 'あり' : 'なし'}` : '0回';
    };
    out.slideIn = [slideIn(30, 20), slideIn(20, 12), slideIn(36, 27)].join(' / ');
    p.x = 15; out.jumpCut = go(1 / 60, 0); p.x = -15; p.life = 2; out.reborn = go(1 / 60, 0);
  } finally { Object.assign(sounds, real); }
  return out;
})()
'@
  Assert-That '着弾は、壁・体・頭・空で分かれる' ($synthetic.wall -eq 'impactWall' -and $synthetic.body -eq 'hit impactBody' -and $synthetic.head -eq 'hit kill impactHead' -and $synthetic.sky -eq '') "壁=$($synthetic.wall) 体=$($synthetic.body) 頭と撃破=$($synthetic.head) 空=$($synthetic.sky)"
  Assert-That '自分が受けた弾に着弾の音は重ねず、続けて届いた射撃も取り違えない' ($synthetic.taken -eq 'shot' -and $synthetic.batch -eq 'shot shot impactBody impactWall') "$($synthetic.taken) / $($synthetic.batch)"
  Assert-That '透視は、使った側と見られた側で違う音になり、使えなかったときは鳴らない' ($synthetic.scan -eq 'scan scanned') $synthetic.scan
  Assert-That '相手の連射でも、音が少しずつ変わる' ($synthetic.heat -eq '0 0.125 0.25 0.375') $synthetic.heat
  Assert-That '出現・ダメージ・倒された・復活が1回ずつ鳴る' ($synthetic.own -eq 'respawn|hurt|death||respawn') $synthetic.own
  Assert-That '相手の足音は、歩き・ダッシュ・しゃがみで変わり、止まれば鳴らない' ($synthetic.walk -match '^(stepWalk ?){2,3}$' -and $synthetic.sprint -match '^(stepSprint ?){3,4}$' -and $synthetic.creep -match '^crouch (stepCrouch ?){1,3}$' -and $synthetic.still -eq '') "$($synthetic.walk) / $($synthetic.sprint) / $($synthetic.creep) / $($synthetic.still)"
  Assert-That '相手のジャンプ・着地・スライディング・ブリンクが鳴る' ($synthetic.jump -eq 'jump land' -and $synthetic.drop -eq 'land' -and $synthetic.slide -like 'slide|stop:slide*' -and $synthetic.blink -match '\bblink\b') "$($synthetic.jump) / 落下=$($synthetic.drop) / $($synthetic.slide) / $($synthetic.blink)"
  $tr = $synthetic.travel; $n = @($tr | ForEach-Object { [int]("$_" -replace '\D.*$', '') })
  Assert-That '小刻みに止まっても、位置の更新が揺れても、進んだ距離ぶんの足音が鳴る' ($n[0] -in 5, 6 -and $n[1] -in 3, 4 -and $n[2] -ge 3 -and $n[3] -in 5, 6 -and $n[4] -eq 0 -and -not ($tr -match ' ')) "続けて12m / 0.1秒ずつ止まって8m / 0.7秒ずつ止まって8m / 0.4mずつ飛んで12m / 立ち止まり = $($tr -join ' / ')"
  Assert-That '範囲の外から滑ってきた相手の音が、範囲に入ったところから1回だけ鳴り、相手について動く' ($synthetic.slideIn -eq '1回 24m から 20m 音量あり / 1回 20m から 12m 音量あり / 0回') $synthetic.slideIn
  Assert-That '上下の階・間の床・屋内・床の材質を、マップの形から読む' ($synthetic.place -eq '1 true deck -1 true true 0 false ground false') $synthetic.place
  Assert-That '着地は落ちた勢いで強くなり、しゃがんで受けると弱まる' ($synthetic.fall -eq '0.31 0.63 0.38') $synthetic.fall
  Assert-That '相手が復活や通信の途切れで飛び移っても、動きの音は鳴らない' ($synthetic.jumpCut -eq '' -and $synthetic.reborn -eq '') "$($synthetic.jumpCut) / $($synthetic.reborn)"

  Invoke-Click $a '#solo'
  if (-not (Wait-Js $a '!!window.__debug.state()?.latest' 10)) { throw '1人用が始まりません' }
  Disable-PointerLock $a
  Assert-That '遊び始めると音が動き出す' (Wait-Js $a "window.__debug.audio()?.state === 'running'" 5)
  Move-ToFrontSide $a -14
  Invoke-Js $a "window.__debug.aim(-Math.PI / 2, 0); 1" | Out-Null
  Reset-Heard; Invoke-Hold $a 'KeyW' 900
  Assert-That '歩くと足音が鳴る' ((Invoke-Js $a $heard) -match '^(stepWalk ?){2,4}$') (Invoke-Js $a $heard)
  Reset-Heard; Send-Key $a 'KeyW' 'keyDown'; Send-Key $a 'ShiftLeft' 'keyDown' 8; Start-Sleep -Milliseconds 600; Send-Key $a 'KeyC' 'keyDown'
  Test-Heard 'slide' | Out-Null; Start-Sleep -Milliseconds 200
  foreach ($key in 'KeyW', 'ShiftLeft', 'KeyC') { Send-Key $a $key 'keyUp' }
  $run = Invoke-Js $a $heard
  Assert-That 'ダッシュの足音とスライディングが鳴る' ($run -match 'stepSprint' -and $run -match '\bslide\b') $run
  Start-Sleep -Milliseconds 400
  Reset-Heard; Invoke-Hold $a 'KeyC' 400; Start-Sleep -Milliseconds 300
  Assert-That 'しゃがむときと立つときに鳴る' ((Invoke-Js $a $heard) -eq 'crouch crouch') (Invoke-Js $a $heard)
  Reset-Heard; Invoke-Hold $a 'Space' 60; Start-Sleep -Milliseconds 120; Invoke-Hold $a 'Space' 60
  $ready = Test-Heard 'blinkReady'
  $air = Invoke-Js $a $heard
  Assert-That 'ジャンプ・ブリンク・着地・待ち時間の終わりが鳴る' ($ready -and $air -match '^jump blink (step\w+ )*land (step\w+ )*blinkReady$') $air
  Reset-Heard; Invoke-Js $a "window.__debug.aim(-Math.PI / 2, -0.4); 1" | Out-Null; Invoke-Click $a
  $wall = Test-Heard 'impactWall'
  Send-Mouse $a 'mousePressed' 640 360 'right'; Start-Sleep -Milliseconds 300; Invoke-Click $a; Start-Sleep -Milliseconds 200; Send-Mouse $a 'mouseReleased' 640 360 'right'; Start-Sleep -Milliseconds 200
  $gun = Invoke-Js $a $heard
  Assert-That '射撃・着弾・スコープ・全弾の一発・リロードが鳴る' ($wall -and $gun -match '^shot impactWall scope heavyShot reload impactWall scope$') $gun
  Reset-Heard; Invoke-Hold $a 'KeyE' 60
  Assert-That '透視を使うと鳴り、12秒後に使えるようになった合図が鳴る' ((Test-Heard 'scan') -and (Wait-Js $a "window.__heard.includes('scanReady')" 15)) (Invoke-Js $a $heard)
  $silent = Invoke-Js $a "['stepWalk', 'stepSprint', 'slide', 'crouch', 'jump', 'land', 'blink', 'blinkReady', 'shot', 'heavyShot', 'impactWall', 'scope', 'reload', 'scan', 'scanReady'].filter((k) => !window.__played[k]).join(' ')"
  Assert-That '頼んだ音が実際に音の部品まで届いている' ($silent -eq '') $silent
  $over = Invoke-Js $a "(async () => { const { sounds } = await import('./js/view/audio.js'); let most = 0; const made = []; for (let i = 0; i < 300; i++) { made.push(sounds.shot(), sounds.stepWalk({ at: [0, 0, 0] })); most = Math.max(most, window.__debug.audio().voices, made.filter((v) => v && !v.done).length); } return most; })()"
  Assert-That '一度に600回頼んでも24で止まり、鳴り終わると0に戻る' ($over -eq 24 -and (Wait-Js $a 'window.__debug.audio().voices === 0' 5)) "最大=$over"

  Write-Host '--- 音量 ---'
  $volumes = "(() => { const v = window.__debug.audio(); return [...document.querySelectorAll('.volume input')].map((i) => i.value + ':' + i.nextElementSibling.textContent).join(' ') + ' ' + localStorage.getItem('volume.master') + ' ' + localStorage.getItem('volume.effects') + (v ? ' ' + v.master.toFixed(3) + ' ' + v.effects.toFixed(3) : ''); })()"
  $before = Invoke-Js $a $volumes
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Reset-Heard
  $bar = Invoke-Js $a "(() => { const r = document.querySelector('#pause .volume input[name=master]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()"
  Send-Mouse $a 'mousePressed' $bar[0] $bar[1]; Send-Mouse $a 'mouseReleased' $bar[0] $bar[1] # 真ん中を押すと50
  $sample = Test-Heard 'shot'
  Invoke-Js $a "(() => { const i = document.querySelector('#pause .volume input[name=effects]'); i.value = 0; i.dispatchEvent(new Event('input')); return 1; })()" | Out-Null
  $after = Invoke-Js $a $volumes
  Save-Shot $a 'sound-pause'
  Assert-That '一時停止の画面で音量を変えると、すぐ効き、保存され、タイトル側にも映る' ($before -eq '80:80 80:80 80:80 80:80   0.640 0.640'.Replace('   ', ' null null ') -and $after -eq '50:50 0:0 50:50 0:0 50 0 0.250 0.000') "$before -> $after"
  Assert-That '音量を決めると、見本の音が鳴る' $sample
  Open-Game $a '?debug=1&bots=0'
  $kept = Invoke-Js $a $volumes
  Invoke-Js $a "document.querySelector('#menu .panel').scrollTop = 0; 1" | Out-Null
  Save-Shot $a 'sound-title'
  Invoke-Click $a '#solo'; Wait-Js $a "window.__debug.audio()?.state === 'running'" 5 | Out-Null
  Assert-That '開き直しても音量を覚えていて、遊び始めた音に効く' ($kept -eq '50:50 0:0 50:50 0:0 50 0' -and (Invoke-Js $a $volumes) -eq '50:50 0:0 50:50 0:0 50 0 0.250 0.000') "$kept"
  Invoke-Js $a "localStorage.setItem('volume.master', 'abc'); localStorage.setItem('volume.effects', '999'); 1" | Out-Null
  Open-Game $a '?debug=1&bots=0'
  Assert-That '保存した値が壊れていれば、初めの音量に戻る' ((Invoke-Js $a $volumes) -like '80:80 80:80*') (Invoke-Js $a $volumes)

  }
  if ($Part -eq 'solo') {
  Write-Host '--- 確認用のボット数の指定 ---'
  foreach ($case in @(@('0', 0), @('50', 3), @('-1', 3))) {
    Open-Game $a "?debug=1&bots=$($case[0])"
    Invoke-Click $a '#solo'
    $ready = Wait-Js $a '!!window.__debug.state()?.latest'
    $count = Invoke-Js $a 'window.__debug.state().latest.players.filter(p => p.bot).length'
    Assert-That "bots=$($case[0]) ならボットは$($case[1])体" ($ready -and $count -eq $case[1]) "${count}体"
  }
  Write-Host '--- 1人で遊ぶ ---'
  Open-Game $a
  Save-Shot $a '1-title'
  Invoke-Click $a '#solo'
  Assert-That '試合が始まる' (Wait-Js $a '!!window.__debug.state()?.latest && window.__debug.state().alive')
  $locked = Wait-Js $a '!!document.pointerLockElement' 2
  if ($locked) {
    $yaw = (Get-State $a).yaw
    Send-Cdp $a 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = 640; y = 360 } | Out-Null
    Send-Cdp $a 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = 740; y = 360 } | Out-Null
    Assert-That 'マウスで視点が回る' ([Math]::Abs((Get-State $a).yaw - $yaw) -gt 0.05)
  } else { Assert-That 'マウスを固定できる' $false }
  Disable-PointerLock $a
  $s0 = Get-State $a
  Assert-That 'ボットが3体いる' (@($s0.latest.players | Where-Object bot).Count -eq 3)
  Invoke-Hold $a 'KeyW' 700
  $s1 = Get-State $a
  Assert-That 'Wで前に進む' ([Math]::Abs($s1.body.x - $s0.body.x) + [Math]::Abs($s1.body.z - $s0.body.z) -gt 1)
  Invoke-Hold $a 'KeyD' 500
  $s2 = Get-State $a
  Assert-That 'Dで横に進む' ([Math]::Abs($s2.body.x - $s1.body.x) + [Math]::Abs($s2.body.z - $s1.body.z) -gt 0.5)
  Send-Key $a 'Space' 'keyDown'; Start-Sleep -Milliseconds 250; $jump = Get-State $a; Send-Key $a 'Space' 'keyUp'
  Assert-That 'Spaceで跳ぶ' ($jump.body.y -gt 0.3) "高さ=$([Math]::Round($jump.body.y, 2))"
  Invoke-Click $a
  Start-Sleep -Milliseconds 200
  $s = Get-State $a
  Assert-That 'クリックで撃つと弾が減る' ($s.ammo -lt 12) "残り=$($s.ammo) 生存=$($s.alive) 体力=$($s.hp)"
  Invoke-Hold $a 'KeyR' 100
  Assert-That 'Rでリロードが始まる' (Get-State $a).reloading
  Assert-That 'リロードが終わると12発' (Wait-Js $a 'window.__debug.state().ammo === 12' 5)
  Assert-That 'ボットが動く' (Wait-Js $a "(() => { const l = window.__debug.state().latest; const now = JSON.stringify(l.players.filter(p => p.bot).map(p => [p.x.toFixed(0), p.z.toFixed(0)])); window.__botStart ??= now; return now !== window.__botStart; })()" 8)
  # 撃てる位置にいるボットを探して撃つ
  $hit = Wait-Js $a @'
(() => {
  const s = window.__debug.state(); if (!s.alive) return false;
  return window.__rayReady ? true : (import('./js/core/physics.js').then((m) => { window.__phys = m; window.__rayReady = true; }), false);
})()
'@ 10
  $damaged = $false; $end = (Get-Date).AddSeconds(45)
  $findBot = @'
(() => {
  const s = window.__debug.state(); if (!s.alive) return 0;
  const eye = [s.body.x, s.body.y + 1.6, s.body.z];
  for (const p of s.shown) {
    if (!p.bot || !p.alive) continue;
    const to = [p.x - eye[0], p.y + 0.9 - eye[1], p.z - eye[2]], d = Math.hypot(...to);
    if (window.__phys.rayMap(eye, to.map(v => v / d)) > d) return p.id;
  }
  return 0;
})()
'@
  while (-not $damaged -and (Get-Date) -lt $end) {
    $target = Invoke-Js $a $findBot
    if ($target) {
      # ボット同士の命中を数えないよう、この射撃の後に「自分」が「狙ったボット」へ当てた知らせだけを見る
      $from = Invoke-Js $a 'window.__debug.events.length'
      Set-AimAt $a $target; Invoke-Click $a
      Start-Sleep -Milliseconds 100
      $damaged = Invoke-Js $a "(() => { const s = window.__debug.state(); const t = s.latest.players.find(p => p.id === $target); return (t.hp < 100 || t.deaths > 0) && window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === s.myId && e.target === $target); })()"
    }
    Start-Sleep -Milliseconds 50
  }
  Assert-That '自分が撃った弾で、狙ったボットの体力が減る' $damaged
  Assert-That 'ボットの弾で自分の体力が減る' (Wait-Js $a '(() => { const s = window.__debug.state(); return s.hp < 100 || s.latest.players.find(p => p.id === s.myId).deaths > 0; })()' 45)
  Save-Shot $a '2-solo'

  # スコープの一発でボットを倒し、ボットにも倒されるまで続け、出た名前を撃破の知らせと比べる
  Watch-Kills $a
  $end = (Get-Date).AddSeconds(90)
  do {
    $target = Invoke-Js $a $findBot
    if ($target -and (Get-State $a).ammo -eq 12) {
      Send-Mouse $a 'mousePressed' 640 360 'right'; Set-AimAt $a $target; Invoke-Click $a; Send-Mouse $a 'mouseReleased' 640 360 'right'
    }
    Start-Sleep -Milliseconds 50
    $kills = Invoke-Js $a 'window.__killsMatch()'
  } while (($kills.killed -eq 0 -or $kills.by -eq 0) -and (Get-Date) -lt $end)
  Wait-Frame $a
  $kills = Invoke-Js $a 'window.__killsMatch()'
  Assert-That '倒したボットと、自分を倒したボットの名前が、撃破の記録どおりに出る' ($kills.ok -and $kills.killed -gt 0 -and $kills.by -gt 0) $kills.text

  # サーチ。ボットに撃たれながら待つので、倒れても困らない最後に試す。遠い角に出ると誰にも届かないことがあるので、近くにボットが来るまで待ってから使う
  # 使った直後に自分か相手が倒れると影が消えるので、そのときは待ち時間が明けてから使い直す
  for ($try = 0; $try -lt 3; $try++) {
    $near = Wait-Js $a "(() => { const s = window.__debug.state(); return window.__debug.scan().wait === 0 && s.alive && s.hp > 25 && s.latest.players.some(p => p.bot && p.alive && Math.hypot(p.x - s.body.x, p.y - s.body.y, p.z - s.body.z) < 22); })()" 60
    if (-not $near) { break }
    Invoke-Hold $a 'KeyE' 60
    $shown = Wait-Js $a "window.__debug.scan().shown > 0 && document.querySelector('#scan').classList.contains('active') && document.querySelector('#found').textContent.includes('見つけました')" 2
    if ($shown) { break }
  }
  Save-Shot $a '13-scan'
  Assert-That 'Eで近くのボットの影が出て、アイコンが効果中になる' ($near -and $shown) "近くにボット=$near 表示=$shown $(Invoke-Js $a "(() => { const s = window.__debug.state(), v = window.__debug.scan(); return [document.querySelector('#scan').className, document.querySelector('#found').textContent, '影=' + v.shown, '見つけた数=' + v.marks.length, '体力=' + s.hp, '最寄り=' + Math.min(...s.latest.players.filter(p => p.bot && p.alive).map(p => Math.hypot(p.x - s.body.x, p.y - s.body.y, p.z - s.body.z))).toFixed(1)].join(' '); })()")"
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Hold $a 'KeyE' 60
  Assert-That '影は3秒ほどで消え、待っている間のEは効かない' ((Wait-Js $a 'window.__debug.scan().shown === 0' 4) -and (Invoke-Js $a "window.__debug.scan().wait > 5 && !window.__debug.events.slice($from).some(e => e.type === 'scan')"))
  Wait-Frame $a
  $icon = Invoke-Js $a "(() => { const e = document.querySelector('#scan'), left = +e.querySelector('.seconds').textContent; return { state: e.className, left, near: Math.abs(left - window.__debug.scan().wait) <= 1.1 }; })()"
  Assert-That '影が消えた後は、透視のアイコンに残り秒数が出る' ($icon.state -match 'cooling|off' -and $icon.left -gt 0 -and $icon.near) "$($icon.state) 残り=$($icon.left)"
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  if (Invoke-Js $a "document.querySelector('#pause').hidden") { Invoke-Js $a 'document.exitPointerLock()' | Out-Null }
  Assert-That 'Escでメニューが出る' (Wait-Js $a "!document.querySelector('#pause').hidden" 3)
  Invoke-Click $a '#leave'
  Assert-That '退出するとタイトルに戻る' (Wait-Js $a "!document.querySelector('#menu').hidden" 3)

  }
  if ($Part -eq 'online') {
  Write-Host '--- オンライン対戦 ---'
  Open-Game $a
  Disable-PointerLock $a
  Invoke-Js $a "document.querySelector('#name').value = 'おや'; 1" | Out-Null
  Invoke-Click $a '#create'
  Assert-That '部屋を作れる' (Wait-Js $a "!document.querySelector('#pause').hidden && !document.querySelector('#invite').hidden" 30) (Invoke-Js $a "document.querySelector('#status').textContent")
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  $url = Invoke-Js $a "document.querySelector('#inviteUrl').value"
  Assert-That '招待URLにコードが入る' ($url -like "*room=$code*") $code
  Save-Shot $a '3-invite'
  Invoke-Click $a '#resume'
  Open-Game $b "?debug=1&room=$code"
  Disable-PointerLock $b
  Invoke-Js $b "document.querySelector('#name').value = 'さんか'; 1" | Out-Null
  Invoke-Click $b '#join'
  Assert-That 'URLから部屋に入れる' (Wait-Js $b '!!window.__debug.state()?.latest' 40) (Invoke-Js $b "document.querySelector('#status').textContent")
  if (-not (Invoke-Js $b '!!window.__debug.state()')) { throw '参加できないので中断します' }
  Assert-That '両方の画面に2人いる' ((Wait-Js $a 'window.__debug.state().latest.players.length === 2' 5) -and (Wait-Js $b 'window.__debug.state().latest.players.length === 2' 5))
  $idA = (Get-State $a).myId; $idB = (Get-State $b).myId

  Move-ToFrontSide $a -6
  Move-ToFrontSide $b 6
  Start-Sleep -Milliseconds 500
  Wait-Frame $a; Wait-Frame $b
  $pa = (Get-State $a).body; $pb = (Get-State $b).body
  $seenB = (Get-State $a).shown | Where-Object id -eq $idB
  $seenA = (Get-State $b).shown | Where-Object id -eq $idA
  Assert-That '参加者の移動が親の画面に届く'([Math]::Abs($seenB.x - $pb.x) + [Math]::Abs($seenB.z - $pb.z) -lt 0.5) "画面=($($seenB.x), $($seenB.z)) 実際=($($pb.x), $($pb.z))"
  Assert-That '親の移動が参加者の画面に届く' ([Math]::Abs($seenA.x - $pa.x) + [Math]::Abs($seenA.z - $pa.z) -lt 0.5)

  # サーチ。2人がほぼ同時に使っても、どちらの画面にも自分の結果と見られた警告の両方が残る。自分宛てでない知らせは届かない
  Invoke-Js $a 'window.__debug.aim(0, 0)' | Out-Null; Invoke-Js $b 'window.__debug.aim(0, 0)' | Out-Null # 奥を向く。相手は、親から見て右、参加者から見て左
  $realA = (Get-State $a).body; $realB = (Get-State $b).body
  Send-Key $b 'KeyE' 'keyDown'; Send-Key $a 'KeyE' 'keyDown'; Send-Key $b 'KeyE' 'keyUp'; Send-Key $a 'KeyE' 'keyUp'
  $lines = "(() => { const seen = document.querySelector('#seen'), found = document.querySelector('#found'); return !seen.hidden && seen.textContent === '位置を見られました' && !found.hidden && found.textContent.includes('近いのはSIDE ') && seen.getBoundingClientRect().bottom <= found.getBoundingClientRect().top; })()"
  $bothB = Wait-Js $b $lines.Replace('SIDE', '左') 1; $bothA = Wait-Js $a $lines.Replace('SIDE', '右') 1
  Save-Shot $b '14-guest-scan'; Save-Shot $a '15-host-scan'
  Assert-That '同時にサーチを使っても、結果と見られた警告が両方の画面に並ぶ' ($bothA -and $bothB) "親=$bothA 参加者=$bothB"
  foreach ($case in @(@('参加者', $b, $idA, $realA), @('親', $a, $idB, $realB))) {
    $mark = (Invoke-Js $case[1] 'window.__debug.scan()').marks[0]
    $private = Invoke-Js $case[1] "(() => { const s = window.__debug.state(), mine = window.__debug.events.filter(e => e.only); return window.__debug.scan().shown === 1 && mine.length === 2 && mine.every(e => e.only === s.myId); })()"
    Assert-That "$($case[0])のサーチで、相手の位置が自分にだけ届く" ($private -and $mark.id -eq $case[2] -and [Math]::Abs($mark.x - $case[3].x) + [Math]::Abs($mark.z - $case[3].z) -lt 0.5) "影=($([Math]::Round($mark.x, 1)), $([Math]::Round($mark.z, 1)))"
  }
  # 画面を書き換えて待ち時間を無視しても、親は位置を渡さない
  $from = Invoke-Js $b 'window.__debug.events.length'
  Invoke-Js $b "window.__debug.forceScan(); 1" | Out-Null
  Assert-That '待ち時間を無視した参加者に、親が位置を渡さない' (Wait-Js $b "window.__debug.events.slice($from).some(e => e.type === 'scan' && e.marks === null && e.wait > 0)" 3)
  Start-Sleep -Milliseconds 2500 # 影が消え、狙う画面に残らないようにする

  # 参加者が真上へブリンクすると、親の画面でも高く上がり、着地まで見える
  Invoke-Js $a "(() => { window.__top = 0; window.__watch = setInterval(() => { const p = window.__debug.state().shown.find((p) => p.id === $idB); if (p) window.__top = Math.max(window.__top, p.y); }, 10); return 1; })()" | Out-Null
  Invoke-Js $b 'window.__debug.aim(0, 1.5)' | Out-Null
  Invoke-Hold $b 'Space' 80; Start-Sleep -Milliseconds 80; Invoke-Hold $b 'Space' 80; Start-Sleep -Milliseconds 1200
  $top = Invoke-Js $a 'clearInterval(window.__watch), window.__top'
  Assert-That '参加者の上へのブリンクが、親の画面でも高く上がって見える' ($top -gt 3.4 -and $top -lt 5 -and (Wait-Js $a "window.__debug.state().shown.find((p) => p.id === $idB).y < 0.01" 2)) "高さ=$([Math]::Round($top, 1))"

  # 連射の拡散: 参加者が誰もいない方へ撃ち続ける。同じ射撃の知らせ(撃った位置と着弾点)が両方に届き、参加者の画面に出ている輪の中に収まる
  $fromA = Invoke-Js $a 'window.__debug.events.length'; $fromB = Invoke-Js $b 'window.__debug.events.length'
  Invoke-Js $b "(() => { window.__debug.aim(0.5, 0.4); window.__ring = 0; const watch = () => { window.__ring = Math.max(window.__ring, window.__debug.state().spread); if (!window.__ringDone) requestAnimationFrame(watch); }; watch(); return 1; })()" | Out-Null
  Send-Mouse $b 'mousePressed' 640 360; Start-Sleep -Milliseconds 1700
  # 弾が尽きて輪が縮む前に、写しより先に測る。幅は、視野の角度75度から求めた値と比べる
  $ring = Invoke-Js $b "new Promise((r) => requestAnimationFrame(r)).then(() => ({ width: document.querySelector('#spread').getBoundingClientRect().width, expected: Math.tan(window.__debug.state().spread) / Math.tan(37.5 * Math.PI / 180) * innerHeight }))"
  Save-Shot $b '11-spread'
  Send-Mouse $b 'mouseReleased' 640 360; Start-Sleep -Milliseconds 300
  $shotsOf = { param($page, $from) Invoke-Js $page "JSON.stringify(window.__debug.events.slice($from).filter(e => e.type === 'shot' && e.by === $idB).map(e => [e.from, e.to]))" }
  $pathA = & $shotsOf $a $fromA; $pathB = & $shotsOf $b $fromB
  $spread = Invoke-Js $b @"
(async () => {
  window.__ringDone = true;
  const { lookDir } = await import('./js/core/physics.js'), l = lookDir(0.5, 0.4);
  const off = ($pathB).map(([from, to]) => { const v = to.map((n, i) => n - from[i]), d = Math.hypot(...v); return Math.acos(Math.min(1, v.reduce((s, n, i) => s + n * l[i], 0) / d)); });
  return { count: off.length, first: off[0], max: Math.max(...off), ring: window.__ring };
})()
"@
  Assert-That '参加者が撃ち続けると散り、同じ着弾点が両方の画面に届く' ($pathA -eq $pathB -and $spread.count -ge 5 -and $spread.first -lt 1e-4 -and $spread.max -gt 0.005) "$($spread.count)発 最大のずれ=$([Math]::Round($spread.max, 4))"
  Assert-That '散った弾が、参加者の画面の輪の中に収まる' ($ring.width -gt 20 -and [Math]::Abs($ring.width - $ring.expected) -lt 6 -and $spread.max -le $spread.ring + 1e-4) "輪=$([Math]::Round($spread.ring, 4)) 幅=$([Math]::Round($ring.width))px 式=$([Math]::Round($ring.expected))px"
  Assert-That '撃つのをやめると輪が消える' (Wait-Js $b "window.__debug.state().spread === 0 && document.querySelector('#spread').style.opacity === '0'" 2)
  Invoke-Hold $b 'KeyR' 100
  if (-not (Wait-Js $b 'window.__debug.state().ammo === 12' 5)) { throw '参加者のリロードが終わりません' }

  # 参加者 -> 親
  Set-AimAt $b $idA; Invoke-Click $b
  Assert-That '参加者の命中が親の体力に反映' (Wait-Js $a 'window.__debug.state().hp < 100' 5)
  Start-Sleep -Milliseconds 300
  $hpA = (Get-State $a).hp
  $hpAonB = ((Get-State $b).latest.players | Where-Object id -eq $idA).hp
  Assert-That '体力が両画面で一致' ($hpA -eq $hpAonB) "親=$hpA 参加者の画面=$hpAonB"
  # 撃たれた向き。参加者が4つの向きを向き直しながら、親のいる方を弧が指し続けるかを見る
  $shooter = (Get-State $a).body
  Invoke-Js $b @"
(() => {
  const frame = () => new Promise((r) => requestAnimationFrame(r)), arc = () => document.querySelector('#hurtFrom path.main');
  window.__from = window.__debug.events.length;
  window.__hurt = (async () => {
    for (const end = performance.now() + 5000; !arc() && performance.now() < end;) await frame();
    const { body } = window.__debug.state(), toward = Math.atan2(body.x - $($shooter.x), body.z - $($shooter.z)), seen = [];
    for (const turn of [0, Math.PI / 2, Math.PI, -Math.PI / 2]) { // 左へ turn だけ向くと、相手は右へ turn の向きになる
      window.__debug.aim(toward + turn, 0); await frame(); await frame();
      const r = arc()?.getBoundingClientRect(); if (!r) return { worst: 9, seen };
      const angle = Math.atan2(r.x + r.width / 2 - innerWidth / 2, innerHeight / 2 - r.y - r.height / 2), off = angle - turn;
      seen.push(Math.round(angle * 180 / Math.PI)); window.__worst = Math.max(seen.length > 1 ? window.__worst : 0, Math.abs(Math.atan2(Math.sin(off), Math.cos(off))));
    }
    return { worst: window.__worst, seen, from: window.__debug.events.slice(window.__from).find((e) => e.type === 'hit' && e.target === $idB)?.from };
  })();
  return 1;
})()
"@ | Out-Null
  Set-AimAt $a $idB; Invoke-Click $a
  $hurt = Invoke-Js $b 'window.__hurt'
  Assert-That '親が撃った位置が、ダメージと一緒に参加者へ届く' ($hurt.from -and [Math]::Abs($hurt.from[0] - $shooter.x) + [Math]::Abs($hurt.from[2] - $shooter.z) -lt 0.01) "届いた位置=($($hurt.from -join ', '))"
  Assert-That '参加者がどちらを向いても、弧が親のいる方を指す' ($hurt.seen.Count -eq 4 -and $hurt.worst -lt 0.02) "弧の角度=$($hurt.seen -join ', ')"
  Start-Sleep -Milliseconds 300
  # 親 -> 参加者(倒すまで)
  Watch-Kills $a; Watch-Kills $b
  for ($i = 0; $i -lt 8 -and (Get-State $b).alive; $i++) { Set-AimAt $a $idB; Invoke-Click $a; Start-Sleep -Milliseconds 300 }
  Assert-That '親が参加者を倒せる' (-not (Get-State $b).alive)
  Save-Shot $b '4-guest-dead'
  $scoreA = (Get-State $a).latest.players | ForEach-Object { "$($_.id):$($_.kills)/$($_.deaths)" }
  Start-Sleep -Milliseconds 200
  $scoreB = (Get-State $b).latest.players | ForEach-Object { "$($_.id):$($_.kills)/$($_.deaths)" }
  Assert-That '得点が両画面で一致' (($scoreA -join ' ') -eq ($scoreB -join ' ') -and ($scoreA -contains "${idA}:1/0")) "親=$($scoreA -join ' ') 参加者=$($scoreB -join ' ')"
  Assert-That '参加者が復活する' (Wait-Js $b 'window.__debug.state().alive && window.__debug.state().hp === 100' 8)
  # 復活後の無敵。どちらの画面にも出て、ほかの操作では終わらず、右クリックで両方から消える
  $selfOn = "window.__debug.state().latest.players.find(p => p.id === window.__debug.state().myId).guard > 0 && !document.querySelector('#guard').hidden"
  $selfOff = "window.__debug.state().latest.players.find(p => p.id === window.__debug.state().myId).guard === 0 && document.querySelector('#guard').hidden"
  $shownOn = (Wait-Js $b $selfOn 2) -and (Wait-Js $a "window.__debug.glowing($idB)" 2)
  Invoke-Hold $b 'Space' 60; Invoke-Hold $b 'KeyW' 100
  $still = (Invoke-Js $b $selfOn) -and (Invoke-Js $a "window.__debug.glowing($idB)")
  Send-Mouse $b 'mousePressed' 640 360 'right'
  $left = Invoke-Js $a "window.__debug.state().latest.players.find(p => p.id === $idB).guard" # 5秒たって終わったのではないことを見る
  $gone = (Wait-Js $b $selfOff 1) -and (Wait-Js $a "!window.__debug.glowing($idB)" 1)
  Send-Mouse $b 'mouseReleased' 640 360 'right'
  Assert-That '復活した参加者の無敵が両方の画面に出て、移動やジャンプでは終わらない' ($shownOn -and $still)
  Assert-That '参加者の右クリックで、無敵が両方の画面から消える' $gone "押した直後に親が持っていた残り=$left"

  # 動いている相手への命中(画面に映った位置を撃つ)
  Move-ToFrontSide $b 6
  Start-Sleep -Milliseconds 500
  $before = ((Get-State $a).latest.players | Where-Object id -eq $idB).hp
  Invoke-Js $b 'window.__debug.aim(0, 0)' | Out-Null
  Send-Key $b 'KeyA' 'keyDown'
  Start-Sleep -Milliseconds 250
  Set-AimAt $a $idB; Invoke-Click $a
  Send-Key $b 'KeyA' 'keyUp'
  Start-Sleep -Milliseconds 400
  $after = ((Get-State $a).latest.players | Where-Object id -eq $idB).hp
  Assert-That '横に動く相手にも映った位置で当たる' ($after -lt $before) "体力 $before -> $after"
  Save-Shot $a '5-host-view'

  # 姿勢の同期: 参加者がしゃがむ -> 親の画面で低くなり、立った頭の高さの弾は外れ、低い胴には当たる
  Move-ToFrontSide $b 6
  Invoke-Js $b 'window.__debug.aim(Math.PI / 2, 0)' | Out-Null
  Send-Key $b 'KeyC' 'keyDown'
  Assert-That '参加者のしゃがみが親の画面に届く' (Wait-Js $a "window.__debug.state().shown.find(p => p.id === $idB).crouch === 1" 3)
  Save-Shot $a '9-guest-crouch'
  $hp = { ((Get-State $a).latest.players | Where-Object id -eq $idB).hp }
  $h0 = & $hp
  Set-AimAt $a $idB 1.6; Invoke-Click $a; Start-Sleep -Milliseconds 300; $h1 = & $hp
  Set-AimAt $a $idB 0.5; Invoke-Click $a; Start-Sleep -Milliseconds 300; $h2 = & $hp
  Assert-That 'しゃがんだ相手には、頭上の弾は外れ低い弾は当たる' ($h1 -eq $h0 -and $h2 -eq $h0 - 25) "体力 $h0 -> $h1 -> $h2"
  Send-Key $b 'KeyC' 'keyUp'
  Assert-That '参加者が立つと親の画面でも戻る' (Wait-Js $a "window.__debug.state().shown.find(p => p.id === $idB).crouch === 0" 3)
  # 参加者のスライディング(親から見て横向きになるよう、西へ滑る)
  Send-Key $b 'KeyW' 'keyDown'; Send-Key $b 'ShiftLeft' 'keyDown' 8; Start-Sleep -Milliseconds 200; Send-Key $b 'KeyC' 'keyDown'
  Assert-That '参加者のスライディングが親の画面に届く' (Wait-Js $a "(() => { const p = window.__debug.state().shown.find(p => p.id === $idB); return p.sliding && p.crouch > 0.9; })()" 2)
  Save-Shot $a '10-guest-slide'
  foreach ($key in 'KeyW', 'ShiftLeft', 'KeyC') { Send-Key $b $key 'keyUp' }
  # 横から、滑っている参加者の頭(中心より少し後ろ)を撃つ
  Move-To $a 8 -18; Move-To $a 8 -13
  Move-ToFrontSide $b 14
  Start-Sleep -Milliseconds 300
  Invoke-Js $b 'window.__debug.aim(Math.PI / 2, 0)' | Out-Null
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Js $a @"
(() => {
  const step = () => {
    const s = window.__debug.state(), t = s.shown.find((p) => p.id === $idB);
    const dx = t.x + 0.1 - s.body.x, dz = t.z - s.body.z; // 西へ滑るので、後ろは +x
    window.__debug.aim(Math.atan2(-dx, -dz), Math.atan2(1.0 - 1.6, Math.hypot(dx, dz)));
    const shot = window.__debug.events.slice($from).some((e) => e.type === 'shot' && e.by === s.myId);
    if (t.sliding && t.crouch === 1 && !shot) document.dispatchEvent(new MouseEvent('mousedown', { button: 0, bubbles: true }));
    if (shot) { document.dispatchEvent(new MouseEvent('mouseup', { button: 0, bubbles: true })); return; }
    requestAnimationFrame(step);
  };
  step(); return 1;
})()
"@ | Out-Null
  Send-Key $b 'KeyW' 'keyDown'; Send-Key $b 'ShiftLeft' 'keyDown' 8; Start-Sleep -Milliseconds 200; Send-Key $b 'KeyC' 'keyDown'
  Assert-That '横に滑る相手の頭に、映った位置で当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.head && e.target === $idB)" 3)
  foreach ($key in 'KeyW', 'ShiftLeft', 'KeyC') { Send-Key $b $key 'keyUp' }
  Move-To $a 8 -18; Move-To $a -6 -18
  Send-Key $a 'KeyC' 'keyDown'
  Assert-That '親のしゃがみが参加者の画面に届く' (Wait-Js $b "window.__debug.state().shown.find(p => p.id === $idA).crouch === 1" 3)
  Send-Key $a 'KeyC' 'keyUp'

  # 相手の足音: 届いている位置と姿勢だけから、両方の画面で相手のいる場所から鳴る。しゃがめば忍び足になる
  $record = "(async () => { const { sounds } = await import('./js/view/audio.js'); window.__steps = []; for (const k of ['stepWalk', 'stepSprint', 'stepCrouch']) { const play = sounds[k]; sounds[k] = (o) => { if (o.at) window.__steps.push([k, o.at]); return play(o); }; } return 1; })()"
  foreach ($case in @('参加者', $b, $a, $idB), @('親', $a, $b, $idA)) {
    $who, $walker, $hearer, $walkerId = $case
    Invoke-Js $hearer $record | Out-Null
    $x = (Get-State $walker).body.x
    Invoke-Js $walker "window.__debug.aim($(if ($x -gt 0) { 'Math.PI / 2' } else { '-Math.PI / 2' }), 0); 1" | Out-Null
    $near = "(() => { const p = window.__debug.state().latest.players.find((p) => p.id === $walkerId), last = window.__steps.at(-1); return { kinds: [...new Set(window.__steps.map(([k]) => k))].join(' '), off: last ? Math.hypot(last[1][0] - p.x, last[1][2] - p.z) : 99 }; })()"
    Invoke-Hold $walker 'KeyW' 700; Start-Sleep -Milliseconds 300
    $walk = Invoke-Js $hearer $near
    Send-Key $walker 'KeyC' 'keyDown'; Start-Sleep -Milliseconds 400; Invoke-Js $hearer 'window.__steps.length = 0; 1' | Out-Null
    Invoke-Hold $walker 'KeyW' 900; Start-Sleep -Milliseconds 300
    $sneak = Invoke-Js $hearer $near
    Send-Key $walker 'KeyC' 'keyUp'
    Assert-That "${who}の足音が、相手の画面でその場所から鳴り、しゃがむと忍び足になる" ($walk.kinds -eq 'stepWalk' -and $walk.off -lt 2.5 -and $sneak.kinds -eq 'stepCrouch') "歩き=$($walk.kinds) 位置の差=$([Math]::Round($walk.off, 1))m しゃがみ=$($sneak.kinds)"
  }
  Move-ToFrontSide $a -6

  # 参加者のスコープの一発: 親が威力を決め、親の画面でも専用の音が鳴る
  if (-not (Wait-Js $b 'window.__debug.state().alive && window.__debug.state().ammo === 12' 8)) { throw '参加者が復活しません' }
  Move-ToFrontSide $b 6
  Invoke-Js $a "(async () => { const { sounds } = await import('./js/view/audio.js'); window.__heard = []; const play = sounds.heavyShot; sounds.heavyShot = (v) => { window.__heard.push('heavyShot'); play(v); }; return 1; })()" | Out-Null
  $from = Invoke-Js $a 'window.__debug.events.length'
  Send-Mouse $b 'mousePressed' 640 360 'right'; Set-AimAt $b $idA; Invoke-Click $b; Send-Mouse $b 'mouseReleased' 640 360 'right'
  Assert-That '参加者のスコープの一発が、合算した威力で親に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idB && e.target === $idA && e.amount >= 290) && window.__heard.length === 1 && !window.__debug.state().alive" 3)
  Wait-Frame $a; Wait-Frame $b
  Save-Shot $a '14-host-dead'; Save-Shot $b '15-guest-kill'
  $killsA = Invoke-Js $a 'window.__killsMatch()'; $killsB = Invoke-Js $b 'window.__killsMatch()'
  Assert-That '倒した相手と倒された相手の名前が、親にも参加者にも正しく出る' ($killsA.ok -and $killsB.ok -and $killsA.text -like '*さんか を撃破*さんか に倒されました。*' -and $killsB.text -like '*おや を撃破*おや に倒されました。*') "親=$($killsA.text) 参加者=$($killsB.text)"
  if (-not (Wait-Js $a 'window.__debug.state().alive' 8)) { throw '親が復活しません' }
  $shownOn = (Wait-Js $a $selfOn 2) -and (Wait-Js $b "window.__debug.glowing($idA)" 2)
  Invoke-Js $a 'window.__debug.aim(0, 1.2)' | Out-Null
  Invoke-Click $a
  Assert-That '親の無敵も両方の画面に出て、左クリックで両方から消える' ($shownOn -and (Wait-Js $a $selfOff 1) -and (Wait-Js $b "!window.__debug.glowing($idA)" 1))
  Move-ToFrontSide $a -6

  # 上の命中で倒れていることがある。位置の知らせを8秒止めると切断と見なされるので、復活と移動を先に済ませる
  if (-not (Wait-Js $b 'window.__debug.state().alive && window.__debug.state().hp === 100' 8)) { throw '参加者が復活しません' }
  Move-ToFrontSide $b 6

  # 混雑のまね: 送信待ちが溜まっていることにすると、参加者の位置の知らせだけが捨てられる
  Invoke-Js $b "Object.defineProperty(RTCDataChannel.prototype, 'bufferedAmount', { configurable: true, get: () => 100000 }); 1" | Out-Null
  Start-Sleep -Milliseconds 300
  Move-ToFrontSide $b 14
  $real = (Get-State $b).body
  $stale = (Get-State $a).latest.players | Where-Object id -eq $idB
  Assert-That '混雑のまねで位置の知らせが止まる' ([Math]::Abs($stale.x - $real.x) -gt 3) "親が知る位置=$([Math]::Round($stale.x, 1)) 実際=$([Math]::Round($real.x, 1))"
  $from = Invoke-Js $a 'window.__debug.events.length'
  Set-AimAt $b $idA; Invoke-Click $b
  $shot = "window.__debug.events.slice($from)"
  Assert-That '混雑中でも撃った位置から判定して当たる' (Wait-Js $a "$shot.some(e => e.type === 'shot' && e.by === $idB && Math.abs(e.from[0] - $($real.x)) < 0.1) && $shot.some(e => e.type === 'hit' && e.by === $idB && e.target === $idA)" 5)
  Assert-That '混雑中でも、親に届くダメージに参加者が撃った位置が載る' (Invoke-Js $a "(() => { const h = $shot.find(e => e.type === 'hit' && e.by === $idB && e.target === $idA); return !!h && Math.abs(h.from[0] - $($real.x)) < 0.1 && !!document.querySelector('#hurtFrom path.main'); })()")
  # サーチも、使った位置が一緒に届く
  Move-ToFrontSide $b 6
  if (-not (Wait-Js $b 'window.__debug.scan().wait === 0' 13)) { throw 'サーチの待ち時間が終わりません' }
  $known = "window.__debug.state().latest.players.find(p => p.id === $idB).x"
  $old = Invoke-Js $a $known; $real = (Get-State $b).body
  Invoke-Hold $b 'KeyE' 60
  Assert-That '混雑中でもサーチを使った位置が親に届く' ([Math]::Abs($old - $real.x) -gt 3 -and (Wait-Js $a "Math.abs($known - $($real.x)) < 0.1" 3)) "親が知る位置=$([Math]::Round($old, 1)) 実際=$([Math]::Round($real.x, 1))"
  Invoke-Js $b "delete RTCDataChannel.prototype.bufferedAmount; 1" | Out-Null

  # 親の送信が混んでいるときの撃破。画面を持たない参加者2人(c)が、位置を申告して順に参加者(b)を倒す
  if (-not (Wait-Js $b 'window.__debug.state().alive' 8)) { throw '参加者が復活しません' }
  $c = New-Page $edgeA 'C'
  Open-Game $c
  Invoke-Js $c @"
(async () => {
  const { createGuestSession } = await import('./js/session.js');
  window.__join = async (name, x, yaw) => {
    const s = await createGuestSession({ name, code: '$code' });
    const pose = { x, y: 0, z: -18, yaw, pitch: Math.atan2(-0.7, 4), crouch: 0, sliding: false, life: 1 };
    s.sendState(pose); setInterval(() => s.sendState(pose), 500); // 黙っていると切断と見なされる
    return { id: s.myId, shoot: () => s.fire({ ...pose, viewTime: 1e8, scoped: true }), poke: () => s.fire({ ...pose, viewTime: 1e8, scoped: false }), leave: () => s.leave() };
  };
  window.__first = await __join('一人目', 10, -Math.PI / 2);
  window.__second = await __join('二人目', 18, Math.PI / 2);
  return 1;
})()
"@ | Out-Null
  $slow = "Object.defineProperty(RTCDataChannel.prototype, 'bufferedAmount', { configurable: true, get: () => 100000 }); 1"
  $normal = 'delete RTCDataChannel.prototype.bufferedAmount; 1'
  Move-ToFrontSide $b 14
  Start-Sleep -Milliseconds 300
  Watch-Kills $b
  Send-Mouse $b 'mousePressed' 640 360 'right' # 押したまま倒される
  Invoke-Js $c '__first.shoot(); 1' | Out-Null
  $firstKill = Wait-Js $b "document.querySelector('#dead').innerText.startsWith('一人目 に倒されました。')" 3
  if (-not (Wait-Js $b 'window.__debug.state().alive' 8)) { throw '参加者が復活しません' }
  $began = Get-Date
  Wait-Frame $b # 無敵の表示は、復活が届いた次に描くコマで出る
  $held = Invoke-Js $b "$selfOn && !window.__debug.state().scoping"
  Send-Mouse $b 'mouseReleased' 640 360 'right'
  Wait-Unguarded $b $idB
  $lasted = ((Get-Date) - $began).TotalSeconds
  Assert-That '押し続けていたボタンでは終わらず、クリックしなければ5秒で終わる' ($held -and $lasted -gt 4 -and $lasted -lt 6.5) "$([Math]::Round($lasted, 1))秒"
  Wait-Frame $b
  Assert-That '復活すると、前に倒された相手の名前が消える' ($firstKill -and (Invoke-Js $b "document.querySelector('#killer').textContent === ''"))
  Move-ToFrontSide $b 14
  Wait-Unguarded $a $idB
  Start-Sleep -Milliseconds 300
  Invoke-Js $a $slow | Out-Null
  Start-Sleep -Milliseconds 300
  # 倒されないダメージも、混雑で捨てられずに向きが出る
  $from = Invoke-Js $b 'window.__debug.events.length'
  Invoke-Js $c '__second.poke(); 1' | Out-Null
  Assert-That '親の送信が混んでいても、撃たれた向きが参加者に届く' (Wait-Js $b "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.target === $idB && Math.abs(e.from[0] - 18) < 0.01) && document.querySelectorAll('#hurtFrom path.main').length === 1 && window.__debug.state().alive" 1)
  Start-Sleep -Milliseconds 300
  Invoke-Js $c '__second.shoot(); 1' | Out-Null
  $named = Wait-Js $b "document.querySelector('#dead').innerText.startsWith('二人目 に倒されました。')" 2
  Start-Sleep -Milliseconds 300
  $behind = (Get-State $a).latest.time - (Get-State $b).latest.time
  Save-Shot $b '16-congested-dead'
  Assert-That '親の送信が混んでいても、2回目に倒した別の相手の名前が出る' ($named -and $behind -gt 0.2) "$(Invoke-Js $b "document.querySelector('#dead').innerText") 遅れ=$([Math]::Round($behind, 1))秒"
  Invoke-Js $a $normal | Out-Null
  if (-not (Wait-Js $b 'window.__debug.state().alive' 8)) { throw '参加者が復活しません' }
  Move-ToFrontSide $b 14
  Start-Sleep -Milliseconds 300
  $second = Invoke-Js $c '__second.id'
  Send-Mouse $b 'mousePressed' 640 360 'right'; Set-AimAt $b $second
  Invoke-Js $a $slow | Out-Null
  Invoke-Click $b; Send-Mouse $b 'mouseReleased' 640 360 'right'
  $shown = Wait-Js $b "document.querySelector('#kills').textContent === '二人目 を撃破'" 2
  $kills = Invoke-Js $b 'window.__killsMatch()'
  Assert-That '親の送信が混んでいても、参加者が倒した相手の名前が一度だけ出る' ($shown -and $kills.ok -and $kills.killed -eq 1 -and $kills.by -eq 2) $kills.text
  Invoke-Js $a $normal | Out-Null
  Invoke-Js $c '__first.leave(); __second.leave(); 1' | Out-Null
  if (-not (Wait-Js $a 'window.__debug.state().latest.players.length === 2' 15)) { throw '確認用の参加者が退出しません' }
  Send-Cdp $a 'Page.bringToFront' | Out-Null # c を開いて後ろに回った親の画面を戻す。描画が止まると、この後の狙いを合わせられない

  # 高さの同期: 参加者がキー操作で階段から2階へ上がり、地面の親と撃ち合う
  Move-To $b 9 -18; Move-To $b 9 -3.5
  $roof = (Get-State $b).body.y
  Assert-That '参加者が階段で2階に上がり、親の画面にも届く' ([Math]::Abs($roof - 3.3) -lt 0.01 -and (Wait-Js $a "Math.abs(window.__debug.state().shown.find(p => p.id === $idB).y - 3.3) < 0.01" 3)) "高さ=$roof"
  Move-ToFrontSide $a 9; Move-To $a 9 -14 # 2階の出入り口が見える、階段の正面へ
  Wait-Unguarded $a $idB; Wait-Unguarded $b $idA
  Set-AimAt $a $idB; Wait-Frame $a; Save-Shot $a '11-guest-on-roof'
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Click $a
  Assert-That '地面の親の弾が2階の参加者に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idA && e.target === $idB)" 3)
  Set-AimAt $b $idA; Wait-Frame $b; Save-Shot $b '12-view-from-roof'; Invoke-Click $b
  Assert-That '2階の参加者の弾が地面の親に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idB && e.target === $idA)" 3)
  # いちばん高い屋上へ、2階の東の踊り場から階段で上がる。親は通りから撃ち合う
  $level = { param([double]$y) Wait-Js $a "(() => { const p = window.__debug.state().shown.find(p => p.id === $idB); return Math.abs(p.y - $y) < 0.01; })()" 3 }
  Move-To $b 13 -3.6; Move-To $b 15.75 -3.6; Move-To $b 15.75 4.2; Move-To $b 13.5 4.2
  $roof = (Get-State $b).body.y
  Assert-That '参加者が階段でいちばん高い屋上(6.6m)に上がり、親の画面にも届く' ([Math]::Abs($roof - 6.6) -lt 0.01 -and (& $level 6.6)) "高さ=$roof"
  # 屋上の箱の前で跳び、上へブリンクして乗る。W は箱の上にいる間だけ押す。描画とゲームの更新は別の時計なので、ゲームが受け取ったのを見て次へ進む
  Move-To $b 13.2 0
  Invoke-Js $b @'
(() => {
  const key = (type, code) => document.dispatchEvent(new KeyboardEvent(type, { code, bubbles: true })), begun = performance.now();
  window.__debug.aim(Math.PI / 2, 1.5);
  let phase = 0, held = false;
  const step = () => {
    const { body } = window.__debug.state(), over = body.y > 8.4 && body.x > 11.4;
    if (phase === 0) { key('keydown', 'Space'); phase = 1; }
    else if (phase === 1 && body.y > 7.2) { key('keyup', 'Space'); phase = 2; }
    else if (phase === 2 && !body.jumpHeld) { key('keydown', 'Space'); phase = 3; }
    else if (phase === 3 && body.blinkWait > 0) { key('keyup', 'Space'); phase = 4; }
    if (over !== held) { held = over; key(over ? 'keydown' : 'keyup', 'KeyW'); }
    if (performance.now() - begun < 2500) requestAnimationFrame(step); else for (const code of ['Space', 'KeyW']) key('keyup', code);
  };
  step(); return 1;
})()
'@ | Out-Null
  $summit = Wait-Js $b '(() => { const { body } = window.__debug.state(); return body.onGround && Math.abs(body.y - 8.4) < 0.01; })()' 4
  Assert-That '参加者がブリンクでいちばん高い所(8.4m)に乗り、親の画面にも届く' ($summit -and (& $level 8.4)) "高さ=$((Get-State $b).body.y)"
  Start-Sleep -Milliseconds 2500 # 上の操作が終わるのを待つ
  Move-To $b 9 -2; Move-To $b 8.8 -4.2; Move-ToFrontSide $a 9
  foreach ($p in $a, $b) { if (-not (Wait-Js $p 'window.__debug.state().alive && window.__debug.state().ammo > 0' 8)) { throw '撃てる状態になりません' } }
  Wait-Unguarded $a $idB; Wait-Unguarded $b $idA
  $from = Invoke-Js $a 'window.__debug.events.length'
  Set-AimAt $a $idB 1.3; Invoke-Click $a
  Assert-That '地面の親の弾が、いちばん高い屋上の参加者に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idA && e.target === $idB)" 3) "高さ=$((Get-State $b).body.y)"
  Set-AimAt $b $idA 1.3; Invoke-Click $b
  Assert-That 'いちばん高い屋上の参加者の弾が、地面の親に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idB && e.target === $idA)" 3)
  # 屋上の橋の口から、真下の中央の橋の高さへ戻る。階段を逆にたどる
  Move-To $b 13.5 4.2; Move-To $b 15.75 4.2; Move-To $b 15.75 -3.6; Move-To $b 13 -3.6; Move-To $b 9.5 -3
  Move-To $b 9.5 0; Move-To $b 0 0; $bridge = (Get-State $b).body.y; Save-Shot $b '13-bridge'
  Move-To $b -9.5 0; Move-To $b -9 3.5; Move-To $b -9 13; $ground = (Get-State $b).body.y
  Invoke-Js $b 'window.__debug.aim(0.35, 0.05)' | Out-Null; Wait-Frame $b; Save-Shot $b '14-house'
  # 階段を上りながら撃つ。親が決めた弾の出る所が、そのとき参加者の画面を描いていた視点と同じ
  Send-Key $b 'KeyR' 'keyDown'; Send-Key $b 'KeyR' 'keyUp'; Wait-Js $b 'window.__debug.state().alive && window.__debug.state().ammo === 12' 6 | Out-Null
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Js $b "window.__debug.aim(0, 0); window.__eyes = []; (function look() { const s = window.__debug.state(); if (!s || window.__eyes.length > 600) return; window.__eyes.push([...s.camera, s.body.stepOffset]); requestAnimationFrame(look); })(); 1" | Out-Null
  Send-Key $b 'KeyW' 'keyDown'; Send-Mouse $b 'mousePressed' 640 360; Start-Sleep -Milliseconds 1700; Send-Mouse $b 'mouseReleased' 640 360; Send-Key $b 'KeyW' 'keyUp'
  Start-Sleep -Milliseconds 300
  $muzzles = Invoke-Js $a "JSON.stringify(window.__debug.events.slice($from).filter(e => e.type === 'shot' && e.by === $idB).map(e => e.from))"
  $same = Invoke-Js $b "(() => { const pairs = $muzzles.map((m) => [m, window.__eyes.find((e) => Math.abs(e[2] - m[2]) < 1e-6)]).filter((p) => p[1]); return { count: pairs.length, moving: pairs.filter((p) => Math.abs(p[1][3]) > 0.02).length, worst: Math.max(...pairs.map(([m, e]) => Math.abs(m[1] - e[1]))) }; })()"
  Assert-That '階段を上りながら撃つ弾が、画面の視点から出る' ($same.count -ge 3 -and $same.moving -ge 1 -and $same.worst -lt 0.001) "比べた弾=$($same.count) 段の途中=$($same.moving) 最大のずれ=$($same.worst)"
  Assert-That '参加者が橋を渡り、反対側の階段で下りられる' ([Math]::Abs($bridge - 3.3) -lt 0.01 -and $ground -eq 0) "橋=$bridge 地面=$ground"

  Invoke-Js $b 'document.exitPointerLock()' | Out-Null
  Send-Key $b 'Escape' 'keyDown'; Send-Key $b 'Escape' 'keyUp'
  Wait-Js $b "!document.querySelector('#pause').hidden" 3 | Out-Null
  Invoke-Click $b '#leave'
  Assert-That '参加者の退出が親に分かる' (Wait-Js $a "window.__debug.state().latest.players.length === 1 && document.querySelector('#feed').textContent.includes('切れました')" 12)

  }
  if ($Part -eq 'room') {
  Write-Host '--- 部屋の出入り ---'
  Open-Game $a
  Invoke-Click $a '#create'
  Assert-That '部屋を作れる' (Wait-Js $a "!document.querySelector('#invite').hidden && !!window.__debug.state()" 45) (Invoke-Js $a "document.querySelector('#status').textContent")
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  if (-not $code) { throw '部屋を作れないので中断します(公開サーバーが混んでいるか、短時間に何度も確認して制限された可能性があります)' }
  # 満員: 親を含めて6人まで
  $extra = @()
  for ($i = 1; $i -le 5; $i++) {
    $p = New-Page $edgeA "B$i"; Open-Game $p "?debug=1&room=$code"; Invoke-Click $p '#join'
    Wait-Js $p '!!window.__debug.state()?.latest' 40 | Out-Null
    $extra += $p
  }
  Assert-That '6人まで入れる' (Wait-Js $a 'window.__debug.state().latest.players.length === 6' 10)
  Open-Game $b "?debug=1&room=$code"; Invoke-Click $b '#join'
  Assert-That '7人目には満員と出る' (Wait-Js $b "document.querySelector('#status').textContent.includes('満員')" 40) (Invoke-Js $b "document.querySelector('#status').textContent")
  Save-Shot $b '6-full'

  Invoke-Js $a 'document.exitPointerLock()' | Out-Null
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Wait-Js $a "!document.querySelector('#pause').hidden" 3 | Out-Null
  Invoke-Click $a '#leave'
  Assert-That 'ホスト離脱が参加者に分かる' (Wait-Js $extra[0] "!document.querySelector('#menu').hidden && document.querySelector('#status').textContent.includes('部屋を作った人')" 15) (Invoke-Js $extra[0] "document.querySelector('#status').textContent")
  foreach ($p in $extra) { Send-Cdp $p 'Page.navigate' @{ url = 'about:blank' } | Out-Null }

  Open-Game $a; Invoke-Click $a '#create'
  Wait-Js $a "!document.querySelector('#invite').hidden && !!window.__debug.state()" 45 | Out-Null
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  Open-Game $b "?debug=1&room=$code"; Invoke-Click $b '#join'
  Wait-Js $b '!!window.__debug.state()?.latest' 40 | Out-Null
  # 部屋の親に、画面を通さず直接つないで確かめる
  Open-Game $extra[0]
  $direct = Invoke-Js $extra[0] @"
(async () => {
  const { joinRoom } = await import('./js/net/peer.js');
  const { VERSION } = await import('./js/core/protocol.js');
  const until = async (test) => { for (let i = 0; i < 100 && !test(); i++) await new Promise((r) => setTimeout(r, 50)); return !!test(); };
  const enter = async (version) => {
    const { link, close } = await joinRoom('$code'), got = [];
    link.onMessage = (m) => got.push(m);
    link.send({ type: 'hello', version, name: 'x' });
    await until(() => got.length);
    const me = got.find((m) => m.type === 'welcome');
    const pose = (x) => ({ x, y: 0, z: 21, yaw: 0, pitch: 0, crouch: 0, sliding: false, life: 1 });
    return { id: me?.id, first: got[0]?.type, link, close, pose, snapshots: () => got.filter((m) => m.snapshot).map((m) => m.snapshot), only: () => got.filter((m) => m.event?.only).map((m) => m.event) };
  };
  const out = { refused: [] };
  for (const version of [3, 4, 5, 6, VERSION.split('+map')[0] + '+map8xvw92', undefined]) { const c = await enter(version); out.refused.push(c.first); c.close(); }
  // user は遠くにいると知らせた直後に、位置の知らせなしで近づいて使う。near は25m以内、far は25mの外
  const user = await enter(VERSION), near = await enter(VERSION), far = await enter(VERSION);
  near.link.send({ type: 'state', ...near.pose(5.2) }); far.link.send({ type: 'state', ...far.pose(6) }); user.link.send({ type: 'state', ...user.pose(-21) });
  await new Promise((r) => setTimeout(r, 300));
  user.link.send({ type: 'scan', ...user.pose(-19.5) });
  await until(() => user.only().length && near.only().length);
  await new Promise((r) => setTimeout(r, 300)); // 余計な知らせが遅れて届かないことを見る
  const ids = user.only()[0].marks.map((m) => m.id);
  out.moved = ids.includes(near.id) && !ids.includes(far.id);
  out.outside = user.only().length === 1 && near.only().map((e) => e.type).join() === 'scanned' && far.only().length === 0;
  for (const c of [user, near, far]) c.close();
  // 復活後の無敵。hunter が prey を倒し、復活した prey を目の前で撃つ。無敵かどうかは親から届く状態で見る
  const hunter = await enter(VERSION), prey = await enter(VERSION);
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const latest = (c) => c.snapshots().at(-1)?.players.find((p) => p.id === prey.id);
  const place = (c, x, life) => c.link.send({ type: 'state', ...c.pose(x), life });
  const strike = async () => { hunter.link.send({ type: 'fire', ...hunter.pose(-21), yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 4), viewTime: 1e8, scoped: false }); await wait(300); return latest(hunter).hp; };
  const keep = setInterval(() => { for (const c of [hunter, prey]) c.link.send({ type: 'reload', life: 0 }); }, 1000); // 黙っていると切断と見なされる
  place(hunter, -21, 1); place(prey, -17, 1); await wait(300);
  hunter.link.send({ type: 'fire', ...hunter.pose(-21), yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 4), viewTime: 1e8, scoped: true });
  out.died = await until(() => latest(prey)?.alive === false);
  hunter.link.send({ type: 'reload', life: 1 });
  await until(() => latest(prey)?.life === 2);
  place(prey, -17, 2); await wait(200);
  const safe = await strike();
  prey.link.send({ type: 'unguard', life: 1 }); await wait(200); // 前の命のクリック
  const kept = latest(hunter).guard > 0 && latest(prey).guard > 0;
  prey.link.send({ type: 'unguard', life: 2 }); await wait(200);
  const ended = latest(hunter).guard === 0 && latest(prey).guard === 0;
  const hurt = await strike();
  clearInterval(keep);
  out.guard = { ok: out.died && safe === 100 && kept && ended && hurt === 75, text: [out.died, safe, kept, ended, hurt].join(' ') };
  hunter.close(); prey.close();
  return out;
})()
"@
  Assert-That '版が違う参加者(3・4・5・6・前のマップなど)は断られる' (@($direct.refused | Where-Object { $_ -eq 'version' }).Count -eq 6) ($direct.refused -join ' ')
  Assert-That '参加者が動いた直後に使っても、使った位置から見つかる' $direct.moved
  Assert-That '無敵の参加者は撃たれても減らず、クリックが親に届くと全員の状態が変わって当たる' $direct.guard.ok $direct.guard.text
  Assert-That '3人目の、25mの外にいる参加者には何も届かない' $direct.outside
  Send-Cdp $extra[0] 'Page.navigate' @{ url = 'about:blank' } | Out-Null

  Send-Cdp $a 'Page.navigate' @{ url = 'about:blank' } | Out-Null
  Assert-That 'ホストがページを閉じても参加者に分かる' (Wait-Js $b "!document.querySelector('#menu').hidden && document.querySelector('#status').textContent.includes('部屋を作った人')" 15) (Invoke-Js $b "document.querySelector('#status').textContent")

  Open-Game $b "?debug=1&room=ZZZZZZ"; Invoke-Click $b '#join'
  Assert-That '無いコードには部屋が無いと出る' (Wait-Js $b "document.querySelector('#status').textContent.includes('部屋が見つかりません')" 40) (Invoke-Js $b "document.querySelector('#status').textContent")

  }
  if ($Part -eq 'basic') {
  Write-Host '--- 名前を保存できないとき ---'
  $blocked = [ordered]@{
    '読み書きとも禁止' = "Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('denied', 'SecurityError'); } });"
    '書き込みだけ失敗' = "Storage.prototype.setItem = () => { throw new DOMException('full', 'QuotaExceededError'); };"
  }
  foreach ($k in $blocked.Keys) {
    $script = Send-Cdp $a 'Page.addScriptToEvaluateOnNewDocument' @{ source = $blocked[$k] }
    $played = $false
    try {
      Open-Game $a
      Invoke-Js $a "document.querySelector('#name').value = 'テスト'; 1" | Out-Null
      Invoke-Click $a '#solo'
      $played = Wait-Js $a "(() => { const s = window.__debug.state(); return !!s?.latest && s.latest.players.find(p => p.id === s.myId).name === 'テスト' && document.querySelector('#menu').hidden; })()" 5
    } catch { Write-Host "  $_" }
    Assert-That "名前を保存できなくても遊べる($k)" $played
    Send-Cdp $a 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $script.identifier } | Out-Null
  }

  Write-Host '--- 通信の部品が読み込めないとき ---'
  $expected = $script:problems.Count
  Send-Cdp $b 'Network.setBlockedURLs' @{ urls = @('*peerjs*') } | Out-Null
  Open-Game $b
  Invoke-Click $b '#create'
  Assert-That '接続失敗が画面に出る' (Wait-Js $b "document.querySelector('#status').textContent.includes('読み込めません')" 15)
  Invoke-Click $b '#solo'
  Assert-That 'その状態でも1人で遊べる' (Wait-Js $b '!!window.__debug.state()?.latest' 10)
  Invoke-Js $b '1' | Out-Null
  # わざと止めたことによる読み込みエラーは数えない
  $script:problems = @($script:problems | Select-Object -First $expected) + @($script:problems | Select-Object -Skip $expected | Where-Object { $_ -notmatch 'ERR_BLOCKED_BY_CLIENT|peerjs' })
  Send-Cdp $b 'Network.setBlockedURLs' @{ urls = @() } | Out-Null

  }
  if ($Part -eq 'relay') {
  Write-Host '--- PeerJS の公開サーバー(1回だけつなぐ) ---'
  Open-Game $a -public
  Invoke-Click $a '#create'
  $made = Wait-Js $a "!document.querySelector('#invite').hidden && !!window.__debug.state()" 45
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  if ($made) { Open-Game $b "?debug=1&room=$code" -public; Invoke-Click $b '#join' }
  Assert-That '公開サーバーで部屋を作って入れる' ($made -and (Wait-Js $b '!!window.__debug.state()?.latest' 45)) "$(Invoke-Js $a "document.querySelector('#status').textContent") $(Invoke-Js $b "document.querySelector('#status')?.textContent")"
  # 混んでいて1回目を断られても(429 など)、ゲームがやり直してつながれば正常。つながらなければ上の項目が失敗になる
  $script:problems | Where-Object { $_ -match '0\.peerjs\.com' } | ForEach-Object { Write-Host "  参考(公開サーバーに断られた記録): $_" }
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '0\.peerjs\.com' })
  Write-Host '--- 中継サーバー経由(直接つながらない回線の想定) ---'
  $mark = $script:problems.Count
  Open-Game $a '?debug=1&relay=1'
  Invoke-Click $a '#create'
  Wait-Js $a "!document.querySelector('#invite').hidden" 30 | Out-Null
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  Open-Game $b "?debug=1&relay=1&room=$code"; Invoke-Click $b '#join'
  $relay = Wait-Js $b "!!window.__debug.state()?.latest || document.querySelector('#status').textContent.includes('直接つながり')" 40
  $relayOk = Invoke-Js $b '!!window.__debug.state()?.latest'
  Write-Host "参考: PeerJS の中継サーバー経由の接続: $(if ($relayOk) { '成功' } else { '失敗' }) $(Invoke-Js $b "document.querySelector('#status').textContent")"
  $script:problems | Select-Object -Skip $mark | ForEach-Object { Write-Host "  参考(中継の確認中): $_" }
  $script:problems = @($script:problems | Select-Object -First $mark)
  }
}
catch { Assert-That '最後まで実行できる' $false "$_ $($_.Exception.GetBaseException().Message) ($($_.InvocationInfo.ScriptLineNumber) 行目)" }
finally {
  Write-Host '--- コンソールのエラーと警告 ---'
  if ($script:problems.Count) { $script:problems | ForEach-Object { Write-Host $_ } } else { Write-Host 'なし' }
  $ng = @($script:results | Where-Object { -not $_.ok }).Count
  Write-Host "結果: $($script:results.Count) 項目中 失敗 $ng / 画面の写し: $Shots"
}
if ($ng -or $script:problems.Count) { exit 1 }
