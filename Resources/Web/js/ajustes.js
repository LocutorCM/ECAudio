const buffers=[32,64,128,256,512,1024,2048,4096];
let currentBufferIdx=2,audioCtx=null,settings={};
const $=id=>document.getElementById(id);
const send=(action,payload={})=>window.__ecAudioSend?.(action,payload);
const cards=()=>Array.from(document.querySelectorAll('.content>.card'));
function readSettings(){
  try{settings=JSON.parse(localStorage.getItem('ecAudio29.settings')||'{}')}catch(_){settings={}}
  const values={outputDevice:'Altavoces MacBook Pro',inputDevice:'Micrófono MacBook Pro',sampleRate:'44100',bufferIdx:2};
  Object.assign(values,settings);
  ['outputDevice','inputDevice','sampleRate'].forEach(id=>{if($(id))$(id).value=String(values[id])});
  currentBufferIdx=Math.max(0,Math.min(7,Number(values.bufferIdx)||0));
  if($('bufferSlider'))$('bufferSlider').value=currentBufferIdx;
  if($('bufferSelect'))$('bufferSelect').value=currentBufferIdx;
  if($('swMonitor'))$('swMonitor').classList.toggle('on',values.monitor!==false);
  ['swLatency','swLowLat','swMetro'].forEach(id=>{if($(id)&&settings[id]!==undefined)$(id).classList.toggle('on',!!settings[id])});
  ['swPrecision','swNorm','swPunch'].forEach(id=>{if($(id)&&settings[id]!==undefined)$(id).classList.toggle('on',!!settings[id])});
  if($('footerDevice'))$('footerDevice').textContent=$('outputDevice')?.value||'Sistema';
  updateLatency();
}
function collectSettings(){
 const v={outputDevice:$('outputDevice')?.value||'',inputDevice:$('inputDevice')?.value||'',sampleRate:$('sampleRate')?.value||'44100',bufferIdx:currentBufferIdx};
 document.querySelectorAll('.switch[id]').forEach(el=>v[el.id]=el.classList.contains('on'));
 v.monitor=$('swMonitor')?.classList.contains('on')??false;
 const ranges=Array.from(document.querySelectorAll('input[type=range]'));
 v.metroVolume=Number(ranges.find(x=>x.closest('.card')?.querySelector('#swMetro'))?.value||70);
 v.recordFormat=document.querySelectorAll('.content>.card')[2]?.querySelectorAll('select')[1]?.value||'32 bits flotante';
 return v;
}
function persistSettings(){settings=collectSettings();try{localStorage.setItem('ecAudio29.settings',JSON.stringify(settings))}catch(_){}}
function toggleSwitch(id){
 const el=$(id);if(!el)return;el.classList.toggle('on');
 if(id==='swMonitor')send('inputMonitor',{enabled:el.classList.contains('on')});
 if(id==='swMetro')send('metronomeSetting',{enabled:el.classList.contains('on')});
 markChanged();persistSettings();
}
function setTab(el,tab){
 document.querySelectorAll('.tabs .tab').forEach(t=>t.classList.toggle('active',t===el));
 const groups={general:[0,3],audio:[0,1,2,3,4],midi:[],avanzado:[3,4],atajos:[]};
 const visible=groups[tab]||groups.audio;
 cards().forEach((card,i)=>card.style.display=visible.includes(i)?'block':'none');
 if(tab==='midi'||tab==='atajos')cards().forEach(card=>card.style.display='none');
}
function setSide(el){
 document.querySelectorAll('.side-item').forEach(t=>t.classList.toggle('active',t===el));
 const label=el.textContent.toLowerCase();
 const map=label.includes('midi')?'midi':label.includes('rendimiento')?'avanzado':label.includes('teclado')?'atajos':label.includes('proyecto')?'general':'audio';
 const tab=document.querySelector('.tabs .tab[onclick*="'+map+'"]');if(tab)setTab(tab,map);
}
function changeBuffer(idx){
 currentBufferIdx=Math.max(0,Math.min(7,parseInt(idx,10)||0));
 const buf=buffers[currentBufferIdx];
 if($('bufferVal'))$('bufferVal').textContent=buf;
 if($('bufferSelect'))$('bufferSelect').value=String(currentBufferIdx);
 if($('bufferSlider'))$('bufferSlider').value=String(currentBufferIdx);
 if($('footerBuffer'))$('footerBuffer').textContent=buf+' muestras';
 document.querySelectorAll('.preset').forEach(p=>p.classList.toggle('active',Number((p.getAttribute('onclick')||'').match(/setBufferPreset\((\d+)/)?.[1])===currentBufferIdx));
 updateLatency();markChanged();persistSettings();
}
function changeBufferSelect(v){changeBuffer(v)}
function setBufferPreset(idx){changeBuffer(idx)}
function updateLatency(){
 const buf=buffers[currentBufferIdx],sr=Number($('sampleRate')?.value||44100),ms=buf/sr*1000,total=ms*2;
 const set=(id,value)=>{if($(id))$(id).textContent=value};
 set('latIn',ms.toFixed(1)+' ms');set('latOut',ms.toFixed(1)+' ms');set('latTotal',total.toFixed(1)+' ms');
 set('latDetail',ms.toFixed(1)+' ms entrada + '+ms.toFixed(1)+' ms salida');set('sideLatency',total.toFixed(1)+' ms');
 set('srVal',(sr/1000).toFixed(1)+' kHz');set('footerSR',(sr/1000).toFixed(1)+' kHz');
 let cpu=Math.max(4,Math.min(95,Math.round(90-(buf/32)*2+(sr/44100)*8)));
 if(buf<=64)cpu=Math.min(95,cpu+25);if(buf>=1024)cpu=Math.max(5,cpu-18);
 set('cpuVal',cpu+'%');set('cpuBarLabel',cpu+'%');if($('cpuBar'))$('cpuBar').style.width=cpu+'%';
 if($('cpuBox'))$('cpuBox').className='lat-box '+(cpu<35?'good':cpu<65?'warn':'bad');
 const tips=['32 es ultra baja latencia; úsalo con pocos plugins y una interfaz estable.','64 es adecuado para grabar con baja latencia.','128 ofrece un buen equilibrio entre grabación y estabilidad.','256 es útil para mezclar con más procesamiento.','512 prioriza estabilidad en sesiones medianas.','1024 o más es para mezclas pesadas, no para monitoreo en vivo.'];
 set('bufferTip',tips[currentBufferIdx<=4?currentBufferIdx:5]);
 if($('latTotal'))$('latTotal').style.color=total<10?'#39ff88':total<20?'#ffe600':'#ff2d95';
}
function updateInfo(){if($('footerDevice'))$('footerDevice').textContent=$('outputDevice')?.value||'Sistema';markChanged();persistSettings()}
function markChanged(){if($('saveMsg')){$('saveMsg').textContent='● Cambios sin guardar';$('saveMsg').style.color='#ffe600'}}
function saveSettings(){
 persistSettings();
 send('applySettings',settings);
 if($('swMonitor'))send('inputMonitor',{enabled:$('swMonitor').classList.contains('on')});
 if($('saveMsg')){$('saveMsg').textContent='✓ Preferencias guardadas';$('saveMsg').style.color='#39ff88'}
}
function resetDefaults(){
 currentBufferIdx=2;
 if($('sampleRate'))$('sampleRate').value='44100';
 if($('outputDevice'))$('outputDevice').selectedIndex=0;
 if($('inputDevice'))$('inputDevice').selectedIndex=0;
 document.querySelectorAll('.switch').forEach(el=>el.classList.toggle('on',['swMonitor','swLatency','swLowLat','swMetro'].includes(el.id)));
 changeBuffer(2);saveSettings();
}
function testAudio(){
 if(!audioCtx)audioCtx=new(window.AudioContext||window.webkitAudioContext)();
 if(audioCtx.state==='suspended')audioCtx.resume();
 const t=audioCtx.currentTime;
 [0,.5,1,1.5].forEach((delay,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.frequency.value=i%2===0?440:880;g.gain.setValueAtTime(.0001,t+delay);g.gain.linearRampToValueAtTime(.22,t+delay+.05);g.gain.exponentialRampToValueAtTime(.001,t+delay+.4);o.connect(g);g.connect(audioCtx.destination);o.start(t+delay);o.stop(t+delay+.45)});
 let i=0;const timer=setInterval(()=>{i++;if($('meterL'))$('meterL').style.width=(Math.random()*70+20)+'%';if($('meterR'))$('meterR').style.width=(Math.random()*70+20)+'%';if(i>=16){clearInterval(timer);if($('meterL'))$('meterL').style.width='0%';if($('meterR'))$('meterR').style.width='0%'}},60);
}
document.querySelectorAll('#sampleRate').forEach(el=>el.addEventListener('change',()=>{updateLatency();markChanged();persistSettings()}));
document.querySelectorAll('select,input[type=range]').forEach(el=>el.addEventListener('change',()=>{if(el.id!=='bufferSlider'&&el.id!=='bufferSelect'&&el.id!=='sampleRate'){markChanged();persistSettings()}}));
readSettings();
