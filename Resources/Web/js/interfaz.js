
let playing=false, rec=false, timer=null, pos=0, step=0;
let audioCtx=null, master=null, panNode1=null, panNode2=null;
function initAudio(){ if(!audioCtx){ audioCtx=new (window.AudioContext||window.webkitAudioContext)(); master=audioCtx.createGain(); master.gain.value=0.8; panNode1=audioCtx.createStereoPanner(); panNode2=audioCtx.createStereoPanner(); panNode1.connect(master); panNode2.connect(master); master.connect(audioCtx.destination);} if(audioCtx.state==='suspended') audioCtx.resume(); }
function kick(panNode){ initAudio(); let o=audioCtx.createOscillator(), g=audioCtx.createGain(); o.frequency.setValueAtTime(140,audioCtx.currentTime); o.frequency.exponentialRampToValueAtTime(40,audioCtx.currentTime+0.25); g.gain.setValueAtTime(0.5,audioCtx.currentTime); g.gain.exponentialRampToValueAtTime(0.001,audioCtx.currentTime+0.25); o.connect(g); g.connect(panNode||master); o.start(); o.stop(audioCtx.currentTime+0.25); }
function hihat(panNode){ initAudio(); let len=audioCtx.sampleRate*0.05, buf=audioCtx.createBuffer(1,len,audioCtx.sampleRate), d=buf.getChannelData(0); for(let i=0;i<len;i++) d[i]=Math.random()*2-1; let s=audioCtx.createBufferSource(); s.buffer=buf; let f=audioCtx.createBiquadFilter(); f.type='highpass'; f.frequency.value=7000; let g=audioCtx.createGain(); g.gain.setValueAtTime(0.12,audioCtx.currentTime); g.gain.exponentialRampToValueAtTime(0.01,audioCtx.currentTime+0.05); s.connect(f); f.connect(g); g.connect(panNode||master); s.start(); }
function togglePlay(){ initAudio(); playing=!playing; document.getElementById('btnPlay').classList.toggle('active-play',playing); if(playing){ timer=setInterval(()=>{ step++; pos+=3; if(pos>900) pos=0; document.getElementById('playhead').style.left=pos+'px'; let bar=Math.floor(pos/80)+1; document.getElementById('lcdBar').textContent='00'+bar+' 1 1'; if(step%8===0) kick(panNode1); if(step%4===0) hihat(panNode1); document.getElementById('vu1').style.height=(Math.random()*60+30)+'%'; document.getElementById('vu2').style.height=(Math.random()*60+30)+'%'; },60);} else { clearInterval(timer); document.getElementById('vu1').style.height='6%'; document.getElementById('vu2').style.height='6%'; } }
function stop(){ playing=false; clearInterval(timer); document.getElementById('btnPlay').classList.remove('active-play'); pos=0; document.getElementById('playhead').style.left=pos+'px'; document.getElementById('lcdBar').textContent='001 1 1'; }
function toStart(){ stop(); }
function back(){ pos=Math.max(0,pos-80); document.getElementById('playhead').style.left=pos+'px'; }
function toggleRec(){ rec=!rec; document.getElementById('btnRec').classList.toggle('active-rec',rec); }
function toggleMS(id){ document.getElementById(id).classList.toggle('m-on'); document.getElementById(id).classList.toggle('s-on'); }
// ===== RUEDAS LOGIC PRO - TODAS FUNCIONAN =====
function makeLogicKnob(id,valId,isPan,panNode){
  let el=document.getElementById(id), val=0, dragging=false, startY=0, startVal=0;
  el.addEventListener('mousedown',e=>{dragging=true; startY=e.clientY; startVal=val;});
  window.addEventListener('mousemove',e=>{
    if(!dragging) return;
    val=Math.max(-100,Math.min(100,startVal+(startY-e.clientY)*0.8));
    el.style.transform=`rotate(${val*1.35}deg)`;
    if(isPan){
      let txt = val===0 ? 'C' : (val<0 ? Math.round(Math.abs(val))+'L' : Math.round(val)+'R');
      document.getElementById(valId).textContent=txt;
      document.getElementById(valId).style.color = val===0 ? '#fff' : (val<0 ? '#00e5ff' : '#ff2d95');
      const targetPan = id==='pan1' || id==='thPan' ? panNode1 : (id==='pan2' ? panNode2 : panNode); if(targetPan && audioCtx) targetPan.pan.value = val/100;
    } else {
      let db = (val/100*6).toFixed(1);
      document.getElementById(valId).textContent=db+' dB';
    }
  });
  window.addEventListener('mouseup',()=>dragging=false);
  el.addEventListener('dblclick',()=>{
    val=0; el.style.transform=`rotate(0deg)`;
    document.getElementById(valId).textContent = isPan ? 'C' : '0.0 dB';
    document.getElementById(valId).style.color='#fff';
    const targetPan = id==='pan1' || id==='thPan' ? panNode1 : (id==='pan2' ? panNode2 : panNode); if(targetPan && audioCtx) targetPan.pan.value=0;
  });
}
makeLogicKnob('pan1','pan1Val',true,panNode1);
makeLogicKnob('pan2','pan2Val',true,panNode2);
makeLogicKnob('thVol','thVolVal',false,null);
makeLogicKnob('thPan','thPanVal',true,panNode1);
function makeFader(capId,trackId){ let cap=document.getElementById(capId), track=document.getElementById(trackId), drag=false; cap.addEventListener('mousedown',()=>drag=true); window.addEventListener('mousemove',e=>{ if(!drag) return; let r=track.getBoundingClientRect(); let y=Math.max(0,Math.min(r.height-33,e.clientY-r.top)); cap.style.top=y+'px'; if(master) master.gain.value=1-(y/(r.height-33)); }); window.addEventListener('mouseup',()=>drag=false); }
makeFader('fCap1','fTrack1'); makeFader('fCap2','fTrack2');
let mk=document.getElementById('masterKnob'), ms=document.getElementById('masterSlider'), mdrag=false; mk.addEventListener('mousedown',()=>mdrag=true); window.addEventListener('mousemove',e=>{ if(!mdrag) return; let r=ms.getBoundingClientRect(); let x=Math.max(0,Math.min(r.width-18,e.clientX-r.left)); mk.style.left=x+'px'; if(master) master.gain.value=x/(r.width-18); }); window.addEventListener('mouseup',()=>mdrag=false);
document.addEventListener('keydown',e=>{ if(e.code==='Space' && e.target.tagName!=='BUTTON'){ e.preventDefault(); togglePlay(); }});


// Recuperar el proyecto elegido y reflejarlo en la superficie principal.
(function hydrateProject(){
  try {
    const project=(window.__ecAudioProject || JSON.parse(localStorage.getItem('ecAudio29.project')||'{}'));
    if(project.name) document.getElementById('projectTitle').textContent=project.name+' — EC Audio 29';
    if(project.tempo) document.getElementById('tempoValue').textContent=String(project.tempo).replace(/[^0-9]/g,'');
    const setup=project.trackSetup;
    if(setup){
      const trackName=(setup.typeName||'Audio')+' 1';
      document.querySelector('.th-name').textContent=trackName;
      document.querySelector('.th-sub').textContent=(setup.typeName||'Audio')+' • '+(setup.input||'Input 1')+' • '+(setup.format||'Mono');
      const inspector=document.querySelector('.ins-title:nth-of-type(2)');
      if(inspector) inspector.textContent='Pista: '+trackName;
    }
  } catch(e) { console.warn('No se pudo recuperar el proyecto',e); }
})();
