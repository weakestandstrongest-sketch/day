// アプリ版（www/）のページに、CSP（動かしてよいスクリプトと、つないでよい相手の一覧）を入れる。
// ページの中のスクリプトは SHA-256 の指紋で許すので、日記やリンクの題名などに <script> や onclick が混ざっても動かない。
// GitHub Pages 版とアーティファクト版の index.html は書き換えない（表示する側がスクリプトを足すことがあるため）。
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const GEN = "https://fonts.googleapis.com", GST = 'https://fonts.gstatic.com';
const MAIN_NET = ['https://api.open-meteo.com', 'https://archive-api.open-meteo.com', 'https://www.jma.go.jp', 'https://cyberjapandata.gsi.go.jp', 'https://itunes.apple.com', 'https://musicbrainz.org', 'https://api.bigdatacloud.net', 'https://www.googleapis.com'];
// 例外（docs/SECURITY.md の「のこっている例外」と合わせる）：グラフの式と、チューナーの中の2つの画面は、その場で関数を組み立てる
const EVAL = new Set(['keisanki/index.html', 'tuner/index.html']);

export function policy(html, page, { net = [], frames = [] } = {}) {
  const self = "'self' capacitor://localhost";
  const hashes = [...html.matchAll(/<script(\s[^>]*)?>([\s\S]*?)<\/script>/gi)].filter(m => !/\ssrc\s*=/i.test(m[1] || '') && m[2])
    .map(m => `'sha256-${createHash('sha256').update(m[2].replace(/\r\n?/g, '\n')).digest('base64')}'`);
  return [
    "default-src 'none'",
    `script-src ${self} 'wasm-unsafe-eval'${EVAL.has(page) ? " 'unsafe-eval'" : ''} ${[...new Set(hashes)].join(' ')}`.trim(),
    `style-src ${self} 'unsafe-inline' ${GEN}`,
    `font-src ${self} data: ${GST}`,
    `img-src ${self} data: blob: https:`,
    `media-src ${self} data: blob: https:`,
    `connect-src ${self} data: blob: ${net.join(' ')}`.trim(),
    `worker-src ${self} blob:`,
    `frame-src ${self} blob: ${frames.join(' ')}`.trim(),
    `manifest-src ${self}`,
    "object-src 'none'", "base-uri 'none'", "form-action 'none'",
  ].join('; ');
}

export async function addCSP(out, page, opt) {
  const f = join(out, page); let html = await readFile(f, 'utf8');
  const bad = html.match(/<[a-z][^<>]*\son[a-z]+\s*=\s*["'][^<>]*>/i);
  if (bad) throw new Error(`${page}: タグの中に書いたスクリプト（on…=）は動かなくなります：${bad[0].slice(0, 120)}`);
  const tag = `<meta http-equiv="Content-Security-Policy" content="${policy(html, page, opt)}">`;
  // 文字コードの指定のすぐあと＝ほとんど何よりも先に読ませる（CSP は長いので、先に置くと文字コードの指定が 1024 バイトを超えて効かなくなる）
  const ch = /<meta\s+charset=[^>]*>/i.exec(html), i = ch && !/<script/i.test(html.slice(0, ch.index)) ? ch.index + ch[0].length : -1;
  if (i < 0) throw new Error(`${page}: <meta charset> が見つかりません`);
  await writeFile(f, html.slice(0, i) + tag + html.slice(i));
}
export { MAIN_NET };
