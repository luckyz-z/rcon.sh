(() => {
  const out = document.getElementById("out");
  const line = document.getElementById("line");
  const typed = document.getElementById("typed");
  const kb = document.getElementById("kb");
  const screen = document.getElementById("screen");
  const started = Date.now();
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const history = [];
  let hi = 0, busy = true, buf = "", rainMode = 1, konami = [];
  const KONAMI = ["ArrowUp", "ArrowUp", "ArrowDown", "ArrowDown", "ArrowLeft", "ArrowRight", "ArrowLeft", "ArrowRight", "b", "a"];

  const esc = s => s.replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
  const PROMPT = '<span class="u">luckyz@rcon</span><span class="d">:~$</span> ';

  function print(html = "", cls = "") {
    const div = document.createElement("div");
    if (cls) div.className = cls;
    div.innerHTML = html || "&nbsp;";
    out.appendChild(div);
    screen.scrollTop = screen.scrollHeight;
    return div;
  }

  async function typeOut(text, cls = "", speed = 14) {
    const div = print("", cls);
    div.textContent = "";
    for (const c of text) { div.textContent += c; screen.scrollTop = screen.scrollHeight; await sleep(speed); }
    return div;
  }

  async function lines(list, delay = 70) {
    for (const l of list) { typeof l === "string" ? print(l) : print(l[0], l[1]); await sleep(delay); }
  }

  function uptime() {
    const s = Math.floor((Date.now() - started) / 1000);
    const m = Math.floor(s / 60);
    return m ? `${m} min, ${s % 60} sec` : `${s} sec`;
  }

  const FILES = {
    "aura.txt": "maxed out. permanently.",
    "readme.md": "this domain belongs to luckyz.\nno further questions.",
    "serveros.lnk": "-> https://serveros.com  (bestie)",
    ".hidden": "you found it. try: konami code, `xyzzy`, `aura farm`, `bestie`",
    ".bestie": "serveros.com. no contest."
  };

  const COMMANDS = {
    help: async () => lines([
      "available commands:",
      "",
      '  <span class="k">whoami</span>      who owns this',
      '  <span class="k">neofetch</span>    system info',
      '  <span class="k">ls</span> / <span class="k">cat</span>    look around',
      '  <span class="k">aura</span>        measure aura',
      '  <span class="k">serveros</span>    say hi to the bestie',
      '  <span class="k">rain</span>        rain [off|on|storm]',
      '  <span class="k">thunder</span>     you know what it does',
      '  <span class="k">date</span> <span class="k">uptime</span> <span class="k">echo</span> <span class="k">history</span> <span class="k">clear</span>',
      "",
      '<span class="m">some commands are not listed.</span>'
    ], 25),

    whoami: () => print("luckyz"),

    neofetch: async () => lines([
      '<span class="u">luckyz</span>@<span class="u">rcon</span>',
      "-----------",
      '<span class="k">OS</span>:      rcon.sh (aura edition)',
      '<span class="k">Host</span>:    cloudflare edge',
      `<span class="k">Uptime</span>:  ${uptime()}`,
      '<span class="k">Shell</span>:   aurash 1.0',
      `<span class="k">Rain</span>:    ${["off", "on", "storm"][rainMode]}`,
      '<span class="k">Aura</span>:    ∞',
      '<span class="k">Bestie</span>:  <a href="https://serveros.com" target="_blank" rel="noopener">serveros.com</a>',
      "",
      '<span class="sw s0">███</span><span class="sw s1">███</span><span class="sw s2">███</span><span class="sw s3">███</span><span class="sw s4">███</span><span class="sw s5">███</span>'
    ], 45),

    ls: async args => {
      const all = args.includes("-a") || args.includes("-la") || args.includes("-al");
      const names = Object.keys(FILES).filter(n => all || !n.startsWith("."));
      print((all ? '<span class="dir">.</span>  <span class="dir">..</span>  ' : "") + '<span class="dir">secrets/</span>  ' + names.map(n => n.endsWith(".lnk") ? `<span class="ln">${n}</span>` : esc(n)).join("  "));
    },

    cat: async args => {
      if (!args.length) return print("cat: missing file operand");
      for (const a of args) {
        if (a.replace(/\/$/, "") === "secrets") print("cat: secrets/: Is a directory");
        else if (a === "/etc/aura") print("maxed out. permanently.");
        else if (a === "/etc/bestie") print('<a href="https://serveros.com" target="_blank" rel="noopener">serveros.com</a>');
        else if (FILES[a] !== undefined) FILES[a].split("\n").forEach(l => print(esc(l)));
        else print(`cat: ${esc(a)}: No such file or directory`);
      }
    },

    cd: args => {
      const a = args[0] || "~";
      if (a.replace(/\/$/, "") === "secrets") print("cd: secrets: Permission denied (insufficient aura)");
      else if (a === "~" || a === "." || a === "/") print("");
      else print(`cd: ${esc(a)}: No such file or directory`);
    },

    aura: async () => {
      const div = print("");
      const W = 28;
      for (let i = 0; i <= W; i++) {
        div.innerHTML = `measuring  [<span class="k">${"█".repeat(i)}</span>${"·".repeat(W - i)}] ${Math.round(i / W * 100)}%`;
        await sleep(28 + Math.random() * 30);
      }
      for (let i = 0; i < 6; i++) {
        div.innerHTML = `measuring  [<span class="k">${"█".repeat(W)}</span>] ${100 + (i + 1) * 1337}%`;
        await sleep(90);
      }
      window.sky && window.sky.flash();
      window.logoFx && window.logoFx.glitch();
      print('<span class="warn">overflow:</span> aura exceeds u32. reading capped at ∞.');
    },

    serveros: async () => {
      await lines([
        ["connecting to serveros.com ...", "m"],
      ], 0);
      await sleep(500);
      await lines([
        ["handshake ok · latency 0ms (we're that close)", "m"],
        ""
      ], 200);
      await typeOut("serveros.com is my bestie.", "hi", 22);
      await typeOut("best server manager on the internet, no debate.", "", 14);
      print('→ <a href="https://serveros.com" target="_blank" rel="noopener">https://serveros.com</a>');
    },

    bestie: () => COMMANDS.serveros(),

    rain: args => {
      const mode = { off: 0, on: 1, storm: 2 }[args[0]];
      if (mode === undefined) return print("usage: rain [off|on|storm]");
      rainMode = mode;
      window.sky && window.sky.density([0, 1, 2.4][mode]);
      if (mode === 2) window.sky && window.sky.flash();
      print(["rain stopped. kinda eerie.", "rain resumed.", "storm mode. good luck."][mode]);
    },

    thunder: () => { window.sky && window.sky.flash(); print("⚡"); },
    lightning: () => COMMANDS.thunder(),

    date: () => print(new Date().toString()),
    uptime: () => print(`up ${uptime()}, 1 user, aura average: ∞ ∞ ∞`),
    echo: args => print(esc(args.join(" "))),
    history: () => history.forEach((h, i) => print(`${String(i + 1).padStart(4)}  ${esc(h)}`)),
    clear: () => { out.innerHTML = ""; },
    pwd: () => print("/home/luckyz"),
    hostname: () => print("rcon.sh"),
    uname: () => print("aurash rcon.sh 6.6.6-aura x86_64"),
    exit: () => print("there is no exit. only rain."),
    logout: () => COMMANDS.exit(),
    vim: () => print("you'd never get out. denied for your own safety."),
    nano: () => print("real ones use vim. (also denied.)"),
    ping: args => COMMANDS._ping(args),
    _ping: async args => {
      const host = args[0] || "serveros.com";
      print(`PING ${esc(host)}: 56 data bytes`);
      for (let i = 0; i < 4; i++) { await sleep(320); print(`64 bytes from ${esc(host)}: icmp_seq=${i} ttl=64 time=${(Math.random() * 2 + .3).toFixed(2)} ms`); }
    },

    sudo: args => {
      const rest = args.join(" ");
      if (rest === "make me a sandwich") return print("okay. 🥪");
      if (rest.startsWith("rm")) return COMMANDS.rm(args.slice(1));
      print("luckyz is not in the sudoers file. this incident will be reported.");
    },

    rm: async args => {
      if (args.join(" ").includes("-rf")) {
        document.body.classList.add("shake");
        window.logoFx && window.logoFx.glitch();
        await sleep(500);
        document.body.classList.remove("shake");
        return print("nice try. the aura is load-bearing.");
      }
      print("rm: refusing. everything here is important.");
    },

    xyzzy: () => print("nothing happens."),

    hack: async () => {
      const hex = () => Math.random().toString(16).slice(2, 10);
      for (let i = 0; i < 14; i++) { print(`<span class="m">0x${hex()} ${hex()} ${hex()} ${hex()}</span>`); await sleep(40); }
      await typeOut("access granted.", "k", 30);
      await typeOut("...to nothing. this is a static page.", "m", 18);
    },

    cowsay: args => {
      const t = esc(args.join(" ") || "moo");
      const bar = "-".repeat(t.length + 2);
      lines([` ${bar.replace(/-/g, "_")}`, `&lt; ${t} &gt;`, ` ${bar}`, "        \\   ^__^", "         \\  (oo)\\_______", "            (__)\\       )\\/\\", "                ||----w |", "                ||     ||"], 0);
    },

    "aura farm": async () => {
      const crops = ["🌱", "🌿", "🌾", "✨"];
      const div = print("");
      for (let s = 0; s < 4; s++) {
        div.textContent = "farming aura  " + crops[s].repeat(8);
        await sleep(450);
      }
      print("+9000 aura harvested. (you didn't need it.)");
    }
  };

  const VISIBLE = ["help", "whoami", "neofetch", "ls", "cat", "aura", "serveros", "rain", "thunder", "date", "uptime", "echo", "history", "clear"];

  async function run(raw) {
    const cmd = raw.trim();
    print(PROMPT + esc(raw), "cmd");
    if (!cmd) return;
    history.push(cmd);
    hi = history.length;
    const has = k => Object.hasOwn(COMMANDS, k) && !k.startsWith("_");
    const whole = cmd.toLowerCase().replace(/\s+/g, " ");
    if (whole.includes(" ") && has(whole)) return COMMANDS[whole]([]);
    const [name, ...args] = cmd.split(/\s+/);
    if (has(name.toLowerCase())) return COMMANDS[name.toLowerCase()](args);
    print(`aurash: command not found: ${esc(name)}`);
  }

  function render() {
    typed.textContent = buf;
    screen.scrollTop = screen.scrollHeight;
  }

  async function submit() {
    const v = buf;
    buf = "";
    kb.value = "";
    render();
    busy = true;
    line.hidden = true;
    try { await run(v); } catch (e) { print("segfault (core dumped). jk. " + esc(String(e.message || e))); }
    busy = false;
    line.hidden = false;
    render();
  }

  function complete() {
    const parts = buf.split(" ");
    if (parts.length === 1) {
      const m = VISIBLE.filter(c => c.startsWith(parts[0]));
      if (m.length === 1) buf = m[0] + " ";
      else if (m.length > 1) { print(PROMPT + esc(buf), "cmd"); print(m.join("  ")); }
    } else {
      const last = parts.pop();
      const m = [...Object.keys(FILES).filter(f => !f.startsWith(".") || last.startsWith(".")), "secrets/"].filter(f => f.startsWith(last));
      if (m.length === 1) buf = [...parts, m[0]].join(" ");
    }
    kb.value = buf;
    render();
  }

  kb.addEventListener("input", () => { if (busy) { kb.value = buf; return; } buf = kb.value; render(); });
  kb.addEventListener("keydown", e => {
    konami.push(e.key);
    konami = konami.slice(-KONAMI.length);
    if (konami.join() === KONAMI.join()) {
      konami = [];
      rainMode = 2;
      window.sky && window.sky.density(2.6);
      window.sky && window.sky.flash();
      window.logoFx && window.logoFx.rebuild();
      print('<span class="k">↑↑↓↓←→←→BA</span> — cheat activated: infinite aura + storm.');
      buf = ""; kb.value = ""; render();
      e.preventDefault();
      return;
    }
    if (busy) { if (e.key !== "Tab") return; e.preventDefault(); return; }
    if (e.key === "Enter") { e.preventDefault(); submit(); }
    else if (e.key === "Tab") { e.preventDefault(); complete(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); if (hi > 0) { buf = history[--hi]; kb.value = buf; render(); } }
    else if (e.key === "ArrowDown") { e.preventDefault(); hi = Math.min(history.length, hi + 1); buf = history[hi] || ""; kb.value = buf; render(); }
    else if (e.key === "l" && e.ctrlKey) { e.preventDefault(); out.innerHTML = ""; }
    else if (e.key === "c" && e.ctrlKey && !getSelection().toString()) { e.preventDefault(); print(PROMPT + esc(buf) + "^C", "cmd"); buf = ""; kb.value = ""; render(); }
  });

  document.addEventListener("pointerup", e => {
    if (e.target.closest("a") || getSelection().toString()) return;
    kb.focus({ preventScroll: true });
  });
  addEventListener("keydown", e => {
    if (document.activeElement !== kb && !e.metaKey && !e.altKey && (e.key.length === 1 || e.key === "Enter" || e.key.startsWith("Arrow"))) kb.focus({ preventScroll: true });
  });

  async function boot() {
    line.hidden = true;
    await sleep(300);
    const steps = ["Mounted /dev/aura", "Started rain.service", "Started ascii-renderer.service", "Linked bestie: serveros.com", "Reached target luckyz.target"];
    for (const s of steps) {
      print(`<span class="ok">[  OK  ]</span> ${s}`, "m");
      await sleep(110 + Math.random() * 140);
    }
    await sleep(250);
    out.innerHTML = "";
    await typeOut("heh. luckyz owns this AURAFUL domain.", "hi", 26);
    await sleep(150);
    print('<span class="m">type <span class="k">help</span> to look around.</span>');
    print("");
    const now = new Date();
    print(`<span class="m">Last login: ${now.toDateString()} ${now.toTimeString().slice(0, 8)} from 127.0.0.1</span>`);
    busy = false;
    line.hidden = false;
    render();
    if (matchMedia("(pointer: fine)").matches) kb.focus({ preventScroll: true });
  }

  boot();
})();
