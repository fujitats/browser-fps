# 1人用の開始、マウスの固定と頼み直し、Ctrl + W の確認、ラウンドの切り替わりと次のマップの投票、一時停止と退出、開発者向けの画面が ?debug=1 のときだけ開くこと、音が鳴り、全体の音量が効くこと。
@{
  browsers = 1
  run = {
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
}
