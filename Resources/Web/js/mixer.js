
const tracks=[
{id:'1',name:'Audio 1',icon:'🎵',color:'#00e5ff',input:'Input 1',fx:'Ecualizador',send:'Send 1'},
{id:'2',name:'Audio 2',icon:'🎤',color:'#ff2d95',input:'Input 2',fx:'Compresor',send:'Send 1'},
{id:'3',name:'Audio 3',icon:'🎸',color:'#ff9f0a',input:'Input 3',fx:'Amp',send:'Send 2'},
{id:'4',name:'Audio 4',icon:'🥁',color:'#ffe600',input:'Input 4',fx:'Ecualizador',send:'Send 2'},
{id:'5',name:'Audio 5',icon:'🎹',color:'#39ff88',input:'Input 5',fx:'Reverb',send:'Send 1'},
{id:'6',name:'Audio 6',icon:'🎻',color:'#a100ff',input:'Input 6',fx:'Delay',send:'Send 2'},
{id:'7',name:'Audio 7',icon:'🎺',color:'#00e5ff',input:'Input 7',fx:'Chorus',send:'Send 1'},
{id:'8',name:'Audio 8',icon:'🎷',color:'#ff2d95',input:'Input 8',fx:'Ecualizador',send:'Send 2'},
];
// El Mixer toma la plantilla y la configuración elegida en las pantallas anteriores.
try {
  const project = (window.__ecAudioProject || JSON.parse(localStorage.getItem('ecAudio29.project') || '{}'));
  const setup = project.trackSetup || {};
  const templateCounts = {empty:1,audio:8,beats:10,electronic:12,rock:6,podcast:3,rnb:6,reggaeton:8,lofi:4};
  const count = Math.max(1, Math.min(64, project.trackCount || setup.count || templateCounts[project.template] || 1));
  const icons = ['🎵','🎤','🎸','🥁','🎹','🎻','🎺','🎷'];
  const colors = ['#00e5ff','#ff2d95','#ff9f0a','#ffe600','#39ff88','#a100ff'];
  const configs=Array.isArray(project.tracks)?project.tracks:[];
  tracks.length = 0;
  for (let i=1;i<=count;i++) {
    const cfg=configs[i-1]||setup;
    tracks.push({id:String(i),name:cfg.name||(cfg.typeName||setup.typeName||'Audio')+' '+i,icon:cfg.icon||setup.icon||icons[(i-1)%icons.length],color:cfg.color||setup.color||colors[(i-1)%colors.length],input:cfg.input||setup.input||('Input '+i),fx:'Ecualizador',send:'Send 1'});
  }
} catch(e) { console.warn('Se usarán las pistas predeterminadas del Mixer',e); }

let mixerState={tracks:{},aux:{},master:{}};
try{const p=JSON.parse(localStorage.getItem('ecAudio29.project')||'{}');if(p.mixerState)mixerState=p.mixerState;}catch(_){}
let audioCtx=null, master=null, panNodes={};
function initAudio(){ if(!audioCtx){ audioCtx=new (window.AudioContext||window.webkitAudioContext)(); master=audioCtx.createGain(); master.gain.value=0.8; master.connect(audioCtx.destination); } if(audioCtx.state==='suspended') audioCtx.resume(); }
function renderMixer(){
  let html='';
  tracks.forEach(t=>{
    html+=`
    <div class="channel" data-type="audio" data-id="${t.id}">
      <div class="ch-top"><span>${t.id}</span><span>⚙️</span></div>
      <div class="ch-color" style="background:${t.color};box-shadow:0 0 10px ${t.color}"></div>
      <div class="ch-icon" style="border-color:${t.color}">${t.icon}</div>
      <div><div class="ch-name">${t.name}</div><div class="ch-sub">Audio • ${t.input}</div></div>
      <button class="slot" type="button" onclick="openMixerPlugins()" title="Insertar Audio Unit">Ajuste</button>
      <button class="slot" type="button" onclick="toggleTrackEQ('${t.id}',this)" title="Activar o desactivar ecualizador">${t.fx}</button>
      <button class="slot cyan" type="button" onclick="openMixerSettings()" title="Configurar entrada">◎ ${t.input}</button>
      <button class="slot dark" type="button" onclick="toggleTrackCompressor('${t.id}',this)" title="Activar o desactivar compresor">Compresor</button>
      <button class="slot orange" type="button" onclick="toggleSend('${t.id}',this)" title="Activar o desactivar envío al Aux">${t.send}</button>
      <button class="slot" type="button" onclick="cycleTrackGroup('${t.id}',this)" title="Cambiar salida">Sal estéreo</button>
      <button class="slot dark" type="button" onclick="cycleTrackGroup('${t.id}',this)">Grupo</button>
      <button class="slot green" type="button" onclick="toggleAutomationRead('${t.id}',this)">Read</button>
      <div class="logic-knob"><div class="logic-knob-ring" id="pan-${t.id}"><div class="logic-knob-line"></div><div class="logic-knob-center" style="background:${t.color}"></div></div></div>
      <div class="logic-knob-labels"><span>L</span><span>C</span><span>R</span></div>
      <div class="logic-knob-val" id="panVal-${t.id}">C</div>
      <div class="fader-wrap"><div class="fader-track" id="fTrack-${t.id}"><div class="fader-cap" id="fCap-${t.id}"></div></div><div class="vu"><div class="vu-fill" id="vu-${t.id}"></div></div></div>
      <div class="ms-row"><button class="ms" type="button" onclick="importTrackAudio('${t.id}')" title="Importar audio a esta pista">＋</button><button class="ms" id="m-${t.id}" onclick="toggleMS('m-${t.id}')">M</button><button class="ms" id="s-${t.id}" onclick="toggleMS('s-${t.id}')">S</button><button class="ms" id="r-${t.id}" onclick="toggleR('r-${t.id}')">R</button><button class="ms" type="button" onclick="toggleInputMonitor('${t.id}',this)" title="Monitoreo de entrada">I</button></div>
      <div class="ch-bottom">${t.name}</div>
    </div>`;
  });
  // AUX
  html+=`
  <div class="channel" data-type="aux" data-id="aux">
    <div class="ch-top"><span>Aux</span><span>⚙️</span></div>
    <div class="ch-color" style="background:#a100ff;box-shadow:0 0 10px #a100ff"></div>
    <div class="ch-icon" style="border-color:#a100ff">🔁</div>
    <div><div class="ch-name">Aux 1</div><div class="ch-sub">Bus • Reverb</div></div>
    <button class="slot" type="button" onclick="openMixerSettings()">Ajuste</button><button class="slot" type="button" onclick="toggleAuxReverb(this)">Reverb</button><button class="slot dark" type="button" onclick="openMixerPlugins()">Audio FX</button><button class="slot dark" type="button" onclick="openMixerSettings()">Grupo</button><button class="slot green" type="button" onclick="toggleAutomationRead('aux',this)">Read</button>
    <div class="logic-knob"><div class="logic-knob-ring" id="pan-aux"><div class="logic-knob-line"></div><div class="logic-knob-center" style="background:#a100ff"></div></div></div>
    <div class="logic-knob-labels"><span>L</span><span>C</span><span>R</span></div>
    <div class="logic-knob-val" id="panVal-aux">C</div>
    <div class="fader-wrap"><div class="fader-track" id="fTrack-aux"><div class="fader-cap" id="fCap-aux"></div></div><div class="vu"><div class="vu-fill" id="vu-aux"></div></div></div>
    <div class="ms-row"><button class="ms" id="m-aux" onclick="toggleMS('m-aux')">M</button><button class="ms" id="s-aux" onclick="toggleMS('s-aux')">S</button></div>
    <div class="ch-bottom">Aux 1</div>
  </div>`;
  // MASTER
  html+=`
  <div class="channel master" data-type="master" data-id="master">
    <div class="ch-top"><span>Master</span><span>⚙️</span></div>
    <div class="ch-color" style="background:#00e5ff;box-shadow:0 0 10px #00e5ff"></div>
    <div class="ch-icon" style="border-color:#00e5ff">🔊</div>
    <div><div class="ch-name">Stereo Out</div><div class="ch-sub">Master • Salida</div></div>
    <button class="slot" type="button" onclick="openMixerSettings()">Ajuste</button><button class="slot" type="button" onclick="toggleMasterEQ(this)">Ecualizador</button><button class="slot" type="button" onclick="toggleMasterLimiter(this)">Limiter</button><button class="slot dark" type="button" onclick="openMixerPlugins()">Audio FX</button><button class="slot dark" type="button" onclick="openMixerSettings()">Grupo</button><button class="slot green" type="button" onclick="toggleAutomationRead('master',this)">Read</button>
    <div class="logic-knob"><div class="logic-knob-ring" id="pan-master"><div class="logic-knob-line"></div><div class="logic-knob-center" style="background:#00e5ff"></div></div></div>
    <div class="logic-knob-labels"><span>L</span><span>C</span><span>R</span></div>
    <div class="logic-knob-val" id="panVal-master">C</div>
    <div class="fader-wrap"><div class="fader-track" id="fTrack-master"><div class="fader-cap" id="fCap-master"></div></div><div class="vu-stereo"><div class="vu"><div class="vu-fill" id="vu-master-L"></div></div><div class="vu"><div class="vu-fill" id="vu-master-R"></div></div></div></div>
    <div class="ms-row"><button class="ms" id="m-master" onclick="toggleMS('m-master')">M</button><button class="ms" type="button" onclick="bounceProject()" title="Exportar mezcla completa">Bnc</button></div>
    <div class="ch-bottom">Stereo Out</div>
  </div>
  <div class="add-btn" onclick="addTrack()">+<span style="font-size:11px">Añadir<br>pista</span></div>`;
  document.getElementById('mixer').innerHTML=html;
  document.querySelectorAll('.channel[data-type="audio"]').forEach(channel=>{
    channel.addEventListener('mousedown',()=>{try{window.parent.postMessage({source:'ecMixer',type:'selectTrack',trackID:channel.dataset.id},'*');}catch(_){}});
  });
  // Activar ruedas y faders para todas
  [...tracks.map(t=>t.id),'aux','master'].forEach(id=>{ makeLogicKnob('pan-'+id,'panVal-'+id,id); makeFader('fCap-'+id,'fTrack-'+id,id); });
}
function makeLogicKnob(id,valId,trackId){
  const el=document.getElementById(id);if(!el)return;
  let state;
  if(trackId==='master')state=mixerState.master||(mixerState.master={});
  else if(trackId==='aux')state=mixerState.aux||(mixerState.aux={});
  else state=mixerState.tracks[String(trackId)]||(mixerState.tracks[String(trackId)]={});
  let val=Number(state.pan||0),dragging=false,startY=0,startVal=val;
  const paint=()=>{el.style.transform='rotate('+(val*1.35)+'deg)';const label=document.getElementById(valId);if(label){label.textContent=val===0?'C':(val<0?Math.round(-val)+'L':Math.round(val)+'R');label.style.color=val===0?'#00e5ff':(val<0?'#00e5ff':'#ff2d95');}};
  paint();
  el.addEventListener('mousedown',e=>{val=Number(state.pan??0);dragging=true;startY=e.clientY;startVal=val;e.preventDefault();});
  window.addEventListener('mousemove',e=>{
    if(!dragging)return;
    val=Math.max(-100,Math.min(100,startVal+(startY-e.clientY)*.8));paint();
    state.pan=val/100;
    if(trackId==='master')sendAudio('masterPan',{value:val/100});else if(trackId==='aux')sendAudio('auxPan',{value:val/100});else sendAudio('trackPan',{trackID:String(trackId),value:val/100});
  });
  window.addEventListener('mouseup',()=>{if(dragging){dragging=false;persistMixerState();}});
  el.addEventListener('dblclick',()=>{val=0;state.pan=0;paint();if(trackId==='master')sendAudio('masterPan',{value:0});else if(trackId==='aux')sendAudio('auxPan',{value:0});else sendAudio('trackPan',{trackID:String(trackId),value:0});persistMixerState();});
}
function makeFader(capId,trackId,channelID){
 const cap=document.getElementById(capId),track=document.getElementById(trackId);if(!cap||!track)return;
 let state;
 if(channelID==='master')state=mixerState.master||(mixerState.master={});
 else if(channelID==='aux')state=mixerState.aux||(mixerState.aux={});
 else state=mixerState.tracks[String(channelID)]||(mixerState.tracks[String(channelID)]={});
 let drag=false,gain=Number(state.volume??(channelID==='master'?.85:1));
 const paint=()=>{const r=track.getBoundingClientRect();cap.style.top=Math.max(0,Math.min(r.height-33,(1-gain/1.5)*(r.height-33)))+'px';};
 paint();
 cap.addEventListener('mousedown',e=>{gain=Number(state.volume??gain);drag=true;e.preventDefault();});
 window.addEventListener('mousemove',e=>{
  if(!drag)return;const r=track.getBoundingClientRect(),y=Math.max(0,Math.min(r.height-33,e.clientY-r.top));
  cap.style.top=y+'px';gain=1.5*(1-y/(r.height-33));state.volume=gain;
  if(channelID==='master')sendAudio('masterVolume',{value:gain});else if(channelID==='aux')sendAudio('auxVolume',{value:gain});else sendAudio('trackVolume',{trackID:String(channelID),value:gain});
 });
 window.addEventListener('mouseup',()=>{if(drag){drag=false;persistMixerState();}});
}
const muteState = {};
let soloTrackID=null;
function toggleMS(id){
  const el=document.getElementById(id);if(!el)return;
  if(id.startsWith('m-')){
    const trackID=id.slice(2),muted=!el.classList.contains('m-on');
    el.classList.toggle('m-on',muted);muteState[trackID]=muted;
    if(trackID==='master'){mixerState.master.muted=muted;sendAudio('masterMute',{muted});}
    else if(trackID==='aux'){mixerState.aux.muted=muted;sendAudio('trackMute',{trackID,muted});}
    else{mixerState.tracks[trackID]=mixerState.tracks[trackID]||{};mixerState.tracks[trackID].muted=muted;sendAudio('trackMute',{trackID,muted});}
    if(soloTrackID)applySolo();
  }else if(id.startsWith('s-')){
    const trackID=id.slice(2);soloTrackID=soloTrackID===trackID?null:trackID;
    document.querySelectorAll('[id^="s-"]').forEach(b=>b.classList.toggle('s-on',b.id==='s-'+soloTrackID));
    mixerState.solo=soloTrackID;applySolo();
  }
  persistMixerState();
}
function applySolo(){
  tracks.forEach(t=>{
    const muted=!!muteState[t.id]||(soloTrackID!==null&&(soloTrackID==='aux'||t.id!==soloTrackID));
    sendAudio('trackMute',{trackID:t.id,muted});
    const button=document.getElementById('m-'+t.id);if(button)button.classList.toggle('m-on',muted);
  });
  const auxMuted=!!muteState.aux||(soloTrackID!==null&&soloTrackID!=='aux');
  sendAudio('trackMute',{trackID:'aux',muted:auxMuted});
  document.getElementById('m-aux')?.classList.toggle('m-on',auxMuted);
}
function toggleR(id){ document.getElementById(id).classList.toggle('r-on'); }
let playing=false, rec=false, timer=null, pos=0, armedTrackID='1';
function sendAudio(action,payload={}){if(window.__ecAudioSend)window.__ecAudioSend(action,payload);else if(window.parent&&window.parent.__ecAudioSend)window.parent.__ecAudioSend(action,payload);}
function togglePlay(){try{if(window.parent.ecToggleTransport){window.parent.ecToggleTransport();return;}}catch(_){}playing=!playing;document.getElementById('btnPlay')?.classList.toggle('active-play',playing);if(playing)sendAudio('play');else sendAudio('stop');}
function stop(){try{if(window.parent.ecStopTransport){window.parent.ecStopTransport();return;}}catch(_){}playing=false;sendAudio('stop');document.getElementById('btnPlay')?.classList.remove('active-play');pos=0;const bar=document.getElementById('lcdBar');if(bar)bar.textContent='001 1 1';}
function toStart(){stop();}
function back(){try{if(window.parent.back){window.parent.back();return;}}catch(_){}pos=Math.max(0,pos-80);}
function importTrackAudio(trackID){let startSeconds=0;try{startSeconds=Number(window.parent.ecGetTransportPosition?.())||0;}catch(_){}sendAudio('importAudio',{trackID:String(trackID),startSeconds});}
function toggleLoop(){try{window.parent.toggleLoop?.();}catch(_){}}
function closeMixer(){try{window.parent.__ecAudioSend?.('toggleMixer');}catch(_){}}
function bounceProject(){sendAudio('bounceProject');}
function openMixerSettings(){try{window.parent.__ecAudioSend?.('showSettings');}catch(_){}}
function openMixerPlugins(){try{window.parent.ecOpenPlugins?.();window.parent.postMessage({source:'ecMixer',type:'openPlugins'},'*');}catch(_){}}
function toggleAuxReverb(button){const enabled=!button.classList.contains('effect-on');button.classList.toggle('effect-on',enabled);mixerState.aux.reverb=enabled;sendAudio('auxReverb',{enabled});persistMixerState();}
function toggleMasterEQ(button){const enabled=!button.classList.contains('effect-on');button.classList.toggle('effect-on',enabled);mixerState.master.eq=enabled;sendAudio('masterEQ',{enabled});persistMixerState();}
function toggleMasterLimiter(button){const enabled=!button.classList.contains('effect-on');button.classList.toggle('effect-on',enabled);mixerState.master.limiter=enabled;sendAudio('masterLimiter',{enabled});persistMixerState();}
function toggleAutomationRead(trackID,button){
  let active=!button.classList.contains('effect-on');
  try{active=window.parent.ecToggleAutomation(String(trackID));}catch(_){}
  button.classList.toggle('effect-on',active);
}
function cycleTrackGroup(trackID,button){
  const groups=['Grupo 1','Grupo 2','Stereo Out'];
  const current=button.dataset.group||'Stereo Out';
  const next=groups[(groups.indexOf(current)+1)%groups.length];
  button.dataset.group=next;
  button.textContent=next;
  mixerState.tracks[String(trackID)]=mixerState.tracks[String(trackID)]||{};mixerState.tracks[String(trackID)].group=next;
  sendAudio('trackGroup',{trackID:String(trackID),group:next});persistMixerState();
}
function toggleSend(trackID,button){
  const enabled=!button.classList.contains('effect-on');
  button.classList.toggle('effect-on',enabled);
  mixerState.tracks[String(trackID)]=mixerState.tracks[String(trackID)]||{};mixerState.tracks[String(trackID)].send=enabled?0.35:0;
  sendAudio('trackSendLevel',{trackID:String(trackID),value:enabled?0.35:0});persistMixerState();
}
function toggleInputMonitor(trackID,button){
  const id=String(trackID);
  mixerState.tracks[id]=mixerState.tracks[id]||{};
  const enabled=!mixerState.tracks[id].monitor;
  mixerState.tracks[id].monitor=enabled;
  const globalMonitor=window.parent?.__ecAudioSettings?.monitor!==false;
  button.classList.toggle('i-on',enabled&&globalMonitor);
  const anyEnabled=Object.values(mixerState.tracks).some(state=>!!state.monitor);
  sendAudio('inputMonitor',{enabled:anyEnabled&&globalMonitor});persistMixerState();
}
function toggleTrackEQ(trackID,button){const enabled=!button.classList.contains('effect-on');button.classList.toggle('effect-on',enabled);mixerState.tracks[String(trackID)]=mixerState.tracks[String(trackID)]||{};mixerState.tracks[String(trackID)].eq=enabled;sendAudio('trackEQ',{trackID:String(trackID),enabled});persistMixerState();}
function toggleTrackCompressor(trackID,button){const enabled=!button.classList.contains('effect-on');button.classList.toggle('effect-on',enabled);mixerState.tracks[String(trackID)]=mixerState.tracks[String(trackID)]||{};mixerState.tracks[String(trackID)].compressor=enabled;sendAudio('trackCompressor',{trackID:String(trackID),enabled});persistMixerState();}
function toggleRec(){try{if(window.parent.ecToggleRecording){window.parent.ecToggleRecording();return;}}catch(_){}rec=!rec;document.getElementById('btnRec')?.classList.toggle('active-rec',rec);sendAudio(rec?'startRecording':'stopRecording',{trackID:armedTrackID});}
function toggleR(id){
 const el=document.getElementById(id);if(!el)return;
 document.querySelectorAll('[id^="r-"]').forEach(b=>b.classList.remove('r-on'));
 el.classList.add('r-on');armedTrackID=id.slice(2);
 try{
  window.parent.ecSetArmedTrack?.(armedTrackID);
  const project=window.parent.__ecAudioProject||JSON.parse(localStorage.getItem('ecAudio29.project')||'{}');
  project.recordArmedTrack=armedTrackID;
  window.parent.__ecAudioProject=project;
  localStorage.setItem('ecAudio29.project',JSON.stringify(project));
  sendAudio('saveProject',{project});
 }catch(_){}
 document.getElementById('status').textContent='Grabación armada: Audio '+armedTrackID;
}
function persistMixerState(){
 const project=(window.__ecAudioProject||JSON.parse(localStorage.getItem('ecAudio29.project')||'{}'));
 project.mixerState=mixerState;window.__ecAudioProject=project;
 try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));}catch(_){}
 sendAudio('applyMixerState',{state:mixerState});sendAudio('saveProject',{project});
 try{window.parent.postMessage({source:'ecMixer',type:'mixerStateChanged',state:mixerState},'*');}catch(_){}
}
function hydrateMixerState(){
 const paintChannel=(channel,state,id)=>{
  if(!channel)return;
  const pan=Math.max(-1,Math.min(1,Number(state.pan??0)));
  const ring=channel.querySelector('.logic-knob-ring'),label=channel.querySelector('.logic-knob-val');
  if(ring)ring.style.transform='rotate('+(pan*100*1.35)+'deg)';
  if(label)label.textContent=pan===0?'C':Math.round(Math.abs(pan*100))+(pan<0?'L':'R');
  const track=channel.querySelector('.fader-track'),cap=channel.querySelector('.fader-cap');
  if(track&&cap){const gain=Math.max(0,Math.min(1.5,Number(state.volume??(id==='master'?.85:1))));const height=track.getBoundingClientRect().height;cap.style.top=Math.max(0,Math.min(height-33,(1-gain/1.5)*(height-33)))+'px';}
 };
 Object.keys(mixerState.tracks||{}).forEach(id=>{
  const state=mixerState.tracks[id]||{},channel=document.querySelector('.channel[data-id="'+id+'"]');
  muteState[id]=!!state.muted;
  if(!channel)return;
  const set=(selector,active)=>channel.querySelector(selector)?.classList.toggle('effect-on',!!active);
  set('button[onclick*="toggleTrackEQ"]',state.eq);set('button[onclick*="toggleTrackCompressor"]',state.compressor);set('button[onclick*="toggleSend"]',Number(state.send)>0);
  channel.querySelector('#m-'+id)?.classList.toggle('m-on',!!state.muted||(!!mixerState.solo&&mixerState.solo!==id));
  channel.querySelector('#s-'+id)?.classList.toggle('s-on',mixerState.solo===id);
  channel.querySelector('.ms[onclick*="toggleInputMonitor"]')?.classList.toggle('i-on',!!state.monitor&&window.parent?.__ecAudioSettings?.monitor!==false);
  const group=state.group||'Stereo Out';channel.querySelectorAll('button[onclick*="cycleTrackGroup"]').forEach(b=>{b.dataset.group=group;b.textContent=group;});
  paintChannel(channel,state,id);
 });
 const aux=document.querySelector('.channel[data-id="aux"]'),masterChannel=document.querySelector('.channel[data-id="master"]');
 muteState.aux=!!mixerState.aux?.muted;
 if(aux){
  aux.querySelector('#m-aux')?.classList.toggle('m-on',!!mixerState.aux?.muted||(!!mixerState.solo&&mixerState.solo!=='aux'));
  aux.querySelector('#s-aux')?.classList.toggle('s-on',mixerState.solo==='aux');
  aux.querySelector('button[onclick*="toggleAuxReverb"]')?.classList.toggle('effect-on',!!mixerState.aux?.reverb);
  paintChannel(aux,mixerState.aux||{},'aux');
 }
 if(masterChannel){
  masterChannel.querySelector('#m-master')?.classList.toggle('m-on',!!mixerState.master?.muted);
  masterChannel.querySelector('button[onclick*="toggleMasterEQ"]')?.classList.toggle('effect-on',!!mixerState.master?.eq);
  masterChannel.querySelector('button[onclick*="toggleMasterLimiter"]')?.classList.toggle('effect-on',!!mixerState.master?.limiter);
  paintChannel(masterChannel,mixerState.master||{},'master');
 }
 soloTrackID=mixerState.solo||null;
 armedTrackID=String((window.__ecAudioProject||{}).recordArmedTrack||'1');
 document.querySelectorAll('[id^="r-"]').forEach(button=>button.classList.toggle('r-on',button.id==='r-'+armedTrackID));
 sendAudio('applyMixerState',{state:mixerState});
}
function persistMixerTracks(){
  try {
    const project=(window.__ecAudioProject || JSON.parse(localStorage.getItem('ecAudio29.project')||'{}'));
    project.trackSetup=project.trackSetup||{type:'audio',typeName:'Audio',count:1,format:'Mono'};
    project.trackSetup.count=tracks.length;
    project.trackCount=tracks.length;
    const previous=Array.isArray(project.tracks)?project.tracks:[];
    project.tracks=tracks.map(t=>({...previous.find(p=>String(p.id)===String(t.id)),id:String(t.id),name:t.name,typeName:previous.find(p=>String(p.id)===String(t.id))?.typeName||'Audio',icon:t.icon,color:t.color,input:t.input}));
    window.__ecAudioProject=project;
    try { localStorage.setItem('ecAudio29.project',JSON.stringify(project)); } catch(_) {}
    if(window.__ecAudioSend) window.__ecAudioSend('saveProject',{project});
    try{window.parent.postMessage({source:'ecMixer',type:'mixerStateChanged',state:mixerState},'*');}catch(_){}
  } catch(e) { console.warn('No se pudo guardar el número de pistas',e); }
}
function addTrack(){
  let n=tracks.length+1;
  let icons=['🎵','🎤','🎸','🥁','🎹','🎻','🎺','🎷','🎧','🎼'];
  let colors=['#00e5ff','#ff2d95','#ff9f0a','#ffe600','#39ff88','#a100ff'];
  tracks.push({id:String(n),name:'Audio '+n,icon:icons[n%icons.length],color:colors[n%colors.length],input:'Input '+n,fx:'Ecualizador',send:'Send 1'});
  sendAudio('createTrack',{trackID:String(n)});
  persistMixerTracks();
  renderMixer();hydrateMixerState();
  try{window.parent.postMessage({source:'ecMixer',type:'addTrack',track:{id:String(n),name:'Audio '+n,icon:icons[n%icons.length],color:colors[n%colors.length],input:'Input '+n}},'*');}catch(_){}
  document.getElementById('status').textContent='Pista Audio '+n+' añadida • '+tracks.length+' pistas de audio';
}
function resetMixer(){soloTrackID=null;Object.keys(muteState).forEach(k=>delete muteState[k]);mixerState={tracks:{},aux:{},master:{}};sendAudio('resetMixer');persistMixerState();document.getElementById('status').textContent='Mixer restablecido • Se conservaron las pistas del proyecto';renderMixer();hydrateMixerState();}
function showAll(btn){ setActive(btn); document.querySelectorAll('.channel').forEach(c=>c.style.display='flex'); document.querySelector('.add-btn').style.display='flex'; }
function showAudio(btn){ setActive(btn); document.querySelectorAll('.channel').forEach(c=>c.style.display=c.dataset.type==='audio'?'flex':'none'); document.querySelector('.add-btn').style.display='none'; }
function showAux(btn){ setActive(btn); document.querySelectorAll('.channel').forEach(c=>c.style.display=c.dataset.type==='aux'?'flex':'none'); document.querySelector('.add-btn').style.display='none'; }
function showMaster(btn){ setActive(btn); document.querySelectorAll('.channel').forEach(c=>c.style.display=c.dataset.type==='master'?'flex':'none'); document.querySelector('.add-btn').style.display='none'; }
function setActive(btn){ document.querySelectorAll('.mixer-toolbar button').forEach(b=>b.classList.remove('active')); btn.classList.add('active'); }
document.addEventListener('keydown',e=>{ if(e.code==='Space' && e.target.tagName!=='BUTTON'){ e.preventDefault(); togglePlay(); }});
renderMixer();
hydrateMixerState();


function syncProjectFromMain(project,focusBus){
  project=project||{};
  window.__ecAudioProject=project;
  const setup=project.trackSetup||{};
  const configs=Array.isArray(project.tracks)?project.tracks:[];
  const templateCounts={empty:1,audio:8,beats:10,electronic:12,rock:6,podcast:3};
  const count=Math.max(1,Math.min(64,Number(project.trackCount||configs.length||setup.count||templateCounts[project.template]||1)));
  const icons=['🎵','🎤','🎸','🥁','🎹','🎻','🎺','🎷'];
  const colors=['#00e5ff','#ff2d95','#ff9f0a','#ffe600','#39ff88','#a100ff'];
  const nextTracks=[];
  for(let i=1;i<=count;i++){
    const cfg=configs.find(t=>String(t.id||'')===String(i))||configs[i-1]||setup;
    const typeName=cfg.typeName||setup.typeName||'Audio';
    nextTracks.push({
      id:String(i),
      name:cfg.name||(typeName+' '+i),
      icon:cfg.icon||setup.icon||icons[(i-1)%icons.length],
      color:cfg.color||setup.color||colors[(i-1)%colors.length],
      input:cfg.input||setup.input||('Input '+i),
      fx:'Ecualizador',
      send:'Send 1'
    });
  }
  const structureChanged=nextTracks.length!==tracks.length||nextTracks.some((t,i)=>!tracks[i]||tracks[i].id!==t.id||tracks[i].name!==t.name||tracks[i].icon!==t.icon||tracks[i].color!==t.color||tracks[i].input!==t.input);
  if(structureChanged){
    tracks.splice(0,tracks.length,...nextTracks);
  }else{
    nextTracks.forEach((t,i)=>Object.assign(tracks[i],t));
  }
  const incoming=project.mixerState||{tracks:{},aux:{},master:{}};
  mixerState.tracks=mixerState.tracks||{};
  for(const id of Object.keys(mixerState.tracks)){
    if(!incoming.tracks?.[id])Object.keys(mixerState.tracks[id]).forEach(key=>delete mixerState.tracks[id][key]);
  }
  for(const [id,values] of Object.entries(incoming.tracks||{})){
    const target=mixerState.tracks[id]||(mixerState.tracks[id]={});
    Object.keys(target).forEach(key=>{if(!(key in values))delete target[key];});
    Object.assign(target,values);
  }
  mixerState.aux=mixerState.aux||{};
  Object.keys(mixerState.aux).forEach(key=>{if(!(key in (incoming.aux||{})))delete mixerState.aux[key];});
  Object.assign(mixerState.aux,incoming.aux||{});
  mixerState.master=mixerState.master||{};
  Object.keys(mixerState.master).forEach(key=>{if(!(key in (incoming.master||{})))delete mixerState.master[key];});
  Object.assign(mixerState.master,incoming.master||{});
  mixerState.solo=incoming.solo||null;
  soloTrackID=mixerState.solo||null;
  try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));}catch(_){}
  if(structureChanged)renderMixer();
  hydrateMixerState();
  const activeAutomation=new Set((project.automation?.tracks||[]).map(String));
  document.querySelectorAll('.channel').forEach(channel=>{
    const read=channel.querySelector('button[onclick*="toggleAutomationRead"]');
    if(read)read.classList.toggle('effect-on',activeAutomation.has(String(channel.dataset.id)));
  });
  const lcd=document.querySelector('.lcd-wrap .lcd');
  if(lcd){
    const values=lcd.querySelectorAll('div b');
    if(values[1])values[1].textContent=String(project.tempo||120);
    if(values[3])values[3].textContent=project.key||'Do may.';
  }
  if(focusBus==='aux'){const b=document.querySelector('.mixer-toolbar button[onclick^="showAux"]');if(b)showAux(b);}
  if(focusBus==='master'){const b=document.querySelector('.mixer-toolbar button[onclick^="showMaster"]');if(b)showMaster(b);}
}
window.addEventListener('message',event=>{
  if(event.source!==window.parent||!event.data||event.data.source!=='ecMain')return;
  if(event.data.type==='syncProject'){syncProjectFromMain(event.data.payload?.project,event.data.payload?.focusBus);return;}
  if(event.data.type==='transport'){
    const playing=!!event.data.payload?.playing;
    document.getElementById('btnPlay')?.classList.toggle('active-play',playing);
    const tempo=document.querySelector('.lcd-wrap .lcd div:nth-child(3) b');
    if(tempo)tempo.textContent=String(event.data.payload?.tempo||120);
    return;
  }
  if(event.data.type==='recording'){
    document.getElementById('btnRec')?.classList.toggle('active-rec',!!event.data.payload?.recording);
    return;
  }
  if(event.data.type==='selectTrack'){
    const id=String(event.data.payload?.trackID||'1');
    document.querySelectorAll('.channel').forEach(ch=>ch.classList.toggle('selected-channel',ch.dataset.id===id));
  }
  if(event.data.type==='addTrack'){addTrack();}
  if(event.data.type==='showAux'){const b=document.querySelector('.mixer-toolbar button[onclick^="showAux"]');if(b)showAux(b);}
  if(event.data.type==='showMaster'){const b=document.querySelector('.mixer-toolbar button[onclick^="showMaster"]');if(b)showMaster(b);}
  if(event.data.type==='showAll'){const b=document.querySelector('.mixer-toolbar button[onclick^="showAll"]');if(b)showAll(b);}
  if(event.data.type==='showAudio'){const b=document.querySelector('.mixer-toolbar button[onclick^="showAudio"]');if(b)showAudio(b);}
});
