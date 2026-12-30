# 公開するもの(_site/)を手元で配信する、開発用の簡易HTTPサーバー。このPCの中からだけ開ける。_site/ は、先に tools/ci/build-site.sh で作っておく。
# 使い方: powershell -ExecutionPolicy Bypass -File tools\serve.ps1  (止めるときは Ctrl+C)
param([int]$Port = 8123, [string]$Site = (Join-Path $PSScriptRoot '..\_site'))

if (-not (Test-Path -LiteralPath (Join-Path $Site 'index.html'))) { throw "$Site に公開するものがありません。先に tools/ci/build-site.sh で作ってください。" }
$root = (Resolve-Path -LiteralPath $Site).Path.TrimEnd('\')
$types = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8'; '.wasm' = 'application/wasm'; '.png' = 'image/png' }
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "http://localhost:$Port/ で配信中 (Ctrl+C で終了)"

try {
  while ($listener.IsListening) {
    $pending = $listener.GetContextAsync()
    while (-not $pending.Wait(300)) { }
    $context = $pending.Result
    $response = $context.Response
    try {
      $relative = [Uri]::UnescapeDataString($context.Request.Url.AbsolutePath).TrimStart('/')
      if ($relative -eq '' -or $relative.EndsWith('/')) { $relative += 'index.html' }
      $path = [IO.Path]::GetFullPath((Join-Path $root $relative))
      $inside = $path.StartsWith($root + [IO.Path]::DirectorySeparatorChar)
      if ($inside -and (Test-Path -LiteralPath $path -PathType Leaf)) {
        $bytes = [IO.File]::ReadAllBytes($path)
        $type = $types[[IO.Path]::GetExtension($path)]
        if ($type) { $response.ContentType = $type }
        $response.Headers.Add('Cache-Control', 'no-store')
        $response.ContentLength64 = $bytes.Length
        $response.OutputStream.Write($bytes, 0, $bytes.Length)
      } else {
        $response.StatusCode = 404
      }
    } catch {
      Write-Warning $_
    } finally {
      $response.Close()
    }
  }
} finally {
  $listener.Stop()
}
