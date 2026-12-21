import script from '../installer/install.sh'
const version = (script.match(/^INSTALLER_VERSION=(\S+)$/m) || [])[1] || 'unknown'

const cli = /^(curl|wget|fetch|libfetch|httpie|aria2|powershell|go-http-client|python-requests|python-urllib)/i

export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    if (url.protocol === 'http:') {
      url.protocol = 'https:'
      return Response.redirect(url.href, 301)
    }
    const ua = request.headers.get('user-agent') || ''
    const html = (request.headers.get('accept') || '').includes('text/html')
    if (url.pathname === '/install.sh' || (url.pathname === '/' && (cli.test(ua) || !html) && !/mozilla/i.test(ua))) {
      return new Response(request.method === 'HEAD' ? null : script, {
        headers: { 'content-type': 'text/x-shellscript; charset=utf-8', 'cache-control': 'no-store', 'x-imperium-installer': version, 'x-content-type-options': 'nosniff' },
      })
    }
    return env.ASSETS.fetch(request)
  },
}
