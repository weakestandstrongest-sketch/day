import test from 'node:test';
import assert from 'node:assert/strict';
import { policy, MAIN_NET } from './csp.mjs';
import { readFileSync } from 'node:fs';

test('ページのスクリプトだけを、指紋で許す', () => {
  const p = policy('<script>a()</script><script src="x.js"></script>', 'index.html');
  const s = p.split('; ').find(x => x.startsWith('script-src'));
  assert.match(s, /'sha256-/); assert.equal((s.match(/sha256-/g) || []).length, 1);
  assert.ok(!/unsafe-inline|unsafe-eval'(?! )|https:|\*/.test(s.replace("'wasm-unsafe-eval'", '')), s);
  assert.ok(!policy('', 'index.html').includes(" 'unsafe-eval'"));
  for (const d of ["default-src 'none'", "object-src 'none'", "base-uri 'none'", "form-action 'none'"]) assert.ok(p.includes(d), d);
});
test('通信の相手に、ゆるい書き方がない', () => { for (const h of MAIN_NET) assert.match(h, /^https:\/\/[a-z0-9.-]+$/); });
test('できあがった www/ の全部のページに入っている', () => {
  for (const f of ['index.html', 'hibi2/index.html', 'links/index.html', 'words/index.html', 'map/index.html', 'rec/index.html', 'tuner/index.html', 'camera/index.html', 'one/index.html']) {
    let t; try { t = readFileSync('www/' + f, 'utf8'); } catch (e) { if (f.startsWith('hibi2')) continue; throw e; }
    const i = t.indexOf('Content-Security-Policy'), c = t.search(/<meta\s+charset/i);
    assert.ok(i > 0 && c >= 0 && c < i && c < 900, f); assert.ok(i < t.indexOf('<script'), f);
  }
});
