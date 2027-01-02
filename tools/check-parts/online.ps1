# 2つのブラウザでの部屋の作成と参加、選んだスキンを覚えていて相手に届くこと、移動・射撃・サーチなどの操作が互いに届くこと、退出。
@{
  browsers = 2 # $a が1人目、$b が2人目
  run = {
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
  Assert-That '選んだスキンを開き直しても覚えていて、部屋の親にも同じに見える。違うスキンなので、どちらも色違いではない' ((Wait-Js $a "$onA.skin === 3" 3) -and (Invoke-Js $b "$me.skin === 3 && $host1.skin === undefined && $host1.tint === undefined"))
  $far = { param($from, $to) [Math]::Sqrt([Math]::Pow($to.x - $from.x, 2) + [Math]::Pow($to.z - $from.z, 2)) }

  Write-Host '--- 動き ---'
  # 参加者のキーで動いた位置を、部屋の親が配った分で見る。壁に当たらないよう、向かい側の広い所を短く動く
  $p0 = Invoke-Js $a $onA; Invoke-Hold $b 'KeyW' 500; Start-Sleep -Milliseconds 200; $p1 = Invoke-Js $a $onA
  $walked = & $far $p0 $p1
  Assert-That 'W で進み、部屋の親に届く' ($walked -gt 1.5 -and $walked -lt 8) "$([Math]::Round($walked, 1))m"
  Assert-That '両方の画面で同じ場所にいる' (Wait-Js $b "Math.hypot($me.x - $($p1.x), $me.z - $($p1.z)) < 0.01" 2)
  Invoke-Hold $b 'KeyS' 500; Start-Sleep -Milliseconds 200; $p2 = Invoke-Js $a $onA
  Assert-That 'S で戻る' ((& $far $p0 $p2) -lt $walked * 0.7) "$([Math]::Round((& $far $p0 $p2), 1))m"
  Invoke-Hold $b 'KeyD' 300; Start-Sleep -Milliseconds 200; $p3 = Invoke-Js $a $onA
  Assert-That 'D で横へ動く' ((& $far $p2 $p3) -gt 0.8) "$([Math]::Round((& $far $p2 $p3), 1))m"
  Invoke-Hold $b 'KeyA' 300
  $h0 = Invoke-Js $b $host1; Invoke-Hold $a 'KeyW' 500; Start-Sleep -Milliseconds 200; $h1 = Invoke-Js $b $host1
  Assert-That '部屋の親の動きが参加者に届く' ((& $far $h0 $h1) -gt 1.5) "$([Math]::Round((& $far $h0 $h1), 1))m"
  foreach ($key in @('ShiftLeft', 'Shift'), @('KeyC', 'C')) {
    Send-Key $b $key[0] 'keyDown'
    Assert-That "$($key[1]) でしゃがむ" (Wait-Js $a "$onA.crouch === 1" 3)
    Send-Key $b $key[0] 'keyUp'
    Assert-That "$($key[1]) を離すと立つ" (Wait-Js $a "$onA.crouch === 0" 3)
  }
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
  Send-Key $b 'KeyW' 'keyDown'; Start-Sleep -Milliseconds 250
  Send-Key $b 'ShiftLeft' 'keyDown'; Start-Sleep -Milliseconds 300
  foreach ($key in 'ShiftLeft', 'KeyW') { Send-Key $b $key 'keyUp' }
  Assert-That '走っている間の Shift で滑る' (Wait-Js $b "window.__seen.sent.some((m) => m.type === 'state' && m.sliding)" 2)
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
  Invoke-Fire $b 60 'right'
  Assert-That '右クリックを短く押すと、残りの弾をまとめたショットガンになる' ((Wait-Js $a "$fires.at(-1).shotgun && !$fires.at(-1).scoped && $fires.at(-1).bullets === 12 && $fires.at(-1).more.length === 24" 3) -and (Wait-Js $b "$fires.at(-1).shotgun" 3))
  Start-Sleep -Milliseconds 1700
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
}
