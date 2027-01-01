# check.ps1 と check-cleanup.ps1 が、PC 全体で同時に1つだけ動くようにする順番待ち。読み込んで使う。
# Mutex は持ち主のプロセスがどう終わっても OS が外すので、強制終了されても次が動ける。
$checkGateName = 'Global\blockarena-check'

# 使い方: $turn = New-CheckGate; try { Wait-CheckGate $turn; … } finally { Exit-CheckGate $turn }
# 作るのと待つのを分けてあるのは、順番が来た瞬間に中断されても、呼ぶ側が Mutex を持っていて必ず外せるようにするため
function New-CheckGate([string]$name = $checkGateName) {
  # 別の権限や別のユーザーで動いていても、同じ Mutex を開けるようにする
  $rule = New-Object Security.AccessControl.MutexAccessRule (New-Object Security.Principal.SecurityIdentifier 'S-1-1-0'), 'FullControl', 'Allow'
  $security = New-Object Security.AccessControl.MutexSecurity
  $security.AddAccessRule($rule)
  $created = $false
  if ($PSVersionTable.PSEdition -eq 'Core') { [Threading.MutexAcl]::Create($false, $name, [ref]$created, $security) } else { New-Object Threading.Mutex $false, $name, ([ref]$created), $security }
}

# 順番が来るまで待つ
function Wait-CheckGate($gate) {
  $watch = [Diagnostics.Stopwatch]::StartNew()
  $next = 0
  # 長く待つと、その間 Ctrl+C が効かないので、短く区切る
  while ($true) {
    try { if ($gate.WaitOne(500)) { break } } catch [Threading.AbandonedMutexException] { break } # 前の持ち主が途中で止まった。自分の番になっている
    if ($watch.Elapsed.TotalSeconds -ge $next) {
      Write-Host "ほかの確認が動いています。終わるまで待ちます($([int]$watch.Elapsed.TotalSeconds) 秒経過)"
      $next += 30
    }
  }
  if ($next) { Write-Host "順番が来ました($([int]$watch.Elapsed.TotalSeconds) 秒待ちました)" }
}

function Exit-CheckGate($gate) {
  try { $gate.ReleaseMutex() } catch [ApplicationException] { } # 持っていなければ何もしない
  $gate.Dispose()
}
