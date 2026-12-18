(() => {
  const parse = value => {
    const old = /^MEDCAB1:(\d{6})$/.exec(value);
    if (old) return old[1];
    try {
      const url = new URL(value);
      if (url.origin === location.origin && url.pathname === '/' && !url.search)
        return /^#invite=(\d{6})$/.exec(url.hash)?.[1] || '';
    } catch {}
    return '';
  };
  let pending = parse(location.href);
  if (pending) history.replaceState(history.state, '', '/');
  window.takeInvite = () => { const value = pending; pending = ''; return value; };
  window.inviteMatrix = code => {
    if (!/^\d{6}$/.test(code)) throw Error('Invalid code');
    const qr = qrcode(0,'Q');
    qr.addData(location.origin + '/#invite=' + code);
    qr.make();
    const n = qr.getModuleCount();
    return Array.from({length:n+8},(_,y)=>Array.from({length:n+8},(_,x)=>
      x>=4 && y>=4 && x<n+4 && y<n+4 && qr.isDark(y-4,x-4)?'1':'0').join('')).join('\n');
  };
  const canvas = document.createElement('canvas');
  const ctx = canvas.getContext('2d',{willReadFrequently:true});
  function decode(image, width, height, crop, limit) {
    const w=crop?Math.min(width,height)*crop:width,h=crop?w:height;
    const scale=Math.min(1,limit/Math.max(w,h));
    canvas.width=Math.round(w*scale); canvas.height=Math.round(h*scale);
    ctx.drawImage(image,(width-w)/2,(height-h)/2,w,h,0,0,canvas.width,canvas.height);
    const rgba=ctx.getImageData(0,0,canvas.width,canvas.height);
    const result=jsQR(rgba.data,rgba.width,rgba.height,{inversionAttempts:'dontInvert'});
    return result ? (activeDevice ? (/^MEDDEVICE:([a-zA-Z0-9_-]{1,64})$/.exec(result.data)?.[1]||'invalid') : parse(result.data))||'invalid' : '';
  }
  let activeDevice=false;
  window.readDeviceCode=()=>window.readFamilyCode(true);
  window.readFamilyCode = (device=false) => new Promise(resolve=>{
    activeDevice=device;
    const dialog=document.createElement('dialog');
    dialog.style.cssText='background:#0b162b;color:white;border:0;border-radius:22px;padding:18px;box-sizing:border-box;width:min(94vw,420px);font:16px system-ui;text-align:center;max-height:94dvh';
    dialog.innerHTML='<h2 style="margin:0 0 14px;font-size:21px">Quét mã mời</h2><video muted autoplay playsinline style="display:block;width:100%;height:min(45dvh,360px);object-fit:cover;border-radius:14px;background:black"></video><p role="status">Đang mở camera…</p><button>Chọn ảnh QR</button> <button>Đóng</button><input type="file" accept="image/*" hidden>';
    if(device)dialog.querySelector('h2').textContent='Quét tem thiết bị';
    const video=dialog.querySelector('video'), status=dialog.querySelector('p'), file=dialog.querySelector('input');
    const [pick,close]=dialog.querySelectorAll('button');
    for(const b of [pick,close]) b.style.cssText='color:white;background:#215ec9;border:none;border-radius:14px;font:inherit;padding:13px 17px;margin:4px';
    document.body.append(dialog);
    let finished=false,stream,timer,frame=0,loading=false;
    function stop(){
      clearTimeout(timer);
      stream?.getTracks().forEach(t=>t.stop());
      video.srcObject=null;
    }
    function finish(result){
      if(finished)return;
      finished=true;stop();dialog.remove();
      window.removeEventListener('pagehide',cancel);
      canvas.width=canvas.height=1;
      resolve(result);
    }
    const cancel=()=>finish('');
    dialog.oncancel=close.onclick=cancel;
    window.addEventListener('pagehide',cancel);
    pick.onclick=()=>file.click();
    file.onchange=async()=>{
      const blob=file.files[0];if(!blob)return;
      loading=true;
      const url=URL.createObjectURL(blob);
      try{
        const img=new Image();img.src=url;await img.decode();
        for(const [crop,size] of [[0,1200],[0.8,920],[0,2000]]){
          const value=decode(img,img.naturalWidth,img.naturalHeight,crop,size);
          if(value && value!=='invalid')return finish(value);
        }
        status.textContent='Chưa thấy QR. Chọn ảnh rõ cả bốn góc hoặc nhập mã thủ công.';
      }catch{status.textContent='Không mở được ảnh. Thử ảnh chụp màn hình.';}
      finally{loading=false;file.value='';URL.revokeObjectURL(url);}
    };
    function tick(){
      if(finished)return;
      if(!loading && video.readyState>=2 && video.videoWidth){
        try{
          const value=decode(video,video.videoWidth,video.videoHeight,++frame%2?0.95:0,840);
          if(value==='invalid')status.textContent='Mã QR không đúng loại.';
          else if(value)return finish(value);
        }catch{status.textContent='Hãy chọn ảnh QR hoặc nhập mã 6 số.';}
      }
      timer=setTimeout(tick,180);
    }
    async function open(){
      try{
        dialog.showModal();
        stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'},width:{ideal:1280}},audio:false});
        if(finished)return stop();
        video.muted=true;video.srcObject=stream;await video.play();
        status.textContent='Đặt trọn mã QR giữa khung hình. Mã sẽ được đọc tự động.';
        tick();
      }catch{
        stop();video.style.display='none';
        status.textContent='Không mở được camera. Cho phép truy cập camera trong trình duyệt hoặc chọn ảnh QR.';
        if(!dialog.open)finish('invalid');
      }
    }
    open();
  });
})();
