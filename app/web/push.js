
if ('serviceWorker' in navigator && location.protocol==='https:') {
 navigator.serviceWorker.register('/alerts.js',{scope:'/alerts/'}).catch(console.error)
}
window.cabinetPush = async function(enable){
 if(enable && Notification.permission!=='granted' && await Notification.requestPermission()!=='granted') throw Error('permission');
 const reg=await navigator.serviceWorker.getRegistration('/alerts/');
 if(!reg || !reg.active) throw Error('worker');
 let sub=await reg.pushManager.getSubscription();
 if(!enable){ if(sub) await sub.unsubscribe(); return ''; }
 if(!sub) sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:Uint8Array.from(atob('BOUrE8Pj4LYgI2Ug66UwNAyYzihdjwemVvVhL3+tGnlYBsVdL7/VFToO/tYJrg1j6Tg4eQwjtuA+qmF7H6Bj+NU='),x=>x.charCodeAt(0))});
 return JSON.stringify(sub.toJSON());
}
