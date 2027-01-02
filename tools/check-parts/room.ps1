# 満員、版の違い、サーチの結果の届き先、復活後の無敵、突然の切断、ない招待コード。
@{
  browsers = 2 # $a が1人目、$b が2人目
  run = {
  Write-Host '--- 部屋の出入り ---'
  Open-Game $a
  $code = New-Room $a
  Invoke-Click $a 'resume'
  Open-Game $b "?debug=1&room=$code"
  Invoke-Click $b 'join'
  if (-not (Test-Playing $b 45)) { throw "参加できないので中断します: $(Invoke-Js $b 'window.__seen.failed')" }
  $version = Invoke-Js $b "window.__seen.sent.find((m) => m.type === 'hello').version"
  # 部屋の親に、画面を通さず直接つなぐ参加者のページ
  $light = New-Page $edgeB 'C'
  Add-Script $light $watch | Out-Null
  Open-Page $light "licenses.txt?debug=1&signal=$($Port + 500)"
  if (-not (Wait-Js $light "document.readyState === 'complete' && !!window.__enter")) { throw '参加者のページが開きません' }
  $direct = Invoke-Js $light @"
(async () => {
  const code = '$code', version = '$version', wait = window.__wait, until = window.__until, out = {};
  const refused = await Promise.all(['4+scan+hitfrom+guard+map8xvw92', version + 'x', undefined].map((v) => window.__enter(code, v)));
  out.refused = refused.map((c) => c.first).join();
  for (const c of refused) c.leave();
  // user は遠くにいると知らせた直後に、位置の知らせなしで動いた先から使う
  const user = await window.__enter(code, version), near = await window.__enter(code, version);
  near.move({ x: 5.2, z: 28 }); user.move({ x: -21, z: 28 });
  await wait(300);
  user.send('scan', { ...user.pose, x: -19.5 });
  await until(() => user.events.some((e) => e.type === 'scan') && near.events.some((e) => e.type === 'scanned'));
  await wait(300); // 余計な知らせが遅れて届かないことを見る
  const marks = user.events.find((e) => e.type === 'scan').marks;
  out.scan = marks.length === 3 && marks.some((m) => m.id === near.id && Math.abs(m.x - 5.2) < 0.001) && near.events.every((e) => e.type !== 'scan') && near.player(user.id).x === -19.5;
  // 復活後の無敵。user が near を倒し、復活した near を目の前で撃つ
  const at = () => user.player(near.id), aim = { yaw: -Math.PI / 2, pitch: Math.atan2(-0.7, 4), viewTime: 1e8 };
  const strike = async (scoped = false) => { user.send('fire', { ...user.pose, ...aim, pitch: scoped ? 0 : aim.pitch, scoped }); await wait(300); };
  user.move({ x: -21, z: 28 }); near.move({ x: -17, z: 28 }); // マップ1の、さえぎるもののない所
  await wait(300);
  await strike(true);
  const died = await until(() => at().alive === false);
  user.send('reload', { life: 1 });
  await until(() => at().life === 2);
  near.move({ life: 2, x: -18.6 }); await wait(200); // 倒された場所には自分の体が残っていて、触れると回復する
  await strike();
  const safe = at().hp;
  near.send('unguard', { life: 1 }); await wait(200); // 前の命のクリック
  const kept = at().guard > 0;
  near.send('unguard', { life: 2 }); await wait(200);
  const ended = at().guard === 0;
  await strike();
  out.guard = { ok: died && safe === 100 && kept && ended && at().hp === 75, text: [died, safe, kept, ended, at().hp].join(' ') };
  user.leave();
  window.__prey = near;
  // 部屋の親の目の前に立って、撃たれるのを待つ
  window.__stand = async () => {
    await until(() => near.player(1).alive);
    const host = near.player(1);
    near.move({ x: host.x - Math.sin(host.yaw) * 2, y: host.y, z: host.z - Math.cos(host.yaw) * 2 });
    await wait(300);
    return true;
  };
  return out;
})()
"@
  Assert-That '版が違う参加者は断られる' ($direct.refused -eq 'version,version,version') $direct.refused
  Assert-That '動いた直後のサーチでも使った位置で決まり、結果は本人だけに届く' $direct.scan
  Assert-That '復活後の無敵は、クリックが届くと全員の画面で終わる' $direct.guard.ok $direct.guard.text
  $hit = "window.__prey.events.find((e) => e.type === 'hit' && e.by === 1)"
  # 撃つ前に、さっき出た分身が部屋の親を倒すことがある。そのときは復活を待ち、立ち直して撃ち直す
  for ($i = 0; $i -lt 4; $i++) {
    Invoke-Js $light 'window.__stand()' | Out-Null
    Invoke-Fire $a
    $struck = Wait-Js $light "!!$hit && window.__prey.player(window.__prey.id).hp < 75" 3
    if ($struck) { break }
  }
  Assert-That '部屋の親が撃った弾が、目の前の参加者に当たる' $struck (Invoke-Js $light "JSON.stringify($hit ?? null)")
  Save-Shot $a '10-hit'

  Write-Host '--- 満員 ---'
  # 親・B・目の前の参加者のほかに1人で、4人になる
  $crowd = Invoke-Js $light "(async () => { window.__fourth = await window.__enter('$code', '$version'); await window.__wait(300); return [window.__fourth.first, window.__prey.players.filter((p) => !p.bot).length]; })()"
  Assert-That '4人まで入れる' ($crowd[0] -eq 'welcome' -and $crowd[1] -eq 4) "$($crowd[1])人"
  $fifth = New-Page $edgeA 'D' # 部屋を作った人のタブが裏に回っても、試合が続くことも一緒に確かめる
  Add-Script $fifth $watch | Out-Null
  Open-Game $fifth "?debug=1&room=$code"
  Invoke-Click $fifth 'join'
  Assert-That '5人目は満員で断られる' (Wait-Js $fifth "window.__seen.answers.includes('full') && !window.__playing" 40)
  Start-Sleep -Milliseconds 300
  Save-Shot $fifth '11-full'
  Send-Cdp $fifth 'Page.navigate' @{ url = 'about:blank' } | Out-Null
  Invoke-Js $light 'for (const c of [window.__prey, window.__fourth]) c.leave(); 1' | Out-Null

  $script:problems = @($script:problems | Where-Object { $_ -notmatch '^\[C\].*favicon\.ico' }) # 軽いページにはアイコンの指定がないだけ

  Write-Host '--- 突然いなくなったとき ---'
  Send-Cdp $a 'Page.navigate' @{ url = 'about:blank' } | Out-Null
  Assert-That '部屋の親がページを閉じても、参加者はタイトルに戻る' (Wait-Js $b 'window.__playing === false' 15)
  Open-Game $b '?debug=1&room=ZZZZZZ'
  Invoke-Click $b 'join'
  Assert-That 'ない招待コードなら、部屋がないと分かる' (Wait-Js $b "window.__seen.failed.includes('部屋が見つかりません')" 40) (Invoke-Js $b 'window.__seen.failed')
  }
}
