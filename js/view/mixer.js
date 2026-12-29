// 音の鳴らし方。層の重ね方、位置と距離、残響、同時に鳴る数の上限、片付けを受け持つ。何の音かは知らない。
const SILENT = 0.0001;
const STEAL_FADE = 0.03;
const FADE_ROOM = 4; // 上限のうち、消えかけの音のために空けておく数

/** 1つの効果音。いくつかの層(波とノイズ)を重ね、全部鳴り終わったら自分を片付ける。 */
class Voice {
  constructor(mixer, { at, volume, priority, near, reach, blocked, echo }) {
    const { context } = mixer;
    Object.assign(this, { mixer, priority, reach, blocked, live: 0, sources: [], done: false });
    this.pitch = mixer.vary(1, 0.05); // 同じ音が続いても単調にならないよう、毎回少し変える
    this.out = context.createGain();
    this.volume = mixer.vary(volume, 0.12);
    this.out.gain.value = this.volume;
    this.nodes = [this.out];
    let end = this.out;
    if (at) {
      this.air = context.createBiquadFilter(); // 遠い音ほど、こもって聞こえる
      this.air.type = 'lowpass';
      this.panner = context.createPanner();
      Object.assign(this.panner, { panningModel: 'equalpower', distanceModel: 'inverse', refDistance: near, rolloffFactor: 1.2 });
      this.nodes.push(this.air, this.panner);
      this.out.connect(this.air).connect(this.panner);
      end = this.panner;
      this.move(at);
    }
    end.connect(mixer.bus);
    if (echo > 0) {
      const send = context.createGain();
      send.gain.value = echo;
      end.connect(send).connect(mixer.reverb);
      this.nodes.push(send);
    }
  }

  move(at) {
    if (!this.panner || this.done) return;
    const p = this.panner;
    if (p.positionX) { p.positionX.value = at[0]; p.positionY.value = at[1]; p.positionZ.value = at[2]; }
    else p.setPosition(...at);
    const far = this.mixer.distance(at);
    this.air.frequency.value = (this.blocked ? 1400 : 18000) / (1 + far / 10); // 壁や床の向こうの音は、さらにこもる
    // 届く距離の外側3割で0まで絞り、境目で急に聞こえたり消えたりしないようにする
    if (!this.stopping) this.out.gain.value = this.volume * (this.blocked ? 0.75 : 1) * Math.max(0, Math.min(1, (1 - far / this.reach) / 0.3));
  }

  /** 波の層。from から to へ高さが変わる。 */
  tone({ type = 'sine', from, to = from, ...shape }) {
    const osc = this.mixer.context.createOscillator();
    osc.type = type;
    this.layer(osc, osc, osc.frequency, from, to, shape);
  }

  /** ノイズの層。フィルターの高さが from から to へ変わる。 */
  noise({ type = 'bandpass', from, to = from, q = 0.8, ...shape }) {
    const { context, hiss, random } = this.mixer;
    const source = context.createBufferSource(), filter = context.createBiquadFilter();
    source.buffer = hiss;
    source.loop = true;
    filter.type = type;
    filter.Q.value = q;
    source.connect(filter);
    this.nodes.push(filter);
    this.layer(source, filter, filter.frequency, from, to, shape, random() * hiss.duration);
  }

  layer(source, last, frequency, from, to, { time, gain, delay = 0, attack = 0.002 }, offset) {
    const { context } = this.mixer, start = context.currentTime + delay, env = context.createGain();
    frequency.setValueAtTime(from * this.pitch, start);
    frequency.exponentialRampToValueAtTime(to * this.pitch, start + time);
    env.gain.setValueAtTime(SILENT, start);
    env.gain.linearRampToValueAtTime(gain, start + attack);
    env.gain.exponentialRampToValueAtTime(SILENT, start + Math.max(time, attack + 0.005));
    last.connect(env).connect(this.out);
    this.nodes.push(source, env);
    this.sources.push(source);
    this.live++;
    source.onended = () => { if (--this.live === 0) this.release(); };
    if (offset === undefined) source.start(start); else source.start(start, offset);
    source.stop(start + time + 0.02);
  }

  /** 途中で消す。ぶつっと切れないよう、短く絞ってから片付ける。片付くまでは voices に残り、上限に数える。 */
  stop(fade = 0.08) {
    if (this.done || this.stopping) return;
    this.stopping = true;
    this.out.gain.setTargetAtTime(0, this.mixer.context.currentTime, fade / 4);
    setTimeout(() => this.release(), fade * 1000 + 20);
  }

  release() {
    if (this.done) return;
    this.done = true;
    this.mixer.voices.delete(this);
    for (const source of this.sources) { source.onended = null; source.stop(); }
    for (const node of this.nodes) node.disconnect();
    this.nodes = this.sources = [];
  }
}

export class Mixer {
  constructor(context, { maxVoices = 24, random = Math.random } = {}) {
    Object.assign(this, { context, maxVoices, random, voices: new Set(), ear: [0, 0, 0] });
    const rate = context.sampleRate;
    this.hiss = context.createBuffer(1, rate, rate);
    const white = this.hiss.getChannelData(0);
    for (let i = 0; i < white.length; i++) white[i] = random() * 2 - 1;

    // 全部の音 -> 音割れを防ぐ圧縮 -> 効果音の音量 -> 全体の音量
    this.bus = context.createGain();
    this.bus.gain.value = 2.5;
    this.reverb = context.createConvolver(); // 残響は全部の音で1つを使い回す
    this.reverb.buffer = this.room(0.7);
    const limiter = context.createDynamicsCompressor();
    limiter.threshold.value = -12;
    limiter.ratio.value = 8;
    limiter.attack.value = 0.002;
    limiter.release.value = 0.12;
    this.effects = context.createGain();
    this.master = context.createGain();
    this.reverb.connect(this.bus);
    this.bus.connect(limiter).connect(this.effects).connect(this.master).connect(context.destination);
  }

  /** 残響の元。左右で違う、だんだん消えるノイズ。 */
  room(seconds) {
    const { context, random } = this, length = Math.round(context.sampleRate * seconds);
    const buffer = context.createBuffer(2, length, context.sampleRate);
    for (let c = 0; c < 2; c++) {
      const data = buffer.getChannelData(c);
      let soft = 0; // 高い音を落とし、壁に返った音らしくする
      for (let i = 0; i < length; i++) {
        soft += (random() * 2 - 1 - soft) * 0.35;
        data[i] = soft * (1 - i / length) ** 3;
      }
    }
    return buffer;
  }

  /** 音量は 0〜1。耳に合うよう2乗して使う。 */
  setVolume({ master, effects }) {
    this.master.gain.value = master ** 2;
    this.effects.gain.value = effects ** 2;
  }

  /** 聞く人の位置と向き。上下は左右の聞こえ方を乱すので使わない。 */
  listen(ear, yaw) {
    this.ear = ear;
    const l = this.context.listener, x = -Math.sin(yaw), z = -Math.cos(yaw);
    if (l.positionX) {
      l.positionX.value = ear[0]; l.positionY.value = ear[1]; l.positionZ.value = ear[2];
      l.forwardX.value = x; l.forwardY.value = 0; l.forwardZ.value = z;
    } else {
      l.setPosition(...ear);
      l.setOrientation(x, 0, z, 0, 1, 0);
    }
  }

  distance(at) { return Math.hypot(at[0] - this.ear[0], at[1] - this.ear[1], at[2] - this.ear[2]); }

  vary(value, amount) { return value * (1 + (this.random() * 2 - 1) * amount); }

  /**
   * 効果音を1つ鳴らす。layers(voice) で層を重ねる。鳴らさなかったときは null。
   * at: 鳴る位置(なければ自分の音)、near: この距離までは満額で聞こえる、reach: これより遠ければ鳴らさない、blocked: 間に壁や床がある、
   * priority: 上限に達したとき、低くて古いものから消す。ほかの音がすべて自分より高ければ鳴らさない。
   */
  play({ at = null, volume = 1, priority = 1, near = 4, reach = Infinity, blocked = false, echo = 0.15 }, layers) {
    if (at && this.distance(at) >= reach) return null;
    const active = [...this.voices].filter((v) => !v.stopping); // 足した順に並ぶ
    if (active.length >= Math.max(1, this.maxVoices - FADE_ROOM)) {
      const weakest = active.reduce((a, b) => (b.priority < a.priority ? b : a)); // 同じ priority なら古いもの
      if (weakest.priority > priority) return null;
      weakest.stop(STEAL_FADE);
    }
    // 消えかけの音で上限まで埋まっていれば、いちばん古いものは絞り終わるのを待たずに片付ける
    if (this.voices.size >= this.maxVoices) [...this.voices].find((v) => v.stopping).release();
    const voice = new Voice(this, { at, volume, priority, near, reach, blocked, echo });
    this.voices.add(voice);
    layers(voice);
    return voice;
  }
}
