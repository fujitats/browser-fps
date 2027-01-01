# 前のアドレスからの移動、設定を保存できないときや通信の部品が読み込めないときも遊べること。
@{
  browsers = 1
  run = {
  Write-Host '--- 前のアドレス ---'
  foreach ($old in 'js', 'godot') {
    Open-Game $a '?room=ABC234' "$old/"
    $at = Invoke-Js $a 'location.pathname + location.search'
    Assert-That "/$old/ を開くと、招待コードを引き継いで入り口のゲームが開く" ($at -like '/[?]room=ABC234*') $at
  }
  Save-Shot $a '1-title'
  Invoke-Click $a 'join'
  Assert-That '引き継いだ招待コードで部屋に入ろうとする' (Wait-Js $a "window.__seen.joined === 'ABC234'")
  $gone = Invoke-Js $a "Promise.all(['js/main.js', 'js/net/peer.js', 'style.css'].map(async (f) => (await fetch('/' + f)).status)).then((s) => s.join())"
  Assert-That 'もとの JavaScript 版のファイルは公開しない' ($gone -eq '404,404,404') $gone
  $script:problems = @($script:problems | Where-Object { $_ -notmatch '404' }) # わざと、ないものを頼んだ分

  Write-Host '--- 設定を保存できないとき ---'
  $blocked = Add-Script $a "Object.defineProperty(window, 'indexedDB', { get() { throw new DOMException('denied', 'SecurityError'); } });"
  $before = $script:problems.Count
  Open-Game $a
  Invoke-Click $a 'solo'
  Assert-That '設定を保存できなくても遊べる' (Test-Playing $a)
  Send-Cdp $a 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $blocked } | Out-Null
  $script:problems = @($script:problems | Select-Object -First $before) + @($script:problems | Select-Object -Skip $before | Where-Object { $_ -notmatch 'denied|IDBFS|indexedDB' })

  Write-Host '--- 通信の部品が読み込めないとき ---'
  $before = $script:problems.Count
  Send-Cdp $a 'Network.setBlockedURLs' @{ urls = @('*peerjs*') } | Out-Null
  Open-Game $a
  Invoke-Click $a 'create'
  Assert-That '部屋を作れない理由が分かる' (Wait-Js $a "window.__seen.failed.includes('読み込めません')") (Invoke-Js $a 'window.__seen.failed')
  Start-Sleep -Milliseconds 300
  Save-Shot $a '2-no-network'
  Invoke-Click $a 'solo'
  Assert-That 'その状態でも1人で遊べる' (Test-Playing $a)
  # わざと止めたことによる読み込みエラーは数えない
  $script:problems = @($script:problems | Select-Object -First $before) + @($script:problems | Select-Object -Skip $before | Where-Object { $_ -notmatch 'ERR_BLOCKED_BY_CLIENT|peerjs' })
  }
}
