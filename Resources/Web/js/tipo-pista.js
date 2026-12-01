
let currentType='audio';
let currentFormat='mono';
function selectType(type,el){
  currentType=type;
  document.querySelectorAll('.type').forEach(t=>t.classList.remove('selected')); el.classList.add('selected');
  document.getElementById('detailAudio').style.display = type==='audio' ? 'block' : 'none';
  document.getElementById('detailSoftware').style.display = type==='software' ? 'block' : 'none';
  document.getElementById('detailDrummer').style.display = type==='drummer' ? 'block' : 'none';
  document.getElementById('detailExternal').style.display = type==='external' ? 'block' : 'none';
  updatePreview();
}
function setFormat(fmt,el){
  currentFormat=fmt;
  document.querySelectorAll('.radio').forEach(r=>r.classList.remove('active')); el.classList.add('active');
  updatePreview();
}
function updatePreview(){
  let icon=document.getElementById('iconSel').value;
  let input=document.getElementById('inputSel').value;
  let output=document.getElementById('outputSel').value;
  let num=document.getElementById('numTracks').value;
  let fmt = currentFormat==='mono' ? 'Mono' : 'Estéreo';
  let typeName = currentType==='audio' ? 'Audio' : currentType==='software' ? 'Instrumento' : currentType==='drummer' ? 'Drummer' : 'MIDI externo';
  if(currentType==='audio'){
    document.getElementById('previewIcon').textContent=icon;
    document.getElementById('previewTitle').textContent='Audio 9 - '+document.getElementById('iconSel').selectedOptions[0].text.replace(/^[^\s]+\s/,'');
    document.getElementById('previewSub').textContent=input+' • '+fmt+' • '+output;
  }
  document.getElementById('footerInfo').textContent=num+' pista'+(num>1?'s':'')+' de '+typeName+' • '+fmt;
}
function updateSoftware(val){ document.getElementById('footerInfo').textContent='1 pista de Instrumento • '+val; }
function testInput(){
  let meter=document.getElementById('previewMeter');
  let i=0; let int=setInterval(()=>{ i++; meter.style.width=(Math.random()*70+20)+'%'; if(i>12){ clearInterval(int); meter.style.width='0%'; } },100);
  // Sonido de prueba mic
  try{
    let ctx=new (window.AudioContext||window.webkitAudioContext)();
    let o=ctx.createOscillator(), g=ctx.createGain();
    o.frequency.value=440; g.gain.setValueAtTime(0.2,ctx.currentTime); g.gain.exponentialRampToValueAtTime(0.001,ctx.currentTime+0.4);
    o.connect(g); g.connect(ctx.destination); o.start(); o.stop(ctx.currentTime+0.45);
  }catch(e){}
}
function closeWindow(){ if(confirm('¿Cancelar la creación de la pista?')){ document.querySelector('.window').innerHTML='<div style="flex:1;display:flex;align-items:center;justify-content:center;flex-direction:column;gap:12px"><div style="font-size:50px">👋</div><h2>Sin pista nueva</h2><p style="color:#aaa">Vuelve a pulsar + para crear otra.</p><button class="btn-create" onclick="location.reload()">Volver</button></div>'; } }
function createTrack(){
  const num=Math.max(1,Math.min(64,parseInt(document.getElementById('numTracks').value,10)||1));
  const icon=document.getElementById('iconSel')?.value || '🎵';
  const input=document.getElementById('inputSel')?.value || 'Input 1';
  const fmt=currentFormat==='mono'?'Mono':'Estéreo';
  const typeName=currentType==='audio'?'Audio':currentType==='software'?'Instrumento de software':currentType==='drummer'?'Drummer':'MIDI externo';
  const track={type:currentType, typeName, count:num, format:fmt, icon, input,
    output:document.getElementById('outputSel')?.value || 'Salida estéreo',
    monitor:!!document.getElementById('chkMonitor')?.checked,
    record:!!document.getElementById('chkRec')?.checked};
  try {
    const project=window.__ecAudioProject || JSON.parse(localStorage.getItem('ecAudio29.project')||'{}');
    project.trackSetup=track;
    project.trackCount=num;
    window.__ecAudioProject=project;
    try { localStorage.setItem('ecAudio29.project',JSON.stringify(project)); } catch(_) {}
    if(window.__ecAudioSend) window.__ecAudioSend('saveProject',{project});
  } catch(e) { console.warn('No se pudo guardar la configuración de pista',e); }
  if(window.__ecAudioSend) window.__ecAudioSend('showInterface',{project:window.__ecAudioProject});
  else location.href='interfaz.html';
}

updatePreview();

