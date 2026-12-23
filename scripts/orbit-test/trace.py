"""uBlock Origin Lite の Safari 用 zip に、どこまで進んだかの記録を足す（テスト専用）"""
import re, sys, zipfile
src, dst = sys.argv[1:3]
HEAD = '''
const __t0 = Date.now(); const __log = [];
export const trace = s => { __log.push(((Date.now() - __t0) / 1000).toFixed(1) + ' ' + s); try { self.browser.storage.local.set({ ['admin.trace.' + __t0]: __log.join('\\n') }); } catch (e) {} };
self.__trace = trace; trace('boot');
const __wrap = (o, tag) => new Proxy({}, { get(_, k) { const f = o[k]; if (typeof f !== 'function') return f; return (...a) => {
  const n = tag + '.' + String(k) + (k === 'updateEnabledRulesets' ? JSON.stringify(a[0]).slice(0, 160) : '');
  const quiet = k === 'isRegexSupported'; if (!quiet) trace('> ' + n);
  if (typeof a[a.length - 1] === 'function') { const cb = a[a.length - 1]; a[a.length - 1] = (...r) => { trace('< ' + n + ' cb'); cb(...r); }; }
  const r = f.apply(o, a);
  if (r && r.then) { r.then(() => { if (!quiet) trace('< ' + n); }, e => trace('! ' + n + ' ' + e)); }
  return r; }; } });
'''
hit = []
with zipfile.ZipFile(src) as z, zipfile.ZipFile(dst, 'w', zipfile.ZIP_DEFLATED) as out:
    for i in z.infolist():
        d = z.read(i)
        n = i.filename
        if n.endswith('js/ext-compat.js'):
            s = d.decode(); s2 = s.replace('webext.declarativeNetRequest;', "__wrap(webext.declarativeNetRequest, 'dnr');", 1)
            hit.append(('compat', s2 != s)); d = (HEAD + s2).encode()
        elif re.search(r'js/(background|ruleset-manager|mode-manager|scripting-manager)\.js$', n):
            s = d.decode(); b = n.rsplit('/', 1)[1]; k = 0; o = []
            for ln, line in enumerate(s.split('\n'), 1):
                m = re.match(r'^(\s+)(const [\w]+ = |const \{?.*\}? = |)await (?!Promise)(.*);$', line)
                if m and line.count('(') == line.count(')'):
                    k += 1; tag = f"{b}:{ln} {m[3][:50]}".replace("'", '').replace('\\', '').replace('`', '')
                    line = f"{m[1]}self.__trace('> {tag}'); {line.strip()} self.__trace('< {tag}');"
                    # 1行の if の中身などは、波かっこ無しだと意味が変わるが、uBO は必ず波かっこを使う
                o.append(line)
            hit.append((b, k)); d = '\n'.join(o).encode()
        out.writestr(i, d)
print('TEST traced', hit)
