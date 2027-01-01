# PeerJS の公開サーバー（部屋の一覧を含む）と中継サーバー。外のサーバーの都合に左右されるので、-Relay か -Part relay を付けたときと、CI（環境変数 CI）でだけ流れる。
@{
  browsers = 2 # $a が1人目、$b が2人目
  onlyWithRelay = $true
  run = {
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
