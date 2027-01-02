# 開いている部屋の一覧に出る・消える、選んで入る、満員の部屋は選べない、「一覧に出す」を外した部屋は出ない。
@{
  browsers = 2 # $a が1人目、$b が2人目
  run = {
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

  Write-Host '--- 部屋ができる前に、別のタブへ移る ---'
  Open-Game $a
  Send-Cdp $a 'Emulation.setFocusEmulationEnabled' @{ enabled = $false } | Out-Null # 付けたままだと、裏に回っても見えていることになる
  Invoke-Click $a 'create'
  if (-not (Wait-Js $a 'window.__preparing === true' 5)) { throw '部屋の用意が始まりません' }
  New-Page $edgeA 'D' | Out-Null # 前に出るので、$a は裏に回る
  $early = (Invoke-Js $a "document.hidden && window.__seen.code === ''")
  Assert-That '部屋ができる前に別のタブへ移っても、部屋ができて一覧に出る' ($early -and (Wait-Js $b "$names === 'プレイヤー1'" 40) -and (Invoke-Js $a 'document.hidden')) "$early $(Invoke-Js $b $names)"
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '^\[C\].*favicon\.ico' }) # 軽いページにはアイコンの指定がないだけ
  }
}
