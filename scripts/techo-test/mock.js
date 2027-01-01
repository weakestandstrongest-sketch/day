// 試験用：iPhone の部品の受け口だけをまねる
(()=>{const L=window.__L={};const post=(n,d)=>{try{webkit.messageHandlers.bar.postMessage({n,d:JSON.stringify(d||{})})}catch(e){}};const dev=new Proxy({},{get:(_,k)=>k=='then'?undefined:k=='addListener'?async(n,cb)=>{(L[n]=L[n]||[]).push(cb);return{remove(){}}}:async a=>{if(k=='tabbarSet'){window.__bar=a;post('bar',a)}if(k=='glassSet')window.__gl=a;return k=='tabbarSet'?{ok:true,safe:window.__safe??34}:{}}});
window.__ev=(n,d)=>(L[n]||[]).forEach(f=>f(d));
window.Capacitor={isNativePlatform:()=>true,getPlatform:()=>'ios',Plugins:new Proxy({},{get:(_,k)=>/Device/.test(String(k))?dev:undefined})}})();
