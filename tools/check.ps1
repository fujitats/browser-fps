# 開発用の通し確認。Edge を画面なしで起動し、キーとマウスの入力を送って確かめる。
# 何も付けないと、独立した7組(basic / height / move / solo / online / room / relay)を同時に走らせる。-Part で1組だけにできる。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\check.ps1
# オンラインの確認には、インターネットと PeerJS の公開サーバーが要る。
param([ValidateSet('all', 'basic', 'height', 'move', 'solo', 'online', 'room', 'relay')][string]$Part = 'all', [int]$Port = 8123, [string]$Shots = (Join-Path $env:TEMP 'blockarena-check'))

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base = "http://localhost:$Port/"
New-Item -ItemType Directory -Force $Shots | Out-Null

if ($Part -eq 'all') {
  $n = 0
  $jobs = foreach ($name in 'basic', 'height', 'move', 'solo', 'online', 'room', 'relay') {
    $n++
    $log = Join-Path $Shots "$name.log"
    $p = Start-Process powershell -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Part $name -Port $($Port + $n) -Shots `"$Shots`""
    $null = $p.Handle # 終了コードを読めるように持っておく
    [pscustomobject]@{ name = $name; process = $p; log = $log }
  }
  $failed = @()
  foreach ($job in $jobs) {
    if (-not $job.process.WaitForExit(300000)) { $failed += "$($job.name)(時間切れ)" }
    elseif ($job.process.ExitCode -ne 0) { $failed += $job.name }
    Write-Host "===== $($job.name) ====="
    Get-Content $job.log, "$($job.log).err" | ForEach-Object { Write-Host $_ }
  }
  if ($failed) { Write-Host "失敗した組: $($failed -join ', ')"; exit 1 }
  Write-Host "7組すべて成功 / 画面の写し: $Shots"
  exit 0
}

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
  $userData = Join-Path $env:TEMP "blockarena-edge-$label-$PID"
  $process = Start-Process $exe -PassThru -ArgumentList "--headless=new --remote-debugging-port=$debugPort --user-data-dir=`"$userData`" --no-first-run --mute-audio --window-size=1280,720 about:blank"
  for ($i = 0; $i -lt 50; $i++) {
    try { Invoke-RestMethod "http://127.0.0.1:$debugPort/json/version" | Out-Null; break } catch { Start-Sleep -Milliseconds 200 }
  }
  [pscustomobject]@{ process = $process; port = $debugPort; userData = $userData }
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

function Open-Game($page, [string]$query = '?debug=1') {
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

function Get-State($page) { Invoke-Js $page 'window.__debug.state()' }

function Send-Mouse($page, [string]$type, $x, $y) {
  Send-Cdp $page 'Input.dispatchMouseEvent' @{ type = $type; x = $x; y = $y; button = 'left'; clickCount = 1 } | Out-Null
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

$server = $null; $edgeA = $null; $edgeB = $null
try {
  $server = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\serve.ps1`" -Port $Port"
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
  w.damage(b, a, true); w.damage(b, a, true);
  for (let i = 0; i < 200; i++) w.update(1 / 60);
  Object.assign(a, { x: -5, z: -18 }); w.update(0.2);
  const fresh = { ...old, life: a.life };
  w.shootFrom(a.id, { ...fresh, yaw: 0, viewTime: w.time }); w.update(0.2);
  const fired = w.shootFrom(a.id, { ...old, viewTime: w.time });
  w.reload(a.id, old.life);
  out.oldLife = a.life === old.life + 1 && !fired && a.weapon.ammo === 11 && !a.weapon.reloading && b.hp === 100;
  w.shootFrom(a.id, { ...fresh, viewTime: w.time }); w.reload(a.id, fresh.life);
  out.newLife = b.hp === 75 && a.weapon.ammo === 10 && a.weapon.reloading;
  const pose = { x: 1, y: 0, z: 1, yaw: 0, pitch: 0, crouch: 0, sliding: false, viewTime: 1 };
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
  const open = botShoots(5, -18, -5, -18), peek = botShoots(8, 17, 8, 5);
  const aimY = (r) => 1.6 + Math.tan(r.aimed) * r.dist;
  out.botLow = open.hit && Math.abs(aimY(open) - 0.5) < 0.1;
  out.botPeek = Math.abs(aimY(peek) - 1.0) < 0.1;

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

  // 見た目の頭の前・後ろ・中心を真横から撃つと、どの姿勢でも頭に当たる
  const THREE = await import('three');
  const { Scene } = await import('./js/view/scene.js');
  const { rayPlayer } = await import('./js/core/physics.js');
  const view = new Scene(document.createElement('canvas'));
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
    speeds = '歩き6・ダッシュ9・しゃがみ3の速さ'; forwardOnly = '横だけの移動ではダッシュしない'; slide = 'ダッシュ中は滑り出し、減速して終わり、しゃがみになる'; standAfter = '離すと立ち上がる'; crouchOnly = 'ダッシュしていなければ滑らない'
    noSpam = '連打しても走るより速くならない'; air = '空中では勢いを保ち、着地で滑り出す'; slideJump = '滑っている途中で跳べる'; ceiling = '低い天井の下では立てず跳べず、出たら立つ'; slideUnder = '天井の下では離しても滑り続ける'
    airShift = '空中でShiftを離しても、勢いと着地の滑りが残る'; airCancel = '空中で前進を離すと滑らず、空中でダッシュは始まらない'
    crash = '壁に正面や斜め45度で当たると滑りが終わる'; graze = '壁を浅くこすったときは滑り続ける'; crashEdge = '壁に30度ちょうどで終わり、29.9度では続く(両方の軸)'; headMatches = '見た目の頭と頭の当たり判定が、どの姿勢でも合う'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $rules.$k }

  }
  if ($Part -eq 'height') {
  Write-Host '--- 高低差のあるマップとボットの上り下り ---'
  Open-Game $a
  $rules = Invoke-Js $a @'
(async () => {
  const { World } = await import('./js/core/world.js');
  const { BOXES, HALF, SPAWNS, WAYPOINTS } = await import('./js/core/map.js');
  const { fits, rayMap, surfaceAt, heights, above } = await import('./js/core/physics.js');
  const { stepPlayer, newMotion } = await import('./js/core/movement.js');
  const { findPath } = await import('./js/core/nav.js');
  const out = { notes: {} }, note = (k, v) => { out.notes[k] = v; };
  const randomFrom = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const EAST = -Math.PI / 2, WEST = Math.PI / 2, NORTH = 0, SOUTH = Math.PI; // 進む向き +x -x -z +z
  const at = (x, y, z) => ({ x, y, z, ...newMotion() });
  const run = (m, seconds, keys, each) => {
    for (let i = 0; i < Math.round(seconds * 60); i++) {
      stepPlayer(m, { forward: 1, side: 0, yaw: 0, jump: false, sprint: false, crouch: false, ...keys }, 1 / 60);
      each?.(m, i);
    }
    return m;
  };
  const near = (a, b, e = 0.05) => Math.abs(a - b) < e;

  // 坂(東の x 4〜10, z 1〜4)。歩く・ダッシュ・しゃがみで上り下りしても、足が離れず速さも変わらない
  out.ramp = true;
  for (const [keys, speed] of [[{}, 6], [{ sprint: true }, 9], [{ crouch: true }, 3]]) {
    const up = at(10.6, 0, 2.5); let grounded = true, count = 0;
    run(up, 7.5 / speed, { yaw: WEST, ...keys }, (m) => { grounded &&= m.onGround; count++; });
    const climbed = near(up.y, 2.4) && near(10.6 - up.x, count / 60 * speed, 0.01);
    const x = up.x; count = 0;
    run(up, 7.5 / speed, { yaw: EAST, ...keys }, (m) => { grounded &&= m.onGround; count++; });
    if (!climbed || !grounded || up.y !== 0 || !near(up.x - x, count / 60 * speed, 0.01)) { out.ramp = false; note('ramp', [speed, up, climbed, grounded]); }
  }
  // 坂の上り下りの途中で滑り出せて、壁に当たった扱いで終わらない
  const slideOn = (x, yaw, y) => {
    const m = at(x, y, 2.5); run(m, 0.2, { yaw, sprint: true });
    let slid = 0, air = 0; run(m, 0.5, { yaw, sprint: true, crouch: true }, (m) => { slid += m.sliding; air += !m.onGround; });
    return slid >= 29 && air === 0;
  };
  out.rampSlide = slideOn(10.6, WEST, 0) && slideOn(3, EAST, 2.4);
  // 坂の途中で跳べて、坂の上に着地する
  let m = run(at(10.6, 0, 2.5), 0.4, { yaw: WEST }); const y0 = m.y; run(m, 0.15, { yaw: WEST, jump: true }); const flew = m.y > y0 + 0.6 && !m.onGround;
  run(m, 0.8, { forward: 0 }); out.rampJump = flew && m.onGround && m.y > 0.8 && m.y < 2.4;
  // 坂の横と裏は壁
  m = run(at(8, 0, 5), 1, { yaw: NORTH }); out.rampSide = near(m.z, 4.4) && m.y === 0;
  // 坂の途中で頭がつかえたら、その場で止まる(坂の外まで戻されない)
  const roof = { min: [5, 3, 0], max: [6.5, 3.5, 5] }; BOXES.push(roof);
  m = run(at(10.6, 0, 2.5), 2, { yaw: WEST }); out.rampRoof = m.x > 6 && m.x < 8 && m.onGround && fits(m, 0);
  BOXES.splice(BOXES.indexOf(roof), 1);

  // 低い段(高さ0.35)は歩いても滑っても止まらずに越える。木箱(0.9)は跳ばないと乗れない
  m = run(at(9, 0, -11), 0.5, { yaw: EAST }); const walked = near(m.y, 0.35) && near(m.x, 12);
  run(m, 0.6, { yaw: WEST }); const down = m.y === 0 && m.onGround;
  m = at(8, 0, -11); run(m, 0.2, { yaw: EAST, sprint: true }); let slid = 0; run(m, 0.5, { yaw: EAST, sprint: true, crouch: true }, (m) => { slid += m.sliding; });
  out.step = walked && down && slid >= 29 && near(m.y, 0.35);
  m = run(at(0.8, 0, 5), 1, { yaw: WEST }); const blocked = near(m.x, 0.4) && m.y === 0;
  run(m, 0.3, { yaw: WEST, jump: true }); run(m, 0.3, { forward: 0 }); const first = near(m.y, 0.9);
  run(m, 0.35, { yaw: WEST, jump: true }); run(m, 0.5, { forward: 0 }); const second = near(m.y, 1.7);
  run(m, 0.35, { yaw: NORTH, jump: true }); run(m, 0.5, { forward: 0 }); out.crates = blocked && first && second && near(m.y, 2.4);
  if (!out.crates) note('crates', [blocked, first, second, m.x, m.y, m.z]);

  // 2階の下は立って通れて、跳ぶと頭が床に当たる。2階の端から落ちると地面に着く
  let top = 0; m = run(at(3, 0, -3), 1, { yaw: SOUTH }, (m) => { top = Math.max(top, m.y); }); const passed = near(m.z, 3) && top === 0;
  run(m, 0.4, { forward: 0, jump: true }, (m) => { top = Math.max(top, m.y); }); out.under = passed && near(top, 2.1 - 1.8, 0.01);
  m = run(at(0, 2.4, 3), 0.5, { yaw: SOUTH }); const falling = !m.onGround && m.y < 2.4; m = run(at(3.4, 2.4, -0.5), 1, { yaw: EAST }); out.fall = falling && m.y === 0 && m.onGround;

  // でたらめに動き続けても、どこにもめり込まず、瞬間移動しない
  const random = randomFrom(11); let inside = 0, jumps = 0, highest = 0, stood = 0, steps = 0;
  for (let k = 0; k < 40; k++) {
    const spawn = SPAWNS[k % SPAWNS.length]; m = at(spawn[0], 0, spawn[1]);
    for (let i = 0; i < 60; i++) {
      const keys = { yaw: random() * 7, forward: random() < 0.9 ? 1 : -1, side: Math.floor(random() * 3) - 1, jump: random() < 0.5, sprint: random() < 0.6, crouch: random() < 0.3 };
      run(m, 0.5, keys, () => { steps++; });
      let last = { ...m };
      run(m, 0.5, keys, (m) => {
        steps++;
        if (!fits(m, m.crouch) || !(m.y >= 0)) inside++;
        if (Math.hypot(m.x - last.x, m.z - last.z) > 0.18 || Math.abs(m.y - last.y) > 0.45) jumps++;
        highest = Math.max(highest, m.y); if (m.onGround && m.y > 0) stood++;
        last = { ...m };
      });
    }
  }
  out.fuzz = inside === 0 && jumps === 0 && highest > 2.4 && stood > 1000; note('fuzz', { steps, inside, jumps, highest, stood });

  // 弾の当たり判定と見た目の形が、坂も含めて同じ
  const THREE = await import('three'); const { Scene } = await import('./js/view/scene.js');
  const view = new Scene(document.createElement('canvas')); view.scene.updateMatrixWorld(true);
  const meshes = view.scene.children.filter((o) => o.isMesh); let differ = 0, ramps = 0;
  const caster = new THREE.Raycaster();
  for (let i = 0; i < 4000; i++) {
    const o = [(random() - 0.5) * 40, random() * 3.8, (random() - 0.5) * 40];
    if (BOXES.some((b) => o[0] > b.min[0] && o[0] < b.max[0] && o[2] > b.min[2] && o[2] < b.max[2] && o[1] > b.min[1] && o[1] < surfaceAt(b, o[0], o[2]))) continue;
    const d = new THREE.Vector3(random() - 0.5, (random() - 0.5) * 0.8, random() - 0.5).normalize();
    caster.set(new THREE.Vector3(...o), d);
    const seen = caster.intersectObjects(meshes, false)[0]; const dist = rayMap(o, d.toArray());
    if (seen && BOXES.some((b) => b.ramp && above({ x: seen.point.x, z: seen.point.z }, b) && Math.abs(seen.point.y - surfaceAt(b, seen.point.x, seen.point.z)) < 1e-3)) ramps++;
    if (seen ? Math.abs(seen.distance - dist) > 1e-3 : dist < 100) differ++;
  }
  view.clear(); view.renderer.dispose();
  out.shape = differ === 0 && ramps > 50; note('shape', { differ, ramps });

  // 射撃。2階と地面の間で当たり、床と坂はさえぎる。高さも、撃った人に見えていた時点で判定する
  const duel = (from, to) => {
    const w = new World({ random: () => 0.5 }), a = w.add('a'), b = w.add('b');
    Object.assign(a, from); Object.assign(b, to); w.update(0.2);
    const aim = (y) => ({ yaw: Math.atan2(-(b.x - a.x), -(b.z - a.z)), pitch: Math.atan2(y - (a.y + 1.6), Math.hypot(b.x - a.x, b.z - a.z)) });
    return { w, a, b, aim };
  };
  const shoot = (from, to) => { const { w, a, b, aim } = duel(from, to); w.fire(a.id, aim(b.y + 0.9)); return b.hp; };
  const roofEdge = { x: 0, y: 2.4, z: 3.5 }, yard = { x: 3, y: 0, z: 9 };
  out.shootFloors = shoot(roofEdge, yard) === 75 && shoot(yard, roofEdge) === 75
    && shoot({ x: 3, y: 2.4, z: 0 }, { x: 3, y: 0, z: 0 }) === 100 // 床の上から真下
    && shoot({ x: 10.6, y: 0, z: 2.5 }, { x: 4.6, y: 2.24, z: 2.5 }) === 75 // 坂を見上げる
    && shoot({ x: 7, y: 0, z: 0 }, { x: 7, y: 0, z: 5 }) === 100; // 坂の胴の向こう
  const r = duel({ x: -5, y: 0, z: -18 }, { x: 5, y: 1, z: -18 }), then = r.w.time, high = r.aim(1.9);
  r.b.y = 0; r.w.update(0.2); r.w.fire(r.a.id, { ...high, viewTime: then }); out.rewindHeight = r.b.hp === 75;

  // 道。どの出現地点・巡回地点の間も行き来でき、跳ぶ所と坂の両方を使う
  const points = [...SPAWNS, ...WAYPOINTS].map(([x, z, y = 0]) => ({ x, y, z }));
  const t0 = performance.now(); findPath(points[0], points[1]); note('道を作る時間(ms)', Math.round(performance.now() - t0));
  const t1 = performance.now(); let n = 0, broken = [], jumpy = 0;
  for (const p of points) for (const q of points) {
    const path = findPath(p, q), end = path?.at(-1); n++;
    if (!end || Math.hypot(end.x - q.x, end.z - q.z) > 1 || Math.abs(end.y - q.y) > 0.3) broken.push([p, q]);
    jumpy += path?.some((s) => s.jump) ?? 0;
  }
  note('道を1本引く時間(ms)', ((performance.now() - t1) / n).toFixed(2));
  out.paths = broken.length === 0 && jumpy > 0; note('paths', { n, broken: broken.slice(0, 3), jumpy });

  // 2階にいる動かない相手へ、どの出現地点からでも同じ階まで追いつく。相手は倒れないようにしておく
  const chase = (spot, start, seconds) => {
    const w = new World({ random: randomFrom(5) }), p = w.add('p'), bot = w.add('bot', { bot: true });
    Object.assign(p, spot); Object.assign(bot, start); let shots = 0, jumped = 0;
    for (let i = 0; i < seconds * 60; i++) {
      p.hp = 100; const vy = bot.vy; w.update(1 / 60); shots += w.takeEvents().some((e) => e.type === 'hit' && e.by === bot.id);
      if (bot.vy > 6 && vy < 1) jumped++;
      if (Math.abs(bot.y - spot.y) < 0.2 && bot.onGround) return { time: i / 60, shots, jumped };
    }
    return null;
  };
  const chases = SPAWNS.map(([x, z]) => chase({ x: 0, y: 2.4, z: z > 0 ? 3.2 : -3.2 }, { x, y: 0, z }, 25));
  out.chaseUp = chases.every(Boolean); note('2階まで追いつく秒', chases.map((c) => c && c.time.toFixed(1)));
  const viaCrates = chase({ x: -1, y: 2.4, z: 3.5 }, { x: 2, y: 0, z: 7 }, 10); out.chaseCrates = viaCrates?.jumped >= 2; note('木箱の道', viaCrates);
  out.chaseDown = Boolean(chase({ x: 3, y: 0, z: 9 }, { x: 0, y: 2.4, z: 3.2 }, 10));
  // 見えなくなった相手を、最後に見た所まで追う
  {
    const w = new World({ random: randomFrom(9) }), p = w.add('p'), bot = w.add('bot', { bot: true });
    Object.assign(p, { x: 0, y: 2.4, z: 3.5 }); Object.assign(bot, { x: 3, y: 0, z: 9 });
    for (let i = 0; i < 30; i++) w.update(1 / 60);
    const saw = bot.brain.targetId === p.id; w.remove(p.id); // いなくなる
    let reached = false; for (let i = 0; i < 900; i++) { w.update(1 / 60); reached ||= Math.hypot(bot.x, bot.z - 3.5) < 1.5 && bot.y > 2.3; }
    out.chaseLost = saw && reached; note('lost', { saw, reached });
  }
  // 巡回。めり込まず、立ち止まり続けず、上の階にも行く
  {
    let inside = 0, idle = 0, worst = 0, up = 0, hops = 0, frames = 0, cost = 0;
    for (let s = 1; s <= 4; s++) {
      const w = new World({ random: randomFrom(s * 97) }), bot = w.add('bot', { bot: true }); let from = { ...bot };
      for (let i = 0; i < 60 * 120; i++) {
        const vy = bot.vy, t = performance.now(); w.update(1 / 60); cost = Math.max(cost, performance.now() - t); frames++;
        if (!fits(bot, 0)) inside++;
        if (bot.y > 2.3) up++; if (bot.vy > 6 && vy < 1) hops++;
        if (Math.hypot(bot.x - from.x, bot.z - from.z) > 0.5) { from = { x: bot.x, z: bot.z }; idle = 0; } else worst = Math.max(worst, ++idle / 60);
      }
    }
    out.patrol = inside === 0 && worst < 3 && up > 300 && hops > 5; note('patrol', { frames, inside, 止まった最長秒: worst.toFixed(1), 二階の秒: (up / 60).toFixed(0), hops, 一番重い1コマms: cost.toFixed(1) });
  }
  // 撃ち合いの最中にも跳ぶ
  {
    const w = new World({ random: randomFrom(3) }), p = w.add('p'), bot = w.add('bot', { bot: true }); let hops = 0;
    Object.assign(p, { x: 5, y: 0, z: -18 }); Object.assign(bot, { x: -5, y: 0, z: -18 });
    for (let i = 0; i < 1200; i++) { p.hp = 100; const vy = bot.vy; w.update(1 / 60); if (bot.vy > 6 && vy < 1) hops++; }
    out.combatHop = hops >= 2 && hops < 20; note('撃ち合いで跳んだ回数(20秒)', hops);
  }
  return out;
})()
'@
  Write-Host "  実測: $($rules.notes | ConvertTo-Json -Depth 6 -Compress)"
  $labels = [ordered]@{
    ramp = '坂を歩き・ダッシュ・しゃがみで、足を離さず同じ速さで上り下りできる'; rampSlide = '坂の上りでも下りでも滑れる'; rampJump = '坂の途中で跳んで坂に着地する'
    rampSide = '坂の横は壁になる'; rampRoof = '坂の途中で頭がつかえたら、その場で止まる'; step = '低い段は歩いても滑っても越える'; crates = '木箱を跳び継いで2階に上がれる'
    under = '2階の下を通れて、跳ぶと頭が当たる'; fall = '2階の端から落ちて着地する'; fuzz = 'でたらめに動いてもめり込まず、瞬間移動しない'; shape = '弾の当たり判定と見た目の形が坂でも合う'
    shootFloors = '2階と地面の間で撃ち合え、床と坂はさえぎる'; rewindHeight = '高さも撃った人に見えていた時点で判定する'; paths = 'ボットの道がすべての地点の間でつながる'
    chaseUp = 'ボットがどの出現地点からでも2階の相手に追いつく'; chaseCrates = 'ボットが木箱を跳び継いで2階へ上がる'; chaseDown = 'ボットが2階から下りて追う'; chaseLost = 'ボットが見失った相手を最後に見た2階まで追う'
    patrol = 'ボットが止まり続けずに巡回し、2階にも行く'; combatHop = 'ボットが撃ち合いの最中にも跳ぶ'
  }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $rules.$k }

  }
  if ($Part -eq 'move') {
  Write-Host '--- ダッシュ・しゃがみ・スライディングの操作 ---'
  Open-Game $a
  Disable-PointerLock $a
  Invoke-Click $a '#menu .fullscreen'
  $full = Wait-Js $a "!!document.fullscreenElement && document.querySelector('#menu .fullscreen').textContent === '全画面をやめる'" 3
  Start-Sleep -Milliseconds 300
  Invoke-Click $a '#menu .fullscreen'
  Assert-That '全画面の切り替えができる' ($full -and (Wait-Js $a "!document.fullscreenElement && document.querySelector('#menu .fullscreen').textContent === '全画面にする'" 3))
  Invoke-Click $a '#create' # ボットのいない部屋で試す
  if (-not (Wait-Js $a "!document.querySelector('#invite').hidden && !!window.__debug.state()" 45)) { throw '部屋を作れません' }
  Invoke-Click $a '#resume'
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
  # 実際のキー操作で坂を上り、2階を歩き、下りる
  Move-ToFrontSide $a -10; Move-To $a -10 -5.5; Move-To $a -10.6 -2.5
  Save-Shot $a '11-slope'
  Move-To $a -7 -2.5; $half = (Get-State $a).body
  Move-To $a -3 -2.5; $up = (Get-State $a).body
  Invoke-Js $a 'window.__debug.aim(-Math.PI * 0.8, -0.25)' | Out-Null; Wait-Frame $a
  Save-Shot $a '12-second-floor'
  Assert-That '坂を歩いて2階に上がれる' ($half.y -gt 0.8 -and $half.y -lt 1.8 -and [Math]::Abs($up.y - 2.4) -lt 0.01) "途中=$([Math]::Round($half.y, 2)) 上=$([Math]::Round($up.y, 2))"
  Move-To $a -10.6 -2.5; $down = (Get-State $a).body
  Assert-That '坂を歩いて下りられる' ($down.y -lt 0.1) "高さ=$([Math]::Round($down.y, 2))"
  # Ctrl+W: 画面なしの Edge でも本当にタブを閉じようとする。確認が出て、キャンセルすれば続けられる
  Send-Key $a 'ControlLeft' 'keyDown' 2
  Send-Cdp $a 'Input.dispatchKeyEvent' @{ type = 'rawKeyDown'; code = 'KeyW'; key = 'w'; windowsVirtualKeyCode = 87; nativeVirtualKeyCode = 87; modifiers = 2 } | Out-Null
  $alive = Wait-Js $a '!!window.__debug.state()' 2
  Start-Sleep -Milliseconds 300
  Assert-That 'Ctrl+Wで閉じかけると確認が出て、続けられる' ($alive -and $script:dialogs -contains 'beforeunload' -and (Invoke-Js $a '!!window.__debug.state()'))
  # Ctrl を押し続けたまま、もう一度 W
  Send-Key $a 'KeyW' 'keyUp' 2
  Send-Cdp $a 'Input.dispatchKeyEvent' @{ type = 'rawKeyDown'; code = 'KeyW'; key = 'w'; windowsVirtualKeyCode = 87; nativeVirtualKeyCode = 87; modifiers = 2 } | Out-Null
  Start-Sleep -Milliseconds 500
  $alive = try { Invoke-Js $a '!!window.__debug.state()' } catch { $false }
  Assert-That 'Ctrlを押したままもう一度Wを押しても確認が出る' ($alive -and @($script:dialogs | Where-Object { $_ -eq 'beforeunload' }).Count -eq 2)
  if (-not $alive) { throw 'タブが閉じました' }
  $asks = "(() => { const e = new Event('beforeunload', { cancelable: true }); dispatchEvent(e); return e.defaultPrevented; })()"
  Invoke-Js $a "dispatchEvent(new Event('blur')); 1" | Out-Null
  $kept = Invoke-Js $a $asks
  Send-Key $a 'KeyW' 'keyUp' 2; Send-Key $a 'ControlLeft' 'keyUp'
  # ショートカットの直後は、ブラウザが keyup をページに渡さない。次のマウスの動きで、離したことが分かる
  Send-Cdp $a 'Input.dispatchMouseEvent' @{ type = 'mouseMoved'; x = 600; y = 300 } | Out-Null
  Assert-That 'Ctrlを離した後は確認を出さない' ($kept -and -not (Invoke-Js $a $asks))

  }
  if ($Part -eq 'solo') {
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
  Assert-That 'クリックで撃つと弾が減る' ($s.ammo -lt 12) "残り=$($s.ammo)"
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
  while (-not $damaged -and (Get-Date) -lt $end) {
    $target = Invoke-Js $a @'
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
  Invoke-Click $a '#create'
  Assert-That '部屋を作れる' (Wait-Js $a "!document.querySelector('#pause').hidden && !document.querySelector('#invite').hidden" 30) (Invoke-Js $a "document.querySelector('#status').textContent")
  $code = Invoke-Js $a "document.querySelector('#inviteCode').textContent"
  $url = Invoke-Js $a "document.querySelector('#inviteUrl').value"
  Assert-That '招待URLにコードが入る' ($url -like "*room=$code*") $code
  Save-Shot $a '3-invite'
  Invoke-Click $a '#resume'
  Open-Game $b "?debug=1&room=$code"
  Disable-PointerLock $b
  Invoke-Click $b '#join'
  Assert-That 'URLから部屋に入れる' (Wait-Js $b '!!window.__debug.state()?.latest' 40) (Invoke-Js $b "document.querySelector('#status').textContent")
  if (-not (Invoke-Js $b '!!window.__debug.state()')) { throw '参加できないので中断します' }
  Assert-That '両方の画面に2人いる' ((Wait-Js $a 'window.__debug.state().latest.players.length === 2' 5) -and (Wait-Js $b 'window.__debug.state().latest.players.length === 2' 5))
  $idA = (Get-State $a).myId; $idB = (Get-State $b).myId

  Move-ToFrontSide $a -8
  Move-ToFrontSide $b 8
  Start-Sleep -Milliseconds 500
  Wait-Frame $a; Wait-Frame $b
  $pa = (Get-State $a).body; $pb = (Get-State $b).body
  $seenB = (Get-State $a).shown | Where-Object id -eq $idB
  $seenA = (Get-State $b).shown | Where-Object id -eq $idA
  Assert-That '参加者の移動が親の画面に届く'([Math]::Abs($seenB.x - $pb.x) + [Math]::Abs($seenB.z - $pb.z) -lt 0.5) "画面=($($seenB.x), $($seenB.z)) 実際=($($pb.x), $($pb.z))"
  Assert-That '親の移動が参加者の画面に届く' ([Math]::Abs($seenA.x - $pa.x) + [Math]::Abs($seenA.z - $pa.z) -lt 0.5)

  # 参加者 -> 親
  Set-AimAt $b $idA; Invoke-Click $b
  Assert-That '参加者の命中が親の体力に反映' (Wait-Js $a 'window.__debug.state().hp < 100' 5)
  Start-Sleep -Milliseconds 300
  $hpA = (Get-State $a).hp
  $hpAonB = ((Get-State $b).latest.players | Where-Object id -eq $idA).hp
  Assert-That '体力が両画面で一致' ($hpA -eq $hpAonB) "親=$hpA 参加者の画面=$hpAonB"
  # 親 -> 参加者(倒すまで)
  for ($i = 0; $i -lt 8 -and (Get-State $b).alive; $i++) { Set-AimAt $a $idB; Invoke-Click $a; Start-Sleep -Milliseconds 300 }
  Assert-That '親が参加者を倒せる' (-not (Get-State $b).alive)
  Save-Shot $b '4-guest-dead'
  $scoreA = (Get-State $a).latest.players | ForEach-Object { "$($_.id):$($_.kills)/$($_.deaths)" }
  Start-Sleep -Milliseconds 200
  $scoreB = (Get-State $b).latest.players | ForEach-Object { "$($_.id):$($_.kills)/$($_.deaths)" }
  Assert-That '得点が両画面で一致' (($scoreA -join ' ') -eq ($scoreB -join ' ') -and ($scoreA -contains "${idA}:1/0")) "親=$($scoreA -join ' ') 参加者=$($scoreB -join ' ')"
  Assert-That '参加者が復活する' (Wait-Js $b 'window.__debug.state().alive && window.__debug.state().hp === 100' 8)

  # 動いている相手への命中(画面に映った位置を撃つ)
  Move-ToFrontSide $b 8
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
  Move-ToFrontSide $b 8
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
  Move-To $a 8 -18; Move-To $a -8 -18
  Send-Key $a 'KeyC' 'keyDown'
  Assert-That '親のしゃがみが参加者の画面に届く' (Wait-Js $b "window.__debug.state().shown.find(p => p.id === $idA).crouch === 1" 3)
  Send-Key $a 'KeyC' 'keyUp'

  # 上の命中で倒れていることがある。位置の知らせを8秒止めると切断と見なされるので、復活と移動を先に済ませる
  if (-not (Wait-Js $b 'window.__debug.state().alive && window.__debug.state().hp === 100' 8)) { throw '参加者が復活しません' }
  Move-ToFrontSide $b 8

  # 高さの同期: 参加者が2階に上がり、地面の親と撃ち合う
  Move-To $b 10 -18; Move-To $b 10 0; Move-To $b 10.6 2.5; Move-To $b 3 2.5; Move-To $b 3 -3
  Assert-That '参加者が2階にいることが親の画面に届く' (Wait-Js $a "Math.abs(window.__debug.state().shown.find(p => p.id === $idB).y - 2.4) < 0.01" 3)
  Set-AimAt $a $idB; Wait-Frame $a; Save-Shot $a '13-guest-upstairs'
  $from = Invoke-Js $a 'window.__debug.events.length'
  Invoke-Click $a
  Assert-That '地面の親の弾が2階の参加者に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idA && e.target === $idB)" 3)
  Set-AimAt $b $idA; Invoke-Click $b
  Assert-That '2階の参加者の弾が地面の親に当たる' (Wait-Js $a "window.__debug.events.slice($from).some(e => e.type === 'hit' && e.by === $idB && e.target === $idA)" 3)
  Move-To $b 3 2.5; Move-To $b 10.6 2.5; Move-To $b 10 0; Move-To $b 10 -18; Move-To $b 8 -18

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
  Invoke-Js $b "delete RTCDataChannel.prototype.bufferedAmount; 1" | Out-Null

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
catch { Assert-That '最後まで実行できる' $false "$_" }
finally {
  foreach ($edge in $edgeA, $edgeB) {
    if ($edge) {
      Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$($edge.userData)*" } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    }
  }
  if ($server) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
  Write-Host '--- コンソールのエラーと警告 ---'
  if ($script:problems.Count) { $script:problems | ForEach-Object { Write-Host $_ } } else { Write-Host 'なし' }
  $ng = @($script:results | Where-Object { -not $_.ok }).Count
  Write-Host "結果: $($script:results.Count) 項目中 失敗 $ng / 画面の写し: $Shots"
}
if ($ng -or $script:problems.Count) { exit 1 }
