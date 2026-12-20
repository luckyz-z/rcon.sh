(() => {
  const canvas = document.getElementById("logo");
  const ctx = canvas.getContext("2d");
  const sample = document.createElement("canvas");
  const sc = sample.getContext("2d", { willReadFrequently: true });
  const RAMP = " .'`^\",:;Il!i><~+_-?][}{1)(|/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$";
  const GLITCH = "!<>-_\\/[]{}=+*^?#@$%&";
  const img = new Image();
  img.src = "assets/logo.webp";

  let S = 0, DPR = 1, cols = 0, rows = 0, cw = 0, ch = 0, lum = null, born = 0;
  let px = -1e4, py = -1e4, glitchRow = -1, glitchUntil = 0, glitchShift = 0;

  function layout() {
    S = canvas.clientWidth;
    DPR = Math.min(devicePixelRatio || 1, 2);
    canvas.width = Math.round(S * DPR);
    canvas.height = Math.round(S * DPR);
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    cw = S > 260 ? 4.2 : 3.4;
    ch = cw * 1.7;
    cols = Math.floor(S / cw);
    rows = Math.floor(S / ch);
    if (!img.complete || !img.naturalWidth) return;
    sample.width = cols;
    sample.height = rows;
    sc.filter = "contrast(1.35) brightness(1.05)";
    sc.drawImage(img, 0, 0, cols, rows);
    const d = sc.getImageData(0, 0, cols, rows).data;
    lum = new Float32Array(cols * rows);
    for (let i = 0; i < cols * rows; i++) lum[i] = (d[i * 4] * .3 + d[i * 4 + 1] * .59 + d[i * 4 + 2] * .11) / 255;
  }

  function draw(t) {
    requestAnimationFrame(draw);
    if (!lum) return;
    const age = (t - born) / 1000;
    ctx.clearRect(0, 0, S, S);
    ctx.save();
    ctx.globalAlpha = Math.min(.38, age * .3);
    ctx.filter = "grayscale(1) sepia(1) hue-rotate(185deg) saturate(2.2) brightness(.85)";
    ctx.drawImage(img, 0, 0, S, S);
    ctx.restore();

    if (t > glitchUntil && Math.random() < .012) {
      glitchRow = Math.random() * rows | 0;
      glitchShift = (Math.random() * 6 | 0) - 3;
      glitchUntil = t + 80 + Math.random() * 160;
    }
    const scan = ((t * .00018) % 1.4 - .2) * rows;
    ctx.font = `500 ${ch * .98}px "Geist Mono", monospace`;
    ctx.textBaseline = "top";
    const buckets = Array.from({ length: 8 }, () => []);
    for (let y = 0; y < rows; y++) {
      const inGlitch = t < glitchUntil && Math.abs(y - glitchRow) < 2;
      const band = Math.max(0, 1 - Math.abs(y - scan) / 3);
      for (let x = 0; x < cols; x++) {
        const reveal = Math.min(1, Math.max(0, age * 1.6 - (1 - y / rows) * .6 - Math.random() * .25));
        let v = lum[y * cols + x];
        const dx = x * cw - px, dy = y * ch - py;
        const near = Math.max(0, 1 - Math.sqrt(dx * dx + dy * dy) / 70);
        v = Math.min(1, v + band * .25 + near * .3);
        if (v < .06) continue;
        let c;
        if (reveal < 1 || inGlitch || (near > .2 && Math.random() < near * .15)) c = GLITCH[Math.random() * GLITCH.length | 0];
        else c = RAMP[Math.min(RAMP.length - 1, v * RAMP.length | 0)];
        if (reveal <= 0) continue;
        const sx = (x + (inGlitch ? glitchShift : 0)) * cw;
        buckets[Math.min(7, v * 8 | 0)].push(c, sx, y * ch, near > .3 || band > .5 ? 1 : 0);
      }
    }
    for (let b = 0; b < 8; b++) {
      const list = buckets[b];
      const a = .18 + b * .115;
      for (let k = 0; k < list.length; k += 4) {
        ctx.fillStyle = list[k + 3] ? `rgba(140,170,255,${Math.min(1, a + .2)})` : `rgba(232,237,255,${a})`;
        ctx.fillText(list[k], list[k + 1], list[k + 2]);
      }
    }
    ctx.save();
    ctx.globalCompositeOperation = "destination-in";
    const g = ctx.createRadialGradient(S / 2, S / 2, S * .36, S / 2, S / 2, S * .6);
    g.addColorStop(0, "#000");
    g.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, S, S);
    ctx.restore();
  }

  canvas.addEventListener("pointermove", e => { const r = canvas.getBoundingClientRect(); px = e.clientX - r.left; py = e.clientY - r.top; });
  canvas.addEventListener("pointerleave", () => { px = py = -1e4; });
  window.logoFx = { glitch() { glitchRow = Math.random() * rows | 0; glitchShift = 4; glitchUntil = performance.now() + 600; }, rebuild() { born = performance.now(); } };

  img.onload = () => { layout(); born = performance.now(); };
  document.fonts.ready.then(layout);
  addEventListener("resize", layout);
  requestAnimationFrame(draw);
})();
