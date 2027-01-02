# 中継サーバーの接続情報を受け取って使うこと、受け取れないときも今までどおり遊べること。中継サーバーは、このPCの中だけで動く tools/turn.mjs を使い、Cloudflare にはつながない。
@{
  browsers = 2 # $a が1人目、$b が2人目
  run = {
  $turn = $Port + 600
  Start-Process node -WindowStyle Hidden -ArgumentList "`"$PSScriptRoot\..\turn.mjs`" $turn"
  for ($i = 0; ; $i++) { try { Invoke-RestMethod "http://localhost:$turn/relayed" | Out-Null; break } catch { if ($i -ge 20) { throw '中継サーバーが動きません(Node.js が要ります)' }; Start-Sleep -Milliseconds 200 } }

  Write-Host '--- 中継サーバー経由だけでつなぐ(直接つながらない回線の想定) ---'
  Open-Game $a "?debug=1&relay=1&turn=$turn"
  $code = New-Room $a
  Open-Game $b "?debug=1&relay=1&turn=$turn"
  Invoke-Click $b 'browse'
  Assert-That '中継サーバー経由でも、部屋が一覧に出る' (Wait-Js $b "Object.values(window.__seen.rooms).some((m) => m.code === '$code')" 30)
  Open-Game $b "?debug=1&relay=1&turn=$turn&room=$code"
  Invoke-Click $b 'join'
  Assert-That '中継サーバー経由でも、部屋に入れる' (Test-Playing $b 45) (Invoke-Js $b 'window.__seen.failed')
  $before = [long](Invoke-RestMethod "http://localhost:$turn/relayed")
  Start-Sleep -Seconds 5
  $rate = ([long](Invoke-RestMethod "http://localhost:$turn/relayed") - $before) / 5
  Assert-That '試合のようすが中継サーバーを通っている' ($rate -gt 1000) "$([Math]::Round($rate / 1000, 1)) KB/秒"

  Write-Host '--- 接続情報を受け取れないとき ---'
  $mark = $script:problems.Count
  $nobody = $turn + 1 # だれも待っていない
  Open-Game $a "?debug=1&turn=$nobody"
  $code = New-Room $a
  Open-Game $b "?debug=1&turn=$nobody&room=$code"
  Invoke-Click $b 'join'
  Assert-That '受け取れなくても、直接つながる相手とは遊べる' (Test-Playing $b 45) (Invoke-Js $b 'window.__seen.failed')
  Open-Game $b "?debug=1&relay=1&turn=$nobody"
  Invoke-Click $b 'browse'
  Assert-That '部屋はあるのにつながらないと、一覧で分かる' (Wait-Js $b 'window.__seen.missed === 1' 40)
  Start-Sleep -Milliseconds 300
  Save-Shot $b '21-list-unreachable'
  Open-Game $b "?debug=1&relay=1&turn=$nobody&room=$code"
  Invoke-Click $b 'join'
  Assert-That '招待コードで入れないときも、部屋はあると分かる' ((Wait-Js $b '!!window.__seen.failed' 45) -and (Invoke-Js $b 'window.__seen.failed') -like '部屋はありますが*') (Invoke-Js $b 'window.__seen.failed')
  Start-Sleep -Milliseconds 300
  Save-Shot $b '22-join-unreachable'
  $script:problems = @($script:problems | Select-Object -First $mark) + @($script:problems | Select-Object -Skip $mark | Where-Object { $_ -notmatch "localhost:$nobody" }) # わざと、つながらない所へ頼んだ分
  }
}
