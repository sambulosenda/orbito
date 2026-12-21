export const SITE = {
  name: 'Bezelcut',
  alternateName: ['Bezelcut app', 'Bezelcut for Mac', 'Orbito'],
  url: 'https://bezelcut.com',
  version: '1.8.1',
  price: 49,
  priceCurrency: 'USD',
  email: 'sambulosendas@gmail.com',
  downloadUrl: 'https://bezelcut.com/Bezelcut.dmg',
  ogImage: 'https://bezelcut.com/media/og.jpg',
  polarCheckoutUrl: 'https://buy.polar.sh/polar_cl_MVBE1tMIeI9XySDZPBKv6Hy4R3SfPT4Sk79HG40VYNa',
  polarPortalUrl: 'https://polar.sh/screencraft/portal',
  productHuntUrl: 'https://www.producthunt.com/products/bezelcut',
  linkedInUrl: 'https://www.linkedin.com/company/bezelcut/',
  productHuntCode: 'PRODUCTHUNT',
  productHuntEndsAt: '2026-12-25T08:00:00Z',
  copyrightYear: 2026,
} as const;

/** Profiles that are the same entity as the site, for search engines (schema.org sameAs). */
export const SAME_AS = [SITE.productHuntUrl, SITE.linkedInUrl];

export const NAV_LINKS = [
  { href: '/#features', homeHref: '#features', label: 'Features' },
  { href: '/#price', homeHref: '#price', label: 'Pricing' },
  { href: '/whats-new', homeHref: '/whats-new', label: "What's new" },
  { href: '/support', homeHref: '/support', label: 'Support' },
] as const;

export const HOME_MOBILE_LINKS = [
  { href: '#features', label: 'Features' },
  { href: '#templates', label: 'Templates' },
  { href: '#shapes', label: 'Export shapes' },
  { href: '#devices', label: 'Devices' },
  { href: '#price', label: 'Pricing' },
  { href: '/whats-new', label: "What's new" },
  { href: '/support', label: 'Support' },
  { href: '/tools/app-store-preview-checker', label: 'Preview Checker' },
] as const;

export const SUBPAGE_MOBILE_LINKS = [
  { href: '/#features', label: 'Features' },
  { href: '/#price', label: 'Pricing' },
  { href: '/whats-new', label: "What's new" },
  { href: '/support', label: 'Support' },
  { href: '/tools/app-store-preview-checker', label: 'Preview Checker' },
] as const;

export const FOOTER_LINKS = [
  { href: '/whats-new', label: "What's new" },
  { href: '/support', label: 'Support' },
  { href: '/privacy', label: 'Privacy' },
  { href: SITE.polarPortalUrl, label: 'Manage licence' },
] as const;

export const FOOTER_GUIDES = [
  { href: '/app-store-preview-video', label: 'App Store previews' },
  { href: '/iphone-duo-app-preview', label: 'iPhone Duo previews' },
  { href: '/tools/app-store-preview-checker', label: 'Preview checker' },
  { href: '/ios-simulator-demo-video', label: 'iOS Simulator' },
  { href: '/mcp-video-agent', label: 'MCP agent' },
  { href: '/vs/rotato', label: 'vs Rotato' },
  { href: '/vs/matte', label: 'vs Matte' },
] as const;

export const MCP_INSTALL_CMD =
  'claude mcp add bezelcut -- "/Applications/Bezelcut.app/Contents/MacOS/bezelcut-mcp"';

export const MCP_TOOLS = [
  { name: 'bezelcut_guide', desc: "Returns Bezelcut's built-in directing, template, lighting and pacing guide for the agent." },
  { name: 'bezelcut_status', desc: 'Checks whether Bezelcut is running and reports open windows and state.' },
  { name: 'open_project', desc: 'Opens an existing project or starts a new one from a recording in the Mac window.' },
  { name: 'describe_project', desc: "Reads the open project's devices, timeline, titles, camera moves, accent colour and style." },
  { name: 'undo', desc: 'Steps back any agent edit in one Undo inside Bezelcut.' },
  { name: 'user_context', desc: 'Reads what you have selected, the playhead, timeline range and inspector tab in an open window.' },
  { name: 'navigate', desc: 'Moves the playhead, selects items by id and scrolls the timeline to show what changed.' },
  { name: 'progress', desc: "Shows a short status line in Bezelcut's toolbar while the agent plans or analyses work." },
  { name: 'edit_title', desc: 'Adds, edits, positions or removes animated headlines and body text.' },
  { name: 'edit_callout', desc: 'Adds or updates tap callouts timed to specific gestures.' },
  { name: 'edit_camera', desc: 'Adds or edits camera orbits, push-ins, sweeps, tap zooms and focal framing.' },
  { name: 'set_style', desc: 'Configures templates (including 7 3D studio desks), lighting moods, backgrounds, grain, vignette, lens blur and face cam.' },
  { name: 'edit_timeline', desc: 'Trims, cuts, speeds up, freezes or slips clips on any device track.' },
  { name: 'edit_devices', desc: 'Adds companion devices, selects hardware models (iPhone, Duo, Pixel, Galaxy, MacBook, Watch, Studio Display) and finishes.' },
  { name: 'edit_recording', desc: 'Crops, rotates, blurs private areas and adds or edits touch ripples on the source recording.' },
  { name: 'edit_audio', desc: 'Adds music or voice-over, adjusts levels, enables ducking and snaps cuts to the beat.' },
  { name: 'edit_captions', desc: 'Adds, styles or edits timed on-device caption tracks.' },
  { name: 'apply_board', desc: 'Applies a complete storyboard of cuts, camera moves and titles in one step.' },
  { name: 'make_video', desc: 'Builds an entire polished demo video from a recording and high-level brief.' },
  { name: 'polish_project', desc: 'Runs Polish Whole Video to trim pauses, aim zooms and fix title/edge overlaps.' },
  { name: 'export_project', desc: 'Exports the open project in one or more shapes (16:9, 9:16, 4:5, 1:1, App Store, GIF, ProRes 4444).' },
  { name: 'save_project', desc: 'Saves the project bundle with its embedded media to disk.' },
  { name: 'inspect_media', desc: 'Reads dimensions, frame rate, codec, duration, and audio tracks of any recording or image.' },
  { name: 'list_presets', desc: 'Lists all 16 templates, 39 spring motions, lighting looks, desks and export aspect ratios.' },
  { name: 'list_simulators', desc: 'Finds running Xcode iOS Simulators available to record or inspect.' },
  { name: 'make_videos_for_app', desc: 'Plays your app on an Xcode Simulator, restores state and outputs a Reel, App Store preview and website clip in one call.' },
  { name: 'simulator_app', desc: 'Launches, inspects or resets an app on a running iOS Simulator.' },
  { name: 'record', desc: 'Starts and stops recording a Simulator or device with exact tap logging.' },
  { name: 'gesture', desc: 'Sends taps, swipes, typing and iPhone Duo fold poses while recording a Simulator.' },
  { name: 'analyze_recording', desc: 'Detects tap locations, long pauses, and private on-screen details automatically on-device.' },
  { name: 'generate_captions', desc: 'Transcribes speech locally on your Mac into timed caption tracks.' },
  { name: 'create_project', desc: 'Builds a full editable Bezelcut project headless with motions, titles, blurs, and camera moves.' },
  { name: 'open_in_bezelcut', desc: 'Opens the generated project directly in the Bezelcut Mac app for final tweaks.' },
  { name: 'review_project', desc: "Runs Bezelcut's own checks, including App Store Connect duration and resolution rules." },
  { name: 'render_frame', desc: 'Renders any exact timestamp as an image so the agent can visually verify framing and text.' },
  { name: 'render_contact_sheet', desc: 'Renders a multi-frame grid across the timeline for quick visual QA in one call.' },
  { name: 'render_demo', desc: 'Renders a standalone video directly in 16:9, 1:1, 4:5, 9:16, App Store sizes, GIF, or ProRes 4444.' },
] as const;

export const MCP_TOOL_COUNT = MCP_TOOLS.length;

export const STUDIO_TABS = [
  {
    label: 'Edit',
    img: '/media/ui-edit.webp',
    alt: "Bezelcut's timeline editor with camera keyframes, tap markers, clips and live 3D iPhone preview",
  },
  {
    label: '3D Stage',
    img: '/media/ui-scene.webp',
    alt: "Bezelcut's 3D Desk Stage picker with Concrete, Walnut, Oak, Obsidian, Golden Loft and Midnight studios",
  },
  {
    label: 'Style',
    img: '/media/ui-style.webp',
    alt: "Bezelcut's Style view with templates, device finish picker and auto-blur controls",
  },
  {
    label: 'Export',
    img: '/media/ui-export.webp',
    alt: "Bezelcut's Export screen batch-exporting YouTube 4K, Reels and App Store Preview together",
  },
] as const;

export interface TemplateItem {
  name: string;
  slug: string;
  desc: string;
  contain?: boolean;
}

export const DESK_TEMPLATES: readonly TemplateItem[] = [
  { name: 'Daylight Desk', slug: 'daylight-desk', desc: 'Pale oak against a plaster wall in morning light.' },
  { name: 'Obsidian Desk', slug: 'obsidian-desk', desc: 'Dark slate and black hardware under a warm pool of light.' },
  { name: 'Epic Concrete', slug: 'epic-concrete', desc: 'Concrete studio desk, cut between wide shots and close-ups.' },
  { name: 'Warm Desk', slug: 'warm-desk', desc: 'Walnut desk, felt mat and lamp, paired with a Studio Display.' },
  { name: 'Golden Loft', slug: 'golden-loft', desc: 'Smoked oak at golden hour, with blind shadows across the wall.' },
];

export const STUDIO_TEMPLATES: readonly TemplateItem[] = [
  { name: 'Headline', slug: 'headline', desc: 'The phone turned toward a headline beside it.' },
  { name: 'Midnight', slug: 'midnight', desc: 'A dark stage with a reflection on the floor.' },
  { name: 'Spotlight', slug: 'spotlight', desc: 'A low, hard light on the phone.' },
  { name: 'Launch', slug: 'launch', desc: "Opens and closes on your app's name." },
  { name: 'Showcase', slug: 'showcase', desc: "The phone centred in your app's colours, then a clean exit." },
  { name: 'Feature', slug: 'feature', desc: 'The phone on the left, with a headline beside it.' },
  { name: 'Vertical', slug: 'vertical', desc: 'A 9:16 layout for Reels, Shorts and TikTok.', contain: true },
];

export const EXPORT_SHAPES = [
  {
    ratio: '16:9',
    cssAspect: '16 / 9',
    ar: '1.7778',
    label: 'YouTube, web',
    src: '/media/v4/fmt-16x9.mp4',
    poster: '/media/v4/fmt-16x9.webp',
    width: 960,
    height: 540,
    ariaLabel: '16:9 widescreen video for YouTube and your website',
  },
  {
    ratio: '1:1',
    cssAspect: '1',
    ar: '1',
    label: 'Square',
    src: '/media/v4/fmt-1x1.mp4',
    poster: '/media/v4/fmt-1x1.webp',
    width: 640,
    height: 640,
    ariaLabel: '1:1 square video for square social posts',
  },
  {
    ratio: '4:5',
    cssAspect: '4 / 5',
    ar: '0.8',
    label: 'Feeds',
    src: '/media/v4/fmt-4x5.mp4',
    poster: '/media/v4/fmt-4x5.webp',
    width: 640,
    height: 800,
    ariaLabel: '4:5 vertical video for social feed posts',
  },
  {
    ratio: '9:16',
    cssAspect: '9 / 16',
    ar: '0.5625',
    label: 'Reels, App Store',
    src: '/media/v4/fmt-9x16.mp4',
    poster: '/media/v4/fmt-9x16.webp',
    width: 540,
    height: 960,
    ariaLabel: '9:16 full vertical video for Reels and TikTok',
  },
] as const;

export const DEVICE_TILES = [
  {
    label: 'iPhone Duo',
    title: 'iPhone Duo.',
    tone: 'Folds mid-take.',
    vivid: true,
    src: '/media/v4/duo.mp4',
    poster: '/media/v4/duo.webp',
    ariaLabel: 'iPhone Duo in front of violet silk: closed, its cover screen shows a star map; it opens to a wider view of the same sky',
  },
  {
    label: 'MacBook Pro',
    title: 'MacBook Pro',
    tone: 'that opens.',
    src: '/media/v3/feat-laptop.mp4',
    poster: '/media/v3/feat-laptop.webp',
    ariaLabel: "A MacBook opening its lid on a grey studio floor, with Bezelcut's editor and timeline on screen",
  },
  {
    label: 'Apple Watch',
    title: 'Apple Watch',
    tone: 'in 3D.',
    src: '/media/v3/feat-watch.mp4',
    poster: '/media/v3/feat-watch.webp',
    ariaLabel: 'An Apple Watch Ultra turning slowly on a grey studio floor, its screen giving walking directions',
  },
  {
    label: 'Studio Display',
    title: 'Studio Display',
    tone: 'XDR.',
    src: '/media/v3/feat-xdr.mp4',
    poster: '/media/v3/feat-xdr.webp',
    ariaLabel: 'A music app for the Mac, browsing a wall of record sleeves, on a Studio Display XDR turning slowly on a lilac studio floor',
  },
  {
    label: 'Pixel & Galaxy',
    title: 'Pixel & Galaxy,',
    tone: 'real finishes.',
    vivid: true,
    src: '/media/v4/pixel.mp4',
    poster: '/media/v4/pixel.webp',
    ariaLabel: 'A running app on a Pixel phone turning into place in front of green silk',
  },
  {
    label: 'Mac windows',
    title: 'Any Mac window,',
    tone: 'floating.',
    src: '/media/v3/mac-window.mp4',
    poster: '/media/v3/mac-window.webp',
    ariaLabel: "Bezelcut's own window floating on a grey studio floor, turning slowly",
  },
  {
    label: 'Screen glow',
    title: 'Real depth',
    tone: 'and screen glow.',
    dark: true,
    src: '/media/v3/feat-lens.mp4',
    poster: '/media/v3/feat-lens.webp',
    ariaLabel: 'A black iPhone showing a running app on a dark stage, with a soft floor reflection and an orange glow from its screen',
  },
  {
    label: 'Motion blur',
    title: 'Fast moves',
    tone: 'blur like film.',
    src: '/media/v3/feat-blur.mp4',
    poster: '/media/v3/feat-blur.webp',
    ariaLabel: 'A phone showing a quiz game, flipping twice over moving silver silk with motion blur on the fast part of the move',
  },
] as const;

export const KIT_COLUMNS = [
  {
    heading: 'Capture',
    items: [
      { title: 'iOS Simulator', desc: 'Direct capture with exact tap logs' },
      { title: 'iPhone & iPad', desc: 'Plugged in over USB or AirDropped' },
      { title: 'Mac windows', desc: 'Clean frame with clicks tracked' },
      { title: 'Auto-create (Beta)', desc: 'Plays your Simulator and cuts demos' },
    ],
  },
  {
    heading: 'Motion',
    items: [
      { title: '39 spring motions', desc: 'Weighted, natural moves with nothing to keyframe' },
      { title: 'Tap zooms', desc: 'Camera leads in before every tap' },
      { title: 'Pause cuts', desc: 'Dead waits trimmed, one Undo back' },
      { title: 'Fold & lid poses', desc: 'Key iPhone Duo folds and MacBook lids' },
    ],
  },
  {
    heading: 'Look',
    items: [
      { title: 'App colours', desc: 'Palette pulled straight from your UI' },
      { title: '7 3D studio desks', desc: 'Real lighting moods and toggleable props' },
      { title: 'Moving backdrops', desc: 'Looping silk, flow, rays and horizon' },
      { title: 'Transparent alpha', desc: 'ProRes 4444 and crisp PNG stills' },
    ],
  },
  {
    heading: 'Finish',
    items: [
      { title: 'Titles & callouts', desc: 'Move clear of the device automatically' },
      { title: 'Local captions', desc: 'On-device speech transcription' },
      { title: 'Private info blur', desc: 'Emails, keys and cards hidden on Mac' },
      { title: 'App Store checks', desc: 'Size and length checked before you upload' },
    ],
  },
] as const;

export const HOME_GUIDES = [
  { img: '/media/v4/guide-preview.webp', href: '/app-store-preview-video', title: 'Make an App Store preview video', desc: 'Sizes, length and framing that App Store Connect accepts' },
  { img: '/media/v4/guide-checker.webp', href: '/tools/app-store-preview-checker', title: 'Check a preview video', desc: 'Free, in your browser, with nothing uploaded' },
  { img: '/media/v4/guide-duo.webp', href: '/iphone-duo-app-preview', title: 'Fit an iPhone Duo app preview', desc: 'Why 886×1920 matches neither screen, and what to do' },
  { img: '/media/v4/guide-simulator.webp', href: '/ios-simulator-demo-video', title: 'Record the iOS Simulator', desc: 'Turn a Simulator take into a 3D demo, taps included' },
] as const;

export const HOME_FAQS = [
  {
    q: 'Is it really free?',
    a: 'Yes. Every feature works with no time limit. Free exports include a small “Made with Bezelcut” mark in the corner.',
    schemaA: 'Yes. Every feature works with no time limit. Free exports include a small Made with Bezelcut mark in the corner.',
  },
  {
    q: 'Does anything get uploaded?',
    a: 'No. Recordings, projects and exports stay on your Mac, with no account or analytics. Licence keys verify with Polar about once a day.',
  },
  {
    q: 'Which Macs does it run on?',
    a: 'Any Apple silicon Mac (M1 or later) running macOS 14 Sonoma or newer.',
  },
  {
    q: 'Are updates included?',
    a: 'Yes. Every 1.x update is included, with no subscription.',
  },
  {
    q: 'Can I use it for client work?',
    a: 'Yes. One licence covers personal and client work on up to three Macs.',
  },
  {
    q: 'Is there a refund?',
    a: 'Yes. Write to us within 15 days of buying for a full refund.',
  },
] as const;

export function breadcrumbSchema(items: { name: string; url: string }[]) {
  return {
    '@type': 'BreadcrumbList',
    itemListElement: items.map((item, idx) => ({
      '@type': 'ListItem',
      position: idx + 1,
      name: item.name,
      item: item.url,
    })),
  };
}

export function softwareAppSchema(overrides: Record<string, unknown> = {}) {
  return {
    '@type': 'SoftwareApplication',
    '@id': `${SITE.url}/#app`,
    name: SITE.name,
    url: `${SITE.url}/`,
    sameAs: SAME_AS,
    softwareVersion: SITE.version,
    applicationCategory: 'MultimediaApplication',
    operatingSystem: 'macOS 14 or later (Apple silicon)',
    publisher: { '@id': `${SITE.url}/#organization` },
    offers: [
      { '@type': 'Offer', name: 'Free', price: '0', priceCurrency: SITE.priceCurrency },
      { '@type': 'Offer', name: 'Licence', price: String(SITE.price), priceCurrency: SITE.priceCurrency },
    ],
    ...overrides,
  };
}

export function faqSchema(
  faqs: readonly { q: string; a: string; schemaA?: string }[],
  id?: string,
) {
  return {
    '@type': 'FAQPage',
    ...(id ? { '@id': id } : {}),
    mainEntity: faqs.map((f) => ({
      '@type': 'Question',
      name: f.q,
      acceptedAnswer: {
        '@type': 'Answer',
        text: f.schemaA ?? f.a,
      },
    })),
  };
}
