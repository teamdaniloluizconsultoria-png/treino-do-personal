/* Treino do Dia — Service Worker
   1) Guarda o app no celular para abrir sem internet e na hora: a página guardada
      aparece primeiro e a versão nova é baixada por trás (vale na próxima abertura).
   2) Avisos push (treino concluído, recados, lembretes, treino atualizado). */
var VERSAO = 'treino-dia-v5';
var FOTOS = 'treino-dia-fotos-v1';
var APP = ['./', 'manifest.webmanifest', 'favicon.svg', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'fontes/barlow-condensed-600.woff2'];

self.addEventListener('install', function(e){
  e.waitUntil(caches.open(VERSAO).then(function(c){ return c.addAll(APP.map(function(u){ return new Request(u, { cache: 'reload' }); })); }).catch(function(){}).then(function(){ return self.skipWaiting(); }));
});
self.addEventListener('activate', function(e){
  e.waitUntil(caches.keys().then(function(ks){
    return Promise.all(ks.filter(function(k){ return k.indexOf('treino-dia-') === 0 && k !== VERSAO && k !== FOTOS; }).map(function(k){ return caches.delete(k); }));
  }).then(function(){ return self.clients.claim(); }));
});

/* página: a guardada primeiro (abre na hora) e a da internet por trás, para a próxima abertura */
function baixarPagina(){
  return fetch(new Request('./', { cache: 'no-cache' })).then(function(r){
    if (!(r && r.ok && r.type === 'basic')) return r;
    var c = r.clone();
    return caches.open(VERSAO).then(function(cc){ return cc.put('./', c); }).catch(function(){}).then(function(){ return r; });
  });
}
/* arquivos que não mudam (ícones, letra dos números, logos, fotos dos exercícios, supabase-js com versão fixa): guardado primeiro */
/* foto de outro site que permite (CDN, Storage): pedida "com permissão" (CORS). Assim ela pode entrar no cartão do treino,
   até sem internet, e ocupa bem menos do espaço que o celular reserva para o app */
function buscar(req){
  if (req.mode !== 'no-cors' || new URL(req.url).origin === self.location.origin) return fetch(req);
  return fetch(new Request(req.url, { mode: 'cors', credentials: 'omit' })).catch(function(){ return fetch(req); });
}
function guardadoPrimeiro(req, nomeCache, limite){
  return caches.open(nomeCache).then(function(c){
    return c.match(req).then(function(achou){
      if (achou && !(achou.type === 'opaque' && req.mode === 'cors')) return achou;
      return buscar(req).then(function(r){
        if (r && (r.ok || r.type === 'opaque')) {
          c.put(req, r.clone()).then(function(){
            if (!limite) return;
            c.keys().then(function(ks){ if (ks.length > limite) for (var i = 0; i < ks.length - limite; i++) c.delete(ks[i]); });
          }).catch(function(){});
        }
        return r;
      });
    });
  });
}
self.addEventListener('fetch', function(e){
  var req = e.request;
  if (req.method !== 'GET') return;
  var url = new URL(req.url);
  if (url.origin === self.location.origin) {
    /* só a página do app (raiz) entra no cache; as outras páginas do site (consultoria, termos, para-personais…) vão direto */
    var raiz = new URL('./', self.location).pathname;
    if (url.pathname === raiz || url.pathname === raiz + 'index.html') {
      var rede = baixarPagina();
      e.waitUntil(rede.catch(function(){}));
      e.respondWith(caches.match('./', { cacheName: VERSAO }).then(function(r){ return r || rede; }));
      return;
    }
    if (/\/sw\.js$/.test(url.pathname)) return;
    if (/\/midias\//.test(url.pathname)) { e.respondWith(guardadoPrimeiro(req, FOTOS, 400)); return; }
    if (/\.(png|svg|webmanifest|woff2)$/.test(url.pathname)) { e.respondWith(guardadoPrimeiro(req, VERSAO)); return; }
    return;
  }
  if (url.hostname === 'cdn.jsdelivr.net' || url.hostname === 'unpkg.com') {
    if (/\/@supabase\/supabase-js@\d/.test(url.pathname)) { e.respondWith(guardadoPrimeiro(req, VERSAO)); return; }
    if (/\/free-exercise-db@[^/]+\/exercises\/.+\.jpg$/.test(url.pathname)) { e.respondWith(guardadoPrimeiro(req, FOTOS, 400)); return; }
  }
  /* logo do Personal (cada troca tem um nome novo): aparece também sem internet */
  if (/\.supabase\.co$/.test(url.hostname) && /^\/storage\/v1\/object\/public\/midias\/[0-9a-f-]{36}\/logo-[0-9A-Za-z-]+\.png$/.test(url.pathname)) { e.respondWith(guardadoPrimeiro(req, VERSAO)); return; }
  /* banco (Supabase) e o resto: direto, sem guardar */
});

self.addEventListener('push', function(e){
  var d = {};
  try { d = e.data ? e.data.json() : {}; } catch (err) { d = { body: e.data ? e.data.text() : '' }; }
  var opts = {
    body: String(d.body || '').slice(0, 300),
    icon: 'icon-192.png',
    badge: 'icon-192.png',
    tag: d.tag || undefined,
    renotify: !!d.tag,
    data: { url: d.url || './' }
  };
  e.waitUntil(self.registration.showNotification(String(d.title || 'Treino do Dia').slice(0, 80), opts));
});

/* Ao tocar no aviso: traz o app para a frente (ou abre) na aba certa. Só aceita o próprio app como destino. */
self.addEventListener('notificationclick', function(e){
  e.notification.close();
  var base = self.registration.scope;
  var url = (e.notification.data && e.notification.data.url) || './';
  if (!/^\.\/(\?aba=[a-z]{2,12})?$/.test(url)) url = './';
  var alvo = new URL(url, base).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(list){
    for (var i = 0; i < list.length; i++) {
      if (list[i].url.indexOf(base) === 0 && 'focus' in list[i]) {
        list[i].postMessage({ tipo: 'abrir', url: url });
        return list[i].focus();
      }
    }
    if (self.clients.openWindow) return self.clients.openWindow(alvo);
  }));
});
