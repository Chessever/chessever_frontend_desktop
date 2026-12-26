// Sharing, used by both pages. shareIt({text,url,pic,title,name}): on a phone the system's own share menu opens, with the picture.
// Where a page may not open it, our own menu does. pic is {blob,url,file} or null.
{
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt()+';'),$=i=>document.getElementById(i);
const coarse=()=>matchMedia('(pointer:coarse)').matches;
window.CROSS='<button class="x" id="shut" aria-label="Close"><svg width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="m4 4 10 10M14 4 4 14"/></svg></button>';
// On chessever.com a normal download. In the preview the frame around the page saves the file.
async function keep(pic,name){if(window.ONSITE){const l=document.createElement('a');l.href=URL.createObjectURL(pic.blob);l.download=name;l.click();setTimeout(()=>URL.revokeObjectURL(l.href),60000);return true}
 const done=new Promise(r=>{const on=e=>{if(e.source===parent&&e.data?.chessever==='saved'){removeEventListener('message',on);r(!!e.data.ok)}};addEventListener('message',on);setTimeout(()=>r(false),20000)});if(window.toSite?.('save',{name,blob:pic.blob}))return done;
 const s=await Promise.race([window.claude?.use?.('downloads')?.catch?.(()=>null)??null,new Promise(r=>setTimeout(r,2500))]);if(!s)return false;try{await s.save({filename:name,data:pic.blob});return true}catch{return false}}
window.shareIt=async({text,url,pic,title,name})=>{const all=text+'\n'+url;
 if(navigator.share&&coarse()){const d={text:all,files:pic?[pic.file]:[]},ok=pic&&navigator.canShare?.(d);try{await navigator.share(ok?d:{text,url});return}catch(e){if(e.name=='AbortError')return}}
 const d=$('dlg'),a=encodeURIComponent(all),u=encodeURIComponent(url);d.oncancel=null;
 d.innerHTML=`<h2 id="dt">${esc(title)}</h2>${pic?`<img id="mini" src="${pic.url}" alt="The picture you share"><button class="go" id="cpic">Copy picture</button><p class="s" id="how">Then paste it into any chat or post.</p>`:''}<div class="ways"><a target="_blank" rel="noopener" href="https://wa.me/?text=${a}">WhatsApp</a><a target="_blank" rel="noopener" href="https://x.com/intent/post?text=${a}">X</a><a target="_blank" rel="noopener" href="https://t.me/share/url?url=${u}&text=${encodeURIComponent(text)}">Telegram</a><a target="_blank" rel="noopener" href="https://www.facebook.com/sharer/sharer.php?u=${u}">Facebook</a><button id="keep">Save picture</button><button id="txt">Copy text</button></div><p class="s" id="tip" hidden></p><textarea id="copied" readonly hidden aria-label="Text to copy"></textarea>${window.CROSS}`;
 $('shut').onclick=()=>d.close();$('keep').hidden=!pic;const say=t=>{$('tip').hidden=false;$('tip').textContent=t};if(pic)$('cpic').onclick=async()=>{try{await navigator.clipboard.write([new ClipboardItem({'image/png':pic.png})]);$('cpic').textContent='Copied'}catch{say(coarse()?'Press and hold the picture above to copy it.':'Right-click the picture above to copy it.')}};
 $('txt').onclick=async()=>{try{await navigator.clipboard.writeText(all);$('txt').textContent='Copied'}catch{$('copied').hidden=false;$('copied').value=all;$('copied').select()}};
 $('keep').onclick=async()=>{if(await keep(pic,name))$('keep').textContent='Saved';else{$('tip').hidden=false;$('tip').textContent=coarse()?'Press and hold the picture above to save it.':'Right-click the picture above to save it.'}};d.showModal()};
// The pictures. Each is a chess scene with the words on top, in the style of ChessEver's own posters.
const W=1080,H=1350,GROUND='#06131a',SANS='Geist, Inter, system-ui, sans-serif',SERIF='"Instrument Serif", Georgia, serif';
const art={},load=f=>art[f]??=new Promise((ok,no)=>{const i=new Image;i.onload=()=>ok(i);i.onerror=no;i.src=f}).catch(()=>{delete art[f];return null});
const canvas=(w,h)=>{const c=document.createElement('canvas');c.width=w;c.height=h;return c};
const fonts=()=>Promise.race([Promise.all(['500 40px Geist','600 40px Geist','700 40px Geist','400 40px "Instrument Serif"','italic 400 40px "Instrument Serif"'].map(f=>document.fonts.load(f))).catch(()=>{}),new Promise(r=>setTimeout(r,3000))]);
// Two versions of the same scene, bright pieces and dark ones: the map says which piece is where, lit says which ones shine.
async function pieces(x,k,lit){const [on,off,map]=await Promise.all([load(`share-${k}-on.webp`),load(`share-${k}-off.webp`),load(`share-${k}-map.webp`)]);if(!on||!off||!map)return;x.drawImage(off,0,0,W,H);
 const m=canvas(map.width,map.height),y=m.getContext('2d',{willReadFrequently:true});y.drawImage(map,0,0);const d=y.getImageData(0,0,m.width,m.height),q=d.data;for(let i=0;i<q.length;i+=4)q[i+3]=lit[Math.round(q[i]/20)-1]?255:0;y.putImageData(d,0,0);
 const l=canvas(W,H),z=l.getContext('2d');z.drawImage(m,0,0,W,H);z.globalCompositeOperation='source-in';z.drawImage(on,0,0,W,H);x.drawImage(l,0,0)}
// poster(scene, lit) gives a picture to write on. head: the two small lines at the top. big: the result. foot: ChessEver and the dare.
window.poster=async(scene,lit)=>{const c=canvas(W,H),x=c.getContext('2d'),[F,small,logo,back]=await Promise.all([load('flags-big.webp'),load('flags.webp'),load('share-logo.webp'),lit?null:load(`share-${scene}.webp`),fonts()]);
 const g=x.createRadialGradient(W*.675,H*.125,0,W*.675,H*.125,W*1.35);g.addColorStop(0,'#0c5570');g.addColorStop(.45,'#083243');g.addColorStop(1,GROUND);x.fillStyle=g;x.fillRect(0,0,W,H);if(lit)await pieces(x,scene,lit);else if(back)x.drawImage(back,0,0,W,H);
 const P={c,x,HI:'#fff',MID:'#b4cad2',LO:'#8faab4',ACC:'#7fddf8',SKY:'#0fb4e5',
  // style: a weight for the plain letters, 'serif' or 'italic' for the display ones. The text gets smaller until it fits max.
  text(t,a,b,z,style,color,align='left',max=0){const f=style=='serif'||style=='italic',gap=f?-.018:-.012,set=()=>{x.font=f?`${style=='italic'?'italic ':''}400 ${z}px ${SERIF}`:`${style} ${z}px ${SANS}`;if('letterSpacing' in x)x.letterSpacing=(gap*z).toFixed(1)+'px'};x.fillStyle=color;x.textAlign=align;set();while(max&&z>20&&x.measureText(t).width>max){z-=2;set()}x.fillText(t,a,b);const w=x.measureText(t).width;if('letterSpacing' in x)x.letterSpacing='0px';return w},
  // the size at which a line fits max
  fit(t,z,style,max){x.save();x.globalAlpha=0;while(z>20&&P.text(t,0,0,z,style,'#000')>max)z-=2;x.restore();return z},
  flag(f,a,b,w,h,r=8){const S=F??small;if(!S||!(f>=0))return;const u=S.width/16,v=u*.75;x.save();x.beginPath();x.roundRect?x.roundRect(a,b,w,h,r):x.rect(a,b,w,h);x.clip();x.drawImage(S,f%16*u,(f>>4)*v,u,v,a,b,w,h);x.restore();x.strokeStyle='#ffffff40';x.lineWidth=1.5;x.beginPath();x.roundRect?x.roundRect(a,b,w,h,r):x.rect(a,b,w,h);x.stroke()},
  // darkens from y0 (clear) to y1 (a), softly, and stays that dark beyond it
  shade(y0,y1,a){const g=x.createLinearGradient(0,y0,0,y1);for(let i=0;i<=8;i++){const t=i/8;g.addColorStop(t,`rgba(6,19,26,${(a*t*t*(3-2*t)).toFixed(3)})`)}x.fillStyle=g;y1>y0?x.fillRect(0,y0,W,H-y0):x.fillRect(0,0,W,y0)},
  head(a,b,dark=.5){P.shade(430,0,dark);P.text(a,72,112,36,600,P.MID);if(b)P.text(b,W-72,112,36,600,P.ACC,'right')},
  big(n,rest,y=312,z=236){const w=P.text(n,64,y,z,'serif',P.SKY);P.text(rest,64+w+z*.17,y,z*.92,'serif',P.HI,'left',W-136-w-z*.17)},
  foot(t){if(logo)x.drawImage(logo,72,1262,46,46);P.text('chessever.com',logo?134:72,1297,36,700,P.HI);P.text(t,W-72,1297,36,600,P.MID,'right',W-144-340)}};return P};
// A small file to send, and a PNG for the clipboard, which takes nothing else.
window.picture=async(c,name)=>{const as=(t,q)=>new Promise(r=>c.toBlob(r,t,q)),[blob,png]=await Promise.all([as('image/jpeg',.93),as('image/png')]);return {blob,png,url:c.toDataURL('image/jpeg',.93),file:new File([blob],name,{type:'image/jpeg'})}};
}
