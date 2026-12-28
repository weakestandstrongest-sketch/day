/// 裏の YouTube（m.youtube.com）のページに入れるスクリプト。MuScript（プレーヤーと窓口）のあとに入れる。
/// - `__wa.home / browse / search / more / watch / comments / shorts / short`：一覧や説明を、読みやすい形にして返す
/// - `__wa.quality`：できるだけきれいな画質にする
enum WaScript {
    static let source = #"""
(function () {
  var mu = window.__mu; if (!mu || window.__wa || !/(^|\.)youtube\.com$/.test(location.hostname)) return;
  var arr = function (x) { return Array.isArray(x) ? x : []; }, find = mu.find, call = mu.call;
  function text(t) { return !t ? '' : typeof t === 'string' ? t : t.content || t.simpleText || arr(t.runs).map(function (r) { return r.text; }).join(''); }
  function clean(s) { return (s || '').replace(/[\u200e\u200f\u2066-\u2069]/g, ''); }
  function pic(t) { var l = arr(t && (t.thumbnails || t.sources)), u = l.length ? l[l.length - 1].url || '' : ''; return u.indexOf('//') === 0 ? 'https:' + u : u; }
  function blank(kind, id) { return { kind: kind, id: id || '', title: '', by: '', byId: '', byArt: '', art: '', dur: '', views: '', when: '', live: false }; }
  function channelId(o) { var m = JSON.stringify(o || '').match(/"browseId":"(UC[\w-]+)"/); return m ? m[1] : ''; }

  function video(r) { // これまでの形
    if (!r.videoId) return null; var it = blank('video', r.videoId), c = r.channelThumbnail && r.channelThumbnail.channelThumbnailWithLinkRenderer || r.channelThumbnailSupportedRenderers && r.channelThumbnailSupportedRenderers.channelThumbnailWithLinkRenderer, by = r.shortBylineText || r.longBylineText || r.ownerText;
    it.title = text(r.headline || r.title); it.by = text(by); it.byId = channelId(by) || channelId(c && c.navigationEndpoint); it.byArt = pic(c && c.thumbnail || r.channelThumbnail); it.art = pic(r.thumbnail);
    it.dur = text(r.lengthText); it.views = text(r.shortViewCountText || r.viewCountText); it.when = text(r.publishedTimeText); it.live = /BADGE_STYLE_TYPE_LIVE_NOW|"style":"LIVE"/.test(JSON.stringify([r.badges, r.thumbnailOverlays]));
    return it.title ? it : null;
  }
  function lockup(r) { // 新しい形
    if (r.contentType !== 'LOCKUP_CONTENT_TYPE_VIDEO' || !r.contentId) return null;
    var it = blank('video', r.contentId), m = r.metadata && r.metadata.lockupMetadataViewModel || {}, rows = arr(find(m.metadata, 'metadataRows', 0));
    it.title = text(m.title); it.art = pic(find(r.contentImage, 'image', 0)); it.byArt = pic(find(m.image, 'image', 0)); it.byId = channelId(m);
    var parts = rows.map(function (x) { return arr(x.metadataParts).map(function (p) { return clean(text(p.text)); }).filter(Boolean); }).filter(function (x) { return x.length; });
    if (parts.length > 1) { it.by = parts[0].join('、'); parts = parts.slice(1); } parts.forEach(function (l) { l.forEach(function (s) { if (/視聴|views|watching/.test(s)) it.views = s; else if (/前|ago|配信|公開/.test(s)) it.when = s; else if (!it.by) it.by = s; }); });
    var b = JSON.stringify(r.contentImage || '').match(/"text":"(\d+(?::\d\d)+)"/); if (b) it.dur = b[1]; it.live = /BADGE_STYLE_LIVE|_LIVE"/.test(JSON.stringify(r.contentImage || ''));
    return it.title ? it : null;
  }
  function short(r) {
    var e = find(r.onTap || r.navigationEndpoint, 'reelWatchEndpoint', 0), it = blank('short', e && e.videoId || r.videoId); if (!it.id) return null;
    it.title = text(r.overlayMetadata && r.overlayMetadata.primaryText) || text(r.headline); it.views = text(r.overlayMetadata && r.overlayMetadata.secondaryText) || text(r.viewCountText);
    it.art = pic(e && e.thumbnail) || pic(find(r.thumbnailViewModel, 'image', 0)) || pic(r.thumbnail); return it;
  }
  function channel(r) {
    if (!r.channelId) return null; var it = blank('channel', r.channelId); it.title = text(r.displayName || r.title); it.by = it.title; it.byId = it.id; it.art = it.byArt = pic(r.thumbnail);
    it.views = clean(/登録者|subscriber/.test(text(r.videoCountText)) ? text(r.videoCountText) : text(r.subscriberCountText)); return it.title ? it : null;
  }
  var MAKE = { videoWithContextRenderer: video, compactVideoRenderer: video, videoRenderer: video, gridVideoRenderer: video, lockupViewModel: lockup, shortsLockupViewModel: short, reelItemRenderer: short, compactChannelRenderer: channel, channelRenderer: channel };
  var SKIP = { menu: 1, topbar: 1, engagementPanels: 1, playerOverlays: 1, responseContext: 1, frameworkUpdates: 1, metadata: 1, microformat: 1, adSlotRenderer: 1 };
  // 並んでいる順に、動画・ショート・チャンネルを拾う
  function gather(o, page) {
    if (!o || typeof o !== 'object') return;
    if (Array.isArray(o)) return o.forEach(function (x) { gather(x, page); });
    Object.keys(o).forEach(function (k) {
      var v = o[k]; if (SKIP[k] || !v || typeof v !== 'object') return;
      if (MAKE[k]) { var it = MAKE[k](v); if (it && !page.seen[it.kind + it.id]) { page.seen[it.kind + it.id] = 1; page.items.push(it); } return; }
      if (k === 'continuationItemRenderer') { var t = find(v, 'token', 0); if (t) page.cont = t; return; }
      if (k === 'chipCloudChipRenderer' || k === 'chipViewModel') { chip(v, page); return; }
      gather(v, page);
    });
  }
  function chip(c, page) {
    var title = text(c.text), e = c.navigationEndpoint || c.tapCommand, t = find(e, 'continuationCommand', 0); if (!title) return;
    page.chips.push({ title: title, token: t && t.token || '', on: !!(c.isSelected || c.selected) });
  }
  function read(j) { var p = { items: [], chips: [], cont: '', seen: {} }; gather(j, p); delete p.seen; return p; }
  var give = function (o) { return JSON.stringify(o); };

  function comments(j) {
    var out = [], c = '';
    arr(find(j.frameworkUpdates, 'mutations', 0)).forEach(function (m) {
      var e = m.payload && m.payload.commentEntityPayload; if (!e) return; var p = e.properties || {}, a = e.author || {}, t = e.toolbar || {};
      out.push({ id: p.commentId || String(out.length), by: a.displayName || '', art: a.avatarThumbnailUrl || '', text: text(p.content), when: p.publishedTime || '', likes: (t.likeCountNotliked || '').trim(), replies: t.replyCount || '' });
    });
    arr(j.onResponseReceivedEndpoints).forEach(function (r) { var l = arr((r.reloadContinuationItemsCommand || r.appendContinuationItemsAction || {}).continuationItems);
      l.forEach(function (x) { // 入れものの形が2通りある
        var e = x.commentThreadRenderer && x.commentThreadRenderer.comment && x.commentThreadRenderer.comment.commentRenderer; if (!e) return;
        out.push({ id: e.commentId || String(out.length), by: text(e.authorText), art: pic(e.authorThumbnail), text: text(e.contentText), when: text(e.publishedTimeText), likes: text(e.voteCount), replies: e.replyCount ? String(e.replyCount) : '' });
      });
      var e = l.length && l[l.length - 1].continuationItemRenderer, k = e && find(e, 'token', 0); if (k) c = k; });
    return { items: out, cont: c };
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

  var wa = {
    read: read,
    home: async function () { return give(read(await call('browse', { browseId: 'FEwhat_to_watch' }))); },
    browse: async function (id, params) { var b = { browseId: id }; if (params) b.params = params; return give(read(await call('browse', b))); },
    search: async function (q, params) { var b = { query: q }; if (params) b.params = params; return give(read(await call('search', b))); },
    more: async function (path, token) { return give(read(await call(path, { continuation: token }))); },
    watch: async function (id) { return give(wa.detail(await call('next', { videoId: id }))); },
    detail: function (j) {
      var v = find(j, 'videoMetadataViewModel', 0) || {}, s = find(v, 'videoSubtitleViewModel', 0) || {}, main = find(j.contents, 'results', 0), p = read(j.contents), o = find(j, 'slimOwnerRenderer', 0), d = find(j.engagementPanels, 'expandableVideoDescriptionBodyRenderer', 0), bar = JSON.stringify(main || '');
      var subs = find(j.engagementPanels, 'videoDescriptionInfocardsSectionRenderer', 0), count = find(find(j.engagementPanels, 'sentimentFactoidRenderer', 0), 'value', 0);
      return { title: text(v.title), views: text(s.viewCount), when: text(s.date), desc: d ? text(d.attributedDescriptionBodyText) || text(d.descriptionBodyText) : '', byId: channelId(o) || channelId(find(main, 'slimVideoMetadataSectionRenderer', 0)), subs: subs ? clean(text(subs.sectionSubtitle)) : '', likes: text(count), liked: /"likeStatus":"LIKE"/.test(bar), subbed: subscribed(j, channelId(o) || channelId(find(main, 'slimVideoMetadataSectionRenderer', 0))), comments: commentToken(j), items: p.items, cont: p.cont };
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
