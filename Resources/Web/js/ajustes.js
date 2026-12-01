const buffers=[32,64,128,256,512,1024,2048,4096];
let currentBufferIdx=2,audioCtx=null,settings={},saveTimer=null;
const $=id=>document.getElementById(id);
const send=(action,payload={})=>window.__ecAudioSend?.(action,payload);
const cards=()=>Array.from(document.querySelectorAll('.content>.card'));
const allSelects=()=>Array.from(document.querySelectorAll('.content select'));
function rowFor(label){
 return Array.from(document.querySelectorAll('.content .row')).find(row=>(row.querySelector('label')?.textContent||'').trim().toLowerCase().includes(label.toLowerCase()));
}
function selectFor(label){return rowFor(label)?.querySelector('select')||null;}
function rangeFor(label){return rowFor(label)?.querySelector('input[type=range]')||null;}
function savedValue(key,fallback){return settings[key]!==undefined?settings[key]:fallback;}
function populateAudioDevices(data){
 let devices={input:[],output:[]};
 try{devices=typeof data?.json==='string'?JSON.parse(data.json):data||devices;}catch(_){}
 const fill=(id,list,noneLabel)=>{
  const select=$(id);if(!select)return;
  const previous=String(settings[id]??select.value??'');
  select.replaceChildren();
  const defaultOption=document.createElement('option');
  defaultOption.value='';
  defaultOption.textContent='Dispositivo del sistema';
  select.appendChild(defaultOption);
  if(noneLabel){
   const none=document.createElement('option');none.value='none';none.textContent='Sin entrada';select.appendChild(none);
  }
  (list||[]).forEach(device=>{
   if(!device?.uid)return;
   const option=document.createElement('option');option.value=device.uid;option.textContent=device.name||device.uid;select.appendChild(option);
  });
  if(previous&&Array.from(select.options).some(o=>o.value===previous))select.value=previous;
  else select.value='';
 };
 fill('outputDevice',devices.output,false);
 fill('inputDevice',devices.input,true);
 if($('footerDevice'))$('footerDevice').textContent=$('outputDevice')?.selectedOptions?.[0]?.textContent||'Dispositivo del sistema';
}
window.ecAudioDevicesLoaded=populateAudioDevices;
function readSettings(){
 try{settings=JSON.parse(localStorage.getItem('ecAudio29.settings')||'{}')}catch(_){settings={}}
 Object.assign(settings,window.__ecAudioSettings||{});
 ['outputDevice','inputDevice','sampleRate'].forEach(id=>{if($(id)&&settings[id]!==undefined&&Array.from($(id).options).some(o=>o.value===String(settings[id])))$(id).value=String(settings[id])});
 currentBufferIdx=Math.max(0,Math.min(7,Number(savedValue('bufferIdx',2))||0));
 if($('bufferSlider'))$('bufferSlider').value=currentBufferIdx;
 if($('bufferSelect'))$('bufferSelect').value=currentBufferIdx;
 document.querySelectorAll('.switch[id]').forEach(el=>{const key=el.id;const fallback=el.classList.contains('on');el.classList.toggle('on',!!savedValue(key,fallback));});
 const controller=selectFor('Controlador');if(controller){Array.from(controller.options).forEach(o=>{if(o.text==='ASIO'||o.text==='WASAPI')o.disabled=true;});controller.value='Core Audio';}
 const threading=selectFor('Procesamiento multihilo');if(threading){Array.from(threading.options).forEach(o=>{if(o.text!=='Automático')o.disabled=true;});threading.value=threading.options[0]?.value||'';}
 const metro=rangeFor('Volumen metrónomo');
 if(metro){metro.value=String(savedValue('metroVolume',Number(metro.value)||70));const label=$('metroVal');if(label)label.textContent=metro.value+'%';}
 const labels=[
  ['Modo de monitoreo','monitorMode'],
  ['Compensación de latencia','latencyCompensation'],
  ['Compensación de latencia de grabación','recordLatency'],
  ['Profundidad de bits','bitDepth'],
  ['Formato de grabación','recordFormat'],
  ['Canales','recordChannels'],
  ['Procesamiento multihilo','threading'],
  ['Cuenta atrás','countIn']
 ];
 labels.forEach(([label,key])=>{const el=selectFor(label);if(el&&settings[key]!==undefined){const option=Array.from(el.options).find(o=>(o.text===settings[key]||o.value===settings[key])&&!o.disabled);if(option)el.value=option.value;}});
 if($('footerDevice'))$('footerDevice').textContent=$('outputDevice')?.selectedOptions?.[0]?.textContent||'Sistema';
 updateLatency();
}
function collectSettings(){
 const v={
  outputDevice:$('outputDevice')?.value||'',
  inputDevice:$('inputDevice')?.value||'',
  sampleRate:Number($('sampleRate')?.value||44100),
  bufferIdx:currentBufferIdx
 };
 document.querySelectorAll('.switch[id]').forEach(el=>v[el.id]=el.classList.contains('on'));
 v.monitor=$('swMonitor')?.classList.contains('on')??false;
 v.metroVolume=Number(rangeFor('Volumen metrónomo')?.value||70);
 v.controller='Core Audio';
 const fields=[
  ['Compensación de latencia','latencyCompensation'],
  ['Compensación de latencia de grabación','recordLatency'],
  ['Profundidad de bits','bitDepth'],
  ['Formato de grabación','recordFormat'],
  ['Canales','recordChannels'],
  ['Procesamiento multihilo','threading'],
  ['Cuenta atrás','countIn']
 ];
 fields.forEach(([label,key])=>{const el=selectFor(label);if(el)v[key]=el.selectedOptions[0]?.textContent||el.value;});
 return v;
}
function persistSettings(){
 settings=collectSettings();
 try{localStorage.setItem('ecAudio29.settings',JSON.stringify(settings));}catch(_){}
 clearTimeout(saveTimer);
 saveTimer=setTimeout(()=>send('applySettings',settings),180);
}
function toggleSwitch(id){
 const el=$(id);if(!el)return;el.classList.toggle('on');
 markChanged();persistSettings();
}
function setTab(el,tab){
 document.querySelectorAll('.tabs .tab').forEach(t=>t.classList.toggle('active',t===el));
 const groups={general:[0,3],audio:[0,1,2,3,4],avanzado:[3,4],atajos:[],midi:[]};
 const visible=groups[tab]??groups.audio;
 cards().forEach((card,i)=>card.style.display=visible.includes(i)?'block':'none');
}
function setSide(el){
 document.querySelectorAll('.side-item').forEach(t=>t.classList.toggle('active',t===el));
 const label=el.textContent.toLowerCase();
 let tab='audio';
 if(label.includes('midi'))tab='midi';
 else if(label.includes('rendimiento')||label.includes('mezcla'))tab='avanzado';
 else if(label.includes('teclado'))tab='atajos';
 else if(label.includes('proyecto')||label.includes('bibliotecas')||label.includes('acerca'))tab='general';
 const target=document.querySelector('.tabs .tab[onclick*="'+tab+'"]');
 if(target)setTab(target,tab);
}
function changeBuffer(idx){
 currentBufferIdx=Math.max(0,Math.min(7,parseInt(idx,10)||0));
 const buf=buffers[effectiveBufferIndex()];
 if($('bufferVal'))$('bufferVal').textContent=buf;
 if($('bufferSelect'))$('bufferSelect').value=String(currentBufferIdx);
 if($('bufferSlider'))$('bufferSlider').value=String(currentBufferIdx);
 if($('footerBuffer'))$('footerBuffer').textContent=buf+' muestras';
 document.querySelectorAll('.preset').forEach(p=>p.classList.toggle('active',Number((p.getAttribute('onclick')||'').match(/setBufferPreset\((\d+)/)?.[1])===currentBufferIdx));
 updateLatency();markChanged();persistSettings();
}
function changeBufferSelect(v){changeBuffer(v)}
function setBufferPreset(idx){changeBuffer(idx)}
function effectiveBufferIndex(){return $('swLowLat')?.classList.contains('on')?Math.min(currentBufferIdx,1):currentBufferIdx;}
function updateLatency(){
 const effectiveIndex=effectiveBufferIndex(),buf=buffers[effectiveIndex],sr=Number($('sampleRate')?.value||44100),ms=buf/sr*1000,total=ms*2;
 if($('bufferVal'))$('bufferVal').textContent=buf;
 if($('footerBuffer'))$('footerBuffer').textContent=buf+' muestras'+(effectiveIndex!==currentBufferIdx?' • baja latencia':'');
 const set=(id,value)=>{if($(id))$(id).textContent=value};
 set('latIn',ms.toFixed(1)+' ms');set('latOut',ms.toFixed(1)+' ms');set('latTotal',total.toFixed(1)+' ms');
 set('latDetail',ms.toFixed(1)+' ms entrada + '+ms.toFixed(1)+' ms salida');set('sideLatency',total.toFixed(1)+' ms');
 set('srVal',(sr/1000).toFixed(1)+' kHz');set('footerSR',(sr/1000).toFixed(1)+' kHz');
 const cpu=Math.max(4,Math.min(95,Math.round(90-(buf/32)*2+(sr/44100)*8+( $('swPrecision')?.classList.contains('on')?8:0))));
 set('cpuVal',cpu+'%');set('cpuBarLabel',cpu+'%');if($('cpuBar'))$('cpuBar').style.width=cpu+'%';
 if($('cpuBox'))$('cpuBox').className='lat-box '+(cpu<35?'good':cpu<65?'warn':'bad');
 const tips=['32 es ultra baja latencia; úsalo con pocos plugins y una interfaz estable.','64 es adecuado para grabar con baja latencia.','128 ofrece un buen equilibrio entre grabación y estabilidad.','256 es útil para mezclar con más procesamiento.','512 prioriza estabilidad en sesiones medianas.','1024 o más es para mezclas pesadas, no para monitoreo en vivo.'];
 set('bufferTip',tips[effectiveIndex<=4?effectiveIndex:5]);
 if($('latTotal'))$('latTotal').style.color=total<10?'#39ff88':total<20?'#ffe600':'#ff2d95';
}
function updateInfo(){
 if($('footerDevice'))$('footerDevice').textContent=$('outputDevice')?.selectedOptions?.[0]?.textContent||'Sistema';
 markChanged();persistSettings();
}
function markChanged(){if($('saveMsg')){$('saveMsg').textContent='● Cambios sin guardar';$('saveMsg').style.color='#ffe600'}}
function saveSettings(){
 clearTimeout(saveTimer);
 settings=collectSettings();
 try{localStorage.setItem('ecAudio29.settings',JSON.stringify(settings));}catch(_){}
 if($('saveMsg')){$('saveMsg').textContent='Aplicando preferencias…';$('saveMsg').style.color='#ffe600'}
 send('applySettings',settings);
}
window.ecAudioSettingsApplied=function(){
 if($('saveMsg')){$('saveMsg').textContent='✓ Preferencias aplicadas y guardadas';$('saveMsg').style.color='#39ff88'}
};
window.ecAudioError=function(data){
 const message=data?.message||'No se pudieron aplicar los ajustes.';
 if($('saveMsg')){$('saveMsg').textContent='● '+message;$('saveMsg').style.color='#ff5b72'}
 alert('EC Audio 29: '+message);
};
function resetDefaults(){
 currentBufferIdx=2;
 const defaults={sampleRate:'44100',bitDepth:'32 bits flotante',recordFormat:'WAV',recordChannels:'Estéreo',threading:'Automático',latencyCompensation:'Automático',recordLatency:'Automático',countIn:'1 compás'};
 if($('sampleRate'))$('sampleRate').value='44100';
 Object.entries(defaults).forEach(([key,value])=>{
  const map={bitDepth:'Profundidad de bits',recordFormat:'Formato de grabación',recordChannels:'Canales',threading:'Procesamiento multihilo',latencyCompensation:'Compensación de latencia',recordLatency:'Compensación de latencia de grabación',countIn:'Cuenta atrás'};
  const el=selectFor(map[key]||key);if(el){const opt=Array.from(el.options).find(o=>o.text===value);if(opt)el.value=opt.value;}
 });
 document.querySelectorAll('.switch[id]').forEach(el=>el.classList.toggle('on',['swMonitor','swLatency','swLowLat','swMetro'].includes(el.id)));
 const metro=rangeFor('Volumen metrónomo');if(metro)metro.value='70';
 if($('outputDevice')&&$('outputDevice').options.length)$('outputDevice').selectedIndex=0;
 if($('inputDevice')&&$('inputDevice').options.length)$('inputDevice').selectedIndex=$('inputDevice').options.length>1?1:0;
 changeBuffer(2);saveSettings();
}
function testAudio(){
 if($('meterL'))$('meterL').style.width='0%';
 if($('meterR'))$('meterR').style.width='0%';
 send('testAudio');
}
document.querySelectorAll('.content select,.content input[type=range]').forEach(el=>el.addEventListener('change',()=>{if(el.id==='bufferSlider'||el.id==='bufferSelect'||el.id==='sampleRate')updateLatency();markChanged();persistSettings()}));
document.querySelectorAll('.content input[type=range]').forEach(el=>el.addEventListener('input',()=>{if(el.closest('.row')?.querySelector('label')?.textContent.includes('Volumen')){const v=$('metroVal');if(v)v.textContent=el.value+'%';}markChanged();persistSettings()}));
readSettings();
send('getAudioDevices');
window.ecReloadSettings=readSettings;
