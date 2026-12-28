# 開発用の通し確認。Edge を画面なしで起動し、キーとマウスの入力を送って確かめる。
# 何も付けないと、独立した5組(basic / solo / online / room / relay)を同時に走らせる。-Part で1組だけにできる。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\check.ps1
# オンラインの確認には、インターネットと PeerJS の公開サーバーが要る。
param([ValidateSet('all', 'basic', 'solo', 'online', 'room', 'relay')][string]$Part = 'all', [int]$Port = 8123, [string]$Shots = (Join-Path $env:TEMP 'blockarena-check'))

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base = "http://localhost:$Port/"
New-Item -ItemType Directory -Force $Shots | Out-Null

if ($Part -eq 'all') {
  $n = 0
  $jobs = foreach ($name in 'basic', 'solo', 'online', 'room', 'relay') {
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
  Write-Host "5組すべて成功 / 画面の写し: $Shots"
  exit 0
}

$script:results = @()
$script:problems = @()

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

$keyInfo = @{ KeyW = @('w', 87); KeyA = @('a', 65); KeyS = @('s', 83); KeyD = @('d', 68); KeyR = @('r', 82); Space = @(' ', 32); Escape = @('Escape', 27) }
function Send-Key($page, [string]$code, [string]$type) {
  Send-Cdp $page 'Input.dispatchKeyEvent' @{ type = $type; code = $code; key = $keyInfo[$code][0]; windowsVirtualKeyCode = $keyInfo[$code][1] } | Out-Null
}
function Invoke-Hold($page, [string]$code, [int]$ms) {
  Send-Key $page $code 'keyDown'; Start-Sleep -Milliseconds $ms; Send-Key $page $code 'keyUp'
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
function Set-AimAt($page, [int]$targetId) {
  Wait-Frame $page
  Invoke-Js $page "(() => { const s = window.__debug.state(); const t = s.shown.find(p => p.id === $targetId); const dx = t.x - s.body.x, dz = t.z - s.body.z; window.__debug.aim(Math.atan2(-dx, -dz), Math.atan2(t.y + 0.9 - (s.body.y + 1.6), Math.hypot(dx, dz))); })()" | Out-Null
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
  w.shootFrom(a.id, { ...level, x: -5, y: 0, z: -18, life: a.life, viewTime: w.time });
  out.shotPosition = b.hp === 75 && a.x === -5 && a.z === -18;
  // 倒される前の入力が復活の後に届いても、何も変わらない
  ({ w, a, b } = setup());
  const old = { ...level, x: -5, y: 0, z: -18, life: a.life };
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
  const pose = { x: 1, y: 0, z: 1, yaw: 0, pitch: 0, viewTime: 1 };
  out.needLife = parseGuestMessage({ type: 'fire', ...pose }) === null && parseGuestMessage({ type: 'reload' }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1, x: 999 }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1 })?.life === 1 && parseGuestMessage({ type: 'reload', life: 1 })?.life === 1;
  out.reject = parseGuestMessage({ type: 'state', x: 999, y: 0, z: 0, yaw: 0, pitch: 0, life: 1 }) === null
    && parseGuestMessage({ type: 'fire', ...pose, life: 1, yaw: NaN }) === null && parseGuestMessage('x') === null;
  return out;
})()
'@
  $labels = @{ body = '胴に当たると体力が25減る'; head = '頭に当たると50減る'; kill = '体力0で撃破と被撃破が1増える'; respawn = '3秒後に復活する'
    wall = '壁の向こうには当たらない'; magazine = '弾は12発で尽きる'; reload = 'リロードで12発に戻る'; rewind = '撃った人に見えていた位置で当たる'; reject = 'おかしな通信内容は捨てる'
    shotPosition = '射撃に付いた位置から判定する'; oldLife = '復活前の射撃とリロードは捨てる'; newLife = '復活後の射撃とリロードは効く'; needLife = '命の番号や位置がおかしい射撃とリロードは捨てる' }
  foreach ($k in $labels.Keys) { Assert-That $labels[$k] $rules.$k }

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
