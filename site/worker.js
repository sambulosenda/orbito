// orbitostudio.app's Worker. The site is static files; this runs only for the videos and the disk
// images (run_worker_first in wrangler.jsonc). Static assets answer a Range request with the whole
// file and a 200. Safari's video player needs the bytes it asked for (a 206) to play and seek, and
// a stopped download needs them to resume, so for these files the Worker answers Range itself.
// _headers isn't applied to what a Worker returns, so the disk images' headers are set here too.

const DISK_IMAGE = /^\/(?:Orbito\.dmg|releases\/[^/]+\.dmg)$/;

export default {
  async fetch(request, env) {
    const head = request.method === 'HEAD';
    if (request.method !== 'GET' && !head) return env.ASSETS.fetch(request);
    const url = new URL(request.url);

    // The whole file, unencoded, so the bytes counted are the bytes on disk.
    const ask = new Headers(request.headers);
    ask.delete('Range');
    ask.delete('If-Range');
    ask.delete('Accept-Encoding');
    const whole = await env.ASSETS.fetch(new Request(url, { method: 'GET', headers: ask }));

    const headers = new Headers(whole.headers);
    if (whole.ok) headers.set('Accept-Ranges', 'bytes');
    // Videos and pictures keep their names when they change, so an hour, not a year: a repeat visit
    // doesn't ask again for each one, and a new version still shows the same day.
    if (whole.ok && url.pathname.startsWith('/media/')) headers.set('Cache-Control', 'public, max-age=3600');
    if (DISK_IMAGE.test(url.pathname)) {
      headers.set('Content-Disposition', `attachment; filename="${url.pathname.split('/').pop()}"`);
      headers.set('Cache-Control', url.pathname === '/Orbito.dmg' ? 'public, max-age=300' : 'public, max-age=31536000, immutable');
    }

    // A part only for one plain range of an unencoded file, and (with If-Range) only if the file is
    // still the one the client holds the rest of.
    const range = request.headers.get('Range');
    const since = request.headers.get('If-Range');
    const wantsPart = range && whole.status === 200 && !whole.headers.has('Content-Encoding')
      && (!since || since === whole.headers.get('ETag') || since === whole.headers.get('Last-Modified'));
    if (!wantsPart) {
      if (head) { whole.body?.cancel(); return new Response(null, { status: whole.status, headers }); }
      return new Response(whole.body, { status: whole.status, statusText: whole.statusText, headers });
    }

    // The asset's response carries no Content-Length, so the file is read to learn its size. The
    // videos are a few MB; a disk image is read whole only when a download resumes.
    const file = await whole.arrayBuffer();
    const size = file.byteLength;
    const part = bytes(range, size);
    if (part === 'unsatisfiable') {
      return new Response(null, { status: 416, headers: { 'Content-Range': `bytes */${size}`, 'Accept-Ranges': 'bytes' } });
    }
    if (!part) return new Response(head ? null : file, { status: 200, headers });

    const [start, end] = part;
    headers.set('Content-Range', `bytes ${start}-${end}/${size}`);
    headers.set('Content-Length', String(end - start + 1));
    return new Response(head ? null : file.slice(start, end + 1), { status: 206, headers });
  },
};

// One range ("bytes=a-b", "bytes=a-" or "bytes=-n") as [first, last] byte, clipped to the file;
// 'unsatisfiable' for a range wholly past the end; null for anything else, which gets the whole file.
function bytes(header, size) {
  const m = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!m || (m[1] === '' && m[2] === '')) return null;
  if (m[1] === '') {
    const n = Number(m[2]);
    return n === 0 ? 'unsatisfiable' : [Math.max(0, size - n), size - 1];
  }
  const start = Number(m[1]);
  const end = m[2] === '' ? size - 1 : Math.min(Number(m[2]), size - 1);
  return start >= size || start > end ? 'unsatisfiable' : [start, end];
}
