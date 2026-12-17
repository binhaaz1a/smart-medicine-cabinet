
self.addEventListener('push',e=>e.waitUntil(self.registration.showNotification('Tủ thuốc gia đình',{body:e.data?.text() || 'Có cập nhật mới',icon:'/icons/Icon-192.png'})));
self.addEventListener('notificationclick',e=>{e.notification.close();e.waitUntil(clients.openWindow('/'))});
