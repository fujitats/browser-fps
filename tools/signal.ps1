# 自動確認用の接続サーバー。PeerJS の公開サーバーの代わりに、このPCの中だけで相手探しを受け持つ。
# 公開サーバーには回数の制限があり、確認を繰り返すと断られるため。ゲームのデータはここを通らない。
param([int]$Port = 8623)

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
$none = [Threading.CancellationToken]::None
$peers = @{}

function Send-Json($peer, $json) {
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  try { $peer.socket.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $bytes)), 'Text', $true, $none).Wait() } catch { }
}
function Start-Receive($peer) { $peer.task = $peer.socket.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList @(, $peer.buffer)), $none) }

try {
  $pending = $listener.GetContextAsync()
  while ($listener.IsListening) {
    $busy = $false
    if ($pending.IsCompleted) {
      $busy = $true
      $context = $pending.Result
      $pending = $listener.GetContextAsync()
      if ($context.Request.IsWebSocketRequest) {
        $id = $context.Request.QueryString['id']
        $peer = @{ id = $id; socket = $context.AcceptWebSocketAsync([NullString]::Value).Result.WebSocket; buffer = New-Object byte[] 65536; text = New-Object IO.MemoryStream; task = $null }
        if ($peers.ContainsKey($id)) { Send-Json $peer '{"type":"ID-TAKEN","payload":{"msg":"ID is taken"}}' }
        else { $peers[$id] = $peer; Send-Json $peer '{"type":"OPEN"}'; Start-Receive $peer }
      } else { # 参加者の番号を決める GET /peerjs/id
        $bytes = [Text.Encoding]::UTF8.GetBytes([Guid]::NewGuid().ToString())
        $context.Response.Headers.Add('Access-Control-Allow-Origin', '*')
        $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        $context.Response.Close()
      }
    }
    foreach ($peer in @($peers.Values)) {
      if (-not $peer.task.IsCompleted) { continue }
      $busy = $true
      if ($peer.task.IsFaulted -or $peer.task.IsCanceled -or $peer.task.Result.MessageType -eq 'Close') { $peers.Remove($peer.id); $peer.socket.Dispose(); continue }
      $peer.text.Write($peer.buffer, 0, $peer.task.Result.Count)
      if ($peer.task.Result.EndOfMessage) {
        $message = [Text.Encoding]::UTF8.GetString($peer.text.ToArray()) | ConvertFrom-Json
        $peer.text.SetLength(0)
        if ($message.dst) {
          $message | Add-Member -NotePropertyName src -NotePropertyValue $peer.id -Force
          if ($peers.ContainsKey($message.dst)) { Send-Json $peers[$message.dst] ($message | ConvertTo-Json -Depth 20 -Compress) }
          elseif ($message.type -in 'OFFER', 'CANDIDATE') { Send-Json $peer (@{ type = 'EXPIRE'; src = $message.dst; dst = $peer.id } | ConvertTo-Json -Compress) }
        }
      }
      Start-Receive $peer
    }
    if (-not $busy) { Start-Sleep -Milliseconds 5 }
  }
} finally { $listener.Stop() }
