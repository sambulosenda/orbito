const dropZone = document.getElementById('dropZone');
const fileInput = document.getElementById('fileInput') as HTMLInputElement | null;
const fileNameEl = document.getElementById('fileName');
const fileMetaEl = document.getElementById('fileMeta');
const overallBadge = document.getElementById('overallBadge');
const checkList = document.getElementById('checkList');
const previewVideo = document.getElementById('previewVideo') as HTMLVideoElement | null;
const previewEmpty = document.getElementById('previewEmpty');

if (dropZone && fileInput && fileNameEl && fileMetaEl && overallBadge && checkList && previewVideo && previewEmpty) {
  const VALID_SIZES: Record<string, string> = {
    '886x1920': 'iPhone 6.9" / 6.7" / 6.5" / 6.1" and iPhone Duo (Portrait)',
    '1920x886': 'iPhone 6.9" / 6.7" / 6.5" / 6.1" and iPhone Duo (Landscape)',
    '1080x1920': 'iPhone 5.5" / 16:9 Portrait slot',
    '1920x1080': 'iPhone 5.5" / macOS / Apple TV (16:9 Landscape)',
    '1200x1600': 'iPad Pro 13" / 12.9" / 11" (Portrait)',
    '1600x1200': 'iPad Pro 13" / 12.9" / 11" (Landscape)',
    '900x1200': 'iPad 10.5" / 9.7" (Portrait)',
    '1200x900': 'iPad 10.5" / 9.7" (Landscape)',
  };

  let currentUrl: string | null = null;

  const fmtSize = (bytes: number | null) => {
    if (bytes === null) return 'Unknown size';
    const mb = bytes / (1024 * 1024);
    return mb >= 1 ? `${mb.toFixed(1)} MB` : `${Math.max(1, Math.round(bytes / 1024))} KB`;
  };

  interface CheckRow {
    state: 'pass' | 'warn' | 'fail' | 'idle';
    title: string;
    detail: string;
  }

  const renderRows = (rows: CheckRow[]) => {
    const icon: Record<CheckRow['state'], string> = { pass: '✓', warn: '!', fail: '✕', idle: '·' };
    const frag = document.createDocumentFragment();
    for (const r of rows) {
      const row = document.createElement('div');
      row.className = `chk-row is-${r.state}`;

      const dot = document.createElement('span');
      dot.className = 'chk-dot';
      dot.setAttribute('aria-hidden', 'true');
      dot.textContent = icon[r.state] || '·';

      const body = document.createElement('div');
      const title = document.createElement('p');
      title.className = 'chk-row-title';
      title.textContent = r.title;
      const detail = document.createElement('p');
      detail.className = 'chk-row-detail';
      detail.textContent = r.detail;

      body.append(title, detail);
      row.append(dot, body);
      frag.append(row);
    }
    checkList.replaceChildren(frag);
  };

  const evaluate = ({
    name,
    sizeBytes,
    width,
    height,
    duration,
  }: {
    name: string;
    sizeBytes: number | null;
    width: number;
    height: number;
    duration: number;
  }) => {
    const ext = (name.split('.').pop() || '').toLowerCase();
    const key = `${width}x${height}`;
    const orientation = height >= width ? 'Portrait' : 'Landscape';
    const ratio = (width / height).toFixed(2);
    const rows: CheckRow[] = [];

    if (VALID_SIZES[key]) {
      rows.push({
        state: 'pass',
        title: `Resolution: ${width}×${height} (${orientation})`,
        detail: `Exact match for ${VALID_SIZES[key]}.`,
      });
    } else {
      const target =
        orientation === 'Portrait'
          ? height / width > 1.9
            ? '886×1920'
            : height / width > 1.55
              ? '1080×1920'
              : '1200×1600'
          : width / height > 1.9
            ? '1920×886'
            : width / height > 1.55
              ? '1920×1080'
              : '1600×1200';
      rows.push({
        state: 'fail',
        title: `Resolution: ${width}×${height} — not an App Store Connect size`,
        detail: `App Store Connect requires exact pixel dimensions. Re-export at ${target} for ${orientation.toLowerCase()} previews.`,
      });
    }

    if (duration >= 15 && duration <= 30) {
      rows.push({
        state: 'pass',
        title: `Duration: ${duration.toFixed(1)} s`,
        detail: "Within Apple's required 15–30 second window.",
      });
    } else if (duration < 15) {
      rows.push({
        state: 'fail',
        title: `Duration: ${duration.toFixed(1)} s — ${(15 - duration).toFixed(1)} s too short`,
        detail: 'App Store Connect rejects previews under 15 seconds. Add an intro/outro card or slow down key moments.',
      });
    } else {
      rows.push({
        state: 'fail',
        title: `Duration: ${duration.toFixed(1)} s — ${(duration - 30).toFixed(1)} s too long`,
        detail: 'App Store Connect rejects previews over 30 seconds. Trim dead pauses or cut redundant steps.',
      });
    }

    const goodExt = ['mp4', 'mov', 'm4v'].includes(ext);
    const maxBytes = 500 * 1024 * 1024;
    if (goodExt && (!sizeBytes || sizeBytes <= maxBytes)) {
      rows.push({
        state: 'pass',
        title: `Container & size: .${ext}${sizeBytes ? ` · ${fmtSize(sizeBytes)}` : ''}`,
        detail: "Accepted container format and well within Apple's 500 MB per-preview limit.",
      });
    } else if (!goodExt) {
      rows.push({
        state: 'fail',
        title: `Container: .${ext || 'unknown'} — unsupported by App Store Connect`,
        detail: 'Export as H.264 .mp4, .mov, or .m4v (ProRes 422 HQ .mov is also accepted).',
      });
    } else {
      rows.push({
        state: 'fail',
        title: `File size: ${fmtSize(sizeBytes)} — exceeds 500 MB limit`,
        detail: "Compress with H.264 at 10–12 Mbps to stay well below Apple's 500 MB ceiling.",
      });
    }

    rows.push({
      state: 'warn',
      title: 'Codec, frame rate & audio checklist',
      detail:
        'Browsers cannot read exact container bitrates. Before uploading, confirm your export uses H.264 (or ProRes 422 HQ), 30 fps max, and stereo AAC audio (44.1 or 48 kHz)—even a silent audio track is valid.',
    });

    const fails = rows.filter((r) => r.state === 'fail').length;
    fileNameEl.textContent = name;
    fileMetaEl.textContent = `${width}×${height} (${ratio}:1) · ${duration.toFixed(1)} s${sizeBytes ? ` · ${fmtSize(sizeBytes)}` : ''}`;
    overallBadge.className = `chk-badge ${fails === 0 ? 'is-pass' : 'is-fail'}`;
    overallBadge.textContent = fails === 0 ? 'Ready for upload' : `${fails} ${fails === 1 ? 'issue' : 'issues'} found`;
    renderRows(rows);
  };

  const inspectUrl = (url: string, name: string, sizeBytes: number | null, revokeAfter: boolean) => {
    if (currentUrl) URL.revokeObjectURL(currentUrl);
    currentUrl = revokeAfter ? url : null;

    previewEmpty.hidden = true;
    previewVideo.hidden = false;
    previewVideo.src = url;

    previewVideo.onloadedmetadata = () => {
      evaluate({
        name,
        sizeBytes,
        width: previewVideo.videoWidth,
        height: previewVideo.videoHeight,
        duration: previewVideo.duration,
      });
    };
    previewVideo.onerror = () => {
      fileNameEl.textContent = name;
      fileMetaEl.textContent =
        'Could not decode this video in your browser (for example, ProRes 4444 or HEVC in unsupported browsers).';
      overallBadge.className = 'chk-badge is-warn';
      overallBadge.textContent = 'Unsupported in browser';
    };
  };

  const handleFile = (file?: File) => {
    if (!file) return;
    inspectUrl(URL.createObjectURL(file), file.name, file.size, true);
  };

  fileInput.addEventListener('change', () => handleFile(fileInput.files?.[0]));

  (['dragenter', 'dragover'] as const).forEach((ev) => {
    dropZone.addEventListener(ev, (e) => {
      e.preventDefault();
      dropZone.classList.add('is-drag');
    });
  });
  (['dragleave', 'drop'] as const).forEach((ev) => {
    dropZone.addEventListener(ev, (e) => {
      e.preventDefault();
      dropZone.classList.remove('is-drag');
    });
  });
  dropZone.addEventListener('drop', (e) => {
    const file = e.dataTransfer?.files?.[0];
    if (file) handleFile(file);
  });

  document.querySelectorAll<HTMLButtonElement>('[data-sample]').forEach((btn) => {
    btn.addEventListener('click', async (e) => {
      e.stopPropagation();
      const sampleUrl = btn.dataset.sample || '';
      let sizeBytes: number | null = null;
      try {
        const res = await fetch(sampleUrl, { headers: { Range: 'bytes=0-0' } });
        const cr = res.headers.get('Content-Range');
        const m = cr && /\/(\d+)$/.exec(cr);
        const cl = res.headers.get('Content-Length');
        if (m) sizeBytes = Number(m[1]);
        else if (cl && /^\d+$/.test(cl)) sizeBytes = Number(cl);
      } catch {}
      inspectUrl(sampleUrl, btn.dataset.name || 'sample.mp4', sizeBytes, false);
    });
  });
}
