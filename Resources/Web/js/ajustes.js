
let buffers=[32,64,128,256,512,1024,2048,4096];
let currentBufferIdx=2;
let audioCtx=null;
function toggleSwitch(id){ document.getElementById(id).classList.toggle('on'); markChanged(); }
function setTab(el,tab){ document.querySelectorAll('.tab').forEach(t=>t.classList.remove('active')); el.classList.add('active'); }
function setSide(el){ document.querySelectorAll('.side-item').forEach(t=>t.classList.remove('active')); el.classList.add('active'); }
function changeBuffer(idx){
  currentBufferIdx=parseInt(idx);
  let buf=buffers[currentBufferIdx];
  let sr=parseInt(document.getElementById('sampleRate').value);
  document.getElementById('bufferVal').textContent=buf;
  document.getElementById('bufferSelect').value=idx;
  document.getElementById('footerBuffer').textContent=buf+' muestras';
  document.querySelectorAll('.preset').forEach(p=>p.classList.remove('active'));
  updateLatency();
  markChanged();
}
function changeBufferSelect(val){ document.getElementById('bufferSlider').value=val; changeBuffer(val); }
function setBufferPreset(idx,btn){ document.getElementById('bufferSlider').value=idx; document.querySelectorAll('.preset').forEach(p=>p.classList.remove('active')); if(btn) btn.classList.add('active'); changeBuffer(idx); }
function updateLatency(){
  let buf=buffers[currentBufferIdx];
  let sr=parseInt(document.getElementById('sampleRate').value);
  let ms=(buf/sr*1000);
  let total=(ms*2).toFixed(1);
  document.getElementById('latIn').textContent=ms.toFixed(1)+' ms';
  document.getElementById('latOut').textContent=ms.toFixed(1)+' ms';
  document.getElementById('latTotal').textContent=total+' ms';
  document.getElementById('latDetail').textContent=ms.toFixed(1)+' ms entrada + '+ms.toFixed(1)+' ms salida';
  document.getElementById('sideLatency').textContent=total+' ms';
  document.getElementById('srVal').textContent=(sr/1000).toFixed(1)+' kHz';
  document.getElementById('footerSR').textContent=(sr/1000).toFixed(1)+' kHz';
  let cpu = Math.max(4, Math.min(85, Math.round(90 - (buf/32)*2 + (sr/44100)*8)));
  if(buf<=64) cpu=Math.min(85,cpu+25); if(buf>=1024) cpu=Math.max(5,cpu-18);
  document.getElementById('cpuVal').textContent=cpu+'%';
  document.getElementById('cpuBar').style.width=cpu+'%';
  document.getElementById('cpuBarLabel').textContent=cpu+'%';
  let box=document.getElementById('cpuBox'); box.className='lat-box '+(cpu<35?'good':cpu<65?'warn':'bad');
  let tip='';
  if(buf<=32) tip='32 es ultra baja latencia, solo si tienes una interfaz muy buena y pocos plugins, si no te va a dar cortes.';
  else if(buf<=64) tip='64 es ideal para grabar con monitoreo en tiempo real, sin sentir retraso.';
  else if(buf<=128) tip='128 es perfecto para grabar voz y guitarra sin sentir retraso y sin cortes.';
  else if(buf<=256) tip='256 es bueno para mezclar con varios plugins, un poco de latencia pero estable.';
  else if(buf<=512) tip='512 es para mezclas medianas, ya se siente un poco de retraso al grabar.';
  else tip='1024 o más es solo para mezclar proyectos pesados, no lo uses para grabar porque vas a sentir mucho retraso.';
  document.getElementById('bufferTip').textContent=tip;
  // Color latencia
  let latEl=document.getElementById('latTotal');
  latEl.style.color = total<10 ? '#39ff88' : total<20 ? '#ffe600' : '#ff2d95';
}
function updateInfo(){
  let out=document.getElementById('outputDevice').value;
  document.getElementById('footerDevice').textContent=out;
  markChanged();
}
function markChanged(){ document.getElementById('saveMsg').textContent='● Cambios sin guardar'; document.getElementById('saveMsg').style.color='#ffe600'; }
function saveSettings(){
  let buf=buffers[currentBufferIdx];
  document.getElementById('saveMsg').textContent='✓ Guardado • Búfer '+buf+' muestras • '+document.getElementById('sampleRate').value+' Hz';
  document.getElementById('saveMsg').style.color='#39ff88';
  setTimeout(()=>{ document.getElementById('saveMsg').textContent='Sin cambios pendientes'; document.getElementById('saveMsg').style.color='#888'; },3000);
}
function resetDefaults(){
  document.getElementById('bufferSlider').value=2; document.getElementById('sampleRate').value='44100'; document.getElementById('outputDevice').selectedIndex=0; document.getElementById('inputDevice').selectedIndex=0;
  changeBuffer(2); saveSettings();
}
function testAudio(){
  if(!audioCtx) audioCtx=new (window.AudioContext||window.webkitAudioContext)();
  if(audioCtx.state==='suspended') audioCtx.resume();
  let t=audioCtx.currentTime;
  [0,0.5,1,1.5].forEach((delay,i)=>{
    let o=audioCtx.createOscillator(), g=audioCtx.createGain();
    o.frequency.value = i%2===0 ? 440 : 880;
    g.gain.setValueAtTime(0.0001,t+delay); g.gain.linearRampToValueAtTime(0.3,t+delay+0.05); g.gain.exponentialRampToValueAtTime(0.001,t+delay+0.4);
    o.connect(g); g.connect(audioCtx.destination); o.start(t+delay); o.stop(t+delay+0.45);
  });
  // Animar medidores
  let i=0; let int=setInterval(()=>{ i++; document.getElementById('meterL').style.width=(Math.random()*70+20)+'%'; document.getElementById('meterR').style.width=(Math.random()*70+20)+'%'; if(i>12){ clearInterval(int); document.getElementById('meterL').style.width='30%'; document.getElementById('meterR').style.width='30%'; } },100);
  document.getElementById('saveMsg').textContent='♪ Sonido de prueba reproduciéndose...';
}
updateLatency();

