// Shows a notification from your own server, and opens Quest base when you press it. It keeps nothing
// and does not touch any request of the page.
self.addEventListener('push', e => {
  let m = {}
  try { m = e.data.json() } catch {}
  e.waitUntil(self.registration.showNotification(m.title || 'Quest base', { body: m.body || '', icon: '/icon-192.png', data: { url: m.url || '/' } }))
})
self.addEventListener('notificationclick', e => {
  e.notification.close()
  const url = new URL(e.notification.data?.url || '/', self.location.origin).href
  e.waitUntil(clients.matchAll({ type: 'window' }).then(async l => {
    for (const c of l) try { return await (await c.navigate(url)).focus() } catch {}
    return clients.openWindow(url)
  }))
})
