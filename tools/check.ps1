# 開発用の通し確認。公開するページ(_site/)を画面なしの Edge で開き、キーとマウスの入力を送って確かめる。
# ルール・動き方・マップ・ボット・音の計算は、Godot のテスト(README の「テスト」)で確かめる。ここで見るのは、書き出したゲームがブラウザで動き、操作と通信がつながっていること。
# 何も付けないと、独立した6組(page / solo / online / room / list / relay)を同時に走らせる。-Part で1組だけにできる。
# 使い方: 先に tools/ci/build-site.sh で _site/ を作ってから、powershell -ExecutionPolicy Bypass -File tools\check.ps1
# オンラインの確認には、インターネットと PeerJS の公開サーバーが要る。
# 1組が -Limit 秒で終わらなければ、時間切れとして止める。
# -Profiles は、このスクリプトが組のプロセスを起動するときだけ使う。
param([ValidateSet('all', 'page', 'solo', 'online', 'room', 'list', 'relay')][string]$Part = 'all', [int]$Port = 8123, [string]$Shots = (Join-Path $env:TEMP 'blockarena-check'), [int]$Limit = 300, [string]$Site = (Join-Path $PSScriptRoot '..\_site'), [string]$Profiles)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath (Join-Path $Site 'index.html'))) { throw "$Site に公開するものがありません。先に tools/ci/build-site.sh で作ってください。" }
$Site = (Resolve-Path -LiteralPath $Site).Path.TrimEnd('\') # 組のプロセスに渡すので、絶対パスにする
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

  $names = if ($Part -eq 'all') { 'page', 'solo', 'online', 'room', 'list', 'relay' } else { $Part }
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
      $entry.process = $job.Start("powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Part $name -Port $partPort -Shots `"$Shots`" -Site `"$Site`" -Profiles `"$profileRoot`"", "blockarena-$id", $log, "$log.err")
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
  if ($Part -eq 'all') { Write-Host "6組すべて成功 / 画面の写し: $Shots" }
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

function Send-Mouse($page, [string]$type, $x, $y, [string]$button = 'left') {
  Send-Cdp $page 'Input.dispatchMouseEvent' @{ type = $type; x = $x; y = $y; button = $button; clickCount = 1 } | Out-Null
}

$keyInfo = @{ KeyW = @('w', 87); KeyA = @('a', 65); KeyS = @('s', 83); KeyD = @('d', 68); KeyR = @('r', 82); Space = @(' ', 32); Escape = @('Escape', 27)
  KeyC = @('c', 67); ShiftLeft = @('Shift', 16); ControlLeft = @('Control', 17) }
$keyInfo.KeyE = @('e', 69)
$keyInfo.F2 = @('F2', 113)
$keyInfo.Digit2 = @('2', 50)
function Send-Key($page, [string]$code, [string]$type, [int]$modifiers = 0) {
  Send-Cdp $page 'Input.dispatchKeyEvent' @{ type = $type; code = $code; key = $keyInfo[$code][0]; windowsVirtualKeyCode = $keyInfo[$code][1]; modifiers = $modifiers } | Out-Null
}
function Invoke-Hold($page, [string]$code, [int]$ms) {
  Send-Key $page $code 'keyDown'; Start-Sleep -Milliseconds $ms; Send-Key $page $code 'keyUp'
}

function Save-Shot($page, [string]$name) {
  Send-Cdp $page 'Page.bringToFront' | Out-Null
  $r = Send-Cdp $page 'Page.captureScreenshot' @{ format = 'png' }
  [IO.File]::WriteAllBytes((Join-Path $Shots "$name.png"), [Convert]::FromBase64String($r.data))
}

# ---- ゲームの操作 ----
# 画面はすべて1枚の絵(canvas)なので、ボタンは場所で押す。1280×720 のときの、ボタンの真ん中。menu.gd の並びを変えたら、-Shots の写しを見て直す
$buttons = @{ skin = @(266, 162); shark = @(656, 283); skinDone = @(640, 628); solo = @(210, 217); browse = @(210, 361); create = @(117, 438); listed = @(303, 451); join = @(117, 516); firstRoom = @(922, 206); resume = @(210, 119); leave = @(210, 675) }

# ページに先に入れておく見張り。ゲームは変えずに、通信の口(godot/web/net.js)を通るものを横から読む。画面の中身は直接読めないため
$watch = @'
(() => {
  const unpack = async (m) => (m.z ? JSON.parse(await new Response(new Blob([Uint8Array.from(atob(m.z), (c) => c.charCodeAt(0))]).stream().pipeThrough(new DecompressionStream('deflate'))).text()) : m);
  // code: できた部屋の招待コード、joined: 入ろうとしたコード、failed: つながらなかった理由、sent: 参加者として送ったもの、closed: 切れた相手の数
  // rooms: 一覧に出ている部屋(つながりの番号ごと)、searched: 一通り探し終えた回数、listed: 作った部屋が一覧に出ているか
  // id・players・events・answers: 部屋の親が配った、自分の番号・全員の様子・出来事・ほかの返事
  const seen = window.__seen = { code: '', joined: '', failed: '', sent: [], closed: 0, rooms: {}, searched: 0, listed: null, id: 0, players: [], events: [], answers: [] };
  seen.player = (id) => seen.players.find((p) => p.id === id);
  let order = Promise.resolve();
  const note = (packed) => { order = order.then(async () => {
    const m = await unpack(packed);
    if (m.type === 'welcome') seen.id = m.id;
    if (m.snapshot) seen.players = m.snapshot.players; else if (!m.event) seen.answers.push(m.type);
    seen.events.push(...(m.events ?? []), ...(m.event ? [m.event] : []));
  }); };
  let net;
  Object.defineProperty(window, 'blockArenaNet', { get: () => net, set: (made) => {
    const { join, send, take, watch } = made;
    let guest = false;
    net = { ...made,
      join: (code) => { guest = true; seen.joined = code; join(code); },
      watch: () => { guest = false; seen.rooms = {}; seen.searched = 0; watch(); },
      send: (id, json, keep) => { if (guest) seen.sent.push(JSON.parse(json)); else note(JSON.parse(json)); send(id, json, keep); },
      take: () => {
        const text = take();
        for (const [kind, first, message] of text ? JSON.parse(text) : []) {
          if (kind === 'opened') seen.code = first;
          else if (kind === 'failed') seen.failed = first;
          else if (kind === 'closed') { seen.closed++; delete seen.rooms[first]; }
          else if (kind === 'searched') seen.searched++;
          else if (kind === 'listed') seen.listed = first;
          else if (kind === 'message' && message?.type === 'room') seen.rooms[first] = message;
          else if (kind === 'message' && guest) note(message);
        }
        return text;
      } };
  } });

  /** 画面を通さず、部屋の親に直接つなぐ参加者。通信の部品だけがある軽いページで使う。 */
  window.__enter = async (code, version) => {
    const { joinRoom } = await import('/peer.js'), { link, close } = await joinRoom(code), me = { id: 0, first: '', players: [], events: [], close };
    let order = Promise.resolve();
    link.onMessage = (packed) => { order = order.then(async () => {
      const m = await unpack(packed);
      me.first ||= m.type;
      if (m.type === 'welcome') me.id = m.id;
      if (m.snapshot) me.players = m.snapshot.players;
      me.events.push(...(m.events ?? []), ...(m.event ? [m.event] : []));
    }); };
    me.player = (id) => me.players.find((p) => p.id === id);
    me.send = (type, more) => link.send({ type, ...more });
    me.pose = { x: 0, y: 0, z: 0, yaw: 0, pitch: 0, crouch: 0, sliding: false, stepOffset: 0, life: 1 };
    me.move = (pose) => { Object.assign(me.pose, pose); me.send('state', me.pose); };
    me.beat = setInterval(() => me.send('reload', { life: 0 }), 1000); // 黙っていると、切れたと見なされる
    me.leave = () => { clearInterval(me.beat); close(); };
    me.send('hello', { version, name: 'x' });
    await window.__until(() => me.first);
    return me;
  };
  /** 画面を通さず、一覧に出す部屋。card は、決まったようすから変える所。 */
  window.__open = async (version, card) => {
    const { hostRoom, listRoom } = await import('/peer.js'), made = await hostRoom({ onJoin() {}, onStatus() {} });
    let shown = false;
    const listing = listRoom((ok) => { shown = ok; }), tell = () => listing.tell({ type: 'room', version, code: made.code, name: 'x', humans: 1, max: 4, map: 1, resting: false, left: 200, ...card });
    tell();
    const beat = setInterval(tell, 2000); // 黙っていると、一覧から消える
    await window.__until(() => shown);
    return { close: () => { clearInterval(beat); listing.close(); made.close(); } };
  };
  window.__wait = (ms) => new Promise((r) => setTimeout(r, ms));
  window.__until = async (test) => { for (let i = 0; i < 200 && !test(); i++) await window.__wait(50); return !!test(); };
})();
'@
# 画面なしの Edge は、何もしなくても数秒でマウスの固定を外し(空のページでも同じ)、ゲームは一時停止になる。結果がぶれないよう、固定したことにする。固定そのものは solo の最初で確かめる
$pretendLock = @'
(() => {
  let locked = null;
  const set = (element) => { locked = element; document.dispatchEvent(new Event('pointerlockchange')); };
  Object.defineProperty(Document.prototype, 'pointerLockElement', { get: () => locked });
  // asked: 頼まれ方の記録、refuse: 断る残りの回数(前からの固定は続く)、old: 動きを直接読む方式がないことにする、slow: 答えるまでのミリ秒、keep: 次の1回は deny() を呼ぶまで答えず、呼んだら断る
  const lock = window.__lock = { asked: [], refuse: 0, old: false, slow: 0, keep: false };
  Element.prototype.requestPointerLock = function (options) {
    lock.asked.push(options?.unadjustedMovement ? 'direct' : 'plain');
    if (lock.old && options?.unadjustedMovement) return Promise.reject(new DOMException('', 'NotSupportedError'));
    if (lock.keep) { lock.keep = false; return new Promise((_, fail) => { lock.deny = () => fail(new DOMException('', 'SecurityError')); }); }
    if (lock.refuse > 0) { lock.refuse--; return Promise.reject(new DOMException('', 'SecurityError')); }
    if (lock.slow) return new Promise((done) => setTimeout(() => { set(this); done(); }, lock.slow));
    set(this);
    return Promise.resolve();
  };
  Document.prototype.exitPointerLock = () => set(null);
})();
'@

function Add-Script($page, [string]$source) { (Send-Cdp $page 'Page.addScriptToEvaluateOnNewDocument' @{ source = $source }).identifier }

# 開いて、ゲームが動き出す(読み込み中の表示が消える)まで待つ。-public を付けると PeerJS の公開サーバーを使う。付けなければこのPCの中の接続サーバーを使う
function Open-Game($page, [string]$query = '?debug=1', [string]$path = '', [switch]$public) {
  if (-not $public) { $query += "&signal=$($Port + 500)" }
  Open-Page $page "$path$query"
  if (-not (Wait-Js $page "document.readyState === 'complete' && !!window.blockArenaNet && !document.getElementById('status')" 90)) { throw "ゲームが起動しません ($($page.label))" }
  Start-Sleep -Milliseconds 300 # 最初の画面が並ぶまで
}
function Open-Page($page, [string]$address) {
  Send-Cdp $page 'Page.navigate' @{ url = "$base$address" } | Out-Null
}

function Invoke-Click($page, [string]$name) {
  Send-Mouse $page 'mouseMoved' $buttons[$name][0] $buttons[$name][1] 'none'
  Send-Mouse $page 'mousePressed' $buttons[$name][0] $buttons[$name][1]
  Start-Sleep -Milliseconds 100 # 押した形と離した形が、別のコマに分かれるようにする
  Send-Mouse $page 'mouseReleased' $buttons[$name][0] $buttons[$name][1]
}
function Invoke-Fire($page, [int]$ms = 60, [string]$button = 'left') {
  Send-Mouse $page 'mousePressed' 640 360 $button; Start-Sleep -Milliseconds $ms; Send-Mouse $page 'mouseReleased' 640 360 $button
}
# 視点を回す。右と下が正
function Invoke-Look($page, [int]$x, [int]$y) {
  Invoke-Js $page "document.querySelector('canvas').dispatchEvent(new PointerEvent('pointermove', { bubbles: true, movementX: $x, movementY: $y })); 1" | Out-Null
}
function Test-Playing($page, [int]$seconds = 20) { Wait-Js $page 'window.__playing === true' $seconds }

# 部屋を作り、招待コードを返す
function New-Room($page, [switch]$public) {
  Invoke-Click $page 'create'
  if (-not (Wait-Js $page "window.__playing === true && !!window.__seen.code" 45)) { Save-Shot $page 'no-room'; throw "部屋を作れないので中断します: $(Invoke-Js $page 'window.__seen.failed')" }
  Start-Sleep -Milliseconds 300
  Invoke-Js $page 'window.__seen.code'
}

# ページを閉じるかの確認が合わせて $count 回になり、ゲームが続いているか。知らせは命令の応答を読むときにだけ数えられるので、読みながら待つ
function Wait-LeaveDialog($page, [int]$count, [int]$seconds = 5) {
  $end = (Get-Date).AddSeconds($seconds)
  do {
    $playing = Invoke-Js $page 'window.__playing === true'
    $seen = @($script:dialogs | Where-Object { $_ -eq 'beforeunload' }).Count
    if ($seen -ge $count) { return $playing -and $seen -eq $count }
    Start-Sleep -Milliseconds 100
  } while ((Get-Date) -lt $end)
  $false
}

# ここで起動したサーバーと Edge は、見守る側がジョブごと止める
try {
  Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\serve.ps1`" -Port $Port -Site `"$Site`""
  Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\signal.ps1`" -Port $($Port + 500)"
  for ($i = 0; $i -lt 50; $i++) { try { Invoke-WebRequest $base -UseBasicParsing | Out-Null; break } catch { Start-Sleep -Milliseconds 200 } }
  $edgeA = Start-Edge ($Port + 1000) 'a'
  $a = New-Page $edgeA 'A'
  Add-Script $a $watch | Out-Null
  if ($Part -in 'online', 'room', 'list', 'relay') {
    $edgeB = Start-Edge ($Port + 1100) 'b' # 裏に回ったタブは描画が止まるので、別のブラウザにする
    $b = New-Page $edgeB 'B'
    foreach ($page in $a, $b) { Add-Script $page $pretendLock | Out-Null }
    Add-Script $b $watch | Out-Null
  }

  if ($Part -eq 'page') {
  Write-Host '--- 前のアドレス ---'
  foreach ($old in 'js', 'godot') {
    Open-Game $a '?room=ABC234' "$old/"
    $at = Invoke-Js $a 'location.pathname + location.search'
    Assert-That "/$old/ を開くと、招待コードを引き継いで入り口のゲームが開く" ($at -like '/[?]room=ABC234*') $at
  }
  Save-Shot $a '1-title'
  Invoke-Click $a 'join'
  Assert-That '引き継いだ招待コードで部屋に入ろうとする' (Wait-Js $a "window.__seen.joined === 'ABC234'")
  $gone = Invoke-Js $a "Promise.all(['js/main.js', 'js/net/peer.js', 'style.css'].map(async (f) => (await fetch('/' + f)).status)).then((s) => s.join())"
  Assert-That 'もとの JavaScript 版のファイルは公開しない' ($gone -eq '404,404,404') $gone
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '404' }) # わざと、ないものを頼んだ分

  Write-Host '--- 設定を保存できないとき ---'
  $blocked = Add-Script $a "Object.defineProperty(window, 'indexedDB', { get() { throw new DOMException('denied', 'SecurityError'); } });"
  $before = $script:problems.Count
  Open-Game $a
  Invoke-Click $a 'solo'
  Assert-That '設定を保存できなくても遊べる' (Test-Playing $a)
  Send-Cdp $a 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $blocked } | Out-Null
  $script:problems = @($script:problems | Select-Object -First $before) + @($script:problems | Select-Object -Skip $before | Where-Object { $_ -notmatch 'denied|IDBFS|indexedDB' })

  Write-Host '--- 通信の部品が読み込めないとき ---'
  $before = $script:problems.Count
  Send-Cdp $a 'Network.setBlockedURLs' @{ urls = @('*peerjs*') } | Out-Null
  Open-Game $a
  Invoke-Click $a 'create'
  Assert-That '部屋を作れない理由が分かる' (Wait-Js $a "window.__seen.failed.includes('読み込めません')") (Invoke-Js $a 'window.__seen.failed')
  Start-Sleep -Milliseconds 300
  Save-Shot $a '2-no-network'
  Invoke-Click $a 'solo'
  Assert-That 'その状態でも1人で遊べる' (Test-Playing $a)
  # わざと止めたことによる読み込みエラーは数えない
  $script:problems = @($script:problems | Select-Object -First $before) + @($script:problems | Select-Object -Skip $before | Where-Object { $_ -notmatch 'ERR_BLOCKED_BY_CLIENT|peerjs' })
  }

  if ($Part -eq 'solo') {
  Write-Host '--- 1人で遊ぶ ---'
  # 音のつなぎ方を横から読む。exit: 出口のすぐ手前の、全体の音量をかける所、played: 鳴らした音の数
  Add-Script $a @'
(() => {
  const sound = window.__sound = { exit: null, played: 0 };
  const { connect } = AudioNode.prototype;
  const { start } = AudioBufferSourceNode.prototype;
  AudioNode.prototype.connect = function (to, ...rest) {
    if (this instanceof GainNode && to instanceof GainNode) to.__from = this;
    if (this instanceof GainNode && to instanceof AudioDestinationNode) { sound.exit = this; while (sound.exit.__from) sound.exit = sound.exit.__from; }
    return connect.call(this, to, ...rest);
  };
  AudioBufferSourceNode.prototype.start = function (...when) { sound.played++; return start.apply(this, when); };
})();
'@ | Out-Null
  Open-Game $a
  Invoke-Click $a 'solo'
  Assert-That '試合が始まる' (Test-Playing $a)
  Assert-That 'マウスを固定する' (Wait-Js $a "document.pointerLockElement?.tagName === 'CANVAS'" 5)
  Add-Script $a $pretendLock | Out-Null
  Open-Game $a '?debug=1&round=4' # 4秒ごとに次のラウンドになる
  Invoke-Click $a 'solo'
  Test-Playing $a | Out-Null
  $round = [Diagnostics.Stopwatch]::StartNew()
  Send-Key $a 'KeyW' 'keyDown'; Invoke-Fire $a 1500; Send-Key $a 'KeyW' 'keyUp'
  Save-Shot $a '3-solo'
  Assert-That '撃つと音が鳴る' ((Invoke-Js $a 'window.__sound.played') -gt 5)
  Assert-That '全体の音量(初めは80)が、すべての音の出口に効く' (Wait-Js $a 'Math.abs(window.__sound.exit.gain.value - 0.64) < 0.01' 5) (Invoke-Js $a 'window.__sound.exit.gain.value')

  Write-Host '--- Ctrl+W ---'
  Send-Key $a 'ControlLeft' 'keyDown' 2
  Send-Key $a 'KeyW' 'keyDown' 2
  $asked = $script:dialogs.Count
  Send-Cdp $a 'Page.reload' | Out-Null # 閉じるときと同じ確認が出る
  Assert-That 'Ctrl を押したまま閉じかけると確認が出て、続けられる' (Wait-LeaveDialog $a ($asked + 1))
  Send-Key $a 'KeyW' 'keyUp' 2
  Send-Key $a 'ControlLeft' 'keyUp'

  Write-Host '--- ラウンドの切り替わり ---'
  # 戦う4秒、結果の8秒、投票の10秒の後に、投票で決まったマップの試合へ移る。投票は12〜22秒の間
  Start-Sleep -Milliseconds ([Math]::Max(0, 14000 - $round.ElapsedMilliseconds))
  Send-Key $a 'Digit2' 'keyDown'; Send-Key $a 'Digit2' 'keyUp'
  Start-Sleep -Milliseconds 300
  Assert-That '投票の間も、マウスの固定は外れない' (Invoke-Js $a '!!document.pointerLockElement && window.__playing === true')
  Save-Shot $a '4-vote'
  Start-Sleep -Milliseconds ([Math]::Max(0, 23500 - $round.ElapsedMilliseconds))
  Assert-That '投票の後、次のラウンドへ移っても続く' (Invoke-Js $a '!!document.pointerLockElement && window.__playing === true')
  Save-Shot $a '4-next-round'

  Write-Host '--- 一時停止と退出 ---'
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Assert-That 'Esc でマウスの固定が外れる' (Wait-Js $a '!document.pointerLockElement' 3)
  Start-Sleep -Milliseconds 300
  Save-Shot $a '5-pause'
  Invoke-Click $a 'resume'
  Assert-That '「ゲームに戻る」で続きを遊べる' (Wait-Js $a '!!document.pointerLockElement && window.__playing' 3)

  Write-Host '--- マウスの固定の頼み方 ---'
  $asked = { Invoke-Js $a "window.__lock.asked.splice(0).join()" }
  $how = & $asked
  Assert-That '動きをマウスから直接読む方式で頼む' ($how -match '^direct(,direct)*$') $how
  Invoke-Js $a 'window.__lock.refuse = 2; document.exitPointerLock(); 1' | Out-Null
  Start-Sleep -Milliseconds 300
  Invoke-Click $a 'resume'
  Start-Sleep -Milliseconds 800
  Save-Shot $a '5-unheld'
  $refused = Invoke-Js $a '!document.pointerLockElement'
  Assert-That '断られても、クリックせずに頼み直して固定する' ($refused -and (Wait-Js $a '!!document.pointerLockElement' 4)) (& $asked)
  # 動きが0の知らせを送る。答えを待つ処理が済んでから戻る
  function Send-Still([int]$count, [string]$buttons = '0') {
    Invoke-Js $a "for (let i = 0; i < $count; i++) document.querySelector('canvas').dispatchEvent(new PointerEvent('pointermove', { bubbles: true, buttons: $buttons })); new Promise((r) => setTimeout(() => r(1), 20))" | Out-Null
  }
  # Esc で外し、「ゲームに戻る」で固定し直す
  function Invoke-Pause { Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'; Wait-Js $a '!document.pointerLockElement' 3 | Out-Null; Start-Sleep -Milliseconds 300 }
  function Invoke-Resume { Invoke-Click $a 'resume'; Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null }
  Send-Still 30 'i % 2'
  $how = & $asked
  Assert-That 'ボタンの上げ下げだけでは、頼み方を変えない' ($how -eq '') $how
  Send-Still 19
  Invoke-Pause; Invoke-Resume
  Send-Still 19
  $how = & $asked
  Assert-That '固定し直したら、動きが0の知らせを初めから数える' ($how -eq 'direct') $how
  Invoke-Js $a 'window.__lock.refuse = 1; 1' | Out-Null
  Send-Still 1
  Send-Still 40
  $how = & $asked
  Assert-That '動きが0の知らせが続いたら、ふつうの方式で頼み直す。断られたら、すぐには繰り返さない' ($how -eq 'plain') $how
  Invoke-Pause
  Start-Sleep -Milliseconds 1100
  Send-Still 40
  $how = & $asked
  Assert-That '断られた後に Esc で外したら、勝手に固定し直さない' ($how -eq '' -and (Invoke-Js $a '!document.pointerLockElement')) $how
  Invoke-Resume
  Invoke-Js $a 'window.__lock.refuse = 1; 1' | Out-Null
  Send-Still 20
  Start-Sleep -Milliseconds 1100
  Send-Still 20
  Send-Still 40
  $how = & $asked
  Assert-That '断られても、間を空けて頼み直し、通ったら終わる' ($how -eq 'direct,plain,plain') $how
  Invoke-Pause; Invoke-Resume
  $how = & $asked
  Assert-That '変えた後は、固定し直してもふつうの方式で頼む' ($how -eq 'plain') $how

  Open-Game $a
  Invoke-Click $a 'solo'
  Test-Playing $a | Out-Null
  Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null
  Start-Sleep -Milliseconds 300
  Invoke-Js $a 'window.__lock.slow = 600; 1' | Out-Null
  Send-Still 20
  Invoke-Pause
  Start-Sleep -Milliseconds 800
  $how = & $asked
  Assert-That '頼んでいる間に Esc で外したら、後から通っても固定したままにしない' ($how -match '^direct(,direct)*,plain$' -and (Invoke-Js $a '!document.pointerLockElement')) $how

  Open-Game $a
  Invoke-Click $a 'solo'
  Test-Playing $a | Out-Null
  Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null
  Start-Sleep -Milliseconds 300
  foreach ($late in '固定し直す前', '固定し直した後') {
    & $asked | Out-Null
    Invoke-Js $a 'window.__lock.keep = true; 1' | Out-Null
    Send-Still 20
    Invoke-Pause
    if ($late -eq '固定し直す前') { Invoke-Js $a 'window.__lock.deny(); 1' | Out-Null }
    Invoke-Resume
    if ($late -eq '固定し直した後') { Invoke-Js $a 'window.__lock.deny(); 1' | Out-Null }
    Send-Still 19
    $before = & $asked
    Invoke-Js $a 'window.__lock.refuse = 1; 1' | Out-Null # 方式を変えずに、もう一方の順も試す
    Send-Still 1
    $how = & $asked
    Assert-That "Esc で外した固定への断りが、${late}に届いても、次の固定に響かない" ($before -eq 'plain,direct' -and $how -eq 'plain') "$before / $how"
    Invoke-Pause; Invoke-Resume
  }

  Open-Game $a
  Invoke-Click $a 'solo'
  Test-Playing $a | Out-Null
  Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null
  Start-Sleep -Milliseconds 300
  & $asked | Out-Null
  Invoke-Js $a 'window.__lock.refuse = 3; 1' | Out-Null
  for ($i = 0; $i -lt 3; $i++) { Send-Still 20; if ($i -lt 2) { Start-Sleep -Milliseconds 1100 } }
  $released = Wait-Js $a '!document.pointerLockElement' 1
  Start-Sleep -Milliseconds 300
  Invoke-Resume
  $how = & $asked
  Assert-That '3回断られたら外して一時停止にし、「ゲームに戻る」でふつうの方式で固定する' ($released -and $how -eq 'plain,plain,plain,plain' -and (Invoke-Js $a '!!document.pointerLockElement')) $how

  Open-Game $a
  Invoke-Js $a 'window.__lock.old = true; 1' | Out-Null
  Invoke-Click $a 'solo'
  Assert-That '直接読む方式がなければ、ふつうの方式で固定する' ((Test-Playing $a) -and (Wait-Js $a '!!document.pointerLockElement' 3)) (& $asked)
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Wait-Js $a '!document.pointerLockElement' 3 | Out-Null
  Start-Sleep -Milliseconds 300
  Invoke-Click $a 'leave'
  Assert-That '退出するとタイトルに戻る' (Wait-Js $a 'window.__playing === false' 3)

  Write-Host '--- 開発者向けの、数値を変える画面 ---'
  foreach ($query in '?debug=1', '?debug=0') {
    Open-Game $a $query
    Invoke-Click $a 'solo'
    Test-Playing $a | Out-Null
    Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null
    Send-Key $a 'F2' 'keyDown'; Send-Key $a 'F2' 'keyUp'
    $opened = Wait-Js $a '!document.pointerLockElement' 2 # 開くと、マウスの固定が外れる
    if ($query -eq '?debug=1') {
      Assert-That '?debug=1 なら F2 で開く' $opened
      Start-Sleep -Milliseconds 300
      Save-Shot $a '5-debug-rules'
      Send-Key $a 'F2' 'keyDown'; Send-Key $a 'F2' 'keyUp'
      Assert-That 'もう一度 F2 を押すと、続きを遊べる' (Wait-Js $a '!!document.pointerLockElement && window.__playing' 3)
    } else { Assert-That '?debug=1 がなければ F2 でも開かない' (-not $opened) }
  }
  }

  if ($Part -eq 'online') {
  Write-Host '--- オンライン対戦 ---'
  Open-Game $a
  $code = New-Room $a
  Assert-That '部屋を作れる' ($code -match '^[A-Z0-9]{6}$') $code
  Save-Shot $a '6-invite'
  Invoke-Click $a 'resume'
  # 参加者だけスキンを選び、開き直してから入る。覚えていれば、部屋の親にもサメ(3番)で見える
  Open-Game $b
  foreach ($step in 'skin', 'shark') { Invoke-Click $b $step; Start-Sleep -Milliseconds 500 }
  Save-Shot $b '6-skin'
  Invoke-Click $b 'skinDone'
  Start-Sleep -Milliseconds 1000 # ブラウザーの中に書き終わるまで
  Open-Game $b "?debug=1&room=$code"
  Invoke-Click $b 'join'
  Assert-That '招待URLから部屋に入れる' (Test-Playing $b 45) (Invoke-Js $b 'window.__seen.failed')
  $me = 'window.__seen.player(window.__seen.id)'; $host1 = 'window.__seen.players.find((p) => p.id !== window.__seen.id)'
  if (-not (Wait-Js $b "window.__seen.players.length === 2 && !!$me" 5)) { throw '参加できないので中断します' }
  $idB = Invoke-Js $b 'window.__seen.id'
  $onA = "window.__seen.player($idB)"
  Assert-That '選んだスキンを開き直しても覚えていて、部屋の親にも同じに見える' ((Wait-Js $a "$onA.skin === 3" 3) -and (Invoke-Js $b "$me.skin === 3 && $host1.skin === undefined"))
  $far = { param($from, $to) [Math]::Sqrt([Math]::Pow($to.x - $from.x, 2) + [Math]::Pow($to.z - $from.z, 2)) }

  Write-Host '--- 動き ---'
  # 参加者のキーで動いた位置を、部屋の親が配った分で見る。壁に当たらないよう、向かい側の広い所を短く動く
  $p0 = Invoke-Js $a $onA; Invoke-Hold $b 'KeyW' 500; Start-Sleep -Milliseconds 200; $p1 = Invoke-Js $a $onA
  $walked = & $far $p0 $p1
  Assert-That 'W で進み、部屋の親に届く' ($walked -gt 1.5 -and $walked -lt 6) "$([Math]::Round($walked, 1))m"
  Assert-That '両方の画面で同じ場所にいる' (Wait-Js $b "Math.hypot($me.x - $($p1.x), $me.z - $($p1.z)) < 0.01" 2)
  Invoke-Hold $b 'KeyS' 500; Start-Sleep -Milliseconds 200; $p2 = Invoke-Js $a $onA
  Assert-That 'S で戻る' ((& $far $p0 $p2) -lt $walked * 0.7) "$([Math]::Round((& $far $p0 $p2), 1))m"
  Invoke-Hold $b 'KeyD' 300; Start-Sleep -Milliseconds 200; $p3 = Invoke-Js $a $onA
  Assert-That 'D で横へ動く' ((& $far $p2 $p3) -gt 0.8) "$([Math]::Round((& $far $p2 $p3), 1))m"
  Invoke-Hold $b 'KeyA' 300
  $h0 = Invoke-Js $b $host1; Invoke-Hold $a 'KeyW' 500; Start-Sleep -Milliseconds 200; $h1 = Invoke-Js $b $host1
  Assert-That '部屋の親の動きが参加者に届く' ((& $far $h0 $h1) -gt 1.5) "$([Math]::Round((& $far $h0 $h1), 1))m"
  Send-Key $b 'KeyC' 'keyDown'
  Assert-That 'C でしゃがむ' (Wait-Js $a "$onA.crouch === 1" 3)
  Send-Key $b 'KeyC' 'keyUp'
  Assert-That '離すと立つ' (Wait-Js $a "$onA.crouch === 0" 3)
  $yaw = (Invoke-Js $a $onA).yaw
  Invoke-Look $b 200 0
  Assert-That 'マウスで視点が回る' (Wait-Js $a "Math.abs($onA.yaw - $yaw + 0.44) < 0.01" 3)
  Invoke-Look $b -200 0
  # 1回の 900 は 1.98 ラジアン。10回で3回転と少し
  Assert-That '視点が元の向きに戻る' (Wait-Js $a "Math.abs($onA.yaw - $yaw) < 0.01" 3)
  foreach ($way in @('右', 900), @('左', -900)) {
    $from = (Invoke-Js $a $onA).yaw
    for ($i = 0; $i -lt 10; $i++) { Invoke-Look $b $way[1] 0 }
    Assert-That "$($way[0])へ3回転しても止まらない" (Wait-Js $a "Math.abs($onA.yaw - $from + $($way[1] * 0.022)) < 0.01" 3) "$([Math]::Round((Invoke-Js $a $onA).yaw - $from, 2)) ラジアン"
  }
  Invoke-Js $b "document.querySelector('canvas').dispatchEvent(new MouseEvent('mouseleave')); 1" | Out-Null
  Invoke-Look $b 200 0
  Assert-That 'マウスの固定中にポインターが外へ出たと知らされても、視点が回る' (Wait-Js $a "Math.abs($onA.yaw - $yaw + 0.44) < 0.01" 3)
  Invoke-Look $b -200 0
  # 参加者が送ったもののうち、ここから後の分
  function Reset-Sent { Invoke-Js $b 'window.__seen.sent.length = 0; 1' | Out-Null }
  Reset-Sent
  Send-Key $b 'ShiftLeft' 'keyDown'; Send-Key $b 'KeyW' 'keyDown'; Start-Sleep -Milliseconds 250
  Send-Key $b 'ControlLeft' 'keyDown'; Start-Sleep -Milliseconds 300
  foreach ($key in 'ControlLeft', 'KeyW', 'ShiftLeft') { Send-Key $b $key 'keyUp' }
  Assert-That 'ダッシュ中の Ctrl で滑る' (Wait-Js $b "window.__seen.sent.some((m) => m.type === 'state' && m.sliding)" 2)
  Start-Sleep -Milliseconds 500
  Reset-Sent
  Invoke-Look $b 0 -500
  Invoke-Hold $b 'Space' 100; Start-Sleep -Milliseconds 150; Invoke-Hold $b 'Space' 100; Start-Sleep -Milliseconds 900
  $top = Invoke-Js $b "Math.max(...window.__seen.sent.filter((m) => m.type === 'state').map((m) => m.y)) - window.__seen.sent.find((m) => m.type === 'state').y"
  Assert-That 'Space で跳び、上を向いてもう一度押すとブリンクで高く上がる' ($top -gt 2.5 -and $top -lt 5) "$([Math]::Round($top, 1))m"
  Invoke-Look $b 0 500

  Write-Host '--- 射撃とサーチ ---'
  $fires = "window.__seen.events.filter((e) => e.type === 'shot' && e.by === $idB)"
  Invoke-Fire $b
  Assert-That '左クリックの射撃が、両方の画面に届く' ((Wait-Js $a "$fires.length === 1 && $fires[0].bullets === 1" 3) -and (Wait-Js $b "$fires.length === 1" 3))
  Invoke-Fire $b 1000
  Assert-That '押し続けると連射する' (Wait-Js $a "$fires.length >= 5" 3) (Invoke-Js $a "$fires.length")
  $fired = Invoke-Js $a "$fires.length"
  # 直前の1回の広がりが残っていても、1回ごとに1発ずつ増える。more は、増えた弾の着弾点(to からのずれを x, y, z の順に並べたもの)
  $pellets = "$fires.map((e) => 1 + (e.more?.length ?? 0) / 3)"
  Assert-That '押し続けるほど、同時に出る弾が増える' (Invoke-Js $a "$pellets[0] === 1 && $pellets.at(-1) >= 5 && $pellets.slice(2).every((n, i) => n >= $pellets[i + 1])") (Invoke-Js $a "$pellets.join()")
  Assert-That '増えた弾の着弾点が、両方の画面で同じ' (Wait-Js $b "JSON.stringify($fires.map((e) => [e.to, e.more])) === '$(Invoke-Js $a "JSON.stringify($fires.map((e) => [e.to, e.more]))")'" 3)
  Send-Mouse $b 'mousePressed' 640 360 'right'; Start-Sleep -Milliseconds 300
  Save-Shot $b '7-scope'
  Invoke-Fire $b
  Send-Mouse $b 'mouseReleased' 640 360 'right'
  Assert-That '覗いて撃つと、残りの弾をまとめた一発になる' (Wait-Js $a "$fires.at(-1).scoped && $fires.at(-1).bullets === $(12 - $fired)" 3) "$(Invoke-Js $a "$fires.at(-1).bullets") 発"
  Start-Sleep -Milliseconds 1700 # 自動のリロードを待つ
  Invoke-Fire $b
  Assert-That '撃ち切ると自動でリロードする' (Wait-Js $a "$fires.at(-1).bullets === 1 && !$fires.at(-1).scoped" 3)
  Reset-Sent
  Invoke-Hold $b 'KeyR' 60
  Assert-That 'R でリロードする' (Wait-Js $b "window.__seen.sent.some((m) => m.type === 'reload')" 2)
  $mine = "window.__seen.events.filter((e) => e.only !== undefined)"
  Invoke-Hold $b 'KeyE' 60
  $found = Wait-Js $b "$mine.some((e) => e.type === 'scan' && e.marks?.length === 1 && Math.hypot(e.marks[0].x - $host1.x, e.marks[0].z - $host1.z) < 0.01)" 3
  Assert-That 'E のサーチで、部屋の親の場所が届く' $found
  Invoke-Hold $a 'KeyE' 60
  Assert-That '部屋の親のサーチでは、見られたことだけが参加者に届く' ((Wait-Js $b "$mine.some((e) => e.type === 'scanned')" 3) -and (Invoke-Js $b "$mine.every((e) => e.only === $idB)"))
  Save-Shot $b '8-online'

  Write-Host '--- 退出 ---'
  Send-Key $b 'Escape' 'keyDown'; Send-Key $b 'Escape' 'keyUp'
  Start-Sleep -Milliseconds 300
  Save-Shot $b '9-room-pause'
  Invoke-Click $b 'leave'
  Assert-That '参加者が退出するとタイトルに戻り、部屋の親にも分かる' ((Wait-Js $b 'window.__playing === false' 3) -and (Wait-Js $a 'window.__seen.closed === 1' 12))
  Open-Game $b "?debug=1&room=$code"
  Invoke-Click $b 'join'
  Assert-That '同じ部屋に入り直せる' (Test-Playing $b 45)
  Send-Key $a 'Escape' 'keyDown'; Send-Key $a 'Escape' 'keyUp'
  Start-Sleep -Milliseconds 300
  Invoke-Click $a 'leave'
  Assert-That '部屋の親が退出すると、参加者もタイトルに戻る' ((Wait-Js $b 'window.__playing === false' 12) -and (Invoke-Js $b "window.__seen.answers.includes('bye')"))
  }

  if ($Part -eq 'room') {
  Write-Host '--- 部屋の出入り ---'
  Open-Game $a
  $code = New-Room $a
  Invoke-Click $a 'resume'
  Open-Game $b "?debug=1&room=$code"
  Invoke-Click $b 'join'
  if (-not (Test-Playing $b 45)) { throw "参加できないので中断します: $(Invoke-Js $b 'window.__seen.failed')" }
  $version = Invoke-Js $b "window.__seen.sent.find((m) => m.type === 'hello').version"
  # 部屋の親に、画面を通さず直接つなぐ参加者のページ
  $light = New-Page $edgeB 'C'
  Add-Script $light $watch | Out-Null
  Open-Page $light "licenses.txt?debug=1&signal=$($Port + 500)"
  if (-not (Wait-Js $light "document.readyState === 'complete' && !!window.__enter")) { throw '参加者のページが開きません' }
  $direct = Invoke-Js $light @"
(async () => {
  const code = '$code', version = '$version', wait = window.__wait, until = window.__until, out = {};
  const refused = await Promise.all(['4+scan+hitfrom+guard+map8xvw92', version + 'x', undefined].map((v) => window.__enter(code, v)));
  out.refused = refused.map((c) => c.first).join();
  for (const c of refused) c.leave();
  // user は遠くにいると知らせた直後に、位置の知らせなしで動いた先から使う
  const user = await window.__enter(code, version), near = await window.__enter(code, version);
  near.move({ x: 5.2, z: 28 }); user.move({ x: -21, z: 28 });
  await wait(300);
  user.send('scan', { ...user.pose, x: -19.5 });
  await until(() => user.events.some((e) => e.type === 'scan') && near.events.some((e) => e.type === 'scanned'));
  await wait(300); // 余計な知らせが遅れて届かないことを見る
  const marks = user.events.find((e) => e.type === 'scan').marks;
  out.scan = marks.length === 3 && marks.some((m) => m.id === near.id && Math.abs(m.x - 5.2) < 0.001) && near.events.every((e) => e.type !== 'scan') && near.player(user.id).x === -19.5;
  // 復活後の無敵。user が near を倒し、復活した near を目の前で撃つ
  const at = () => user.player(near.id), aim = { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 4), viewTime: 1e8 };
  const strike = async (scoped = false) => { user.send('fire', { ...user.pose, ...aim, pitch: scoped ? 0 : aim.pitch, scoped }); await wait(300); };
  user.move({ x: -21, z: 28 }); near.move({ x: -17, z: 28 }); // マップ1の、さえぎるもののない所
  await wait(300);
  await strike(true);
  const died = await until(() => at().alive === false);
  user.send('reload', { life: 1 });
  await until(() => at().life === 2);
  near.move({ life: 2 }); await wait(200);
  await strike();
  const safe = at().hp;
  near.send('unguard', { life: 1 }); await wait(200); // 前の命のクリック
  const kept = at().guard > 0;
  near.send('unguard', { life: 2 }); await wait(200);
  const ended = at().guard === 0;
  await strike();
  out.guard = { ok: died && safe === 100 && kept && ended && at().hp === 75, text: [died, safe, kept, ended, at().hp].join(' ') };
  user.leave();
  window.__prey = near;
  // 部屋の親の目の前に立って、撃たれるのを待つ
  window.__stand = async () => {
    await until(() => near.player(1).alive);
    const host = near.player(1);
    near.move({ x: host.x - Math.sin(host.yaw) * 2, y: host.y, z: host.z - Math.cos(host.yaw) * 2 });
    await wait(300);
    return true;
  };
  return out;
})()
"@
  Assert-That '版が違う参加者は断られる' ($direct.refused -eq 'version,version,version') $direct.refused
  Assert-That '動いた直後のサーチでも使った位置で決まり、結果は本人だけに届く' $direct.scan
  Assert-That '復活後の無敵は、クリックが届くと全員の画面で終わる' $direct.guard.ok $direct.guard.text
  $hit = "window.__prey.events.find((e) => e.type === 'hit' && e.by === 1)"
  # 撃つ前に、さっき出た分身が部屋の親を倒すことがある。そのときは復活を待ち、立ち直して撃ち直す
  for ($i = 0; $i -lt 4; $i++) {
    Invoke-Js $light 'window.__stand()' | Out-Null
    Invoke-Fire $a
    $struck = Wait-Js $light "!!$hit && window.__prey.player(window.__prey.id).hp < 75" 3
    if ($struck) { break }
  }
  Assert-That '部屋の親が撃った弾が、目の前の参加者に当たる' $struck (Invoke-Js $light "JSON.stringify($hit ?? null)")
  Save-Shot $a '10-hit'

  Write-Host '--- 満員 ---'
  # 親・B・目の前の参加者のほかに1人で、4人になる
  $crowd = Invoke-Js $light "(async () => { window.__fourth = await window.__enter('$code', '$version'); await window.__wait(300); return [window.__fourth.first, window.__prey.players.filter((p) => !p.bot).length]; })()"
  Assert-That '4人まで入れる' ($crowd[0] -eq 'welcome' -and $crowd[1] -eq 4) "$($crowd[1])人"
  $fifth = New-Page $edgeA 'D' # 部屋を作った人のタブが裏に回っても、試合が続くことも一緒に確かめる
  Add-Script $fifth $watch | Out-Null
  Open-Game $fifth "?debug=1&room=$code"
  Invoke-Click $fifth 'join'
  Assert-That '5人目は満員で断られる' (Wait-Js $fifth "window.__seen.answers.includes('full') && !window.__playing" 40)
  Start-Sleep -Milliseconds 300
  Save-Shot $fifth '11-full'
  Send-Cdp $fifth 'Page.navigate' @{ url = 'about:blank' } | Out-Null
  Invoke-Js $light 'for (const c of [window.__prey, window.__fourth]) c.leave(); 1' | Out-Null

  $script:problems = @($script:problems | Where-Object { $_ -notmatch '^\[C\].*favicon\.ico' }) # 軽いページにはアイコンの指定がないだけ

  Write-Host '--- 突然いなくなったとき ---'
  Send-Cdp $a 'Page.navigate' @{ url = 'about:blank' } | Out-Null
  Assert-That '部屋の親がページを閉じても、参加者はタイトルに戻る' (Wait-Js $b 'window.__playing === false' 15)
  Open-Game $b '?debug=1&room=ZZZZZZ'
  Invoke-Click $b 'join'
  Assert-That 'ない招待コードなら、部屋がないと分かる' (Wait-Js $b "window.__seen.failed.includes('部屋が見つかりません')" 40) (Invoke-Js $b 'window.__seen.failed')
  }

  if ($Part -eq 'list') {
  $names = "Object.values(window.__seen.rooms).map((m) => m.name + m.humans).sort().join()"
  Write-Host '--- 開いている部屋の一覧 ---'
  Open-Game $b
  Invoke-Click $b 'browse'
  Assert-That '部屋がなければ、探し終えて、ないと分かる' ((Wait-Js $b 'window.__seen.searched >= 1') -and (Invoke-Js $b $names) -eq '')
  Start-Sleep -Milliseconds 300
  Save-Shot $b '12-list-empty'
  Open-Game $a
  Save-Shot $a '13-create'
  $code = New-Room $a
  Assert-That '作った部屋が、開いたままの一覧に自動で出る' ((Wait-Js $a 'window.__seen.listed === true') -and (Wait-Js $b "$names === 'プレイヤー1'" 30)) (Invoke-Js $b $names)
  Start-Sleep -Milliseconds 300
  Save-Shot $a '14-listed-room'
  Save-Shot $b '15-list-one'
  Invoke-Click $b 'firstRoom'
  Assert-That '一覧から選ぶと、招待なしで入れる' ((Test-Playing $b 45) -and (Invoke-Js $b "window.__seen.joined === '$code'")) (Invoke-Js $b 'window.__seen.failed')
  Invoke-Click $a 'resume'
  Start-Sleep -Milliseconds 800
  Save-Shot $b '16-entered'

  Write-Host '--- いくつかの部屋と、満員 ---'
  $version = Invoke-Js $b "window.__seen.sent.find((m) => m.type === 'hello').version"
  $light = New-Page $edgeB 'C'
  Add-Script $light $watch | Out-Null
  Open-Page $light "licenses.txt?debug=1&signal=$($Port + 500)"
  if (-not (Wait-Js $light "document.readyState === 'complete' && !!window.__open")) { throw '部屋を作るページが開きません' }
  Invoke-Js $light "(async () => { window.__in = await window.__enter('$code', '$version'); window.__rooms = await Promise.all([{ name: 'あおい', humans: 4, map: 2, left: 74 }, { name: 'みどり', humans: 3, map: 3, resting: true, left: 6 }].map((card) => window.__open('$version', card))); return 1; })()" | Out-Null
  Send-Cdp $b 'Page.bringToFront' | Out-Null # 裏のタブは止まるので、見るページを前に戻す
  Open-Game $b
  Invoke-Click $b 'browse'
  Assert-That '全部の部屋と、今の人数が出る' (Wait-Js $b "$names === 'あおい4,みどり3,プレイヤー2'" 30) (Invoke-Js $b $names)
  Start-Sleep -Milliseconds 300
  Save-Shot $b '17-list-many'
  Invoke-Js $light "(async () => { for (const room of window.__rooms) room.close(); for (let i = 0; i < 2; i++) await window.__enter('$code', '$version'); return 1; })()" | Out-Null
  Assert-That '閉じた部屋は消え、満員になった部屋は人数が変わる' (Wait-Js $b "$names === 'プレイヤー4'" 20) (Invoke-Js $b $names)
  Start-Sleep -Milliseconds 300
  Save-Shot $b '18-list-full'
  Invoke-Click $b 'firstRoom'
  Start-Sleep -Milliseconds 1000
  Assert-That '満員の部屋は選べない' (Invoke-Js $b "window.__seen.joined === '' && !window.__playing")

  Write-Host '--- 一覧に出さない部屋 ---'
  Open-Game $a
  Assert-That '部屋を作った人がページを開き直すと、一覧から消える' (Wait-Js $b "$names === ''" 20) (Invoke-Js $b $names)
  Invoke-Click $a 'listed'
  Start-Sleep -Milliseconds 300
  Save-Shot $a '19-create-unlisted'
  New-Room $a | Out-Null
  $round = Invoke-Js $b 'window.__seen.searched'
  Assert-That '「一覧に出す」を外した部屋は、探し直しても出ない' ((Wait-Js $b "window.__seen.searched >= $($round + 2)" 40) -and (Invoke-Js $b $names) -eq '' -and (Invoke-Js $a 'window.__seen.listed') -eq $null)
  Save-Shot $a '20-unlisted-room'
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '^\[C\].*favicon\.ico' }) # 軽いページにはアイコンの指定がないだけ
  }

  if ($Part -eq 'relay') {
  Write-Host '--- PeerJS の公開サーバー(1回だけつなぐ) ---'
  Open-Game $a -public
  $code = New-Room $a
  Open-Game $b -public # ?debug=1 の一覧は、遊ぶ人の一覧とは別になる
  Invoke-Click $b 'browse'
  Assert-That '公開サーバーでも、作った部屋が一覧に出る' (Wait-Js $b "Object.values(window.__seen.rooms).some((m) => m.code === '$code')" 45) "$(Invoke-Js $a 'window.__seen.listed') $(Invoke-Js $b 'window.__seen.searched')"
  Open-Game $b "?debug=1&room=$code" -public
  Invoke-Click $b 'join'
  Assert-That '公開サーバーで部屋を作って入れる' (Test-Playing $b 45) (Invoke-Js $b 'window.__seen.failed')
  # 混んでいて1回目を断られても(429 など)、ゲームがやり直してつながれば正常。つながらなければ上の項目が失敗になる
  $script:problems | Where-Object { $_ -match '0\.peerjs\.com' } | ForEach-Object { Write-Host "  参考(公開サーバーに断られた記録): $_" }
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '0\.peerjs\.com' })
  Write-Host '--- 中継サーバー経由(直接つながらない回線の想定) ---'
  $mark = $script:problems.Count
  Open-Game $a '?debug=1&relay=1'
  $code = New-Room $a
  Open-Game $b "?debug=1&relay=1&room=$code"
  Invoke-Click $b 'join'
  Wait-Js $b "window.__playing === true || !!window.__seen.failed" 45 | Out-Null
  Write-Host "参考: PeerJS の中継サーバー経由の接続: $(if (Invoke-Js $b 'window.__playing === true') { '成功' } else { '失敗' }) $(Invoke-Js $b 'window.__seen.failed')"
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
