// orbitostudio.app, www.orbitostudio.app and www.bezelcut.com: a permanent redirect to the same
// path and query on bezelcut.com. Copies of the app from before the rename read their update feed
// at orbitostudio.app/appcast.xml; Sparkle follows the redirect to bezelcut.com/appcast.xml.

const TARGET = 'https://bezelcut.com';

// Addresses that changed with the rename, not just the host.
const MOVED = {
  '/Orbito.dmg': '/Bezelcut.dmg',
  '/alternatives/rotato': '/vs/rotato',
  '/alternatives/matte': '/vs/matte',
};

export default {
  fetch(request) {
    const url = new URL(request.url);
    let path = url.pathname.replace(/\/+$/, '') || '/';
    path = MOVED[path] ?? path;
    return new Response(null, {
      status: 301,
      headers: {
        Location: TARGET + path + url.search,
        'Cache-Control': 'public, max-age=86400',
      },
    });
  },
};
