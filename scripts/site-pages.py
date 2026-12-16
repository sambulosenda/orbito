#!/usr/bin/env python3
"""Writes site/privacy.html, support.html, whats-new.html and start.html from docs/site/*.md, in the landing page's style.
Run by scripts/deploy-site.sh, so the pages on bezelcut.com follow the Markdown."""
import html
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
PAGES = {
    "privacy": ("Privacy Policy — 100% Local on Mac | Bezelcut", "Privacy Policy", "WebPage"),
    "support": ("Support, FAQ & Licence Help | Bezelcut", "Support", "ContactPage"),
    "whats-new": ("What's New & Release Notes | Bezelcut", "What's new", "WebPage"),
    "start": ("Getting Started with Bezelcut on Mac | Bezelcut", "Getting started", "WebPage"),
}
# For search results: what the page is, in a sentence.
DESCRIPTIONS = {
    "privacy": "Bezelcut collects no personal data: no account, no analytics, and your recordings stay on your Mac. "
               "What the licence and update checks send, and to whom.",
    "support": "Getting started with Bezelcut on Mac, answers to common questions on recording, projects and licences, and how to reach support.",
    "whats-new": "Release notes for Bezelcut on Mac: 3D studio desks, Studio Display, moving backgrounds, Make Videos of My App, realistic devices and 33 MCP tools.",
    "start": "Install Bezelcut on Mac and make your first app demo video: open Bezelcut.dmg, record or drop in footage, style and export.",
}
# The download buttons on the site lead to /start?dl: the page starts the download, then shows what to do next.
SCRIPTS = {
    # With ?dl the download starts and the first line says so; a phone or tablet is told to use a Mac.
    "start": """<script>
addEventListener('load', () => {
  const lead = document.querySelector('main p');
  const handheld = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));
  if (handheld) { lead.textContent = 'Bezelcut is a Mac app. Open this page on your Mac to download it, then follow the steps below.'; return; }
  if (!new URLSearchParams(location.search).has('dl')) return;
  lead.innerHTML = 'Bezelcut is downloading. If nothing happened, <a href="/Bezelcut.dmg">download it again</a>.';
  const a = document.createElement('a'); a.href = '/Bezelcut.dmg'; a.download = ''; document.body.append(a); a.click(); a.remove();
});
</script>
""",
}


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"\[(.+?)\]\((\S+?)\)", r'<a href="\2">\1</a>', text)
    return re.sub(r"([\w.+-]+@[\w-]+\.[\w.]+)", r'<a href="mailto:\1">\1</a>', text)


def body(markdown):
    out, open_list = [], None
    for line in markdown.splitlines():
        heading = re.match(r"^(#+) (.*)", line)
        bullet = re.match(r"^- (.*)", line)
        numbered = re.match(r"^\d+\. (.*)", line)
        kind = "ul" if bullet else "ol" if numbered else None
        if open_list and open_list != kind:
            out.append(f"</{open_list}>")
            open_list = None
        if heading:
            level = len(heading.group(1))
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
        elif kind:
            if not open_list:
                out.append(f"<{kind}>")
                open_list = kind
            out.append(f"<li>{inline((bullet or numbered).group(1))}</li>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
    if open_list:
        out.append(f"</{open_list}>")
    return "\n".join(out)


for name, (full_title, crumb_name, page_type) in PAGES.items():
    content = body((ROOT / "docs/site" / f"{name}.md").read_text())
    desc = html.escape(DESCRIPTIONS[name])
    page_title = html.escape(full_title)
    page_url = f"https://bezelcut.com/{name}"
    schema_data = {
        "@context": "https://schema.org",
        "@graph": [
            {
                "@type": "BreadcrumbList",
                "itemListElement": [
                    {"@type": "ListItem", "position": 1, "name": "Bezelcut", "item": "https://bezelcut.com/"},
                    {"@type": "ListItem", "position": 2, "name": crumb_name, "item": page_url},
                ],
            },
            {
                "@type": page_type,
                "@id": f"{page_url}#webpage",
                "url": page_url,
                "name": full_title,
                "description": DESCRIPTIONS[name],
                "isPartOf": {"@id": "https://bezelcut.com/#website"},
                "about": {"@id": "https://bezelcut.com/#app"},
            },
        ],
    }
    schema_json = f'<script type="application/ld+json">\n{json.dumps(schema_data, indent=2)}\n</script>\n'
    nav_items = [
        ("/#features", "Features"),
        ("/#price", "Pricing"),
        ("/whats-new", "What's new"),
        ("/support", "Support"),
    ]
    cur_path = f"/{name}"
    desktop_nav = "".join(
        f'<a href="{href}"{" aria-current=\"page\"" if href == cur_path else ""}>{label}</a>'
        for href, label in nav_items
    )
    mobile_items = nav_items + [("/tools/app-store-preview-checker", "Preview Checker")]
    mobile_nav = "\n      ".join(
        f'<a href="{href}"{" aria-current=\"page\"" if href == cur_path else ""} data-menu-close>{label}</a>'
        for href, label in mobile_items
    )
    (ROOT / "site" / f"{name}.html").write_text(f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{page_title}</title>
<meta name="description" content="{desc}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Bezelcut">
<meta property="og:url" content="{page_url}">
<meta property="og:title" content="{page_title}">
<meta property="og:description" content="{desc}">
<meta property="og:image" content="https://bezelcut.com/media/og.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="{page_title}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{page_title}">
<meta name="twitter:description" content="{desc}">
<meta name="twitter:image" content="https://bezelcut.com/media/og.jpg">
<meta name="twitter:image:alt" content="{page_title}">
<link rel="canonical" href="{page_url}">
<link rel="icon" href="/favicon.png">
<link rel="preload" href="/fonts/instrument-sans.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/fonts/dm-sans.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/styles.css">
<meta name="color-scheme" content="light">
<meta name="theme-color" content="#FFFFFF">
{schema_json}{SCRIPTS.get(name, "")}</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<div class="mobile-menu" id="mobileMenu" role="dialog" aria-modal="true" aria-label="Site navigation" hidden>
  <div class="mobile-menu-panel">
    <div class="mobile-menu-head">
      <a class="brand brand-ink" href="/" data-menu-close>
        <img src="/media/icon-60.webp" width="28" height="28" alt="">
        <span>Bezelcut</span>
      </a>
      <button class="menu-close" type="button" data-menu-close aria-label="Close menu">
        <svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><path d="M5 5l10 10M15 5L5 15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>
      </button>
    </div>
    <nav class="mobile-menu-links" aria-label="Mobile navigation">
      {mobile_nav}
    </nav>
    <div class="mobile-menu-actions">
      <a class="btn-primary btn-card" href="/start?dl" data-get data-menu-close>Download for Mac</a>
    </div>
  </div>
</div>
<header class="top">
  <div class="wrap">
    <a class="brand" href="/" aria-label="Bezelcut, home"><img src="/media/icon-60.webp" width="30" height="30" alt="">Bezelcut</a>
    <nav aria-label="Site">{desktop_nav}</nav>
    <div class="end">
      <a class="btn primary sm" href="/start?dl" data-get data-away="Send to Mac">Download</a>
      <button class="menu-btn menu-btn-ink" type="button" data-menu-toggle aria-label="Open menu" aria-expanded="false" aria-controls="mobileMenu">
        <svg width="20" height="20" viewBox="0 0 20 20" aria-hidden="true"><path d="M3 6h14M3 10h14M3 14h14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"/></svg>
      </button>
    </div>
  </div>
</header>
<main class="wrap doc" id="main">
{content}
</main>
<footer class="foot">
  <div class="wrap base">
    <span>© 2026 Bezelcut · <a href="/whats-new">What's new</a> · <a href="/support">Support</a> · <a href="/privacy">Privacy</a> · <a href="/tools/app-store-preview-checker">Preview checker</a> · <a href="/app-store-preview-video">App Store previews</a> · <a href="/ios-simulator-demo-video">iOS Simulator</a> · <a href="/mcp-video-agent">MCP agent</a> · <a href="/vs/rotato">vs Rotato</a> · <a href="/vs/matte">vs Matte</a></span>
  </div>
</footer>
<script src="/main.js" defer></script>
</body>
</html>
""")
