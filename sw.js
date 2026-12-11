/* Treino do Personal — Service Worker
   Cuida dos avisos push. Não guarda páginas em cache (o app sempre carrega a versão mais nova). */
self.addEventListener('install', function(){ self.skipWaiting(); });
self.addEventListener('activate', function(e){ e.waitUntil(self.clients.claim()); });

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
  e.waitUntil(self.registration.showNotification(String(d.title || 'Treino do Personal').slice(0, 80), opts));
});

/* Ao tocar no aviso: traz o app para a frente (ou abre). Só aceita o próprio app como destino. */
self.addEventListener('notificationclick', function(e){
  e.notification.close();
  var base = self.registration.scope;
  var url = (e.notification.data && e.notification.data.url) || './';
  if (!/^\.\/(\?aba=[a-z]{2,12})?$/.test(url)) url = './';
  var alvo = new URL(url, base).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(list){
    for (var i = 0; i < list.length; i++) {
      if (list[i].url.indexOf(base) === 0 && 'focus' in list[i]) return list[i].focus();
    }
    if (self.clients.openWindow) return self.clients.openWindow(alvo);
  }));
});
