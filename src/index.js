const script = `#!/bin/sh
set -eu
if [ -t 1 ]; then b=$(printf '\\033[1m'); a=$(printf '\\033[38;5;69m'); d=$(printf '\\033[2m'); r=$(printf '\\033[0m'); else b=''; a=''; d=''; r=''; fi
printf '\\n'
printf '  %sImperium%s\\n' "$b" "$r"
printf '  The game server panel for every game.\\n\\n'
printf '  The one-line installer is not out yet. It is on the way.\\n\\n'
printf '  Until then:\\n'
printf '    %sCode%s      https://github.com/imperiumhq/panel\\n' "$a" "$r"
printf '    %sDiscord%s   https://discord.gg/T5n38kwYDq\\n' "$a" "$r"
printf '    %sUpdates%s   https://x.com/ImperiumPanel\\n' "$a" "$r"
printf '    %sWebsite%s   https://imperiumpanel.com\\n\\n' "$a" "$r"
printf '  %sNothing was installed or changed on this machine.%s\\n\\n' "$d" "$r"
exit 0
`

const cli = /^(curl|wget|fetch|libfetch|httpie|aria2|powershell|go-http-client|python-requests|python-urllib)/i

export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    const ua = request.headers.get('user-agent') || ''
    const html = (request.headers.get('accept') || '').includes('text/html')
    if (url.pathname === '/install.sh' || (url.pathname === '/' && (cli.test(ua) || !html) && !/mozilla/i.test(ua))) {
      return new Response(request.method === 'HEAD' ? null : script, {
        headers: { 'content-type': 'text/x-shellscript; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' },
      })
    }
    return env.ASSETS.fetch(request)
  },
}
