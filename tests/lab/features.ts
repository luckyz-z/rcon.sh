const BASE = process.env.BASE ?? 'https://panel.lab.test'
const PASSWORD = process.env.ADMIN_PASSWORD ?? ''
const dir = process.env.LAB_DIR ?? '/lab'
let failed = 0
let cookie = ''

const say = (ok: boolean, what: string, detail?: unknown) => {
  if (!ok) failed++
  console.log(`${ok ? 'PASS' : 'FAIL'} ${what}${ok || detail === undefined ? '' : ` ${JSON.stringify(detail)?.slice(0, 600)}`}`)
}

async function api(method: string, path: string, body?: unknown) {
  const form = body instanceof FormData
  const res = await fetch(`${BASE}/api${path}`, { method, headers: { ...(cookie ? { cookie } : {}), ...(body && !form ? { 'content-type': 'application/json' } : {}) }, body: form ? body : body ? JSON.stringify(body) : undefined })
  const set = res.headers.get('set-cookie')
  if (set) cookie = set.split(';')[0]!
  const text = await res.text()
  let data: any = text
  try {
    data = JSON.parse(text)
  } catch {}
  return { status: res.status, data }
}

const until = async (ok: () => boolean, ms = 15_000) => {
  for (const end = Date.now() + ms; Date.now() < end && !ok(); ) await Bun.sleep(100)
  return ok()
}

async function install(id: string, file: string) {
  const form = new FormData()
  form.append('file', new File([await Bun.file(`${dir}/${file}`).arrayBuffer()], file, { type: 'application/zip' }))
  const up = await api('POST', '/admin/plugins', form)
  say([200, 201, 409].includes(up.status), `${id} installs from its package`, up)
  return api('POST', `/admin/plugins/${id}/enable`, {})
}

const only = (process.argv[2] ?? 'plugins,console,mail').split(',')
const login = await api('POST', '/auth/login', { login: 'admin', password: PASSWORD })
say(login.status === 200, 'admin signs in over HTTPS', login)
const server = (await api('GET', '/servers')).data?.[0]

if (only.includes('no-sandbox')) {
  const notes = await install('acme.player-notes', 'player-notes.imp')
  say(notes.status === 503 && notes.data.error.code === 'sandbox_unavailable', 'without a sandbox the plugin refuses to run', notes)
}

if (only.includes('plugins')) {
  const notes = await install('acme.player-notes', 'player-notes.imp')
  say(notes.data?.runtime?.state === 'running' && notes.data.runtime.isolation === 'sandbox', 'player-notes runs sandboxed', notes)
  if (server) {
    const made = await api('POST', '/plugins/acme.player-notes/notes', { server: server.id, player: 'Steve', body: 'from the lab' })
    say(made.status === 201, 'player-notes writes a note through its server code', made)
    const list = await api('GET', `/plugins/acme.player-notes/notes?server=${server.id}`)
    say(list.data?.some?.((n: { body: string }) => n.body === 'from the lab'), 'player-notes reads it back', list)
  }
  const probe = await install('lab.sandbox-probe', 'sandbox-probe.imp')
  say(probe.data?.runtime?.isolation === 'sandbox', 'the hostile probe runs sandboxed', probe)
  const r = await api('GET', '/plugins/lab.sandbox-probe/probe?canary=player-notes')
  for (const [name, c] of Object.entries((r.data?.checks ?? {}) as Record<string, { safe: boolean; detail: unknown }>)) say(c.safe, `probe: ${name}`, c.detail)
  say(r.data?.safe === true, 'the probe found no way out', r.status === 200 ? undefined : r)
  for (const url of ['http://postgres:5432/', 'http://10.0.2.2:8000/', 'http://169.254.169.254/', 'https://www.iana.org/']) {
    const f = await api('GET', `/plugins/lab.sandbox-probe/fetch?url=${encodeURIComponent(url)}`)
    say(typeof f.data?.refused === 'string', `ctx.fetch refuses ${url}`, f)
  }
  const ok = await api('GET', `/plugins/lab.sandbox-probe/fetch?url=${encodeURIComponent('https://example.com/')}`)
  say(ok.data?.status === 200, 'ctx.fetch reaches the host in its manifest', ok)
}

if (only.includes('sandbox-down')) {
  const r = await api('GET', `/plugins/acme.player-notes/notes?server=${server.id}`)
  say(r.status === 503, 'with the plugin container stopped, plugin code does not run', r)
}

if (only.includes('sandbox-back')) {
  let r = await api('GET', `/plugins/acme.player-notes/notes?server=${server.id}`)
  for (let i = 0; i < 30 && r.status !== 200; i++) {
    await Bun.sleep(2000)
    r = await api('GET', `/plugins/acme.player-notes/notes?server=${server.id}`)
  }
  say(r.status === 200 && r.data.length > 0, 'the plugin comes back with its notes', r)
}

if (only.includes('console')) {
  const t = await api('GET', `/servers/${server.id}/ws-token`)
  const url = String(t.data?.url)
  say(url.startsWith(`${BASE.replace(/^http/, 'ws')}/api/relay/console?token=`), 'the console link points at the panel', url.replace(/token=.*/, 'token=...'))
  const lines: string[] = []
  const ws = new WebSocket(url)
  let state = 'connecting'
  ws.onopen = () => {
    state = 'open'
    ws.send(JSON.stringify({ event: 'send command', args: ['echo over-the-$((40 + 2))-relay'] }))
  }
  ws.onclose = (e) => (state = `closed ${e.code}`)
  ws.onmessage = (e) => void lines.push(String(e.data))
  say(await until(() => state === 'open'), 'the console opens over wss', state)
  say(await until(() => lines.some((l) => l.includes('console output') && l.includes('over-the-42-relay'))), 'a command runs and its output comes back', lines.slice(0, 5))
  const again = new WebSocket(url)
  let reused = false
  again.onopen = () => (reused = true)
  await Bun.sleep(1500)
  say(!reused, 'the same console link does not work twice')
  ws.close()

  const data = crypto.getRandomValues(new Uint8Array(5 * 1024 * 1024)).map((b) => b)
  const big = new Uint8Array(200 * 1024 * 1024)
  for (let i = 0; i < 40; i++) big.set(data, i * data.length)
  const up = await api('POST', `/servers/${server.id}/files/upload-url`, { directory: '/' })
  const form = new FormData()
  form.append('files', new File([big], 'relay.bin'))
  const put = await fetch(up.data.url, { method: 'POST', body: form })
  say(put.status === 200 && up.data.url.startsWith(BASE), 'a 200 MB upload goes through the panel', [put.status, await put.text()])
  const down = await api('GET', `/servers/${server.id}/files/download-url?file=/relay.bin`)
  const res = await fetch(down.data.url)
  const got = new Uint8Array(await res.arrayBuffer())
  say(Bun.hash(got) === Bun.hash(big) && String(res.headers.get('content-disposition')).startsWith('attachment'), 'the same bytes download through the panel', [res.status, got.length])
}

if (only.includes('mail') || only.includes('mail-untrusted')) {
  const save = await api('PUT', '/admin/settings', { mail: { provider: 'smtp', host: 'mail.lab.test', port: Number(process.env.SMTP_PORT ?? 2525), secure: process.env.SMTP_MODE ?? 'starttls', user: 'panel@lab.test', password: 'lab mail password', from: 'Lab Panel <panel@lab.test>', replyTo: 'help@lab.test' } })
  say(save.status === 200, 'SMTP settings save', save)
  const sent = await api('POST', '/admin/settings/mail/test', { to: 'owner@lab.test' })
  if (only.includes('mail-untrusted')) say(sent.status === 502 && sent.data.error.message.includes('certificate'), 'a mail server with an unknown certificate is refused', sent)
  else say(sent.status === 200 && sent.data.sent, `send test works over ${process.env.SMTP_MODE ?? 'starttls'}`, sent)
}

process.exit(failed ? 1 : 0)
