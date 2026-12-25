// bezelcut.com's Worker. The site is static files; this runs only for the videos, the disk images
// and the built scripts and styles (run_worker_first in wrangler.jsonc). Static assets answer a Range request with the whole
// file and a 200. Safari's video player needs the bytes it asked for (a 206) to play and seek, and
// a stopped download needs them to resume, so for these files the Worker answers Range itself.
// _headers isn't applied to what a Worker returns, so security and disk image headers are set here too.
//
// The disk images themselves are kept in an R2 bucket (the DOWNLOADS binding), at the addresses
// they always had: a static file may be 25 MiB at most, and the app with its 3D models is past
// that. scripts/deploy-site.sh puts them there. One the bucket doesn't hold is still looked for
// among the static files.

const DISK_IMAGE = /^\/(?:Bezelcut\.dmg|releases\/[^/]+\.dmg)$/;
// The photoreal rooms the app downloads the first time a desk needs one, from the bucket too. A
// version's files never change (stagebake/list_rooms.py).
const ROOM = /^\/rooms\/\d+\/[a-z]+-[a-z]+\/[a-z0-9_]+\.(?:jpg|hdr|bin)$/;

export default {
  async fetch(request, env) {
    const head = request.method === 'HEAD';
    if (request.method !== 'GET' && !head) return env.ASSETS.fetch(request);
    const url = new URL(request.url);
    // Scripts and styles have a hash in their name, so they are kept for a year, but only once they
    // are there. For a few seconds after a deploy a new one can be "not found", and _headers would
    // have browsers keep that for a year too, leaving the page without its script.
    if (url.pathname.startsWith('/assets/')) {
      const file = await env.ASSETS.fetch(request);
      const headers = new Headers(file.headers);
      headers.set('Cache-Control', file.status < 400 ? 'public, max-age=31536000, immutable' : 'no-store');
      headers.set('X-Content-Type-Options', 'nosniff');
      return new Response(file.body, { status: file.status, statusText: file.statusText, headers });
    }
    if (env.DOWNLOADS && (DISK_IMAGE.test(url.pathname) || ROOM.test(url.pathname))) {
      const stored = await diskImage(request, env.DOWNLOADS, url.pathname.slice(1), head);
      if (stored) return stored;
    }
    const range = request.headers.get('Range');

    // The whole file, unencoded, so the bytes counted are the bytes on disk.
    const ask = new Headers(request.headers);
    ask.delete('Range');
    ask.delete('If-Range');
    ask.delete('Accept-Encoding');
    const whole = await env.ASSETS.fetch(new Request(url, { method: head && !range ? 'HEAD' : 'GET', headers: ask }));

    const headers = new Headers(whole.headers);
    headers.set('Strict-Transport-Security', 'max-age=31536000; includeSubDomains; preload');
    headers.set('X-Content-Type-Options', 'nosniff');
    headers.set('Referrer-Policy', 'strict-origin-when-cross-origin');
    if (whole.ok) headers.set('Accept-Ranges', 'bytes');
    if (whole.status >= 400) headers.set('Cache-Control', 'no-store');
    // Videos and pictures keep their names when they change, so an hour, not a year: a repeat visit
    // doesn't ask again for each one, and a new version still shows the same day.
    if (whole.ok && url.pathname.startsWith('/media/')) {
      headers.set('Cache-Control', 'public, max-age=3600, stale-while-revalidate=86400');
    }
    // Only for a disk image that is there: a "not found" kept for a year would outlast the upload.
    if (whole.ok && DISK_IMAGE.test(url.pathname)) {
      headers.set('Content-Disposition', `attachment; filename="${url.pathname.split('/').pop()}"`);
      headers.set('Cache-Control', url.pathname === '/Bezelcut.dmg' ? 'public, max-age=300' : 'public, max-age=31536000, immutable');
    }

    // A part only for one plain range of an unencoded file, and (with If-Range) only if the file is
    // still the one the client holds the rest of.
    const since = request.headers.get('If-Range');
    const wantsPart = range && whole.status === 200 && !whole.headers.has('Content-Encoding')
      && (!since || since === whole.headers.get('ETag') || since === whole.headers.get('Last-Modified'));
    if (!wantsPart) {
      if (head) { whole.body?.cancel(); return new Response(null, { status: whole.status, headers }); }
      return new Response(whole.body, { status: whole.status, statusText: whole.statusText, headers });
    }

    // Stream-slice without buffering when ASSETS provides Content-Length.
    const lengthHeader = whole.headers.get('Content-Length');
    const knownSize = lengthHeader && /^\d+$/.test(lengthHeader) ? Number(lengthHeader) : null;
    if (knownSize !== null && whole.body) {
      const part = bytes(range, knownSize);
      if (part === 'unsatisfiable') {
        whole.body.cancel();
        return new Response(null, {
          status: 416,
          headers: { 'Content-Range': `bytes */${knownSize}`, 'Accept-Ranges': 'bytes', 'X-Content-Type-Options': 'nosniff' },
        });
      }
      if (!part) {
        if (head) { whole.body.cancel(); return new Response(null, { status: 200, headers }); }
        return new Response(whole.body, { status: 200, headers });
      }
      const [start, end] = part;
      headers.set('Content-Range', `bytes ${start}-${end}/${knownSize}`);
      headers.set('Content-Length', String(end - start + 1));
      if (head) { whole.body.cancel(); return new Response(null, { status: 206, headers }); }
      return new Response(sliceStream(whole.body, start, end), { status: 206, headers });
    }

    // Fallback when ASSETS omits Content-Length: read once and serve a zero-copy Uint8Array view
    // instead of duplicating the buffer with ArrayBuffer.prototype.slice.
    const file = await whole.arrayBuffer();
    const size = file.byteLength;
    const part = bytes(range, size);
    if (part === 'unsatisfiable') {
      return new Response(null, {
        status: 416,
        headers: { 'Content-Range': `bytes */${size}`, 'Accept-Ranges': 'bytes', 'X-Content-Type-Options': 'nosniff' },
      });
    }
    if (!part) return new Response(head ? null : file, { status: 200, headers });

    const [start, end] = part;
    headers.set('Content-Range', `bytes ${start}-${end}/${size}`);
    headers.set('Content-Length', String(end - start + 1));
    return new Response(head ? null : new Uint8Array(file, start, end - start + 1), { status: 206, headers });
  },
};

// A disk image from the bucket: whole, or the part a Range asks for (a stopped download resumes),
// with the headers the static files gave it. null if the bucket doesn't hold it.
async function diskImage(request, bucket, key, head) {
  // The latest release is put under the same name each time: should it change between being
  // looked up and being read, look it up again.
  for (let attempt = 0; attempt < 2; attempt++) {
    const about = await bucket.head(key);
    if (!about) return null;
    const size = about.size;
    const modified = about.uploaded.toUTCString();
    const headers = new Headers({
      'Content-Type': 'application/octet-stream',
      'Content-Length': String(size),
      'Content-Disposition': `attachment; filename="${key.split('/').pop()}"`,
      'Cache-Control': key === 'Bezelcut.dmg' ? 'public, max-age=300' : 'public, max-age=31536000, immutable',
      'ETag': about.httpEtag,
      'Last-Modified': modified,
      'Accept-Ranges': 'bytes',
      'Strict-Transport-Security': 'max-age=31536000; includeSubDomains; preload',
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'X-Store': 'r2',
    });

    const held = request.headers.get('If-None-Match');
    if (held && (held.trim() === '*' || held.split(',').some((tag) => tag.trim().replace(/^W\//, '') === about.httpEtag))) {
      headers.delete('Content-Length');
      return new Response(null, { status: 304, headers });
    }

    // A part only if (with If-Range) the file is still the one the client holds the rest of.
    const range = request.headers.get('Range');
    const since = request.headers.get('If-Range');
    const part = range && (!since || since === about.httpEtag || since === modified) ? bytes(range, size) : null;
    if (part === 'unsatisfiable') {
      return new Response(null, {
        status: 416,
        headers: { 'Content-Range': `bytes */${size}`, 'Accept-Ranges': 'bytes', 'X-Content-Type-Options': 'nosniff' },
      });
    }
    if (part) {
      headers.set('Content-Range', `bytes ${part[0]}-${part[1]}/${size}`);
      headers.set('Content-Length', String(part[1] - part[0] + 1));
    }
    const status = part ? 206 : 200;
    if (head) return new Response(null, { status, headers });

    const object = await bucket.get(key, {
      onlyIf: { etagMatches: about.etag },
      ...(part ? { range: { offset: part[0], length: part[1] - part[0] + 1 } } : {}),
    });
    if (!object) return null;
    if (object.body) return new Response(object.body, { status, headers });
  }
  return new Response('The download changed while it was being read. Try again.', { status: 503, headers: { 'Retry-After': '1' } });
}

function sliceStream(body, start, end) {
  const reader = body.getReader();
  let offset = 0;
  return new ReadableStream({
    async pull(controller) {
      while (true) {
        const { done, value } = await reader.read();
        if (done) {
          controller.close();
          return;
        }
        const chunkStart = offset;
        const chunkEnd = offset + value.byteLength - 1;
        offset += value.byteLength;
        if (chunkEnd < start) continue;
        const from = Math.max(0, start - chunkStart);
        const to = Math.min(value.byteLength, end - chunkStart + 1);
        if (to > from) controller.enqueue(value.subarray(from, to));
        if (chunkEnd >= end) {
          await reader.cancel();
          controller.close();
          return;
        }
        return;
      }
    },
    cancel(reason) {
      return reader.cancel(reason);
    },
  });
}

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
