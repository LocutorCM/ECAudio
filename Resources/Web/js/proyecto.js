
let selectedType='empty';
let selectedName='Proyecto Vacío';
function showTab(name,el){
  document.querySelectorAll('.tab').forEach(t=>t.classList.remove('active')); el.classList.add('active');
  document.getElementById('contentNuevo').style.display = name==='nuevo' || name==='plantillas' ? 'block' : 'none';
  document.getElementById('contentRecientes').style.display = name==='recientes' ? 'block' : 'none';
  document.getElementById('contentAbrir').style.display = name==='abrir' ? 'block' : 'none';
  if(name==='plantillas'){ document.getElementById('contentNuevo').style.display='block'; }
  if(name==='abrir'){ document.getElementById('detailTitle').textContent='Abrir Proyecto'; document.getElementById('detailDesc').textContent='Selecciona un proyecto existente en tu Mac o iCloud Drive para continuar donde lo dejaste.'; document.getElementById('detailIcon').textContent='📂'; }
}
function setSide(el,type){
  document.querySelectorAll('.side-item').forEach(i=>i.classList.remove('active')); el.classList.add('active');
  if(type==='recientes'){ showTab('recientes',document.getElementById('tabRecientes')); }
  if(type==='empty'){ showTab('nuevo',document.getElementById('tabNuevo')); }
  if(type==='audio'){ selectCard(document.querySelectorAll('.card')[1],'audio','Grabación de Audio','8 pistas de audio listas para grabar banda completa.','🎤','linear-gradient(180deg,#3d0f3d,#220822)'); showTab('nuevo',document.getElementById('tabNuevo')); }
  if(type==='beats'){ selectCard(document.querySelectorAll('.card')[2],'beats','Beats / Hip-Hop','Drums, bajo 808, pads y 4 pistas de voz. Tempo 140 BPM.','🥁','linear-gradient(180deg,#3d2a00,#1a1200)'); showTab('nuevo',document.getElementById('tabNuevo')); }
}
function selectCard(el,type,title,desc,icon,bg){
  document.querySelectorAll('.card').forEach(c=>c.classList.remove('selected')); el.classList.add('selected');
  selectedType=type; selectedName=title;
  document.getElementById('detailTitle').textContent=title;
  document.getElementById('detailDesc').textContent=desc;
  document.getElementById('detailIcon').textContent=icon;
  document.getElementById('detailIcon').style.background=bg;
  let tracksMap={empty:'1 pista',audio:'8 pistas',beats:'10 pistas',electronic:'12 pistas',rock:'6 pistas',podcast:'3 pistas'};
  document.getElementById('detailTracks').textContent=tracksMap[type]||'1 pista';
  document.getElementById('projectName').value=title+' 1';
}
function selectRecent(el,name,meta){
  document.querySelectorAll('.recent-item').forEach(i=>i.classList.remove('selected')); el.classList.add('selected');
  selectedName=name;
  document.getElementById('detailTitle').textContent=name;
  document.getElementById('detailDesc').textContent=meta+' • Haz clic en Abrir para continuar este proyecto.';
  document.getElementById('detailIcon').textContent='📂';
  document.getElementById('projectName').value=name;
  document.getElementById('btnCreateFooter').textContent='Abrir';
}
function filterCards(q){
  q=q.toLowerCase();
  document.querySelectorAll('.card').forEach(c=>{ c.style.display = c.textContent.toLowerCase().includes(q) ? 'block' : 'none'; });
}
function clearRecents(){ document.querySelector('.recent').innerHTML='<div style="padding:20px;text-align:center;color:#888">Sin proyectos recientes</div>'; }
function closeWindow(){ if(confirm('¿Cerrar EC Audio 29 sin crear proyecto?')){ document.querySelector('.window').innerHTML='<div style="flex:1;display:flex;align-items:center;justify-content:center;flex-direction:column;gap:12px"><div style="font-size:50px">👋</div><h2>EC Audio 29 cerrado</h2><p style="color:#aaa">Vuelve a abrir la app para crear un proyecto.</p><button class="btn-create" onclick="location.reload()">Volver a abrir</button></div>'; } }
function createProject(){
  const name=(document.getElementById('projectName').value || 'Mi Canción 1').trim();
  const tempo=document.getElementById('tempoSel').value;
  const project={name, template:selectedType, templateName:selectedName, tempo, sampleRate:44100, buffer:128, createdAt:new Date().toISOString()};
  window.__ecAudioProject=project;
  try { localStorage.setItem('ecAudio29.project', JSON.stringify(project)); } catch(e) { console.warn('El proyecto se conservará en la sesión nativa',e); }
  if (window.__ecAudioSend) window.__ecAudioSend('showTrackType',{project});
  else location.href='tipo-pista.html';
}
