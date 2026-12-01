let playing=false, rec=false, timer=null, pos=0;
const trackState = { volume: 1, pan: 0, muted: false };
function sendAudio(action,payload={}) { if(window.__ecAudioSend) window.__ecAudioSend(action,payload); }
function togglePlay(){
  playing=!playing;
  document.getElementById('btnPlay')?.classList.toggle('active-play',playing);
  if(playing){
    sendAudio('play');
    timer=setInterval(()=>{ pos+=3; if(pos>900) pos=0; const head=document.getElementById('playhead'); if(head) head.style.left=pos+'px'; const bar=document.getElementById('lcdBar'); if(bar) bar.textContent='00'+(Math.floor(pos/80)+1)+' 1 1'; },60);
  } else { clearInterval(timer); sendAudio('stop'); }
}
function stop(){ playing=false; clearInterval(timer); sendAudio('stop'); document.getElementById('btnPlay')?.classList.remove('active-play'); pos=0; const h=document.getElementById('playhead'); if(h) h.style.left='0px'; const b=document.getElementById('lcdBar'); if(b) b.textContent='001 1 1'; }
function toStart(){ stop(); }
function back(){ pos=Math.max(0,pos-80); const h=document.getElementById('playhead'); if(h) h.style.left=pos+'px'; }
function toggleRec(){
  rec=!rec;
  document.getElementById('btnRec')?.classList.toggle('active-rec',rec);
  sendAudio(rec?'startRecording':'stopRecording',{trackID:'1'});
}
function toggleMS(id){
  const el=document.getElementById(id); if(!el) return;
  el.classList.toggle('m-on');
  const muted=el.classList.contains('m-on');
  if(id==='m1') { trackState.muted=muted; sendAudio('trackMute',{trackID:'1',muted}); }
}
function importAudioFile(){ sendAudio('importAudio'); }
window.ecAudioFileImported = ({name}) => {
  const title=document.getElementById('projectTitle'); if(title) title.textContent=(name||'Audio importado')+' — EC Audio 29';
  const sub=document.querySelector('.th-sub'); if(sub) sub.textContent='Audio importado • '+(name||'archivo');
  const lane=document.getElementById('lane');
  if(lane){ lane.querySelector('.audio-region')?.remove(); const region=document.createElement('div'); region.className='audio-region'; region.textContent=name||'Audio'; Object.assign(region.style,{position:'absolute',left:'0',top:'8px',height:'52px',width:'320px',background:'linear-gradient(90deg,#075d69,#0aa6b5)',border:'1px solid #27eaff',borderRadius:'5px',padding:'8px',color:'#fff',overflow:'hidden'}); lane.appendChild(region); }
};
window.ecAudioRecordingFinished = ({name}) => { rec=false; document.getElementById('btnRec')?.classList.remove('active-rec'); window.ecAudioFileImported({name}); };
window.ecAudioError = ({message}) => { alert('EC Audio 29: '+message); rec=false; document.getElementById('btnRec')?.classList.remove('active-rec'); };
function makeLogicKnob(id,valId,isPan,trackID){
  const el=document.getElementById(id); if(!el) return;
  let val=0,dragging=false,startY=0,startVal=0;
  el.addEventListener('mousedown',e=>{dragging=true;startY=e.clientY;startVal=val;e.preventDefault();});
  window.addEventListener('mousemove',e=>{
    if(!dragging)return;
    val=Math.max(-100,Math.min(100,startVal+(startY-e.clientY)*0.8));
    el.style.transform='rotate('+(val*1.35)+'deg)';
    const label=document.getElementById(valId); if(!label)return;
    if(isPan){ label.textContent=val===0?'C':(val<0?Math.round(-val)+'L':Math.round(val)+'R'); sendAudio('trackPan',{trackID,value:val/100}); }
    else { const db=(val/100*6).toFixed(1); label.textContent=db+' dB'; trackState.volume=Math.pow(10,db/20); sendAudio('trackVolume',{trackID,value:trackState.volume}); }
  });
  window.addEventListener('mouseup',()=>dragging=false);
  el.addEventListener('dblclick',()=>{val=0;el.style.transform='rotate(0deg)';const label=document.getElementById(valId);if(label)label.textContent=isPan?'C':'0.0 dB';sendAudio(isPan?'trackPan':'trackVolume',{trackID,value:isPan?0:1});});
}
function makeFader(capId,trackId,channelID){
  const cap=document.getElementById(capId),track=document.getElementById(trackId);if(!cap||!track)return;
  let drag=false;
  cap.addEventListener('mousedown',e=>{drag=true;e.preventDefault();});
  window.addEventListener('mousemove',e=>{if(!drag)return;const r=track.getBoundingClientRect();const y=Math.max(0,Math.min(r.height-33,e.clientY-r.top));cap.style.top=y+'px';const gain=1.5*(1-y/(r.height-33));sendAudio(channelID==='master'?'masterVolume':'trackVolume',{trackID:channelID,value:gain});});
  window.addEventListener('mouseup',()=>drag=false);
}
makeLogicKnob('pan1','pan1Val',true,'1');
makeLogicKnob('pan2','pan2Val',true,'1');
makeLogicKnob('thVol','thVolVal',false,'1');
makeLogicKnob('thPan','thPanVal',true,'1');
makeFader('fCap1','fTrack1','1');makeFader('fCap2','fTrack2','master');
document.addEventListener('keydown',e=>{if(e.code==='Space'&&!['BUTTON','INPUT','TEXTAREA'].includes(e.target.tagName)){e.preventDefault();togglePlay();}});
(function hydrateProject(){
  try{const project=window.__ecAudioProject||JSON.parse(localStorage.getItem('ecAudio29.project')||'{}');if(project.name){const t=document.getElementById('projectTitle');if(t)t.textContent=project.name+' — EC Audio 29';}if(project.tempo){const t=document.getElementById('tempoValue');if(t)t.textContent=String(project.tempo).replace(/[^0-9]/g,'');}const setup=project.trackSetup;if(setup){const name=(setup.typeName||'Audio')+' 1';const n=document.querySelector('.th-name');if(n)n.textContent=name;const s=document.querySelector('.th-sub');if(s)s.textContent=(setup.typeName||'Audio')+' • '+(setup.input||'Input 1')+' • '+(setup.format||'Mono');}}catch(e){console.warn(e);}
})();
