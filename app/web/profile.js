window.getPref=k=>{try{return localStorage.getItem('cab-'+k)||''}catch{return ''}};
window.setPref=(k,v)=>localStorage.setItem('cab-'+k,v);
window.choosePhoto=()=>new Promise((resolve,reject)=>{
 const input=document.createElement('input');input.type='file';input.accept='image/*';
 input.oncancel=()=>resolve('');
 input.onchange=async()=>{try{
 const file=input.files[0];if(!file)return resolve('');
 const img=new Image(),url=URL.createObjectURL(file);
 try{img.src=url;await img.decode();
 const c=document.createElement('canvas');c.width=c.height=256;
 const n=Math.min(img.width,img.height);
 c.getContext('2d').drawImage(img,(img.width-n)/2,(img.height-n)/2,n,n,0,0,256,256);
 resolve(c.toDataURL('image/jpeg',.84).split(',')[1]);
 }finally{URL.revokeObjectURL(url)}
 }catch(e){reject(e)}};
 input.click();
});
window.exportCare=data=>{
 const {title,format,rows}=JSON.parse(data);
 if(format==='CSV'){
 const cell=v=>'"'+(/^\s*[=+\-@]/.test(v)?"'":"")+v.replaceAll('"','""')+'"';
 const url=URL.createObjectURL(new Blob(['\uFEFF'+rows.map(row=>row.map(cell).join(',')).join('\r\n')],{type:'text/csv;charset=utf-8'}));
 const a=document.createElement('a');a.href=url;a.download=title+'.csv';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);return;
 }
 const win=open('','_blank');if(!win)return;
 const doc=win.document;doc.title=title;
 const style=doc.createElement('style');style.textContent='body{font:14px system-ui;color:#102544;margin:5%}table{width:100%;border-collapse:collapse}th,td{border-bottom:1px solid #ccd;padding:9px;text-align:left;overflow-wrap:anywhere}tr{break-inside:avoid}@media print{button{display:none}}';doc.head.append(style);
 const h=doc.createElement('h2');h.textContent=title;doc.body.append(h);
 const btn=doc.createElement('button');btn.textContent='In hoặc lưu PDF';btn.onclick=()=>win.print();doc.body.append(btn);
 const table=doc.createElement('table');doc.body.append(table);
 rows.forEach((r,i)=>{const row=table.insertRow();for(const v of r){const td=doc.createElement(i?'td':'th');td.textContent=v;row.append(td);}});
 win.print();
};
