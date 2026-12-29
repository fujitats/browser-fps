// 画面の文字表示。名前は相手が決めた字なので textContent だけで出す。
import { RULES } from '../core/rules.js';
import { becameReady } from './ability.js';

const $ = (id) => document.getElementById(id);

export class Hud {
  constructor() { this.reset(); }

  reset() {
    this.hit = 0;
    this.hurt = 0;
    this.alertLeft = { seen: 0, found: 0 };
    this.scoreKey = '';
    this.abilities = {};
    $('feed').replaceChildren();
    $('kills').replaceChildren();
    $('killer').replaceChildren();
    $('notice').textContent = '';
  }

  notice(text) { if ($('notice').textContent !== text) $('notice').textContent = text; }

  /** 2秒だけ出す短い知らせ。見られた警告(seen)と自分の結果(found)は別の行なので、同時に届いても両方読める。 */
  alert(line, text) {
    this.alertLeft[line] = 2;
    $(line).textContent = text;
  }

  /** 能力のアイコン。id は scan か blink、now は ability.js が決めた状態。 */
  ability(id, now) {
    const box = $(id), before = this.abilities[id];
    this.abilities[id] = now;
    for (const state of ['ready', 'active', 'cooling', 'off']) box.classList.toggle(state, now.state === state);
    if (becameReady(before, now)) {
      box.classList.add('flash');
      box.onanimationend = () => box.classList.remove('flash');
    } else if (!before || now.state !== 'ready') box.classList.remove('flash');
    box.style.setProperty('--fill', now.fill);
    box.querySelector('.seconds').textContent = now.seconds || '';
    box.querySelector('.use')?.classList.toggle('spent', now.uses === 0);
  }

  /** 短い知らせの残り。 */
  tickAlerts(dt) {
    for (const line of ['seen', 'found']) {
      this.alertLeft[line] = Math.max(0, this.alertLeft[line] - dt);
      $(line).hidden = this.alertLeft[line] === 0;
    }
  }

  /** 弾が散る範囲を、照準のまわりの輪と、十字の腕の開きで示す。 */
  spread(radius) {
    $('spread').style.width = $('spread').style.height = `${radius * 2}px`;
    $('spread').style.opacity = Math.min(1, radius / 6);
    $('crosshair').style.setProperty('--gap', `${Math.max(4, radius)}px`);
  }

  feed(text) {
    const li = document.createElement('li');
    li.textContent = text;
    $('feed').append(li);
    while ($('feed').children.length > 5) $('feed').firstChild.remove();
    setTimeout(() => li.remove(), 6000);
  }

  /** 自分が倒した相手。新しいものを下に足し、3人まで積む。 */
  killed(name) {
    const li = document.createElement('li'), b = document.createElement('b');
    b.textContent = name;
    li.append(b, ' を撃破');
    li.onanimationend = () => li.remove();
    $('kills').append(li);
    while ($('kills').children.length > 3) $('kills').firstChild.remove();
  }

  /** 自分を倒した相手。復活を待つ間の表示に出る。 */
  killedBy(name) { $('killer').textContent = name; }

  flashHit(head, amount) { this.hit = 1; $('hitAmount').textContent = amount; $('hitmarker').style.color = head ? '#ff7a5c' : '#fff'; }
  flashHurt() { this.hurt = 1; }

  update(me, weapon, players, dt, { scoped }) {
    $('scope').hidden = !scoped;
    $('crosshair').hidden = scoped;
    $('scopeText').textContent = weapon.reloading ? 'リロード中…' : `全弾 ×${weapon.ammo}`;
    $('healthValue').textContent = me.hp;
    $('healthBar').style.width = `${(me.hp / RULES.maxHp) * 100}%`;
    $('ammoValue').textContent = weapon.ammo;
    $('ammoMax').textContent = `/ ${RULES.magazine}`;
    $('reloading').hidden = !weapon.reloading;
    $('guard').hidden = !(me.guard > 0);
    $('guardLeft').textContent = `無敵 ${Math.ceil(me.guard)}`;
    $('dead').hidden = me.alive;
    if (me.alive) $('killer').textContent = ''; // 次に倒されたとき、前の相手の名前を出さない
    $('respawnIn').textContent = me.alive ? '' : `${Math.ceil(me.respawnIn)}秒後に復活します。`;
    this.hit = Math.max(0, this.hit - dt * 5);
    this.hurt = Math.max(0, this.hurt - dt * 2);
    $('hitmarker').style.opacity = this.hit;
    $('damage').style.opacity = this.hurt * 0.8;

    const sorted = [...players].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths);
    const key = JSON.stringify(sorted.map((p) => [p.id, p.name, p.kills, p.deaths]));
    if (key === this.scoreKey) return;
    this.scoreKey = key;
    document.querySelector('#scores tbody').replaceChildren(...sorted.map((p) => {
      const tr = document.createElement('tr');
      if (p.id === me.id) tr.className = 'me';
      for (const value of [p.name, p.kills, p.deaths]) {
        const td = document.createElement('td');
        td.textContent = value;
        tr.append(td);
      }
      return tr;
    }));
  }
}
