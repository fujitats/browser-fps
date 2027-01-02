# Tab でスキルを選ぶ画面を開け閉めしても、ブラウザーのほかの所へ操作が移らず、マウスの固定も試合も続くこと。選んだスキルを使えること。
@{
  browsers = 1
  run = {
  Write-Host '--- スキルを選んで使う ---'
  $keyInfo.Tab = @('Tab', 9)
  $keyInfo.Digit4 = @('4', 52)
  Add-Script $a $pretendLock | Out-Null
  Open-Game $a '?debug=1&map=1'
  Invoke-Click $a 'solo'
  Test-Playing $a | Out-Null
  Wait-Js $a '!!document.pointerLockElement' 3 | Out-Null
  Start-Sleep -Milliseconds 300
  function Send-Tap([string]$code) { Send-Key $a $code 'keyDown'; Start-Sleep -Milliseconds 60; Send-Key $a $code 'keyUp'; Start-Sleep -Milliseconds 250 }
  $still = "document.activeElement?.tagName === 'CANVAS' && !!document.pointerLockElement && window.__playing === true"
  Send-Tap 'Tab'
  Save-Shot $a '6-skill-select'
  Assert-That 'Tab を押しても、操作はゲームに残る' (Invoke-Js $a $still)
  Send-Tap 'Digit2'
  Invoke-Look $a 0 -150
  Send-Tap 'KeyE'
  Save-Shot $a '6-skill-grapple'
  Send-Tap 'Tab'
  Send-Tap 'Digit4'
  Save-Shot $a '6-skill-change' # 名前と絵が替わり、待ち時間は残る
  Assert-That '選んで使った後も、試合が続く' (Invoke-Js $a $still)
  }
}
