// 安全の点検。push のたびに GitHub で動く（.github/workflows/security.yml）。手元でも：node scripts/security-check.mjs
// 1つでもだめなら止まる。見つけたものを通したいときは、理由を docs/SECURITY.md の「のこっている例外」に書いてから、ここを直す。
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';

const read = f => readFileSync(f, 'utf8'), bad = [], ok = (c, m) => { if (!c) bad.push(m); };
const files = execFileSync('git', ['ls-files', '-co', '--exclude-standard'], { encoding: 'utf8' }).split('\n').filter(f => f && existsSync(f));
const text = files.filter(f => /\.(html|js|mjs|ts|json|yml|yaml|swift|rb|py|sh|md|plist|entitlements|txt)$/.test(f) && !/(^|\/)vendor\/|\.min\.|package-lock\.json|Resources\//.test(f));

// 1. 鍵やパスワードが、うっかり入っていないか
const SECRETS = [/AIza[0-9A-Za-z_-]{35}/, /GOCSPX-[\w-]{20,}/, /gh[pousr]_[A-Za-z0-9]{30,}/, /github_pat_\w{30,}/, /sk-(ant-|proj-)?[A-Za-z0-9_-]{32,}/, /xox[baprs]-[\w-]{10,}/, /AKIA[0-9A-Z]{16}/, /-----BEGIN [A-Z ]*PRIVATE KEY-----/, /hf_[A-Za-z0-9]{30,}/, /ya29\.[\w-]{20,}/, /1\/\/0[\w-]{30,}/];
for (const f of text) { const t = read(f); if (f !== 'scripts/security-check.mjs') for (const r of SECRETS) ok(!r.test(t), `${f}: 鍵のようなものが入っています（${r.source.slice(0, 16)}…）`); }
for (const f of files) ok(!/(^|\/)(\.env(\..+)?|.*\.(p12|pem|key|mobileprovision))$/.test(f), `${f}: リポジトリに入れてはいけない種類のファイルです`);

// 2. GitHub Actions：部品は中身の番号（40桁）で決め打ち、権限は読むだけ、鍵を残さない
for (const f of files.filter(f => /^\.github\/workflows\//.test(f))) {
  const t = read(f);
  for (const m of t.matchAll(/uses:\s*(\S+)/g)) ok(/@[0-9a-f]{40}$/.test(m[1]), `${f}: ${m[1]} は番号で決め打ちにしてください`);
  ok(/^permissions:\s*(\{ contents: read \}|\n\s+contents: read\s*$)/m.test(t), `${f}: permissions は contents: read だけにしてください`);
  ok((t.match(/actions\/checkout@/g) || []).length === (t.match(/persist-credentials: false/g) || []).length, `${f}: checkout に persist-credentials: false がありません`);
  ok(!/pull_request_target|npm install(?! -g)/.test(t), `${f}: pull_request_target と npm install は使いません（npm ci を使う）`);
  ok(!/run:[^\n]*\$\{\{\s*github\.(event|head_ref)/.test(t), `${f}: 外から来た文字を、そのままコマンドに入れています`);
}

// 3. 本体のページ
const html = read('index.html');
ok(!/\beval\(|new Function\(/.test(html), 'index.html: 文字をプログラムとして動かすものがあります');
ok(!/<[a-z][^<>]*\son[a-z]+\s*=\s*["']/i.test(html), 'index.html: タグの中の on…= は使いません');
for (const l of html.split('\n')) if (/Math\.random/.test(l)) ok(!/\b(token|secret|salt|nonce|state|key|uid|id)\s*=[^;]*Math\.random/i.test(l), 'index.html: 鍵・印・番号に Math.random は使いません（crypto.getRandomValues を使う）');
for (const t of ['HibiGuard.install(', 'HibiCover.start(']) ok(read('native/hibi-llm/ios/Sources/HibiLLMPlugin/HibiDevicePlugin.swift').includes(t), `HibiDevicePlugin.swift: ${t} がなくなっています`);

// 4. モデル：受け取る住所のファイルは、全部 ModelPins に指紋がある
const P = 'native/hibi-llm/ios/Sources/HibiLLMPlugin/', pins = read(P + 'ModelPins.swift');
for (const f of files.filter(f => f.startsWith(P) && f.endsWith('.swift'))) for (const m of read(f).matchAll(/huggingface\.co\/[^"\s]+\/([^"\/\s]+\.gguf)/g)) ok(pins.includes(`"${m[1]}"`), `${f}: ${m[1]} の指紋が ModelPins.swift にありません`);
for (const f of files.filter(f => f.endsWith('.swift'))) for (const [i, l] of read(f).split('\n').entries()) if (/isInspectable = true/.test(l)) ok(/#if DEBUG/.test(read(f).split('\n').slice(Math.max(0, i - 2), i).join('\n')), `${f}:${i + 1}: isInspectable は DEBUG のときだけ`);

if (bad.length) { console.error(bad.map(x => '✕ ' + x).join('\n')); process.exit(1); }
console.log(`安全の点検：問題なし（${text.length} ファイル）`);
