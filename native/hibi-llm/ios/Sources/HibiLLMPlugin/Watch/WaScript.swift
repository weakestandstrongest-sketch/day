/// 裏の YouTube（m.youtube.com）のページに入れるスクリプト。MuScript（プレーヤーと窓口）のあとに入れる。
/// - `__wa.home / browse / search / more / watch / comments / shorts / short`：一覧や説明を、読みやすい形にして返す
/// - `__wa.channel / history / forget`：チャンネルの画面・再生履歴・履歴から消す
/// - `__wa.quality`：できるだけきれいな画質にする
enum WaScript {
    static let source = #"""
(function () {
  var mu = window.__mu; if (!mu || window.__wa || !/(^|\.)youtube\.com$/.test(location.hostname)) return;
  var arr = function (x) { return Array.isArray(x) ? x : []; }, find = mu.find, call = mu.call;
  function all(o, key) { var out = []; (function go(x, d) { if (!x || typeof x !== 'object' || d > 24) return; for (var k in x) { if (k === key) out.push(x[k]); else go(x[k], d + 1); } })(o, 0); return out; } // 深いところにあるもの全部
  function text(t) { return !t ? '' : typeof t === 'string' ? t : t.content || t.simpleText || arr(t.runs).map(function (r) { return r.text; }).join(''); }
  function clean(s) { return (s || '').replace(/[\u200e\u200f\u2066-\u2069]/g, ''); }
  function pic(t) { var l = arr(t && (t.thumbnails || t.sources)), u = l.length ? l[l.length - 1].url || '' : ''; return u.indexOf('//') === 0 ? 'https:' + u : u; }
  function blank(kind, id) { return { kind: kind, id: id || '', title: '', by: '', byId: '', byArt: '', art: '', dur: '', views: '', when: '', live: false }; }
  function channelId(o) { var m = JSON.stringify(o || '').match(/"browseId":"(UC[\w-]+)"/); return m ? m[1] : ''; }

  // 見たところまで（%）・たて長か・履歴から消すための印
  function marks(it, face, menu) {
    var t = JSON.stringify(face || ''), m = t.match(/"(?:percentDurationWatched|startPercent)":(\d+)/); if (m) it.pct = +m[1];
    if (/"style":"SHORTS"|_SHORTS"/.test(t)) it.tall = true;
    (function go(o) { if (it.forget || !o || typeof o !== 'object') return; if (!Array.isArray(o) && /履歴.{0,3}から|watch history/i.test(text(o.text || o.title))) { var f = find(o, 'feedbackToken', 0); if (f) { it.forget = f; return; } } for (var k in o) go(o[k]); })(menu);
    return it;
  }
  function video(r) { // これまでの形
    if (!r.videoId) return null; var it = blank('video', r.videoId), c = r.channelThumbnail && r.channelThumbnail.channelThumbnailWithLinkRenderer || r.channelThumbnailSupportedRenderers && r.channelThumbnailSupportedRenderers.channelThumbnailWithLinkRenderer, by = r.shortBylineText || r.longBylineText || r.ownerText;
    it.title = text(r.headline || r.title); it.by = text(by); it.byId = channelId(by) || channelId(c && c.navigationEndpoint); it.byArt = pic(c && c.thumbnail || r.channelThumbnail); it.art = pic(r.thumbnail);
    it.dur = text(r.lengthText); it.views = text(r.shortViewCountText || r.viewCountText); it.when = text(r.publishedTimeText); it.live = /BADGE_STYLE_TYPE_LIVE_NOW|"style":"LIVE"/.test(JSON.stringify([r.badges, r.thumbnailOverlays]));
    marks(it, [r.thumbnailOverlays, r.navigationEndpoint && r.navigationEndpoint.reelWatchEndpoint ? { style: 'SHORTS' } : 0], r.menu); return it.title ? it : null;
  }
  function lockup(r) { // 新しい形
    if (r.contentId && (/_(PLAYLIST|PODCAST|COURSE|MIX|RADIO)$/.test(r.contentType || '') || /^RD/.test(r.contentId))) return lockList(r);
    if (r.contentType !== 'LOCKUP_CONTENT_TYPE_VIDEO' || !r.contentId) return null;
    var it = blank('video', r.contentId), m = r.metadata && r.metadata.lockupMetadataViewModel || {}, rows = arr(find(m.metadata, 'metadataRows', 0));
    it.title = text(m.title); it.art = pic(find(r.contentImage, 'image', 0)); it.byArt = pic(find(m.image, 'image', 0)); it.byId = channelId(m);
    var parts = rows.map(function (x) { return arr(x.metadataParts).map(function (p) { return clean(text(p.text)); }).filter(Boolean); }).filter(function (x) { return x.length; });
    if (parts.length > 1) { it.by = parts[0].join('、'); parts = parts.slice(1); } parts.forEach(function (l) { l.forEach(function (s) { if (/視聴|views|watching/.test(s)) it.views = s; else if (/前|ago|配信|公開/.test(s)) it.when = s; else if (!it.by) it.by = s; }); });
    var b = JSON.stringify(r.contentImage || '').match(/"text":"(\d+(?::\d\d)+)"/); if (b) it.dur = b[1]; it.live = /BADGE_STYLE_LIVE|_LIVE"/.test(JSON.stringify(r.contentImage || ''));
    marks(it, r.contentImage, m.menuButton); return it.title ? it : null;
  }
  // 再生リスト（views に本数）
  function lockList(r) {
    var it = blank('playlist', r.contentId), m = r.metadata && r.metadata.lockupMetadataViewModel || {}, b = JSON.stringify(r.contentImage || '').match(/"text":"([^"]*\d[^"]*(?:本|レッスン|エピソード|video|lesson|episode)[^"]*)"/);
    it.title = text(m.title); it.art = pic(find(r.contentImage, 'image', 0)); it.views = b ? b[1] : '';
    if (/^RD/.test(it.id)) { it.lead = lead(r.rendererContext || r, it.id); it.views = 'ミックス'; it.by = arr(find(m.metadata, 'metadataRows', 0)).map(function (x) { return arr(x.metadataParts).map(function (p) { return clean(text(p.text)); }).filter(Boolean).join('・'); }).filter(Boolean)[0] || ''; }
    return it.title ? it : null;
  }
  // ミックス（YouTube が自動で作る、終わりのない再生リスト）の、はじめの1本
  function lead(o, id) { var e = find(o, 'watchEndpoint', 0) || {}; return e.videoId || (/^RD(MM)?[\w-]{11}$/.test(id) ? id.slice(-11) : ''); }
  function list(r) {
    if (!r.playlistId) return null; var it = blank('playlist', r.playlistId); it.title = text(r.title); it.by = text(r.shortBylineText).split(' · ')[0].trim(); it.art = pic(r.thumbnail || find(r.thumbnails, 'thumbnails', 0) && { thumbnails: find(r.thumbnails, 'thumbnails', 0) }); it.views = text(r.videoCountText || r.thumbnailText); it.when = text(r.publishedTimeText); if (/^RD/.test(it.id)) { it.lead = lead(r.navigationEndpoint, it.id); it.views = 'ミックス'; } return it.title ? it : null;
  }
  // 投稿（views に高評価・dur にコメントの数）
  function post(r) {
    r = r.post && (r.post.backstagePostRenderer || r.post.sharedPostRenderer) || r; if (!r.postId) return null;
    var it = blank('post', r.postId), im = find(r.backstageAttachment, 'image', 0), b = find(r.actionButtons, 'replyButton', 0); it.title = text(r.contentText || r.content); it.by = text(r.authorText || r.displayName); it.byId = channelId(r.authorEndpoint); it.byArt = pic(r.authorThumbnail);
    it.when = text(r.publishedTimeText); it.views = text(r.voteCount); it.dur = text(b && b.buttonRenderer && b.buttonRenderer.text);
    // ついているもの：写真（何枚か）・アンケート・動画。ほかの人の投稿を広めたものは、中身を元の投稿から
    var a = r.backstageAttachment, from = find(r.originalPost, 'backstagePostRenderer', 0); if (!a && from) { var o = post(from); if (o) { it.title = [it.title, (o.by ? o.by + '：' : '') + o.title].filter(Boolean).join('\n\n'); it.art = o.art; it.pics = o.pics; it.poll = o.poll; it.clip = o.clip; } return it.title || it.art ? it : null; }
    var many = all(a, 'backstageImageRenderer').map(function (x) { return pic(x.image); }).filter(Boolean), q = find(a, 'pollRenderer', 0), v = { items: [], chips: [], cont: '', sections: [], loose: 0, seen: {} }; if (!q) gather(a, v); v = v.items[0];
    it.art = many[0] || (v ? v.art : pic(im)); if (many.length > 1) it.pics = many; if (q) it.poll = arr(q.choices).map(function (c) { return text(c.text); }).filter(Boolean); if (v && /^(video|short)$/.test(v.kind)) it.clip = v.id;
    return it.title || it.art ? it : null;
  }
  function short(r) {
    var e = find(r.onTap || r.navigationEndpoint, 'reelWatchEndpoint', 0), it = blank('short', e && e.videoId || r.videoId); if (!it.id) return null;
    var o = r.overlayMetadata || {}, says = (r.accessibilityText || '').match(/^(.+?)[、,]\s*[\d.,]+\s*[万億KM]?\s*(?:回|views)/);
    it.title = text(o.primaryText) || text(r.headline) || (says ? says[1] : ''); it.views = text(o.secondaryText) || text((find(o.secondRow, 'metadataParts', 0) || [{}])[0].text) || text(r.viewCountText);
    it.art = pic(e && e.thumbnail) || pic(find(r.thumbnailViewModel, 'image', 0)) || pic(r.thumbnail); return it;
  }
  function channel(r) {
    if (!r.channelId) return null; var it = blank('channel', r.channelId); it.title = text(r.displayName || r.title); it.by = it.title; it.byId = it.id; it.art = it.byArt = pic(r.thumbnail);
    it.views = clean(/登録者|subscriber/.test(text(r.videoCountText)) ? text(r.videoCountText) : text(r.subscriberCountText)); return it.title ? it : null;
  }
  var MAKE = { videoWithContextRenderer: video, compactVideoRenderer: video, videoRenderer: video, gridVideoRenderer: video, lockupViewModel: lockup, shortsLockupViewModel: short, reelItemRenderer: short, compactChannelRenderer: channel, channelRenderer: channel,
    channelFeaturedVideoRenderer: video, channelVideoPlayerRenderer: video, playlistVideoRenderer: video, compactPlaylistRenderer: list, playlistRenderer: list, gridPlaylistRenderer: list, radioRenderer: list, compactRadioRenderer: list, gridRadioRenderer: list, playlistPanelVideoRenderer: video,
    backstagePostThreadRenderer: post, backstagePostRenderer: post, sharedPostRenderer: post, postRenderer: post };
  var SHELF = { shelfRenderer: 1, reelShelfRenderer: 1, richShelfRenderer: 1, itemSectionRenderer: 1 };
  var SKIP = { menu: 1, topbar: 1, engagementPanels: 1, playerOverlays: 1, responseContext: 1, frameworkUpdates: 1, metadata: 1, microformat: 1, adSlotRenderer: 1 };
  // 並んでいる順に、動画・ショート・チャンネルを拾う
  function gather(o, page) {
    if (!o || typeof o !== 'object') return;
    if (Array.isArray(o)) return o.forEach(function (x) { gather(x, page); });
    Object.keys(o).forEach(function (k) {
      var v = o[k]; if (SKIP[k] || !v || typeof v !== 'object') return;
      if (MAKE[k]) { var it = MAKE[k](v); if (it) keep(it, page); return; }
      if (SHELF[k] && !page.now) { // 見出しのついた、ひとまとまり（チャンネルのホーム・履歴の日付）
        var h = text(v.title) || text(find(v.header, 'title', 0)), to = find([v.endpoint, v.title && find(v.title, 'navigationEndpoint', 0)], 'browseEndpoint', 0);
        if (h) { page.now = { title: h, to: to && /^VL/.test(to.browseId || '') ? to.browseId.slice(2) : '', items: [], seen: {} }; gather(v, page); if (page.now.items.length) page.sections.push(page.now); page.now = null; return; }
      }
      if (k === 'continuationItemRenderer') { var t = find(v, 'token', 0); if (t) page.cont = t; return; }
      if (k === 'chipCloudChipRenderer' || k === 'chipViewModel') { chip(v, page); return; }
      gather(v, page);
    });
  }
  function keep(it, page) {
    var id = it.kind + it.id, now = page.now; if (now && !now.seen[id]) { now.seen[id] = 1; now.items.push(it); }
    if (!page.seen[id]) { page.seen[id] = 1; page.items.push(it); if (!now) page.loose++; }
  }
  function chip(c, page) {
    var title = text(c.text), e = c.navigationEndpoint || c.tapCommand, t = find(e, 'continuationCommand', 0); if (!title) return;
    page.chips.push({ title: title, token: t && t.token || '', on: !!(c.isSelected || c.selected) });
  }
  function read(j) { var p = { items: [], chips: [], cont: '', sections: [], loose: 0, seen: {} }; gather(j, p); delete p.seen; delete p.now; p.sections.forEach(function (s) { delete s.seen; }); return p; }
  var give = function (o) { return JSON.stringify(o); };

  // コメント：`more` は、返信を読むための印。返信の一覧も、同じ形で来る
  function comments(j) {
    var out = [], c = '', made = {};
    arr(find(j.frameworkUpdates, 'mutations', 0)).forEach(function (m) {
      var e = m.payload && m.payload.commentEntityPayload; if (!e) return; var p = e.properties || {}, a = e.author || {}, t = e.toolbar || {};
      var o = { id: p.commentId || String(out.length), by: a.displayName || '', byId: a.channelId || '', art: a.avatarThumbnailUrl || '', text: text(p.content), when: p.publishedTime || '', likes: (t.likeCountNotliked || '').trim(), replies: (t.replyCount || '').trim(), more: '' };
      made[o.id] = o; out.push(o);
    });
    arr(j.onResponseReceivedEndpoints || j.onResponseReceivedActions).forEach(function (r) { var l = arr((r.reloadContinuationItemsCommand || r.appendContinuationItemsAction || {}).continuationItems);
      l.forEach(function (x) { // 入れものの形が何通りかある
        var th = x.commentThreadRenderer || {}, e = th.comment && th.comment.commentRenderer || x.commentRenderer, o;
        if (e) { o = { id: e.commentId || String(out.length), by: text(e.authorText), byId: channelId(e.authorEndpoint), art: pic(e.authorThumbnail), text: text(e.contentText), when: text(e.publishedTimeText), likes: text(e.voteCount), replies: e.replyCount ? String(e.replyCount) : '', more: '' }; made[o.id] = o; out.push(o); }
        else o = made[find(th.commentViewModel || x.commentViewModel, 'commentId', 0) || ''];
        if (o) o.more = find(th.replies || e && e.replies, 'token', 0) || find(find(th.replies || e && e.replies, 'nextContinuationData', 0), 'continuation', 0) || '';
      });
      var e = l.length && l[l.length - 1].continuationItemRenderer, k = e && find(e, 'token', 0); if (k) c = k; });
    return { items: out, cont: c };
  }
  // チャプター：投稿者が区切ったもの。一覧がなければ、映像の下の線に付いた区切りから
  function chapters(j) {
    var out = [], put = function (t, title, art) { if (t >= 0 && title && !out.some(function (c) { return c.t === t; })) out.push({ t: t, title: title, art: art }); };
    arr(j.engagementPanels).forEach(function (p) {
      if (out.length) return; // 投稿者のもの・自動のもの・よく見られたところ…と、板が分かれている。はじめに来たひと組だけ
      if (/heatmap|key-moments|transcript/i.test(find(p, 'panelIdentifier', 0) || '')) return;
      all(p, 'macroMarkersListItemRenderer').forEach(function (m) {
        var e = find(m.onTap, 'watchEndpoint', 0) || {}, s = text(m.timeDescription).trim(), t = e.startTimeSeconds != null ? +e.startTimeSeconds : /^\d+(:\d\d)+$/.test(s) ? s.split(':').reduce(function (a, b) { return a * 60 + +b; }, 0) : -1; put(t, text(m.title), pic(m.thumbnail)); });
    });
    if (!out.length) all(j.playerOverlays, 'chapterRenderer').forEach(function (c) { put(Math.floor((+c.timeRangeStartMillis || 0) / 1000), text(c.title), pic(c.thumbnail)); });
    out.sort(function (a, b) { return a.t - b.t; }); return out;
  }
  function commentToken(j) {
    var t = ''; arr(j.engagementPanels).forEach(function (p) { p = p.engagementPanelSectionListRenderer; if (p && /comment/.test(p.panelIdentifier || JSON.stringify(p.identifier || ''))) t = t || find(p.content, 'token', 0) || ''; }); return t;
  }

  // 登録しているか：ボタンの中には「登録したあとの形」も入っているので、いまの状態だけが入った場所を見る（印の中にチャンネルの番号がある）
  function subscribed(j, id) {
    return arr(find(j.frameworkUpdates, 'mutations', 0)).some(function (m) {
      var e = m.payload && m.payload.subscriptionStateEntity; if (!e || !e.subscribed) return false;
      try { return !id || atob(decodeURIComponent(e.key)).indexOf(id) >= 0; } catch (x) { return false; }
    }) || (find(j.contents, 'subscribeButtonRenderer', 0) || {}).subscribed === true;
  }

  // チャンネルの頭の部分と、いま開いているタブの中身
  function chan(j, id) {
    var h = find(j.header, 'pageHeaderViewModel', 0) || {}, old = find(j.header, 'c4TabbedHeaderRenderer', 0) || {}, m = find(j.metadata, 'channelMetadataRenderer', 0) || {}, tabs = [], o = { id: id, title: m.title || text(old.title), art: pic(find(h.image, 'image', 0)) || pic(m.avatar), banner: pic(find(h.banner, 'image', 0)) || pic(old.banner), handle: '', subs: '', count: '', desc: m.description || '', link: clean(text(find(h.attribution, 'text', 0))).trim(), subbed: subscribed(j, id) };
    arr(find(h.metadata, 'metadataRows', 0)).forEach(function (x) { arr(x.metadataParts).forEach(function (p) { var s = clean(text(p.text)).trim(); if (/^@/.test(s)) o.handle = s; else if (/登録者|subscriber/.test(s)) o.subs = s; else if (/動画|video/.test(s)) o.count = s; }); });
    all(j.contents, 'tabRenderer').forEach(function (t) { var e = find(t.endpoint, 'browseEndpoint', 0) || {}, k = ''; try { k = atob(decodeURIComponent(e.params || '').replace(/-/g, '+').replace(/_/g, '/')).slice(2).match(/^[a-z]+/)[0]; } catch (x) {} if (t.title && !/^(search|store|about|membership)/.test(k)) tabs.push({ title: t.title, params: e.params || '', kind: k, on: !!t.selected }); });
    o.tabs = tabs; o.page = read(j.contents); return o;
  }

  var wa = {
    read: read, chan: chan, talk: comments,
    channel: async function (id, params, q) { var b = { browseId: id }; if (params) b.params = params; if (q) { b.params = 'EgZzZWFyY2jyBgQKAloA'; b.query = q; } return give(chan(await call('browse', b), id)); },
    history: async function (q) { var b = { browseId: 'FEhistory' }; if (q) b.query = q; return give(read(await call('browse', b))); },
    forget: async function (token) { await call('feedback', { feedbackTokens: [token], isFeedbackTokenUnencrypted: false, shouldMerge: false }); return 'ok'; },
    home: async function () { return give(read(await call('browse', { browseId: 'FEwhat_to_watch' }))); },
    browse: async function (id, params) { var b = { browseId: id }; if (params) b.params = params; return give(read(await call('browse', b))); },
    search: async function (q, params) { var b = { query: q }; if (params) b.params = params; return give(read(await call('search', b))); },
    // ミックスの中身は、再生リストの画面ではなく、再生する画面のほうにある。続きは、最後の1本から先をもらう
    mix: async function (id, first, last) {
      var b = { playlistId: id }; if (last || first) b.videoId = last || first;
      var l = all((await call('next', b)).contents, 'playlistPanelVideoRenderer').map(video).filter(Boolean), at = last ? l.map(function (x) { return x.id; }).lastIndexOf(last) : -1; l = l.slice(at + 1);
      return give({ items: l, chips: [], cont: l.length ? 'mix|' + id + '|' + l[l.length - 1].id : '' });
    },
    more: async function (path, token) { var m = /^mix\|([^|]+)\|(.+)$/.exec(token); if (m) return wa.mix(m[1], '', m[2]); return give(read(await call(path, { continuation: token }))); },
    watch: async function (id) { return give(wa.detail(await call('next', { videoId: id }))); },
    detail: function (j) {
      var v = find(j, 'videoMetadataViewModel', 0) || {}, s = find(v, 'videoSubtitleViewModel', 0) || {}, main = find(j.contents, 'results', 0), p = read(j.contents), o = find(j, 'slimOwnerRenderer', 0), d = find(j.engagementPanels, 'expandableVideoDescriptionBodyRenderer', 0), bar = JSON.stringify(main || '');
      var subs = find(j.engagementPanels, 'videoDescriptionInfocardsSectionRenderer', 0), count = find(find(j.engagementPanels, 'sentimentFactoidRenderer', 0), 'value', 0);
      return { title: text(v.title), views: text(s.viewCount), when: text(s.date), desc: d ? text(d.attributedDescriptionBodyText) || text(d.descriptionBodyText) : '', byId: channelId(o) || channelId(find(main, 'slimVideoMetadataSectionRenderer', 0)), subs: subs ? clean(text(subs.sectionSubtitle)) : '', likes: text(count), liked: /"likeStatus":"LIKE"/.test(bar), subbed: subscribed(j, channelId(o) || channelId(find(main, 'slimVideoMetadataSectionRenderer', 0))), comments: commentToken(j), chapters: chapters(j), items: p.items, cont: p.cont };
    },
    // ショートのコメントだけは窓口が違う（印のはじめの文字で見分ける）
    comments: async function (token) { return give(comments(await call(/^4qmFsg/.test(token) ? 'browse' : 'next', { continuation: token }))); },
    // ショート：おすすめの並び。最初は種をもらい、あとは続きをもらう
    shorts: async function (token) {
      var j, items = [];
      if (!token) { var r = await call('reel/reel_item_watch', { inputType: 'REEL_WATCH_INPUT_TYPE_SEEDLESS', params: 'CA8%3D', disablePlayerResponse: true }); token = r.sequenceContinuation; if (!token) return give({ items: [], cont: '' }); var f = wa.reel(r), e = find(r.replacementEndpoint, 'reelWatchEndpoint', 0); if (e && e.videoId) { f.id = e.videoId; f.art = pic(e.thumbnail); items.push(f); } }
      j = await call('reel/reel_watch_sequence', { sequenceParams: token }); return give(wa.sequence(j, items));
    },
    sequence: function (j, items) {
      arr(j.entries).forEach(function (x) { var e = find(x, 'reelWatchEndpoint', 0); if (!e || !e.videoId || e.adClientParams || items.some(function (i) { return i.id === e.videoId; })) return; var it = blank('short', e.videoId); it.art = pic(e.thumbnail); items.push(it); });
      return { items: items, chips: [], cont: (find(j.continuationEndpoint, 'token', 0) || '') };
    },
    reel: function (j) {
      var it = blank('short', ''), o = j.overlay || {}, b = find(o, 'reelChannelBarViewModel', 0) || {}, l = find(o, 'likeButtonRenderer', 0) || {};
      it.title = text((find(o, 'shortsVideoTitleViewModel', 0) || {}).text); it.by = text(b.channelName); it.byId = channelId(b); it.byArt = pic(find(b.decoratedAvatarViewModel, 'image', 0)); it.views = text(l.likeCountText); it.when = text(find(o, 'timestampText', 0)); it.liked = l.likeStatus === 'LIKE'; it.comments = commentToken(j); return it;
    },
    short: async function (id) { var it = wa.reel(await call('reel/reel_item_watch', { playerRequest: { videoId: id }, params: 'CAYwAg%3D%3D', disablePlayerResponse: true })); it.id = id; return give(it); },
    subscribe: async function (id, on) { await call(on ? 'subscription/subscribe' : 'subscription/unsubscribe', { channelIds: [id] }); return 'ok'; },
    // 画質：上限までで、いちばんきれいなもの。いま出ている大きさを返す
    quality: function (max) {
      var p = document.getElementById('movie_player'), v = document.querySelector('#movie_player video'), all = ['highres', 'hd2880', 'hd2160', 'hd1440', 'hd1080', 'hd720', 'large', 'medium', 'small', 'tiny'], l = [];
      try { l = arr(p.getAvailableQualityLevels()).filter(function (x) { return x !== 'auto'; }); } catch (e) {}
      if (max && l.length) { var top = all.indexOf(max), pick = all.filter(function (x, i) { return i >= top && l.indexOf(x) >= 0; })[0] || l[0]; try { p.setPlaybackQualityRange(pick, pick); } catch (e) {} }
      return give({ size: v ? Math.min(v.videoWidth, v.videoHeight) : 0, levels: l });
    }
  };
  Object.defineProperty(window, '__wa', { value: wa });
})();
"""#
}
