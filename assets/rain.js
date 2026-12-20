const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
const rain = document.getElementById("rain");
const rc = rain.getContext("2d");
const ascii = document.getElementById("ascii");
const ac = ascii.getContext("2d");
const probe = document.createElement("canvas");
const pc = probe.getContext("2d", { willReadFrequently: true });

let W = 0, H = 0, DPR = 1, drops = [], splashes = [], flash = 0, nextFlash = 4000;
const CELL = 11;
let cols = 0, rows = 0;
const RAMP = " .,:;-=+*|/!1lI#%@";
const wind = -0.16;

function resize() {
  DPR = Math.min(window.devicePixelRatio || 1, 2);
  W = innerWidth; H = innerHeight;
  for (const c of [rain, ascii]) { c.width = Math.round(W * DPR); c.height = Math.round(H * DPR); }
  rc.setTransform(DPR, 0, 0, DPR, 0, 0);
  ac.setTransform(DPR, 0, 0, DPR, 0, 0);
  cols = Math.ceil(W / CELL); rows = Math.ceil(H / CELL);
  probe.width = cols; probe.height = rows;
  const count = Math.round(Math.min(2200, W * H / 900));
  drops = Array.from({ length: count }, () => spawn(true));
}

function spawn(anywhere) {
  const z = Math.pow(Math.random(), 1.6);
  return {
    x: Math.random() * (W + 200) - 50,
    y: anywhere ? Math.random() * H : -Math.random() * 200 - 20,
    z,
    len: 10 + z * 46,
    v: 520 + z * 1500,
    w: .5 + z * 1.6,
    floor: H * (.72 + z * .3)
  };
}

function light(x, y) {
  const dx = (x - W * .5) / (W * .55), dy = (y - H * .18) / (H * .9);
  return Math.max(0, 1 - Math.sqrt(dx * dx + dy * dy));
}

function drawBackground() {
  const g = rc.createLinearGradient(0, 0, 0, H);
  g.addColorStop(0, "#070a12");
  g.addColorStop(.6, "#05070c");
  g.addColorStop(1, "#020306");
  rc.fillStyle = g;
  rc.fillRect(0, 0, W, H);
  const r = rc.createRadialGradient(W * .5, H * .12, 0, W * .5, H * .12, Math.max(W, H) * .7);
  r.addColorStop(0, "rgba(70,110,255,.22)");
  r.addColorStop(.35, "rgba(37,99,255,.07)");
  r.addColorStop(1, "rgba(0,0,0,0)");
  rc.fillStyle = r;
  rc.fillRect(0, 0, W, H);
  const f = rc.createLinearGradient(0, H * .7, 0, H);
  f.addColorStop(0, "rgba(120,140,190,0)");
  f.addColorStop(1, "rgba(120,140,190,.08)");
  rc.fillStyle = f;
  rc.fillRect(0, H * .7, W, H * .3);
}

const LAYERS = 4, BUCKETS = 5;
const paths = [];

function step(dt) {
  for (let i = 0; i < LAYERS * BUCKETS; i++) paths[i] = new Path2D();
  for (let i = 0; i < drops.length; i++) {
    const d = drops[i];
    d.y += d.v * dt;
    d.x += d.v * wind * dt;
    if (d.y > d.floor) {
      if (d.z > .35 && splashes.length < 600) {
        const n = 2 + (Math.random() * 3 | 0);
        for (let k = 0; k < n; k++) splashes.push({ x: d.x, y: d.floor, vx: (Math.random() - .5) * 140 * d.z, vy: -(60 + Math.random() * 160) * d.z, life: 1, z: d.z });
      }
      drops[i] = spawn(false);
      continue;
    }
    const layer = Math.min(LAYERS - 1, d.z * LAYERS | 0);
    const l = light(d.x, d.y) + flash * .8;
    const b = Math.min(BUCKETS - 1, l * BUCKETS | 0);
    const p = paths[layer * BUCKETS + b];
    p.moveTo(d.x, d.y);
    p.lineTo(d.x - d.len * wind, d.y - d.len);
  }
  rc.lineCap = "round";
  for (let layer = 0; layer < LAYERS; layer++) {
    rc.lineWidth = .6 + layer * .55;
    for (let b = 0; b < BUCKETS; b++) {
      const a = (.08 + layer * .07) * (.35 + b * .32);
      rc.strokeStyle = `rgba(${190 + b * 10},${205 + b * 8},255,${Math.min(.9, a)})`;
      rc.stroke(paths[layer * BUCKETS + b]);
    }
  }
  rc.fillStyle = "rgba(200,215,255,.5)";
  for (let i = splashes.length - 1; i >= 0; i--) {
    const s = splashes[i];
    s.vy += 900 * dt; s.x += s.vx * dt; s.y += s.vy * dt; s.life -= dt * 2.6;
    if (s.life <= 0) { splashes.splice(i, 1); continue; }
    const r = .6 + s.z * 1.1;
    rc.globalAlpha = s.life * (.3 + light(s.x, s.y));
    rc.fillRect(s.x, s.y, r, r);
  }
  rc.globalAlpha = 1;
  if (flash > 0) {
    rc.fillStyle = `rgba(170,190,255,${flash * .35})`;
    rc.fillRect(0, 0, W, H);
  }
}

let asciiTick = 0;
function drawAscii(t) {
  pc.drawImage(rain, 0, 0, cols, rows);
  const data = pc.getImageData(0, 0, cols, rows).data;
  ac.clearRect(0, 0, W, H);
  ac.font = `500 ${CELL}px "Geist Mono", monospace`;
  ac.textBaseline = "top";
  const scan = ((t * .00012) % 1.3 - .15) * rows;
  const buckets = [[], [], [], [], [], []];
  for (let y = 0; y < rows; y++) {
    const band = Math.max(0, 1 - Math.abs(y - scan) / 6);
    for (let x = 0; x < cols; x++) {
      const i = (y * cols + x) * 4;
      let lum = (data[i] * .2 + data[i + 1] * .7 + data[i + 2] * .1) / 255;
      const wave = Math.sin(x * .09 + t * .0007) * Math.cos(y * .12 - t * .0005) * .5 + .5;
      const glow = light(x * CELL, y * CELL);
      lum = lum * 4 + wave * wave * .22 * (.4 + glow) + glow * .16 + band * .22 + flash * .3;
      if (lum < .14) continue;
      const ch = RAMP[Math.min(RAMP.length - 1, lum * RAMP.length | 0)];
      if (ch === " ") continue;
      buckets[Math.min(5, lum * 6 | 0)].push(ch, x * CELL, y * CELL);
    }
  }
  for (let b = 0; b < 6; b++) {
    const list = buckets[b];
    if (!list.length) continue;
    const a = .16 + b * .12;
    ac.fillStyle = b > 3 ? `rgba(215,225,255,${a})` : `rgba(90,135,255,${a})`;
    for (let k = 0; k < list.length; k += 3) ac.fillText(list[k], list[k + 1], list[k + 2]);
  }
}

let last = performance.now();
function frame(now) {
  const dt = Math.min(.05, (now - last) / 1000);
  last = now;
  nextFlash -= dt * 1000;
  if (nextFlash <= 0) { flash = .9 + Math.random() * .4; nextFlash = 7000 + Math.random() * 12000; setTimeout(() => flash = Math.max(flash, .6), 120); }
  flash = Math.max(0, flash - dt * 2.2);
  drawBackground();
  step(reduce ? 0 : dt);
  if ((asciiTick++ & 1) === 0) drawAscii(now);
  if (!reduce) requestAnimationFrame(frame);
}

window.sky = {
  flash() { flash = 1.3; nextFlash = 9000; },
  density(mult) {
    const count = Math.round(Math.min(5000, W * H / 900 * mult));
    while (drops.length < count) drops.push(spawn(false));
    drops.length = count;
  }
};
addEventListener("resize", resize);
resize();
requestAnimationFrame(frame);
