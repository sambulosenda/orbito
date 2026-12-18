import privacyMd from '../../../docs/site/privacy.md?raw';
import startMd from '../../../docs/site/start.md?raw';
import supportMd from '../../../docs/site/support.md?raw';
import whatsNewMd from '../../../docs/site/whats-new.md?raw';

const DOCS = {
  privacy: privacyMd,
  start: startMd,
  support: supportMd,
  'whats-new': whatsNewMd,
} as const;

function escapeHtml(text: string): string {
  return text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
}

function renderInline(raw: string): string {
  let text = escapeHtml(raw);
  text = text.replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>');
  text = text.replace(/`([^`]+)`/g, '<code>$1</code>');
  text = text.replace(/\[(.+?)\]\((\S+?)\)/g, '<a href="$2">$1</a>');
  text = text.replace(/([\w.+-]+@[\w-]+\.[\w.]+)/g, '<a href="mailto:$1">$1</a>');
  return text;
}

export function renderDocMarkdown(markdown: string): string {
  const out: string[] = [];
  let openList: 'ul' | 'ol' | null = null;

  for (const line of markdown.split(/\r?\n/)) {
    const heading = /^(#+) (.*)/.exec(line);
    const bullet = /^- (.*)/.exec(line);
    const numbered = /^\d+\. (.*)/.exec(line);
    const kind: 'ul' | 'ol' | null = bullet ? 'ul' : numbered ? 'ol' : null;

    if (openList && openList !== kind) {
      out.push(`</${openList}>`);
      openList = null;
    }

    if (heading) {
      const level = heading[1].length;
      out.push(`<h${level}>${renderInline(heading[2])}</h${level}>`);
    } else if (kind) {
      if (!openList) {
        out.push(`<${kind}>`);
        openList = kind;
      }
      out.push(`<li>${renderInline((bullet || numbered)![1])}</li>`);
    } else if (line.trim()) {
      out.push(`<p>${renderInline(line)}</p>`);
    }
  }

  if (openList) {
    out.push(`</${openList}>`);
  }

  return out.join('\n');
}

export function readSiteDoc(name: keyof typeof DOCS): string {
  return renderDocMarkdown(DOCS[name]);
}
