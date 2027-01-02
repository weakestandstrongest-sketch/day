/// 裏の YouTube Music のページに入れるスクリプト。
/// - `__mu.page / search / suggest / queue / lyrics / like`：ページ自身と同じ窓口に聞いて、一覧を読みやすい形にして返す
/// - `__mu.play / pause / seek …`：ページのプレーヤーを動かす。曲が終わったら、預かっている先の数曲へ順に進む
///   （画面を閉じているあいだはアプリ側の動きが遅れることがあるので、次の曲だけはページの中に持っておく）
enum MuScript {
    static let source = #"""
(function () {
  if (window.__mu) return;
  var arr = function (x) { return Array.isArray(x) ? x : []; };
  function runs(t) { return arr(t && t.runs); }
  function text(t) { return t ? (t.simpleText || runs(t).map(function (r) { return r.text; }).join('')) : ''; }
  function secs(s) { if (!/^\d+(:\d\d)+$/.test(s || '')) return 0; return s.split(':').reduce(function (a, b) { return a * 60 + (+b); }, 0); }
  function pageType(b) { try { return b.browseEndpointContextSupportedConfigs.browseEndpointContextMusicConfig.pageType.replace('MUSIC_PAGE_TYPE_', ''); } catch (e) { return ''; } }
  var KINDS = { ALBUM: 'album', AUDIOBOOK: 'album', ARTIST: 'artist', USER_CHANNEL: 'artist', LIBRARY_ARTIST: 'artist', PLAYLIST: 'playlist', PODCAST_SHOW_DETAIL_PAGE: 'playlist' };
  function kindOf(b) {
    if (!b) return '';
    var k = KINDS[pageType(b)]; if (k) return k;
    var id = b.browseId || ''; return /^MPRE/.test(id) ? 'album' : /^VL/.test(id) ? 'playlist' : /^(UC|MPLAUC)/.test(id) ? 'artist' : '';
  }
  // いちばん大きい絵のアドレス（正方形のジャケットは大きさを後から選べる）
  function art(o) {
    if (!o) return '';
    var t = o.musicThumbnailRenderer || o.croppedSquareThumbnailRenderer || o.musicAnimatedThumbnailRenderer && o.musicAnimatedThumbnailRenderer.backupRenderer || o;
    var l = arr(t.thumbnail ? t.thumbnail.thumbnails : t.thumbnails); if (!l.length) return '';
    var u = l[l.length - 1].url || ''; return u.indexOf('//') === 0 ? 'https:' + u : u;
  }
  function find(o, key, depth) { // 深いところにある1つ
    if (!o || typeof o !== 'object' || depth > 14) return null;
    if (o[key] !== undefined) return o[key];
    for (var k in o) { var r = find(o[k], key, (depth || 0) + 1); if (r !== null) return r; }
    return null;
  }
  function all(o, key) { // 深いところにあるもの全部
    var out = []; (function go(x, d) { if (!x || typeof x !== 'object' || d > 24) return; for (var k in x) { if (k === key) out.push(x[k]); else go(x[k], d + 1); } })(o, 0); return out;
  }
  // 「曲 • アーティスト • アルバム • 4:05」のような並びから、必要なものを拾う
  function credits(rs, it) {
    rs.forEach(function (r) {
      var b = r.navigationEndpoint && r.navigationEndpoint.browseEndpoint, k = kindOf(b);
      if (k === 'artist') it.artists.push({ name: r.text, id: b.browseId });
      else if (k === 'album') it.album = { name: r.text, id: b.browseId };
      else if (secs(r.text)) it.dur = secs(r.text);
    });
  }
  // 行に「高く評価」の印が付いていれば true・付いていないとわかれば false（書いていなければ、そのまま）
  function likedOf(menu, it) {
    arr(menu && menu.menuRenderer && menu.menuRenderer.topLevelButtons).forEach(function (b) { var s = b.likeButtonRenderer && b.likeButtonRenderer.likeStatus; if (s) it.liked = s === 'LIKE'; });
  }
  function fromMenu(menu, it) {
    likedOf(menu, it);
    arr(menu && menu.menuRenderer && menu.menuRenderer.items).forEach(function (m) {
      var n = m.menuNavigationItemRenderer, b = n && n.navigationEndpoint && n.navigationEndpoint.browseEndpoint, k = kindOf(b);
      if (k === 'album' && !it.album) it.album = { name: '', id: b.browseId };
      if (k === 'artist' && !it.artists.length) it.artists.push({ name: '', id: b.browseId });
      var w = n && n.navigationEndpoint && (n.navigationEndpoint.watchEndpoint || n.navigationEndpoint.watchPlaylistEndpoint);
      if (w && /^RD/.test(w.playlistId || '')) it.radio = w.playlistId;
    });
  }
  // 動く映像のあるもの（ミュージックビデオなど）か。曲だけのものは、ジャケットの静止画が入っているだけ
  function moving(w) { var t = ''; try { t = w.watchEndpointMusicSupportedConfigs.watchEndpointMusicConfig.musicVideoType || ''; } catch (e) {} return !!t && !/_ATV$/.test(t); }
  function blank() { return { kind: '', id: '', title: '', sub: '', artists: [], album: null, art: '', dur: 0, explicit: false, playlist: '', params: '', radio: '', wide: false }; }
  function explicit(badges) { return JSON.stringify(badges || []).indexOf('EXPLICIT') >= 0; }

  function listItem(r) {
    var it = blank(), cols = arr(r.flexColumns).map(function (c) { return c.musicResponsiveListItemFlexColumnRenderer; }).filter(Boolean);
    it.title = text(cols[0] && cols[0].text);
    var rest = []; cols.slice(1).forEach(function (c) { var l = runs(c.text); if (l.length) { if (rest.length) rest.push({ text: ' • ' }); rest = rest.concat(l); } });
    it.sub = rest.map(function (x) { return x.text; }).join('');
    credits(rest, it);
    arr(r.fixedColumns).forEach(function (c) { var d = secs(text(c.musicResponsiveListItemFixedColumnRenderer && c.musicResponsiveListItemFixedColumnRenderer.text)); if (d) it.dur = d; });
    it.art = art(r.thumbnail); it.explicit = explicit(r.badges); fromMenu(r.menu, it);
    var b = r.navigationEndpoint && r.navigationEndpoint.browseEndpoint;
    var w = r.playlistItemData && r.playlistItemData.videoId ? r.playlistItemData : null, t0 = runs(cols[0] && cols[0].text)[0];
    w = w || (t0 && t0.navigationEndpoint && t0.navigationEndpoint.watchEndpoint) || (r.navigationEndpoint && r.navigationEndpoint.watchEndpoint);
    var play = r.overlay && r.overlay.musicItemThumbnailOverlayRenderer && r.overlay.musicItemThumbnailOverlayRenderer.content;
    play = play && play.musicPlayButtonRenderer && play.musicPlayButtonRenderer.playNavigationEndpoint;
    if (b && kindOf(b)) { it.kind = kindOf(b); it.id = b.browseId; it.params = b.params || ''; it.playlist = (play && play.watchPlaylistEndpoint && play.watchPlaylistEndpoint.playlistId) || ''; }
    else { w = w || (play && play.watchEndpoint); if (!w || !w.videoId) return null; it.kind = 'song'; it.id = w.videoId; it.video = moving(play && play.watchEndpoint) || moving(t0 && t0.navigationEndpoint && t0.navigationEndpoint.watchEndpoint) || moving(w); if (r.playlistItemData) it.entry = r.playlistItemData.playlistSetVideoId || ''; it.gone = r.musicItemRendererDisplayPolicy === 'MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT'; }
    return it.title ? it : null;
  }
  function card(r) {
    var it = blank(), nav = r.navigationEndpoint || {}, b = nav.browseEndpoint, w = nav.watchEndpoint;
    it.title = text(r.title); it.sub = text(r.subtitle); credits(runs(r.subtitle), it);
    it.art = art(r.thumbnailRenderer); it.explicit = explicit(r.subtitleBadges); fromMenu(r.menu, it);
    it.wide = r.aspectRatio === 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_RECTANGLE_16_9';
    var o = r.thumbnailOverlay && r.thumbnailOverlay.musicItemThumbnailOverlayRenderer, p = o && o.content && o.content.musicPlayButtonRenderer && o.content.musicPlayButtonRenderer.playNavigationEndpoint;
    if (w && w.videoId) { it.kind = 'song'; it.id = w.videoId; it.video = moving(w); }
    else if (b && kindOf(b)) { it.kind = kindOf(b); it.id = b.browseId; it.params = b.params || ''; it.playlist = (p && p.watchPlaylistEndpoint && p.watchPlaylistEndpoint.playlistId) || ''; }
    else if (nav.watchPlaylistEndpoint) { it.kind = 'mix'; it.id = nav.watchPlaylistEndpoint.playlistId; it.playlist = it.id; it.params = nav.watchPlaylistEndpoint.params || ''; }
    else return null;
    return it.title ? it : null;
  }
  function mood(r) {
    var it = blank(), b = r.clickCommand && r.clickCommand.browseEndpoint; if (!b) return null;
    it.kind = 'mood'; it.title = text(r.buttonText); it.id = b.browseId; it.params = b.params || '';
    it.color = r.solid && r.solid.leftStripeColor ? r.solid.leftStripeColor % 16777216 : 0;
    return it;
  }
  function panelVideo(x) {
    var wrap = x.playlistPanelVideoWrapperRenderer, r = x.playlistPanelVideoRenderer || (wrap && wrap.primaryRenderer.playlistPanelVideoRenderer); if (!r || !r.videoId) return null;
    var it = blank(); it.kind = 'song'; it.id = r.videoId; it.title = text(r.title); it.sub = text(r.shortBylineText) || text(r.longBylineText); credits(runs(r.longBylineText), it);
    it.dur = secs(text(r.lengthText)); it.art = art(r.thumbnail); it.explicit = explicit(r.badges); fromMenu(r.menu, it); it.video = moving(r.navigationEndpoint && r.navigationEndpoint.watchEndpoint);
    // 同じ曲の、もう一方（曲なら動画、動画なら曲）
    var o = arr(wrap && wrap.counterpart)[0], q = o && o.counterpartRenderer && panelVideo(o.counterpartRenderer); if (q && !q.video !== !it.video) it.pair = [q];
    return it;
  }
  function item(x) {
    if (x.musicResponsiveListItemRenderer) return listItem(x.musicResponsiveListItemRenderer);
    if (x.musicTwoRowItemRenderer) return card(x.musicTwoRowItemRenderer);
    if (x.musicNavigationButtonRenderer) return mood(x.musicNavigationButtonRenderer);
    return x.playlistPanelVideoRenderer || x.playlistPanelVideoWrapperRenderer ? panelVideo(x) : null;
  }
  var items = function (l) { return arr(l).map(item).filter(Boolean); };
  function cont(o) { // 続きの印（古い形・新しい形）
    var c = arr(o && o.continuations)[0]; c = c && (c.nextContinuationData || c.reloadContinuationData || c.nextRadioContinuationData); if (c) return 'q:' + c.continuation;
    var l = arr(o && o.contents).concat(arr(o && o.continuationItems)), e = l.length && l[l.length - 1].continuationItemRenderer, t = e && find(e, 'token', 0); return t ? 'b:' + t : '';
  }
  function more(b) { return b && b.browseEndpoint && b.browseEndpoint.browseId ? { id: b.browseEndpoint.browseId, params: b.browseEndpoint.params || '' } : null; }

  // 棚（見出しと中身）
  function shelves(list, page) {
    arr(list).forEach(function (s) {
      var c = s.musicCarouselShelfRenderer || s.musicImmersiveCarouselShelfRenderer, v = s.musicShelfRenderer, p = s.musicPlaylistShelfRenderer, g = s.gridRenderer, k = s.musicCardShelfRenderer, d = s.musicDescriptionShelfRenderer, out = null;
      if (s.itemSectionRenderer) return shelves(s.itemSectionRenderer.contents, page);
      if (s.musicResponsiveListItemRenderer || s.musicTwoRowItemRenderer) { // 棚に入らず、1つずつ並んでいるもの（検索の「すべて」）
        var one = item(s), last = page.shelves[page.shelves.length - 1]; if (!one) return;
        if (!last || !last.loose) page.shelves.push(last = { title: '', sub: '', items: [], more: null, style: 'rows', loose: true }); last.items.push(one); return;
      }
      if (c) {
        var h = c.header && (c.header.musicCarouselShelfBasicHeaderRenderer || {}), btn = h && h.moreContentButton && h.moreContentButton.buttonRenderer, l = items(c.contents);
        out = { title: text(h && h.title), sub: text(h && h.strapline), items: l, more: more(btn && btn.navigationEndpoint) || more(runs(h && h.title)[0] && runs(h && h.title)[0].navigationEndpoint),
                style: l[0] && l[0].kind === 'mood' ? 'moods' : arr(c.contents)[0] && c.contents[0].musicResponsiveListItemRenderer ? 'columns' : 'cards' };
      } else if (v) out = { title: text(v.title), sub: '', items: items(v.contents), more: more(v.bottomEndpoint) || more(runs(v.title)[0] && runs(v.title)[0].navigationEndpoint), style: 'rows', cont: cont(v) };
      else if (p) { out = { title: '', sub: '', items: items(p.contents), more: null, style: 'rows', cont: cont(p) }; }
      else if (g) { var gl = items(g.items); out = { title: text(g.header && g.header.gridHeaderRenderer && g.header.gridHeaderRenderer.title), sub: '', items: gl, more: null, style: gl[0] && gl[0].kind === 'mood' ? 'moods' : 'grid', cont: cont(g) }; }
      else if (k) {
        var t = blank(), r0 = runs(k.title)[0] || {}, n = r0.navigationEndpoint || {}; t.title = text(k.title); t.sub = text(k.subtitle); credits(runs(k.subtitle), t); t.art = art(k.thumbnail); fromMenu(k.menu, t); t.explicit = explicit(k.subtitleBadges);
        if (n.watchEndpoint) { t.kind = 'song'; t.id = n.watchEndpoint.videoId; t.video = moving(n.watchEndpoint); } else if (n.browseEndpoint) { t.kind = kindOf(n.browseEndpoint); t.id = n.browseEndpoint.browseId; }
        var kl = items(k.contents); if (t.kind === 'artist') kl.forEach(function (i) { if (i.kind === 'song' && !i.artists.some(function (a) { return a.name; })) i.artists = [{ name: t.title, id: t.id }]; });
        if (t.kind) page.shelves.push({ title: '', sub: '', items: [t].concat(kl), more: null, style: 'top' });
      } else if (d && !page.desc) page.desc = text(d.description);
      if (out && out.items.length) page.shelves.push(out);
    });
  }
  function header(o, page) {
    if (!o) return;
    if (o.musicEditablePlaylistDetailHeaderRenderer) page.mine = true; // 自分で作ったもの
    if (o.musicEditablePlaylistDetailHeaderRenderer) return header(o.musicEditablePlaylistDetailHeaderRenderer.header, page);
    var h = o.musicResponsiveHeaderRenderer || o.musicImmersiveHeaderRenderer || o.musicVisualHeaderRenderer || o.musicDetailHeaderRenderer || o.musicHeaderRenderer; if (!h) return;
    page.title = text(h.title) || page.title; page.sub = text(h.subtitle); page.sub2 = text(h.secondSubtitle);
    page.art = art(h.foregroundThumbnail) || art(h.thumbnail); page.explicit = explicit(h.subtitleBadge || h.subtitleBadges);
    var by = runs(h.straplineTextOne).length ? h.straplineTextOne : null; page.by = by ? text(by) : '';
    var it = blank(); credits(runs(by || h.subtitle), it); page.artists = it.artists; if (!page.by) page.by = it.artists.map(function (a) { return a.name; }).join('、');
    var d = h.description; page.desc = text(d && d.musicDescriptionShelfRenderer ? d.musicDescriptionShelfRenderer.description : d);
    page.year = (page.sub.match(/\b(19|20)\d\d\b/) || [''])[0];
    var js = JSON.stringify([h.buttons, h.playButton, h.menu]), m = js.match(/"playlistId":"((?:OLAK5uy_|PL|VL|RDCLAK|RDAO|LM|SE)[^"]*)"/); if (m) page.playlist = m[1];
    var r = JSON.stringify([h.startRadioButton, h.buttons, h.menu]).match(/"playlistId":"(RD(?!CLAK)[^"]*)"/); if (r) page.radio = r[1];
  }
  function emptyPage() { return { title: '', sub: '', sub2: '', by: '', art: '', desc: '', year: '', explicit: false, artists: [], playlist: '', radio: '', shelves: [], cont: '', chips: [] }; }
  function chips(o, page) {
    arr(o && o.chipCloudRenderer && o.chipCloudRenderer.chips).forEach(function (c) {
      c = c.chipCloudChipRenderer; if (!c) return; var n = c.navigationEndpoint || {}, e = n.searchEndpoint || n.browseEndpoint; if (e && text(c.text)) page.chips.push({ title: text(c.text), id: e.browseId || '', params: e.params || '', on: !!c.isSelected });
    });
  }
  function section(o, page) { if (!o) return; shelves(o.contents, page); chips(o.header, page); page.cont = cont(o) || page.cont; }
  function parse(j) {
    var page = emptyPage(), c = j.contents || {}, two = c.twoColumnBrowseResultsRenderer, one = c.singleColumnBrowseResultsRenderer || c.tabbedSearchResultsRenderer, tab = function (r) { return arr(r && r.tabs).map(function (t) { return t.tabRenderer && t.tabRenderer.content; }).filter(Boolean)[0]; };
    header(j.header, page);
    if (two) {
      var t = tab(two), l = arr(t && t.sectionListRenderer && t.sectionListRenderer.contents);
      header(l[0], page); section(two.secondaryContents && two.secondaryContents.sectionListRenderer, page);
      shelves(l.filter(function (x) { return !x.musicResponsiveHeaderRenderer && !x.musicEditablePlaylistDetailHeaderRenderer; }), page);
    } else if (one) { var o = tab(one); section(o && o.sectionListRenderer, page); }
    else if (c.sectionListRenderer) section(c.sectionListRenderer, page);
    var cc = j.continuationContents; if (cc) { var k = Object.keys(cc)[0], v = cc[k];
      if (k === 'sectionListContinuation') section(v, page);
      else { var it = items(v.contents || v.items); if (it.length) page.shelves.push({ title: '', sub: '', items: it, more: null, style: 'rows', cont: cont(v) }); } }
    arr(j.onResponseReceivedActions).forEach(function (a) { var l = a.appendContinuationItemsAction && a.appendContinuationItemsAction.continuationItems; if (l) { var it = items(l); if (it.length) page.shelves.push({ title: '', sub: '', items: it, more: null, style: 'rows', cont: cont({ contents: l }) }); else shelves(l, page); } });
    // アルバムの曲の一覧には、ジャケットと名前が付いていない
    var named = function (i) { return i.artists.some(function (a) { return a.name; }) || !/^(再生回数.*|\d+(:\d\d)+)?( • .*)?$/.test(i.sub); };
    page.shelves.forEach(function (s) { if (s.style === 'rows') s.items.forEach(function (i) { if (i.kind !== 'song') return; if (!i.art) i.art = page.art; if (named(i)) return; if (page.artists.length) i.artists = page.artists; else if (page.by && i.artists.length < 2) i.artists = [{ name: page.by, id: '' }]; }); });
    return page;
  }

  // ---- 窓口
  async function sha(s) { var b = await crypto.subtle.digest('SHA-1', new TextEncoder().encode(s)); return Array.from(new Uint8Array(b)).map(function (x) { return x.toString(16).padStart(2, '0'); }).join(''); }
  var cookie = function (n) { var m = document.cookie.match(new RegExp('(?:^|; )' + n + '=([^;]*)')); return m ? m[1] : ''; };
  async function call(path, body, query) {
    var y = window.ytcfg, ctx = JSON.parse(JSON.stringify(y.get('INNERTUBE_CONTEXT'))), h = { 'Content-Type': 'application/json' }, id = cookie('SAPISID') || cookie('__Secure-3PAPISID');
    ctx.client.hl = 'ja'; if (!y.get('LOGGED_IN')) ctx.client.gl = 'JP';
    if (y.get('VISITOR_DATA')) h['X-Goog-Visitor-Id'] = y.get('VISITOR_DATA');
    if (id && y.get('LOGGED_IN')) { // ページ自身と同じ、ログインしていることの示し方
      var t = Math.floor(Date.now() / 1000); h.Authorization = 'SAPISIDHASH ' + t + '_' + await sha(t + ' ' + id + ' ' + location.origin);
      h['X-Origin'] = location.origin; h['X-Goog-AuthUser'] = String(y.get('SESSION_INDEX') || 0); if (y.get('DELEGATED_SESSION_ID')) h['X-Goog-PageId'] = y.get('DELEGATED_SESSION_ID');
    }
    var r = await fetch('/youtubei/v1/' + path + '?prettyPrint=false' + (query || ''), { method: 'POST', credentials: 'same-origin', headers: h, body: JSON.stringify(Object.assign({ context: ctx }, body)) });
    if (!r.ok) throw new Error('http ' + r.status); return r.json();
  }
  function contArgs(c) { var t = encodeURIComponent(c.slice(2)); return c[0] === 'q' ? [{}, '&ctoken=' + t + '&continuation=' + t + '&type=next'] : [{ continuation: c.slice(2) }, '']; }

  var mu = {
    parse: parse, call: call, find: find,
    ready: function () { return !!(window.ytcfg && ytcfg.get && ytcfg.get('INNERTUBE_CONTEXT')); },
    loggedIn: function () { return !!(window.ytcfg && ytcfg.get('LOGGED_IN')); },
    page: async function (id, params) { var b = { browseId: id }; if (params) b.params = params; return JSON.stringify(parse(await call('browse', b))); },
    more: async function (c) { var a = contArgs(c); return JSON.stringify(parse(await call('browse', a[0], a[1]))); },
    search: async function (q, params) { var b = { query: q }; if (params) b.params = params; return JSON.stringify(parse(await call('search', b))); },
    moreSearch: async function (c) { var a = contArgs(c); return JSON.stringify(parse(await call('search', a[0], a[1]))); },
    suggest: async function (q) {
      var j = await call('music/get_search_suggestions', { input: q }), out = [];
      arr(j.contents).forEach(function (s) { arr(s.searchSuggestionsSectionRenderer && s.searchSuggestionsSectionRenderer.contents).forEach(function (x) { var r = x.searchSuggestionRenderer || x.historySuggestionRenderer; if (r) out.push(text(r.suggestion)); }); });
      return JSON.stringify(out);
    },
    // 続けて流す曲：プレイリスト・ミックス・曲から始めるラジオ
    queue: async function (video, list, params) {
      var b = { enablePersistentPlaylistPanel: true, isAudioOnly: true, tunerSettingValue: 'AUTOMIX_SETTING_NORMAL' }; if (video) b.videoId = video; if (list) b.playlistId = list.replace(/^VL/, ''); if (params) b.params = params;
      var j = await call('next', b), p = find(j, 'playlistPanelRenderer', 0), l = '';
      arr(find(j, 'tabs', 0)).forEach(function (t) { var e = t.tabRenderer && t.tabRenderer.endpoint && t.tabRenderer.endpoint.browseEndpoint; if (e && /^MPLYt/.test(e.browseId)) l = e.browseId; });
      return JSON.stringify({ title: text(p && p.title), items: items(p && p.contents), lyrics: l, cont: cont(p) });
    },
    lyrics: async function (id) { var j = await call('browse', { browseId: id }), d = find(j, 'musicDescriptionShelfRenderer', 0); return JSON.stringify({ text: text(d && d.description), from: text(d && d.footer) }); },
    like: async function (id, on) { await call(on ? 'like/like' : 'like/removelike', { target: { videoId: id } }); return 'ok'; },
    // 自分で作ったプレイリスト：YouTube Music の「再生リストに追加」と同じ一覧に、ライブラリの絵と曲数を足す
    own: async function (id) {
      var none = function () { return null; }, got = await Promise.all([call('playlist/get_add_to_playlist', { videoIds: [id] }).catch(none), call('browse', { browseId: 'FEmusic_liked_playlists' }).catch(none)]);
      if (!got[0] && !got[1]) throw new Error('offline');
      var cards = {}, out = [], skip = /^(LM|SE|WL)$/;
      all(got[1], 'musicTwoRowItemRenderer').forEach(function (r) {
        var i = items([{ musicTwoRowItemRenderer: r }])[0]; if (!i || i.kind !== 'playlist') return; var k = i.id.replace(/^VL/, '');
        cards[k] = { id: k, title: i.title, sub: i.sub.split(' • ').filter(function (x) { return /\d/.test(x) && /曲|本|track|song/.test(x); }).pop() || '', art: i.art, has: false, mine: /"(playlistEditorEndpoint|deletePlaylistEndpoint)"/.test(JSON.stringify(r.menu || {})) };
      });
      all(got[0], 'playlistAddToOptionRenderer').forEach(function (r) { var k = r.playlistId, c = cards[k] || {}; if (!k || skip.test(k) || out.some(function (o) { return o.id === k; })) return; out.push({ id: k, title: text(r.title) || c.title || '', sub: c.sub || '', art: c.art || '', has: r.containsSelectedVideos === 'ALL' }); });
      Object.keys(cards).forEach(function (k) { var c = cards[k]; if (c.mine && !skip.test(k) && !out.some(function (o) { return o.id === k; })) out.push({ id: k, title: c.title, sub: c.sub, art: c.art, has: false }); });
      return JSON.stringify(out);
    },
    add: async function (list, id) {
      var j = await call('browse/edit_playlist', { playlistId: list, actions: [{ action: 'ACTION_ADD_VIDEO', addedVideoId: id, dedupeOption: 'DEDUPE_OPTION_CHECK' }] });
      return /SUCCEEDED/.test(j.status || '') ? 'ok' : /DEDUPE_OPTION|confirmDialog/.test(JSON.stringify(j)) ? 'dup' : 'no';
    },
    // entry は、プレイリストの中での1曲ごとの番号。わからないときは、中を順に見て探す
    remove: async function (list, id, entry) {
      var found = entry ? [entry] : [];
      for (var p = found.length ? null : parse(await call('browse', { browseId: 'VL' + list })), n = 0; p && n < 20; n++) {
        p.shelves.forEach(function (s) { s.items.forEach(function (i) { if (i.id === id && i.entry) found.push(i.entry); }); });
        var c = p.shelves.map(function (s) { return s.style === 'rows' && s.cont; }).filter(Boolean)[0]; if (found.length || !c) break;
        var a = contArgs(c); p = parse(await call('browse', a[0], a[1]));
      }
      var j = await call('browse/edit_playlist', { playlistId: list, actions: found.length ? found.map(function (e) { return { action: 'ACTION_REMOVE_VIDEO', setVideoId: e, removedVideoId: id }; }) : [{ action: 'ACTION_REMOVE_VIDEO_BY_VIDEO_ID', removedVideoId: id }] });
      return /SUCCEEDED/.test(j.status || '') ? 'ok' : 'no';
    },
    create: async function (title, id) { var j = await call('playlist/create', { title: title, privacyStatus: 'PRIVATE', videoIds: [id] }); return j.playlistId ? 'ok' : 'no'; },
    account: async function () { var j = await call('account/account_menu', {}), a = find(j, 'activeAccountHeaderRenderer', 0); return JSON.stringify({ name: text(a && a.accountName), art: art(a && a.accountPhoto) }); }
  };

  // ---- プレーヤー
  var want = null, next = [], over = false, held = false, early = 0, loadAt = 0, rate = 1, sent = 0, loads = 0;
  function P() { return document.getElementById('movie_player'); }
  // 映像の部品が2つあるとき（入れ替えの途中・次の用意）は、いま鳴っているほう
  var lastV = null;
  function V() {
    var l = document.querySelectorAll('#movie_player video'); if (l.length < 2) return lastV = l[0] || document.querySelector('video');
    l = Array.from(l); return lastV = l.find(function (v) { return !v.paused && v.readyState > 1; }) || l.find(function (v) { return v === lastV; }) || l.find(function (v) { return v.currentSrc; }) || l[0];
  }
  function post(o) { try { window.webkit.messageHandlers.muEvent.postMessage(o); } catch (e) {} }
  function mine() { var p = P(), d = p && p.getVideoData && p.getVideoData(); return d ? d.video_id : ''; }
  function ad() { var p = P(); return !!(p && /\bad-(showing|interrupting)\b/.test(p.className)); }
  function tell(name) { var v = V(); if (!v || !want) return; sent = Date.now(); post({ name: name, id: mine(), want: want.id, t: v.currentTime || 0, d: isFinite(v.duration) ? v.duration : 0, on: !v.paused && !v.ended, wait: v.readyState < 3 && !v.paused, ad: ad(), pip: small(v) }); }
  function info() { // ロック画面・コントロールセンター
    if (!want || !navigator.mediaSession || !window.MediaMetadata) return;
    try { orig.meta.call(navigator.mediaSession, new MediaMetadata({ title: want.title, artist: want.artist, album: want.album, artwork: want.art ? [{ src: want.art, sizes: '544x544', type: 'image/jpeg' }] : [] })); } catch (e) {}
  }
  var orig = {};
  try {
    var S = MediaSession.prototype, m = Object.getOwnPropertyDescriptor(S, 'metadata'), act = S.setActionHandler; orig.meta = m.set; orig.act = act;
    Object.defineProperty(S, 'metadata', { configurable: true, enumerable: true, get: m.get, set: function (v) { if (!want) m.set.call(this, v); } });
    S.setActionHandler = function (n, f) { if (!want) return act.call(this, n, f); };
  } catch (e) {}
  function handlers() {
    if (!orig.act) return; var s = navigator.mediaSession, on = function (n, f) { try { orig.act.call(s, n, f); } catch (e) {} };
    on('play', function () { mu.resume(); }); on('pause', function () { mu.pause(); });
    on('nexttrack', function () { post({ name: 'next' }); }); on('previoustrack', function () { post({ name: 'previous' }); });
    on('seekto', function (d) { mu.seek(d.seekTime); }); on('seekforward', null); on('seekbackward', null);
  }
  function load(it, at) {
    want = it; over = held = false; early = 0; loadAt = Date.now(); var p = P(), n = ++loads; if (!p || !p.loadVideoById) return 'none';
    handlers(); info(); p.loadVideoById(it.id, at || 0); if (p.playVideo) p.playVideo(); if (p.unMute) p.unMute();
    [600, 1800, 4000].forEach(function (t) { setTimeout(function () { if (n !== loads) return; info(); var v = V(); if (v) v.playbackRate = rate; if (v && v.paused && !held && mine() === it.id && !v.currentTime) { var q = v.play(); if (q && q.catch) q.catch(function () {}); } }, t); });
    setTimeout(function () { // 鳴らせない曲（地域・年齢の制限など）
      if (n !== loads) return; var v = V(), s = p.getPlayerResponse && (p.getPlayerResponse() || {}).playabilityStatus;
      if (v && v.currentTime > 0.1) return; if (s && s.status && s.status !== 'OK') post({ name: 'fail', want: it.id, why: s.reason || text(s.messages) || s.status });
    }, 7000);
    return 'ok';
  }
  function step() { var n = next.shift(); if (!n) return; load(n, 0); post({ name: 'moved', id: n.id }); }
  mu.play = function (it, after, at) { next = arr(after); return load(it, at); };
  // アプリからの知らせは遅れて届くことがある：もう別の曲に進んでいたら聞かず、終わって待っていたらすぐ始める
  mu.next = function (list, now) { if (!want || want.id !== now) return; next = arr(list); if (over && !held) step(); };
  mu.pause = function () {
    held = true; if (window.__orbitMedia && __orbitMedia.stop) __orbitMedia.stop();
    // 読み込んでいる途中に止めた：読み込みが終わると鳴り出すので、プレーヤーにも止めると伝えて、しばらく見張る
    var v = V(), p = P(); if (!over && (!v || v.readyState < 3 || Date.now() - loadAt < 3000)) { early = Date.now(); if (p && p.pauseVideo) p.pauseVideo(); }
    if (v) v.pause();
  };
  mu.resume = function () { held = false; var v = V(); if (early) { early = 0; if (P() && P().playVideo) P().playVideo(); } if (v) { var q = v.play(); if (q && q.catch) q.catch(function () {}); } };
  mu.seek = function (t) { var p = P(), v = V(); if (p && p.seekTo) p.seekTo(t, true); else if (v) v.currentTime = t; setTimeout(function () { tell('time'); }, 150); };
  // 映像を、このページいっぱいに出す（ページは動画の置き場所に移されている）。上にある部品ごと押し広げる
  var staged = false;
  function stage() {
    var v = V(); if (!v) return;
    for (var e = v; e && e !== document.documentElement; e = e.parentElement) if (!e.hasAttribute('mu-up')) e.setAttribute('mu-up', '');
    // 入れ替わる前の部品に印が残っていると、黒いまま上にかぶさる
    document.querySelectorAll('[mu-up]').forEach(function (e) { if (!e.contains(v)) e.removeAttribute('mu-up'); });
  }
  // ---- 音は進んでいるのに、映像だけ黒い・止まっているとき
  // （このあとに入る MediaKeeper が、画面を離れたこと・小窓のことを、ページから隠す。その前に、本当のことを聞く方法を取っておく）
  var truly = Object.getOwnPropertyDescriptor(Document.prototype, 'visibilityState'), form = Object.getOwnPropertyDescriptor(HTMLVideoElement.prototype, 'webkitPresentationMode');
  function away() { return !!truly && truly.get.call(document) === 'hidden'; }
  function small(v) { try { return !!form && form.get.call(v) === 'picture-in-picture'; } catch (e) { return false; } }
  function outside(v) { try { return !!form && form.get.call(v) !== 'inline'; } catch (e) { return false; } }
  // 映像の部品を一瞬だけ外して、iPhone に映像の層を作り直させる（音は続く）
  mu.redraw = function () {
    var v = V(); if (!staged || !v || away() || outside(v)) return 'no';
    stage(); v.style.setProperty('display', 'none', 'important'); void v.offsetHeight;
    setTimeout(function () { v.style.removeProperty('display'); }, 60);
    return 'ok';
  };
  function frames(v) { try { if (v.getVideoPlaybackQuality) return v.getVideoPlaybackQuality().totalVideoFrames; } catch (e) {} return typeof v.webkitDecodedFrameCount === 'number' ? v.webkitDecodedFrameCount : -1; }
  var eye = {};
  function watch() {
    var v = V(); if (!staged || !want || !v || v.paused || v.seeking || v.readyState < 3 || away() || outside(v) || ad()) { eye.t = v ? v.currentTime : 0; return; }
    var f = frames(v), t = v.currentTime;
    if (eye.v !== v || eye.id !== want.id) { eye = { v: v, id: want.id, f: f, t: t, seen: false, step: 0, since: t }; return; }
    if (f !== eye.f) { if (f > eye.f && eye.f >= 0) eye.seen = true; eye.f = f; eye.t = t; if (eye.step && t - eye.since > 20) eye.step = 0; return; }
    if (t < eye.t) eye.t = t;
    if (!eye.seen && v.videoWidth) return; // コマの数を数えられないとき
    if (t - eye.t < 3 * Math.max(1, v.playbackRate)) return;
    eye.t = eye.since = t; eye.step++;
    if (eye.step === 1) mu.redraw(); else if (eye.step === 2) v.currentTime = t; else if (eye.step === 3) post({ name: 'dark', id: mine(), want: want.id, t: t });
  }
  setInterval(watch, 1000);
  // 小窓や全画面から戻ったあと
  window.addEventListener('webkitpresentationmodechanged', function (e) { if (e.target === V()) tell('time'); if (e.target === V() && !outside(e.target)) setTimeout(mu.redraw, 500); }, true);
  window.addEventListener('webkitendfullscreen', function () { setTimeout(mu.redraw, 800); }, true);
  mu.stage = function (on) {
    staged = on;
    if (on && !document.getElementById('mu-up')) {
      var s = document.createElement('style'); s.id = 'mu-up';
      s.textContent = '[mu-up]{display:block!important;visibility:visible!important;opacity:1!important;transform:none!important;translate:none!important;scale:none!important;filter:none!important;contain:none!important;clip-path:none!important;perspective:none!important;will-change:auto!important;transition:none!important;animation:none!important;overflow:visible!important;position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;min-width:0!important;min-height:0!important;max-width:none!important;max-height:none!important;margin:0!important;padding:0!important;border-radius:0!important;z-index:2147483647!important;background:#000!important}video[mu-up]{object-fit:contain!important}';
      document.documentElement.appendChild(s);
    }
    if (on) stage(); else document.querySelectorAll('[mu-up]').forEach(function (e) { e.removeAttribute('mu-up'); });
    window.dispatchEvent(new Event('resize')); // 大きさに合った画質になるように
  };
  setInterval(function () { if (staged) stage(); }, 700);
  // 全画面から戻ると iPhone が止めるので、鳴っていたなら続ける
  var haltedAt = 0;
  window.addEventListener('pause', function (e) { if (e.target === V()) haltedAt = Date.now(); }, true);
  window.addEventListener('webkitendfullscreen', function () { [100, 500].forEach(function (t) { setTimeout(function () { var v = V(); if (v && v.paused && !v.ended && Date.now() - haltedAt < 1200) mu.resume(); }, t); }); }, true);
  mu.full = function () { var v = V(); if (v && v.webkitEnterFullscreen) v.webkitEnterFullscreen(); };
  mu.rate = function (r) { rate = r; var v = V(); if (v) v.playbackRate = r; };
  mu.now = function () { return { id: mine(), v: V(), ad: ad(), since: Date.now() - loadAt }; }; // MuListen が使う
  mu.stop = function () { next = []; over = false; mu.pause(); want = null; };
  mu.state = function () { var v = V(); return JSON.stringify({ player: !!(P() && P().loadVideoById), id: mine(), want: want && want.id, t: v && v.currentTime, d: v && v.duration, paused: v && v.paused, muted: v && v.muted, status: P() && P().getPlayerResponse && (P().getPlayerResponse() || {}).playabilityStatus }); };
  window.addEventListener('ended', function (e) {
    if (!want || e.target !== V() || ad()) return; e.stopImmediatePropagation(); // ページが自分の次の曲へ進まないように
    tell('ended'); over = true; if (!held) step();
  }, true);
  ['playing', 'pause', 'waiting', 'seeked', 'durationchange'].forEach(function (n) { window.addEventListener(n, function (e) { if (e.target === V()) { if (n === 'playing' && held && Date.now() - early < 10000) { e.target.pause(); return; } if (n === 'playing') { over = held = false; info(); if (e.target.playbackRate !== rate) e.target.playbackRate = rate; } tell(n); } }, true); });
  window.addEventListener('timeupdate', function (e) { if (e.target === V() && Date.now() - sent > 450) tell('time'); }, true);
  Object.defineProperty(window, '__mu', { value: mu });
})();
"""#
}
