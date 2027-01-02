# 部屋のルール: 作る前に選べる、一覧と入った人に届く、途中で変えると全員にすぐ効く。
@{
  browsers = 2 # $a が1人目、$b が2人目
  run = {
  Write-Host '--- 部屋のルール ---'
  Open-Game $a
  foreach ($step in 'rules', 'noClones', 'healthDouble') { Invoke-Click $a $step; Start-Sleep -Milliseconds 300 }
  Save-Shot $a '30-rules-create'
  New-Room $a | Out-Null
  Open-Game $b
  Invoke-Click $b 'browse'
  $rules = 'Object.values(window.__seen.rooms)[0]?.room'
  Assert-That '一覧に、いつもと違うルールが届く' (Wait-Js $b "$($rules)?.clones === false && $($rules)?.health === 2" 30)
  Start-Sleep -Milliseconds 300
  Save-Shot $b '31-rules-list'
  Invoke-Click $b 'firstRoomWithRules'
  if (-not (Test-Playing $b 45)) { throw "参加できないので中断します: $(Invoke-Js $b 'window.__seen.failed')" }
  $hp = 'window.__seen.player(window.__seen.id)?.hp'
  Assert-That '入った人の体力も2倍になる' (Wait-Js $b "$hp === 200" 5) (Invoke-Js $b $hp)
  Save-Shot $b '32-rules-entered'
  Send-Key $b 'Escape' 'keyDown'; Send-Key $b 'Escape' 'keyUp'
  Start-Sleep -Milliseconds 500
  Invoke-Click $b 'pauseRules'
  Start-Sleep -Milliseconds 300
  Save-Shot $b '33-rules-guest'
  Invoke-Click $b 'healthHalf'
  Start-Sleep -Milliseconds 800
  Assert-That '入った人は変えられない' (Invoke-Js $b "$hp === 200")
  Send-Cdp $a 'Page.bringToFront' | Out-Null
  Invoke-Click $a 'pauseRules'
  Start-Sleep -Milliseconds 300
  Save-Shot $a '34-rules-host'
  Invoke-Click $a 'healthHalf'
  Assert-That '部屋を作った人が途中で変えると、入った人にすぐ届いて効く' ((Wait-Js $b "window.__seen.answers.includes('roomRules')" 3) -and (Wait-Js $b "$hp === 50" 3)) (Invoke-Js $b $hp)
  Start-Sleep -Milliseconds 300
  Save-Shot $b '35-rules-guest-changed'
  Invoke-Click $b 'resume'
  Start-Sleep -Milliseconds 800
  Save-Shot $b '36-rules-log'
  }
}
