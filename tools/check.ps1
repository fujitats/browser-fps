# 開発用の通し確認。公開するページ(_site/)を画面なしの Edge で開き、キーとマウスの入力を送って確かめる。
# ルール・動き方・マップ・ボット・音の計算は、Godot のテスト(README の「テスト」)で確かめる。ここで見るのは、書き出したゲームがブラウザで動き、操作と通信がつながっていること。
# 確かめる組は、tools/check-parts/ の1ファイルが1組。ファイルを足すだけで流れる。画面のボタンの位置は tools/check-buttons.ps1 にある。
# 何も付けないと、外のサーバーが要る組(onlyWithRelay)以外のすべてを同時に走らせる。-Part で1組だけにできる。-Relay を付けたときと CI では、残りの組も流す。
# 重いので、PC 全体で同時に1つしか動かない。ほかで動いていれば、終わるまで待つ。待つ時間は -Limit に数えない。
# 使い方: 先に tools/ci/build-site.sh で _site/ を作ってから、powershell -ExecutionPolicy Bypass -File tools\check.ps1
# relay の組には、インターネットと PeerJS の公開サーバーが要る。
# 1組が -Limit 秒で終わらなければ、時間切れとして止める。
# ポートは空いている所を自動で選ぶ。-Port で決めることもでき、使われていれば始めずに止まる。
# -Profiles は、このスクリプトが組のプロセスを起動するときだけ使う。-Gate は、自分で順番を取った check-cleanup.ps1 だけが使う。
param([string]$Part = 'all', [int]$Port, [string]$Shots = (Join-Path $env:TEMP 'blockarena-check'), [int]$Limit = 300, [string]$Site = (Join-Path $PSScriptRoot '..\_site'), [string]$Profiles, [switch]$Relay, [string]$Gate)

$ErrorActionPreference = 'Stop'
$partFolder = Join-Path $PSScriptRoot 'check-parts'
$allParts = @(Get-ChildItem -LiteralPath $partFolder -Filter '*.ps1' | Sort-Object Name | ForEach-Object BaseName)
if ($Part -ne 'all' -and $allParts -notcontains $Part) { throw "-Part $Part はありません。選べるもの: all, $($allParts -join ', ')" }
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
  . (Join-Path $PSScriptRoot 'check-job.ps1')

  . (Join-Path $PSScriptRoot 'check-gate.ps1')
  if (-not $Gate) { $Gate = $checkGateName }
  $skipped = @(if ($Part -eq 'all' -and -not ($Relay -or $env:CI)) { $allParts | Where-Object { (. (Join-Path $partFolder "$_.ps1")).onlyWithRelay } })
  $names = @(if ($Part -eq 'all') { $allParts | Where-Object { $skipped -notcontains $_ } } else { $Part })
  $id = "$PID-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
  $profileRoot = Join-Path $env:TEMP "blockarena-edge-$id" # この回の Edge の一時フォルダーは、すべてこの中に作る
  $jobs = @()
  $failed = @()
  $ready = New-Object Threading.EventWaitHandle $false, 'ManualReset', "blockarena-ready-$id"
  $finished = New-Object Threading.EventWaitHandle $false, 'ManualReset', "blockarena-finished-$id"
  $turn = New-CheckGate $Gate
  try {
    Wait-CheckGate $turn
    # 使われているポートで始めると、よその確認のサーバーや Edge につながり、結果が混ざる。順番を待たない古い版の既定(8123 から)も避ける
    $used = @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | ForEach-Object Port)
    $offsets = if ($Part -eq 'all') { 1..$names.Count } else { 0 }
    $busy = { param($from) foreach ($n in $offsets) { foreach ($use in 0, 500, 600, 1000, 1100) { if ($used -contains ($from + $n + $use)) { $from + $n + $use } } } } # ページ、接続サーバー、中継サーバー、Edge 2つ
    if ($Port) { if ($taken = @(& $busy $Port)) { throw "ポート $($taken -join ', ') が使われています。-Port を省くと、空いている所を選びます。" } }
    else { $Port = 18123; while (@(& $busy $Port)) { $Port += 10 } }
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
      $entry = [pscustomobject]@{ name = $name; process = $null; job = $job; log = $log; closed = $false }
      $jobs += $entry
      $entry.process = $job.Start("powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Part $name -Port $partPort -Shots `"$Shots`" -Site `"$Site`" -Profiles `"$profileRoot`"", "blockarena-$id", $log, "$log.err")
    }
    $end = (Get-Date).AddSeconds($Limit)
    # 終わった組から順に片付ける。残しておくと、ほかの組を待つ間も Edge が描き続ける
    while ($open = @($jobs | Where-Object { -not $_.closed })) {
      $late = (Get-Date) -ge $end
      foreach ($job in $open) {
        if ($job.process.HasExited) { if ($job.process.ExitCode -ne 0) { $failed += $job.name } }
        elseif ($late) { $failed += "$($job.name)(時間切れ)" }
        else { continue }
        $job.job.Dispose() # 残っているサーバーと Edge を止める
        $job.closed = $true
        Write-Host "===== $($job.name) ====="
        Get-Content $job.log, "$($job.log).err" | ForEach-Object { Write-Host $_ }
      }
      Start-Sleep -Milliseconds 200 # WaitForExit で長く待つと、その間 Ctrl+C が効かない
    }
  } finally {
    try {
      foreach ($job in $jobs) { $job.job.Dispose() }
      # 止めた直後は Edge がファイルをつかんでいることがあるので、消えるまで少し待つ
      for ($i = 0; $i -lt 50 -and (Test-Path -LiteralPath $profileRoot); $i++) {
        Remove-Item -LiteralPath $profileRoot -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $profileRoot) { Start-Sleep -Milliseconds 200 }
      }
      $finished.Set() | Out-Null
      $ready.Dispose(); $finished.Dispose()
    } finally { Exit-CheckGate $turn } # 片付けに失敗しても、順番は次へ回す
  }
  if ($failed) { Write-Host "失敗した組: $($failed -join ', ')"; exit 1 }
  if ($Part -eq 'all') { Write-Host "$($names.Count)組すべて成功$(if ($skipped) { "($($skipped -join ', ') は流していません。流すなら -Relay)" }) / 画面の写し: $Shots" }
  exit 0
}

# ---- 1組を確かめる側 ----
$check = . (Join-Path $partFolder "$Part.ps1")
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
  Add-Script $page $limitFrames | Out-Null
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
. (Join-Path $PSScriptRoot 'check-buttons.ps1')

# ページに先に入れておく見張り。ゲームは変えずに、通信の口(godot/web/net.js)を通るものを横から読む。画面の中身は直接読めないため
$watch = @'
(() => {
  const unpack = async (m) => (m.z ? JSON.parse(await new Response(new Blob([Uint8Array.from(atob(m.z), (c) => c.charCodeAt(0))]).stream().pipeThrough(new DecompressionStream('deflate'))).text()) : m);
  // code: できた部屋の招待コード、joined: 入ろうとしたコード、failed: つながらなかった理由、sent: 参加者として送ったもの、closed: 切れた相手の数
  // rooms: 一覧に出ている部屋(つながりの番号ごと)、searched: 一通り探し終えた回数、missed: 部屋はあるのにつながらなかった数、listed: 作った部屋が一覧に出ているか
  // id・players・events・answers: 部屋の親が配った、自分の番号・全員の様子・出来事・ほかの返事
  const seen = window.__seen = { code: '', joined: '', failed: '', sent: [], closed: 0, rooms: {}, searched: 0, missed: 0, listed: null, id: 0, players: [], events: [], answers: [] };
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
          else if (kind === 'searched') { seen.searched++; seen.missed = first; }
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

# 画面なしの Edge は、この PC の画面に合わせて毎秒 200 コマ前後で描き、CPU を使いすぎる。確認のときだけ、描くのを毎秒 60 コマまでにする。ゲームの設定は変えない
$limitFrames = @'
(() => {
  const native = window.requestAnimationFrame.bind(window), step = 1000 / 60;
  let waiting = new Map(), last = 0, due = 0, armed = false;
  const arm = () => { if (!armed) { armed = true; native(tick); } };
  const tick = (time) => {
    armed = false;
    if (time < due - 1) return arm();
    due = Math.max(due + step, time); // 遅れた分を、後からまとめて描かない
    const runs = waiting;
    waiting = new Map();
    for (const run of runs.values()) run(time);
  };
  window.requestAnimationFrame = (run) => { waiting.set(++last, run); arm(); return last; };
  window.cancelAnimationFrame = (id) => { waiting.delete(id); };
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
  if ($check.browsers -eq 2) {
    $edgeB = Start-Edge ($Port + 1100) 'b' # 裏に回ったタブは描画が止まるので、別のブラウザにする
    $b = New-Page $edgeB 'B'
    foreach ($page in $a, $b) { Add-Script $page $pretendLock | Out-Null }
    Add-Script $b $watch | Out-Null
  }

  . $check.run
}
catch { Assert-That '最後まで実行できる' $false "$_ $($_.Exception.GetBaseException().Message) ($(Split-Path $_.InvocationInfo.ScriptName -Leaf) の $($_.InvocationInfo.ScriptLineNumber) 行目)" }
finally {
  Write-Host '--- コンソールのエラーと警告 ---'
  if ($script:problems.Count) { $script:problems | ForEach-Object { Write-Host $_ } } else { Write-Host 'なし' }
  $ng = @($script:results | Where-Object { -not $_.ok }).Count
  Write-Host "結果: $($script:results.Count) 項目中 失敗 $ng / 画面の写し: $Shots"
}
if ($ng -or $script:problems.Count) { exit 1 }
