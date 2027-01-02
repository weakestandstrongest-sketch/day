for (let i = 0; i < 120 && !(window.Capacitor && Capacitor.Plugins && Capacitor.Plugins.GuardTest); i++) await new Promise(r => setTimeout(r, 500));
const seeded = []; addEventListener('securitypolicyviolation', e => seeded.push(Math.round(performance.now()) + ' ' + e.violatedDirective + ' ' + String(e.sample).slice(0, 40)));
const out = {}, G = m => window.Capacitor.Plugins.GuardTest.ping({ who: m }), wait = t => new Promise(r => setTimeout(r, t));
out.plugins = !!(window.Capacitor && Capacitor.Plugins && Capacitor.Plugins.GuardTest);
await G('main frame');
// 1) CSP：混ざったスクリプト
window.__p = '';
const d = document.createElement('div'); d.innerHTML = '<img src=x onerror="window.__p+=\'img \'"><svg onload="window.__p+=\'svg \'"></svg>'; document.body.append(d);
const s = document.createElement('script'); s.textContent = 'window.__p+="inline "'; document.body.append(s);
await wait(4000); out.injected = window.__p || 'blocked'; d.remove();
out.style = getComputedStyle(document.body).fontFamily.slice(0, 40); out.main = (document.querySelector('#main') || {}).children?.length;
// 2) 中のアプリ：制限に引っかかるものがないか
const viol = []; const hook = (w, n) => { try { w.addEventListener('securitypolicyviolation', e => viol.push(n + ' ' + e.violatedDirective + ' ' + e.blockedURI + ' ' + e.sourceFile.slice(-30) + ':' + e.lineNumber)); } catch (e) { viol.push(n + ' hook ' + e.message); } };
hook(window, 'main'); out.apps = {};
for (const a of ['one', 'tuner', 'keisanki', 'links', 'words', 'map', 'timer', 'camera', 'beauty', 'heya', 'pdf', 'kinen', 'rec', 'hibi2']) {
  const f = document.createElement('iframe'); f.style.cssText = 'position:fixed;inset:0;width:100%;height:100%;border:0;z-index:99999;background:#000'; f.src = a + '/index.html'; f.allow = 'camera; microphone'; document.body.append(f);
  await new Promise(r => { const t = setInterval(() => { try { if (f.contentWindow && f.contentWindow.location.href !== 'about:blank') { clearInterval(t); hook(f.contentWindow, a); r(); } } catch (e) {} }, 4); setTimeout(r, 4000); });
  await wait(1800); try { out.apps[a] = f.contentDocument.body.innerText.trim().length + 'ch/' + f.contentDocument.querySelectorAll('*').length + 'el'; } catch (e) { out.apps[a] = 'X ' + e.message; } f.remove();
}
out.viol = [...new Set(viol)]; out.seeded = seeded;
// 3) 中の画面から、iPhone の機能をじかに呼ぶ
const f = document.createElement('iframe'); f.src = 'evil.html?who=same-origin-frame'; document.body.append(f); await wait(1200);
const g = document.createElement('iframe'); g.setAttribute('sandbox', 'allow-scripts'); g.src = 'evil.html?who=foreign-frame'; document.body.append(g); await wait(1200);
await G('main frame again');
return JSON.stringify(out);
