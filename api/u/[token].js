import fs from 'node:fs';
import path from 'node:path';

const BACKEND_ORIGIN = 'https://chartinlovebackend.onrender.com';
const PUBLIC_ORIGIN = 'https://chat-in-love-front.vercel.app';
const FALLBACK_IMAGE = `${PUBLIC_ORIGIN}/icons/og-image.png`;

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function resolveImageUrl(raw) {
  if (!raw || typeof raw !== 'string') return FALLBACK_IMAGE;
  const trimmed = raw.trim();
  if (!trimmed) return FALLBACK_IMAGE;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('/')) {
    return `${BACKEND_ORIGIN}${trimmed}`;
  }
  return `${BACKEND_ORIGIN}/${trimmed}`;
}

async function loadIndexHtml() {
  const candidates = [
    path.join(process.cwd(), 'build', 'web', 'index.html'),
    path.join(process.cwd(), 'index.html'),
    path.join(process.cwd(), 'web', 'index.html'),
  ];
  for (const filePath of candidates) {
    if (fs.existsSync(filePath)) {
      return fs.readFileSync(filePath, 'utf8');
    }
  }
  const res = await fetch(`${PUBLIC_ORIGIN}/index.html`);
  return await res.text();
}

export default async function handler(req, res) {
  const rawToken = Array.isArray(req.query.token)
    ? req.query.token[0]
    : req.query.token;
  const token = (rawToken || '').toString().trim();

  let title = 'In Love - Real-time Chat Application';
  let description =
    'In Love is a real-time messaging application for fast, seamless, and secure communication.';
  let image = FALLBACK_IMAGE;
  const pageUrl = token
    ? `${PUBLIC_ORIGIN}/u/${encodeURIComponent(token)}`
    : PUBLIC_ORIGIN;

  if (token) {
    try {
      const apiRes = await fetch(
        `${BACKEND_ORIGIN}/api/public/profiles/shared/${encodeURIComponent(token)}`,
        {
          headers: { Accept: 'application/json' },
          signal: AbortSignal.timeout(5000),
        }
      );
      if (apiRes.ok) {
        const profile = await apiRes.json();
        const name = (profile.displayName || profile.username || '').trim();
        const username = (profile.username || '').trim();
        if (name) {
          title = username && name !== username
            ? `${name} (@${username}) • In Love`
            : `${name} • In Love`;
        }
        description = (profile.bio && profile.bio.trim())
          ? profile.bio.trim()
          : `Connect with ${name || '@' + username} on In Love`;
        image = resolveImageUrl(profile.avatarUrl || profile.profileImageUrl);
      }
    } catch (_) {
      // Fall back to default app OG metadata if backend is unreachable/cold-starting.
    }
  }

  let html = await loadIndexHtml();
  const safeTitle = escapeHtml(title);
  const safeDesc = escapeHtml(description);
  const safeImg = escapeHtml(image);
  const safeUrl = escapeHtml(pageUrl);

  html = html
    .replace(/<title>[\s\S]*?<\/title>/i, `<title>${safeTitle}</title>`)
    .replace(
      /<meta\s+name="title"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="title" content="${safeTitle}">`
    )
    .replace(
      /<meta\s+name="description"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="description" content="${safeDesc}">`
    )
    .replace(
      /<meta\s+property="og:url"\s+content="[^"]*"\s*\/?>/i,
      `<meta property="og:url" content="${safeUrl}">`
    )
    .replace(
      /<meta\s+property="og:title"\s+content="[^"]*"\s*\/?>/i,
      `<meta property="og:title" content="${safeTitle}">`
    )
    .replace(
      /<meta\s+property="og:description"\s+content="[^"]*"\s*\/?>/i,
      `<meta property="og:description" content="${safeDesc}">`
    )
    .replace(
      /<meta\s+property="og:image"\s+content="[^"]*"\s*\/?>/i,
      `<meta property="og:image" content="${safeImg}">`
    )
    .replace(
      /<meta\s+property="og:image:secure_url"\s+content="[^"]*"\s*\/?>/i,
      `<meta property="og:image:secure_url" content="${safeImg}">`
    )
    .replace(
      /<meta\s+name="twitter:url"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="twitter:url" content="${safeUrl}">`
    )
    .replace(
      /<meta\s+name="twitter:title"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="twitter:title" content="${safeTitle}">`
    )
    .replace(
      /<meta\s+name="twitter:description"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="twitter:description" content="${safeDesc}">`
    )
    .replace(
      /<meta\s+name="twitter:image"\s+content="[^"]*"\s*\/?>/i,
      `<meta name="twitter:image" content="${safeImg}">`
    );

  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'public, max-age=60, s-maxage=60');
  res.status(200).send(html);
}
