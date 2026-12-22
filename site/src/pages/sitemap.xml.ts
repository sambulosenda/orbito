import type { APIRoute } from 'astro';
import { SITE } from '../data/site';

const ROUTES = [
  { path: '/', lastmod: '2026-12-21' },
  { path: '/app-store-preview-video', lastmod: '2026-12-21' },
  { path: '/iphone-duo-app-preview', lastmod: '2026-12-21' },
  { path: '/tools/app-store-preview-checker', lastmod: '2026-12-21' },
  { path: '/ios-simulator-demo-video', lastmod: '2026-12-18' },
  { path: '/mcp-video-agent', lastmod: '2026-12-18' },
  { path: '/vs/rotato', lastmod: '2026-12-18' },
  { path: '/vs/matte', lastmod: '2026-12-21' },
  { path: '/start', lastmod: '2026-12-18' },
  { path: '/whats-new', lastmod: '2026-12-18' },
  { path: '/support', lastmod: '2026-12-18' },
  { path: '/privacy', lastmod: '2026-12-18' },
];

export const GET: APIRoute = () => {
  const urls = ROUTES.map(
    (r) =>
      `  <url>\n    <loc>${r.path === '/' ? `${SITE.url}/` : `${SITE.url}${r.path}`}</loc>\n    <lastmod>${r.lastmod}</lastmod>\n  </url>`,
  ).join('\n');

  const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`;

  return new Response(xml, {
    headers: { 'Content-Type': 'application/xml; charset=utf-8' },
  });
};
