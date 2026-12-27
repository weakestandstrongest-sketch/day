// 届いた音のデータの写しだけを読む：鳴らす仕組みには触らない
(function(){ if (window.__tap) return; var T = window.__tap = { env: {}, segs: 0, fail: 0, ms: 0, secs: 0, kinds: [], src: [] };
function cat(a,b){ var r=new Uint8Array(a.length+b.length); r.set(a); r.set(b,a.length); return r; }
function read(buf, at, n){ var v=0; for (var i=0;i<n;i++) v=v*256+buf[at+i]; return v; }
function vint(b,p,keep){ var f=b[p],l=1; while(l<=8&&!(f&(0x100>>l)))l++; if(l>8||p+l>b.length)return null; var v=keep?f:f&((0x100>>l)-1),all=v===((0x100>>l)-1); for(var i=1;i<l;i++){v=v*256+b[p+i]; if(b[p+i]!==255)all=false;} return {v:v,l:l,all:all}; }
function mp4(s){ for(;;){ var b=s.rest; if(b.length<8)return; var n=read(b,0,4),k=String.fromCharCode(b[4],b[5],b[6],b[7]); if(n===1)n=read(b,8,8); if(n<8){s.rest=new Uint8Array(0);return;} if(b.length<n)return; var x=b.slice(0,n); s.rest=b.slice(n);
  if(k==='ftyp'){s.init=x;} else if(k==='moov'){s.init=cat(s.init||new Uint8Array(0),x); for(var i=0;i<x.length-24;i++) if(x[i]===109&&x[i+1]===100&&x[i+2]===104&&x[i+3]===100){ s.scale=x[i+4]?read(x,i+24,4):read(x,i+16,4); break; } }
  else if(k==='moof'){s.moof=x; s.t=0; for(var j=0;j<x.length-16;j++) if(x[j]===116&&x[j+1]===102&&x[j+2]===100&&x[j+3]===116){ s.t=(x[j+4]?read(x,j+8,8):read(x,j+8,4))/(s.scale||48000); break; } }
  else if(k==='mdat'&&s.moof&&s.init){ decode(cat(cat(s.init,s.moof),x),s.t); s.moof=null; } } }
function webm(s){ for(;;){ var b=s.rest,id=b.length>4&&vint(b,0,true); if(!id)return; var z=vint(b,id.l,false); if(!z)return; var h=id.l+z.l;
  if(id.v===0x18538067){ var u=b.slice(0,id.l+1); u[id.l]=0xff; s.init=cat(s.init||new Uint8Array(0),u); s.rest=b.slice(h); continue; }
  if(z.all||b.length<h+z.v)return; var x=b.slice(0,h+z.v); s.rest=b.slice(h+z.v);
  if(id.v===0x1F43B675){ var q=h,t=0; var a=vint(x,q,true),c=vint(x,q+a.l,false); if(a.v===0xE7) t=read(x,q+a.l+c.l,c.v)/1000; decode(cat(s.init,x),t); }
  else if(id.v===0x1A45DFA3){ s.init=x; } else if(id.v===0x1549A966||id.v===0x1654AE6B){ s.init=cat(s.init,x); } } }
var ctx; function decode(bytes,t){ ctx=ctx||new OfflineAudioContext(1,48000,48000); var t0=performance.now(); ctx.decodeAudioData(bytes.buffer).then(function(a){ T.segs++; T.ms+=performance.now()-t0; T.secs+=a.duration; var d=a.getChannelData(0),n=Math.round(a.sampleRate/50); for(var i=0;i+n<=d.length;i+=n){ var m=0; for(var j=i;j<i+n;j+=3) m+=d[j]*d[j]; T.env[Math.round((t+i/a.sampleRate)*50)]=Math.sqrt(m*3/n); } }, function(e){ T.fail++; T.err=String(e); }); }
[window.MediaSource,window.ManagedMediaSource].forEach(function(C){ if(!C)return; var P=C.prototype,add=P.addSourceBuffer; if(add.__t)return; P.addSourceBuffer=function(m){ var b=add.apply(this,arguments); T.kinds.push(m); if(/^audio/.test(m)) b.__s={kind:/webm/.test(m)?webm:mp4,rest:new Uint8Array(0)}; return b; }; P.addSourceBuffer.__t=1; });
T.appends=0; [window.SourceBuffer,window.ManagedSourceBuffer].forEach(function(C){ if(!C||!Object.prototype.hasOwnProperty.call(C.prototype,'appendBuffer'))return; T.hooked=(T.hooked||'')+C.name+' '; var ap=C.prototype.appendBuffer; C.prototype.appendBuffer=function(d){ T.appends++; try{ if(this.__s&&!T.off){ var u=d instanceof ArrayBuffer?new Uint8Array(d):new Uint8Array(d.buffer,d.byteOffset,d.byteLength); this.__s.rest=cat(this.__s.rest,u); this.__s.kind(this.__s); } }catch(e){ T.err='x'+e; } return ap.apply(this,arguments); }; });
var S=Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype,'src'); Object.defineProperty(HTMLMediaElement.prototype,'src',{configurable:true,enumerable:true,get:S.get,set:function(v){ T.src.push(String(v).slice(0,46)); S.set.call(this,v); }});
})();
