import AppKit
import WebKit
import AVFoundation
import AudioToolbox
import UniformTypeIdentifiers

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var currentScreen = "logo"
    private let audioEngine = ECAudioEngine()
    private var pluginEditorWindows: [String: NSWindow] = [:]
    private var webDirectory: URL {
        Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.userContentController.add(self, name: "ecAudio")

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        audioEngine.onRecordingLevel = { [weak self] level in
            DispatchQueue.main.async {
                self?.webView.evaluateJavaScript("window.ecAudioRecordingLevel && window.ecAudioRecordingLevel(\(level))", completionHandler: nil)
            }
        }
        audioEngine.onOutputLevel = { [weak self] left, right in
            DispatchQueue.main.async {
                self?.sendToWeb("window.ecAudioOutputLevel", values: ["left": String(left), "right": String(right)])
            }
        }
        audioEngine.onTrackLevel = { [weak self] trackID, level in
            DispatchQueue.main.async {
                self?.sendToWeb("window.ecAudioTrackLevel", values: ["trackID": trackID, "level": String(level)])
            }
        }
        audioEngine.onRecordingFinished = { [weak self] path, name, trackID, duration, startSeconds, regionID in
            guard let self else { return }
            var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
            var files = project["audioFiles"] as? [String: String] ?? [:]
            files[trackID] = path
            project["audioFiles"] = files
            var offsets = project["audioOffsets"] as? [String: Double] ?? [:]
            offsets[trackID] = startSeconds
            project["audioOffsets"] = offsets
            let region: [String: Any] = ["id": regionID, "name": name, "duration": duration, "startSeconds": startSeconds, "sourceStartSeconds": 0, "path": path]
            var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
            regions[trackID, default: []].append(region)
            project["audioRegions"] = regions
            var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]
            metadata[trackID] = region
            project["audioMeta"] = metadata
            project["modifiedAt"] = ISO8601DateFormatter().string(from: Date())
            UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
            DispatchQueue.main.async {
                self.sendToWeb("window.ecAudioRecordingFinished", values: ["path": path, "name": name, "trackID": trackID, "duration": String(duration), "startSeconds": String(startSeconds), "regionID": regionID, "sourceStartSeconds": "0"])
            }
        }

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "EC Audio 29"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 1024, height: 680)
        window.center()
        window.contentView = webView

        // Mantener visibles los controles estándar de macOS: cerrar, minimizar y ampliar.
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = false
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        restoreAudioFiles()
        showScreen("logo")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.currentScreen == "logo" else { return }
            self.showScreen("project")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func showScreen(_ screen: String) {
        currentScreen = screen
        let files = ["logo":"logo.html","project":"proyecto.html","trackType":"tipo-pista.html","interface":"interfaz.html","mixer":"mixer.html","settings":"ajustes.html"]
        guard let file = files[screen] else { return }
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(source: bridgeScript(for: screen), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        webView.loadFileURL(webDirectory.appendingPathComponent(file), allowingReadAccessTo: webDirectory)
    }

    private func bridgeScript(for screen: String) -> String {
        let savedProject = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        let savedSettings = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
        let projectData = (try? JSONSerialization.data(withJSONObject: savedProject, options: [.sortedKeys])) ?? Data("{}".utf8)
        let settingsData = (try? JSONSerialization.data(withJSONObject: savedSettings, options: [.sortedKeys])) ?? Data("{}".utf8)
        let projectJSON = String(data: projectData, encoding: .utf8) ?? "{}"
        let settingsJSON = String(data: settingsData, encoding: .utf8) ?? "{}"
        let common = """
        (() => {
          const send = (action, payload = {}) => {
            try { window.webkit.messageHandlers.ecAudio.postMessage({action, payload}); } catch (_) {}
          };
          window.__ecAudioSend = send;
          window.__ecAudioProject = \(projectJSON);
          window.__ecAudioSettings = \(settingsJSON);
          try {
            localStorage.setItem('ecAudio29.project', JSON.stringify(window.__ecAudioProject));
            localStorage.setItem('ecAudio29.settings', JSON.stringify(window.__ecAudioSettings));
            if(window.__ecAudioProject?.name)localStorage.setItem('ecAudio29.recentProject',JSON.stringify(window.__ecAudioProject));
          } catch (_) {}
          if(window.ecReloadSettings)window.ecReloadSettings();
          document.addEventListener('keydown', (event) => {
            if (event.key && event.key.toLowerCase() === 'x' && !['INPUT','TEXTAREA','SELECT'].includes((document.activeElement && document.activeElement.tagName) || '')) {
              event.preventDefault(); event.stopImmediatePropagation(); send('toggleMixer');
            }
            if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') {
              event.preventDefault(); send('saveProjectFile');
            }
            if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'o') {
              event.preventDefault(); send('openProjectFile');
            }
            if (event.key === 'Escape' && \(screen == "settings" ? "true" : "false")) { event.preventDefault(); send('showInterface'); }
          }, true);
        """
        let pageSpecific: String
        switch screen {
        case "project":
            pageSpecific = """
              window.crear = function() {
                const name=(document.getElementById('nombre')?.value||'Mi proyecto').trim();
                const templateName=(typeof elegido!=='undefined'?elegido:'Proyecto Vacío');
                const template=({'Hip Hop Trap':'beats','Pop':'pop','R&B Soul':'rnb','Electrónica':'electronic','Podcast':'podcast','Rock':'rock','Reguetón':'reggaeton','Lo-Fi':'lofi'}[templateName]||'empty');
                const templateCounts={empty:1,beats:10,pop:6,rnb:6,electronic:12,podcast:3,rock:6,reggaeton:8,lofi:4};
                const project={
                  name,templateName,template,
                  tempo:Math.max(40,Math.min(300,Number(document.getElementById('bpm')?.value||120))),
                  key:document.getElementById('tono')?.value||'Do mayor',
                  timeSignature:{beats:4,unit:4},
                  trackCount:templateCounts[template]||1,
                  tracks:[],
                  createdAt:new Date().toISOString(),
                  modifiedAt:new Date().toISOString()
                };
                window.__ecAudioProject=project;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));localStorage.setItem('ecAudio29.recentProject',JSON.stringify(project));}catch(_){}
                window.__ecAudioSend('saveProject',{project});
                window.__ecAudioSend('showTrackType',{project});
              };
              window.closeWindow=function(){window.__ecAudioSend('showProject');};
            """
        case "trackType":
            pageSpecific = """
              window.crear = function() {
                const selected=document.querySelector('.card.sel');
                const typeName=selected?.querySelector('b')?.textContent?.trim()||'Audio';
                const project=window.__ecAudioProject||{};
                const checks=Array.from(document.querySelectorAll('.opt input[type=checkbox]'));
                const selects=Array.from(document.querySelectorAll('.opt select'));
                const setup={
                  typeName,
                  type:({'Audio':'audio','Instrumento Software':'software','Drummer':'drummer','Guitarra':'guitar','Bajo':'bass','Voz':'voice','Teclado':'keyboard','Auxiliar':'aux','Master':'master'}[typeName]||'audio'),
                  count:1,
                  format:'Mono',
                  icon:selected?.querySelector('.icon')?.textContent?.trim()||'🎵',
                  input:selects[0]?.value||'Input 1',
                  output:selects[1]?.value||'Stereo Out',
                  monitor:!!checks[0]?.checked,
                  record:!!checks[1]?.checked,
                  color:document.getElementById('colorPick')?.value||'#00e5ff',
                  name:(document.getElementById('nombre')?.value||typeName+' 1').trim()
                };
                if(typeName==='Auxiliar'||typeName==='Master'){
                  project.focusBus=typeName==='Auxiliar'?'aux':'master';
                  window.__ecAudioProject=project;
                  try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));}catch(_){}
                  window.__ecAudioSend('saveProject',{project});
                  window.__ecAudioSend('showInterface',{project});
                  return;
                }
                const existing=Array.isArray(project.tracks)?project.tracks.slice():[];
                const templateCounts={empty:1,beats:10,pop:6,rnb:6,electronic:12,podcast:3,rock:6,reggaeton:8,lofi:4};
                const targetCount=Math.max(1,Math.min(64,Number(project.trackCount)||templateCounts[project.template]||1));
                const countLabel=document.getElementById('count');if(countLabel)countLabel.textContent=targetCount+' pista'+(targetCount===1?'':'s');
                if(existing.length===0){
                  for(let index=1;index<=targetCount;index++){
                    const isFirst=index===1;
                    const config=isFirst?{...setup}:{typeName:'Audio',type:'audio',format:'Mono',icon:'🎵',input:'Input 1',output:'Stereo Out',monitor:false,record:false,color:['#00e5ff','#ff2d95','#ff9f0a','#ffe600','#39ff88','#a100ff'][(index-1)%6],name:'Audio '+index};
                    config.id=String(index);
                    existing.push(config);
                  }
                } else {
                  setup.id=String(existing.length+1);
                  existing.push(setup);
                }
                project.tracks=existing;
                project.trackCount=existing.length;
                project.trackSetup={...setup,count:project.trackCount};
                project.modifiedAt=new Date().toISOString();
                window.__ecAudioProject=project;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));localStorage.setItem('ecAudio29.recentProject',JSON.stringify(project));}catch(_){}
                window.__ecAudioSend('createTracks',{count:project.trackCount,tracks:project.tracks,trackSetup:project.trackSetup});
                window.__ecAudioSend('saveProject',{project});
                window.__ecAudioSend('showInterface',{project});
              };
              window.closeWindow=function(){window.__ecAudioSend('showProject');};
            """
        case "interface":
            pageSpecific = """
              let ecPlaying=false, ecRecording=false, ecRecordActive=false, ecRecordTimer=0, ecTimer=0, ecLastFrame=0, ecPosition=0, ecRecordStartPosition=0, ecArmedTrack='1';
              const ecSend=(action,payload={})=>window.__ecAudioSend(action,payload);
              const project=window.__ecAudioProject||{};
              const setup=project.trackSetup||{};
              const projectTracks=Array.isArray(project.tracks)?project.tracks:[];
              const firstSetup=projectTracks[0]||setup;
              const focusBus=project.focusBus||null;
              if(focusBus){delete project.focusBus;window.__ecAudioProject=project;ecSend('saveProject',{project});}
              let ecTempo=Math.max(40,Math.min(300,Number(project.tempo)||120));
              window.ecSetTransportPlaying?.(false,ecTempo);
              window.ecSetArmedTrack=id=>{ecArmedTrack=String(id||'1');};
              window.ecGetTransportPosition=()=>ecPosition*4*60/(80*ecTempo);
              window.ecSelectedTrack=window.ecSelectedTrack||'1';
              const title=document.getElementById('projectTitle');if(title&&project.name)title.textContent=project.name+' — EC Audio 29';
              const tempoLabel=document.getElementById('tempoValue');if(tempoLabel)tempoLabel.textContent=String(ecTempo);
              const keyLabel=document.querySelector('.lcd > div:last-child b');if(keyLabel&&project.key)keyLabel.textContent=project.key;
              const firstTrack=document.querySelector('.track-head');
              if(firstTrack){
                firstTrack.dataset.trackId='1';
                const name=firstTrack.querySelector('.th-name');if(name)name.textContent=firstSetup.name||((firstSetup.typeName||'Audio')+' 1');
                const sub=firstTrack.querySelector('.th-sub');if(sub)sub.textContent=(firstSetup.typeName||'Audio')+' • '+(firstSetup.input||'Input 1')+' • '+(firstSetup.format||'Mono');
                const color=firstTrack.querySelector('.th-color');if(color&&firstSetup.color)color.style.background=firstSetup.color;
                const icon=firstTrack.querySelector('.th-icon');if(icon&&firstSetup.icon)icon.textContent=firstSetup.icon;
              }
              const firstState=project.mixerState?.tracks?.['1']||{},savedSolo=project.mixerState?.solo||null;
              if(firstTrack){
                const controls=firstTrack.querySelectorAll('.th-left .ms');
                controls[0]?.classList.toggle('m-on',!!firstState.muted||(!!savedSolo&&savedSolo!=='1'));
                controls[1]?.classList.toggle('s-on',savedSolo==='1');
                controls[3]?.classList.toggle('i-on',!!(firstState.monitor||firstSetup.monitor)&&window.__ecAudioSettings?.monitor!==false);
                const knobs=firstTrack.querySelectorAll('.th-knobs .logic-knob-ring');
                const gainValue=Math.max(-100,Math.min(100,20*Math.log10(Math.max(.001,Number(firstState.volume??1)))/6*100));
                const panValue=Math.max(-100,Math.min(100,Number(firstState.pan??0)*100));
                if(knobs[0])knobs[0].style.transform='rotate('+(gainValue*1.35)+'deg)';
                if(knobs[1])knobs[1].style.transform='rotate('+(panValue*1.35)+'deg)';
                const labels=firstTrack.querySelectorAll('.logic-pan-val-small');
                if(labels[0])labels[0].textContent=(gainValue/100*6).toFixed(1)+' dB';
                if(labels[1])labels[1].textContent=panValue===0?'C':Math.round(Math.abs(panValue))+(panValue<0?'L':'R');
              }
              ecArmedTrack=String(project.recordArmedTrack||'1');
              window.ecSetArmedTrack(ecArmedTrack);
              if(ecArmedTrack==='1')firstTrack?.querySelector('.th-left .ms:nth-child(3)')?.classList.add('r-on');
              const mainMute=document.getElementById('m1');mainMute?.classList.toggle('m-on',!!firstState.muted||(!!savedSolo&&savedSolo!=='1'));
              const mainSolo=document.getElementById('s1');mainSolo?.classList.toggle('s-on',savedSolo==='1');
              const masterState=project.mixerState?.master||{};
              document.getElementById('m2')?.classList.toggle('m-on',!!masterState.muted);
              const templateCounts={empty:1,audio:8,beats:10,electronic:12,rock:6,podcast:3,rnb:6,reggaeton:8,lofi:4};
              const initialCount=Math.max(1,Math.min(64,Number(project.trackCount||setup.count||templateCounts[project.template]||1)));
              ecSend('createTracks',{count:initialCount,tracks:projectTracks,trackSetup:setup});
              ecSend('applyMixerState',{state:project.mixerState||{tracks:{},aux:{},master:{}}});
              const mixerFrame=document.getElementById('mixerFrame');
              const syncMixerProject=()=>{
                try{mixerFrame?.contentWindow?.postMessage({source:'ecMain',type:'syncProject',payload:{project:window.__ecAudioProject||project,focusBus}},'*');}catch(_){}
              };
              if(mixerFrame){
                if(mixerFrame.contentDocument?.readyState==='complete')syncMixerProject();
                else mixerFrame.addEventListener('load',syncMixerProject,{once:true});
              }
              if(typeof window.ecAddTrackFromMixer==='function'){
                for(let id=2;id<=initialCount;id++){
                  const config=projectTracks[id-1]||{};
                  window.ecAddTrackFromMixer({id:String(id),name:config.name||(config.typeName||setup.typeName||'Audio')+' '+id,typeName:config.typeName||setup.typeName||'Audio',input:config.input||setup.input||('Input '+id),color:config.color||setup.color,icon:config.icon||setup.icon});
                }
              }
              projectTracks.forEach((config,index)=>{
                const id=String(config.id||index+1),row=document.querySelector('.track-head[data-track-id="'+id+'"]');
                if(config.record){ecArmedTrack=id;row?.querySelector('.th-left .ms:nth-child(3)')?.classList.add('r-on');}
                const monitor=project.mixerState?.tracks?.[id]?.monitor??config.monitor??setup.monitor;
                row?.querySelectorAll('.th-left .ms')[3]?.classList.toggle('i-on',!!monitor&&window.__ecAudioSettings?.monitor!==false);
              });
              const trackMonitor=projectTracks.some(config=>config.monitor)||!!setup.monitor||Object.values(project.mixerState?.tracks||{}).some(state=>state.monitor);
              ecSend('inputMonitor',{enabled:!!window.__ecAudioSettings?.monitor&&trackMonitor});
              window.ecRestoreAutomation?.(project.automation||{});
              window.togglePlay=function(){
                if(ecPlaying){ecPlaying=false;cancelAnimationFrame(ecTimer);window.ecSetTransportPlaying?.(false,ecTempo);ecSend('stop');if(ecRecordActive){ecSend('stopRecording');ecRecordActive=false;ecRecording=false;document.getElementById('btnRec')?.classList.remove('on-rec');window.ecSetRecordingState?.(false);}document.getElementById('btnPlay')?.classList.remove('on-play');return;}
                const selectedLoop=window.ecGetLoopRange?.();
                if(selectedLoop&&(ecPosition<selectedLoop.start||ecPosition>=selectedLoop.end))ecPosition=selectedLoop.start;
                ecPlaying=true;document.getElementById('btnPlay')?.classList.add('on-play');
                window.ecSetTransportPlaying?.(true,ecTempo);
                ecSend('play',{startSeconds:ecPosition*4*60/(80*ecTempo)});
                ecLastFrame=0;
                const tick=now=>{
                  if(!ecPlaying)return;
                  if(ecLastFrame){
                    const delta=Math.min(50,now-ecLastFrame);
                    ecPosition+=delta*ecTempo*4/(3*4*1000);
                    const loopRange=window.ecGetLoopRange?.();if(loopRange&&ecPosition>=loopRange.end)ecPosition=loopRange.start;
                    const head=document.getElementById('playhead');if(head)head.style.transform='translate3d('+ecPosition+'px,0,0)';
                    if(window.ecApplyAutomationAt)window.ecApplyAutomationAt(ecPosition);
                    const prefs=window.__ecAudioSettings||{};
                    const punchRange=window.ecGetLoopRange?.();
                    if(ecRecording&&prefs.swPunch&&punchRange){
                      const inside=ecPosition>=punchRange.start&&ecPosition<punchRange.end;
                      if(inside&&!ecRecordActive){ecRecordActive=true;ecRecordStartPosition=ecPosition;ecSend('startRecording',{trackID:ecArmedTrack,startSeconds:ecPosition*4*60/(80*ecTempo)});}
                      else if(!inside&&ecRecordActive){ecRecordActive=false;ecSend('stopRecording');}
                    }
                    const bar=document.getElementById('lcdBar');if(bar)bar.textContent=String(Math.floor(ecPosition/80)+1).padStart(3,'0')+' 1 1';
                  }
                  ecLastFrame=now;ecTimer=requestAnimationFrame(tick);
                };
                ecTimer=requestAnimationFrame(tick);
              };
              window.stop=function(){
                ecPlaying=false;cancelAnimationFrame(ecTimer);window.ecSetTransportPlaying?.(false,ecTempo);ecSend('stop');
                clearTimeout(ecRecordTimer);if(ecRecordActive)ecSend('stopRecording');ecRecordActive=false;ecRecording=false;window.ecSetRecordingState?.(false);
                document.getElementById('btnRec')?.classList.remove('on-rec');document.getElementById('btnPlay')?.classList.remove('on-play');
                ecPosition=0;const head=document.getElementById('playhead');if(head){head.style.transform='translate3d(0,0,0)';head.style.left='0px';}
                const bar=document.getElementById('lcdBar');if(bar)bar.textContent='001 1 1';
              };
              window.toStart=window.stop;
              window.ecToggleTransport=()=>window.togglePlay();
              window.ecStopTransport=()=>window.stop();
              window.ecToggleRecording=()=>window.toggleRec();
              window.back=function(){
                ecPosition=Math.max(0,ecPosition-80);
                const head=document.getElementById('playhead');if(head)head.style.transform='translate3d('+ecPosition+'px,0,0)';
                const seconds=ecPosition*4*60/(80*ecTempo);
                ecSend('seek',{seconds,playing:ecPlaying});
              };
              window.toggleRec=function(){
                if(ecRecording){
                  ecRecording=false;clearTimeout(ecRecordTimer);
                  if(ecRecordActive)ecSend('stopRecording');
                  ecRecordActive=false;document.getElementById('btnRec')?.classList.remove('on-rec');window.ecSetRecordingState?.(false);return;
                }
                ecRecording=true;document.getElementById('btnRec')?.classList.add('on-rec');window.ecSetRecordingState?.(true);
                const prefs=window.__ecAudioSettings||{},countIn=String(prefs.countIn||'Sin cuenta atrás');
                const bars=countIn.includes('2')?2:(countIn.includes('1')?1:0);
                const delay=bars*4*60/ecTempo*1000;
                if(!ecPlaying)window.togglePlay();
                const begin=()=>{
                  if(!ecRecording)return;
                  const range=window.ecGetLoopRange?.();
                  ecRecordActive=true;ecRecordStartPosition=ecPosition;ecSend('startRecording',{trackID:ecArmedTrack,startSeconds:ecPosition*4*60/(80*ecTempo)});
                };
                if(delay>0)ecRecordTimer=setTimeout(begin,delay);else begin();
              };
              const mixerProject=()=>{
                const p=window.__ecAudioProject||{};
                p.mixerState=p.mixerState||{tracks:{},aux:{},master:{}};
                p.mixerState.tracks=p.mixerState.tracks||{};
                return p;
              };
              const saveMainMixerState=()=>{
                const p=mixerProject();window.__ecAudioProject=p;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(p));}catch(_){}
                ecSend('saveProject',{project:p});ecSend('applyMixerState',{state:p.mixerState});
                document.getElementById('mixerFrame')?.contentWindow.postMessage({source:'ecMain',type:'syncProject',payload:{project:p}},'*');
              };
              window.toggleMS=function(id){
                const el=document.getElementById(id);if(!el)return;
                const p=mixerProject();
                if(id==='m2'){
                  const muted=!el.classList.contains('m-on');el.classList.toggle('m-on',muted);
                  p.mixerState.master.muted=muted;ecSend('masterMute',{muted});
                }else if(id.startsWith('m')){
                  const trackID=id.slice(1),muted=!el.classList.contains('m-on');el.classList.toggle('m-on',muted);
                  p.mixerState.tracks[trackID]=p.mixerState.tracks[trackID]||{};p.mixerState.tracks[trackID].muted=muted;
                  ecSend('trackMute',{trackID,muted});
                }else if(id.startsWith('s')){
                  const trackID=id.slice(1),solo=p.mixerState.solo===trackID?null:trackID;
                  p.mixerState.solo=solo;
                  document.querySelectorAll('.strip .ms[id^="s"]').forEach(b=>b.classList.toggle('s-on',b===el&&solo===trackID));
                  document.querySelectorAll('.strip .ms[id^="m"]').forEach(m=>{
                    const otherID=m.id.slice(1),manual=!!p.mixerState.tracks[otherID]?.muted;
                    const muted=solo?otherID!==solo:manual;
                    m.classList.toggle('m-on',muted);ecSend('trackMute',{trackID:otherID,muted});
                  });
                }
                saveMainMixerState();
              };
              window.toggleAutomationRead=function(trackID,button){
                const enabled=window.ecToggleAutomation?.(String(trackID))||false;
                button?.classList.toggle('effect-on',enabled);
              };
              document.querySelector('.strip .slot.green')?.classList.toggle('effect-on',(project.automation?.tracks||[]).map(String).includes('1'));
              window.openSettings=()=>ecSend('showSettings');
              window.openMixer=()=>ecSend('toggleMixer');
              window.toggleLoop=()=>window.ecToggleLoop&&window.ecToggleLoop();
              const cycleButton=document.querySelector('.transport .tbtn:nth-child(6)');
              if(cycleButton)cycleButton.onclick=window.toggleLoop;
              const addButton=document.querySelector('.empty-area button');
              if(addButton)addButton.onclick=()=>ecSend('showTrackType');
              window.ecAudioFileImported=function(data){
                const id=String(data.trackID||'1');
                const row=document.querySelector('.track-head[data-track-id="'+id+'"]');
                const lane=row?.querySelector('.lane');if(!lane)return;
                const duration=Math.max(.05,Number(data.duration)||4);
                const startSeconds=Number.isFinite(Number(data.startSeconds))?Number(data.startSeconds):ecPosition*4*60/(80*ecTempo);
                const sourceStartSeconds=Math.max(0,Number(data.sourceStartSeconds)||0);
                const regionID=String(data.regionID||('clip-'+Date.now()+'-'+Math.random().toString(36).slice(2,8)));
                if(lane.querySelector('.region[data-region-id="'+regionID+'"]'))return;
                const region=document.createElement('div');region.className='region';
                region.dataset.regionId=regionID;
                region.dataset.sourcePath=data.path||'';
                region.dataset.durationSeconds=String(duration);
                region.dataset.startSeconds=String(startSeconds);
                region.dataset.sourceStartSeconds=String(sourceStartSeconds);
                region.dataset.pitch=String(Number(data.pitch)||0);
                region.style.left=Math.max(0,startSeconds*ecTempo/3)+'px';
                region.style.width=Math.max(24,duration*ecTempo/3)+'px';
                const caption=document.createElement('small');caption.textContent=data.name||'Audio importado';region.appendChild(caption);lane.appendChild(region);
                const sub=row.querySelector('.th-sub');if(sub)sub.textContent=(row.querySelector('.th-name')?.textContent||'Audio')+' • '+(data.name||'archivo');
                const current=window.__ecAudioProject||{};
                current.audioFiles=current.audioFiles||{};if(data.path)current.audioFiles[id]=data.path;
                current.audioOffsets=current.audioOffsets||{};current.audioOffsets[id]=startSeconds;
                current.audioMeta=current.audioMeta||{};
                const meta={id:regionID,name:data.name||'Audio importado',duration,startSeconds,sourceStartSeconds,path:data.path||'',pitch:Number(data.pitch)||0};
                current.audioMeta[id]=meta;
                current.audioRegions=current.audioRegions||{};
                current.audioRegions[id]=current.audioRegions[id]||[];
                if(!current.audioRegions[id].some(item=>String(item.id)===regionID))current.audioRegions[id].push(meta);
                current.modifiedAt=new Date().toISOString();
                window.__ecAudioProject=current;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(current));}catch(_){}
                ecSend('saveProject',{project:current});
              };
              window.ecAudioRegionSplit=function(data){
                const row=document.querySelector('.track-head[data-track-id="'+data.trackID+'"]');
                const region=row?.querySelector('.lane .region[data-region-id="'+data.regionID+'"]');
                if(!region)return;
                const offset=Math.max(0,Number(data.offsetSeconds)||0),offsetPx=offset*ecTempo/3;
                const originalDuration=Number(region.dataset.durationSeconds)||0;
                const originalWidth=parseFloat(region.style.width)||Math.max(24,originalDuration*ecTempo/3);
                const right=region.cloneNode(true);
                region.dataset.regionId=String(data.leftID);
                region.dataset.durationSeconds=String(offset);
                region.style.width=Math.max(12,offsetPx)+'px';
                right.dataset.regionId=String(data.rightID);
                right.dataset.startSeconds=String((Number(region.dataset.startSeconds)||0)+offset);
                right.dataset.sourceStartSeconds=String((Number(region.dataset.sourceStartSeconds)||0)+offset);
                right.dataset.durationSeconds=String(Math.max(0,originalDuration-offset));
                right.style.left=(parseFloat(region.style.left)||0)+offsetPx+'px';
                right.style.width=Math.max(12,originalWidth-offsetPx)+'px';
                region.after(right);
                const project=window.__ecAudioProject||{},regions=project.audioRegions?.[String(data.trackID)]||[];
                const old=regions.find(item=>String(item.id)===String(data.regionID));
                if(old){
                  const left={...old,id:String(data.leftID),duration:offset};
                  const second={...old,id:String(data.rightID),startSeconds:(Number(old.startSeconds)||0)+offset,sourceStartSeconds:(Number(old.sourceStartSeconds)||0)+offset,duration:Math.max(0,(Number(old.duration)||0)-offset)};
                  project.audioRegions[String(data.trackID)]=regions.flatMap(item=>String(item.id)===String(data.regionID)?[left,second]:[item]);
                  project.audioMeta=project.audioMeta||{};project.audioMeta[String(data.trackID)]=left;
                  window.__ecAudioProject=project;try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));}catch(_){}
                  ecSend('saveProject',{project});
                }
              };
              window.ecAudioRegionUpdated=function(data){
                const trackID=String(data.trackID),regionID=String(data.regionID);
                const region=document.querySelector('.track-head[data-track-id="'+trackID+'"] .lane .region[data-region-id="'+regionID+'"]');
                if(!region)return;
                const startSeconds=Math.max(0,Number(data.startSeconds)||0),durationSeconds=Math.max(0,Number(data.durationSeconds)||0);
                region.dataset.startSeconds=String(startSeconds);region.dataset.durationSeconds=String(durationSeconds);
                region.style.left=(startSeconds*ecTempo/3)+'px';region.style.width=Math.max(12,durationSeconds*ecTempo/3)+'px';
                const items=window.__ecAudioProject?.audioRegions?.[trackID]||[],item=items.find(value=>String(value.id)===regionID);
                if(item){item.startSeconds=startSeconds;item.duration=durationSeconds;try{localStorage.setItem('ecAudio29.project',JSON.stringify(window.__ecAudioProject));}catch(_){}}
              };
              const savedRegions=project.audioRegions||{};
              Object.entries(savedRegions).forEach(([trackID,items])=>(items||[]).forEach(item=>window.ecAudioFileImported({...item,trackID})));
              if(!Object.keys(savedRegions).length){
                Object.entries(project.audioMeta||{}).forEach(([trackID,item])=>window.ecAudioFileImported({...item,trackID}));
              }
              window.ecAudioRecordingFinished=function(data){
                const prefs=window.__ecAudioSettings||{};
                const latency=String(prefs.recordLatency||'Automático');
                const sampleRate=Number(prefs.sampleRate)||44100;
                const match=latency.match(/([+-]?\\d+)\\s*muestras/i);
                let offsetSamples=match?Number(match[1]):0;
                if(latency==='Automático'){
                  const sizes=[32,64,128,256,512,1024,2048,4096];
                  let index=Math.max(0,Math.min(7,Number(prefs.bufferIdx)||2));
                  if(prefs.swLowLat)index=Math.min(index,1);
                  offsetSamples=sizes[index];
                }
                data.startSeconds=Number.isFinite(Number(data.startSeconds))?Math.max(0,Number(data.startSeconds)):Math.max(0,ecRecordStartPosition*4*60/(80*ecTempo)-offsetSamples/sampleRate);
                window.ecAudioFileImported(data);
                if(ecRecording&&prefs.swPunch&&ecPlaying){ecRecordActive=false;return;}
                ecRecording=false;ecRecordActive=false;clearTimeout(ecRecordTimer);document.getElementById('btnRec')?.classList.remove('on-rec');window.ecSetRecordingState?.(false);
              };
              window.ecAudioError=function(data){
                alert('EC Audio 29: '+(data.message||'Error de audio'));
                ecRecording=false;ecRecordActive=false;clearTimeout(ecRecordTimer);document.getElementById('btnRec')?.classList.remove('on-rec');window.ecSetRecordingState?.(false);
              };
              window.ecAudioBounceFinished=function(data){
                const message=data.message||'Exportación terminada';
                if(data.success==='true')alert(message);else alert('EC Audio 29: '+message);
              };
              window.ecAudioOutputLevel=function(data){
                const left=Math.max(0,Math.min(1,Number(data.left)||0))*100;
                const right=Math.max(0,Math.min(1,Number(data.right)||0))*100;
                const frame=document.getElementById('mixerFrame');
                const doc=frame?.contentDocument;
                const l=doc?.getElementById('vu-master-L'),r=doc?.getElementById('vu-master-R');
                if(l)l.style.height=left+'%';if(r)r.style.height=right+'%';
                const mainL=document.getElementById('vu2');if(mainL)mainL.style.height=Math.max(left,right)+'%';
              };
              window.ecAudioTrackLevel=function(data){
                document.getElementById('mixerFrame')?.contentWindow?.postMessage({source:'ecMain',type:'trackLevel',payload:data},'*');
              };
              const trackState=(id)=>{
                const p=mixerProject();
                if(id==='master')return p.mixerState.master||(p.mixerState.master={});
                return p.mixerState.tracks[String(id)]||(p.mixerState.tracks[String(id)]={});
              };
              const wirePan=(id,labelID,trackID)=>{
                const knob=document.getElementById(id),label=document.getElementById(labelID);if(!knob)return;
                const state=trackState(trackID);let value=Math.max(-100,Math.min(100,Number(state.pan||0)*100)),drag=false,startY=0,startValue=value;
                const paint=()=>{knob.style.transform='rotate('+(value*1.35)+'deg)';if(label)label.textContent=value===0?'C':Math.round(Math.abs(value))+(value<0?'L':'R');};
                paint();
                knob.addEventListener('mousedown',e=>{value=Number(state.pan??0)*100;drag=true;startY=e.clientY;startValue=value;e.preventDefault();});
                window.addEventListener('mousemove',e=>{
                  if(!drag)return;value=Math.max(-100,Math.min(100,startValue+(startY-e.clientY)*.8));paint();state.pan=value/100;
                  if(trackID==='master')ecSend('masterPan',{value:value/100});else ecSend('trackPan',{trackID,value:value/100});
                });
                window.addEventListener('mouseup',()=>{if(drag){drag=false;saveMainMixerState();}});
                knob.addEventListener('dblclick',()=>{value=0;state.pan=0;paint();if(trackID==='master')ecSend('masterPan',{value:0});else ecSend('trackPan',{trackID,value:0});saveMainMixerState();});
              };
              const wireFader=(capID,trackID,channelID)=>{
                const cap=document.getElementById(capID),track=document.getElementById(trackID);if(!cap||!track)return;
                const state=trackState(channelID);let gain=Number(state.volume??(channelID==='master'?.85:1)),drag=false;
                const paint=()=>{const r=track.getBoundingClientRect();cap.style.top=Math.max(0,Math.min(r.height-33,(1-gain/1.5)*(r.height-33)))+'px';};
                paint();
                cap.addEventListener('mousedown',e=>{gain=Number(state.volume??(channelID==='master'?.85:1));drag=true;e.preventDefault();});
                window.addEventListener('mousemove',e=>{
                  if(!drag)return;const r=track.getBoundingClientRect(),y=Math.max(0,Math.min(r.height-33,e.clientY-r.top));
                  cap.style.top=y+'px';gain=1.5*(1-y/(r.height-33));state.volume=gain;
                  ecSend(channelID==='master'?'masterVolume':'trackVolume',channelID==='master'?{value:gain}:{trackID:channelID,value:gain});
                });
                window.addEventListener('mouseup',()=>{if(drag){drag=false;saveMainMixerState();}});
                cap.addEventListener('dblclick',()=>{gain=channelID==='master'?.85:1;state.volume=gain;paint();ecSend(channelID==='master'?'masterVolume':'trackVolume',channelID==='master'?{value:gain}:{trackID:channelID,value:gain});saveMainMixerState();});
              };
              wirePan('pan1','pan1Val','1');wirePan('pan2','pan2Val','master');
              wireFader('fCap1','fTrack1','1');wireFader('fCap2','fTrack2','master');
              const masterSlider=document.getElementById('masterSlider'),masterKnob=document.getElementById('masterKnob');
              if(masterSlider&&masterKnob){
                const state=trackState('master');let gain=Number(state.volume??.85),drag=false;
                const paint=()=>{const width=masterSlider.clientWidth-18;masterKnob.style.left=Math.max(0,Math.min(width,gain/1.5*width))+'px';};
                paint();masterKnob.addEventListener('mousedown',e=>{gain=Number(state.volume??.85);paint();drag=true;e.preventDefault();});
                window.addEventListener('mousemove',e=>{if(!drag)return;const r=masterSlider.getBoundingClientRect(),x=Math.max(0,Math.min(r.width-18,e.clientX-r.left));masterKnob.style.left=x+'px';gain=1.5*x/(r.width-18);state.volume=gain;ecSend('masterVolume',{value:gain});});
                window.addEventListener('mouseup',()=>{if(drag){drag=false;saveMainMixerState();}});
                masterKnob.addEventListener('dblclick',()=>{gain=.85;state.volume=gain;paint();ecSend('masterVolume',{value:gain});saveMainMixerState();});
              }
              const firstStrip=document.querySelector('.channel-area .strip:first-child'),masterStrip=document.querySelector('.channel-area .strip:nth-child(2)');
              const bindSlot=(slot,title,fn)=>{if(slot){slot.style.cursor='pointer';slot.title=title;slot.addEventListener('click',fn);}};
              const toggleTrackEffect=(key,action,slot)=>{
                const state=trackState('1'),enabled=!state[key];state[key]=enabled;slot?.classList.toggle('effect-on',enabled);
                ecSend(action,{trackID:'1',enabled});saveMainMixerState();
              };
              const toggleMasterEffect=(key,action,slot)=>{
                const state=trackState('master'),enabled=!state[key];state[key]=enabled;slot?.classList.toggle('effect-on',enabled);
                ecSend(action,{enabled});saveMainMixerState();
              };
              const cycleOutput=(slot)=>{
                const state=trackState('1'),groups=['Grupo 1','Grupo 2','Stereo Out'],current=state.group||'Stereo Out';
                const next=groups[(groups.indexOf(current)+1)%groups.length];state.group=next;if(slot)slot.textContent=next;
                ecSend('trackGroup',{trackID:'1',group:next});saveMainMixerState();
              };
              const firstSlots=firstStrip?.querySelectorAll('.slot')||[];
              bindSlot(firstSlots[0],'Insertar Audio Unit',()=>window.ecOpenPlugins?.());
              bindSlot(firstSlots[1],'Activar o desactivar ecualizador',()=>toggleTrackEffect('eq','trackEQ',firstSlots[1]));
              bindSlot(firstSlots[2],'Configurar entrada de audio',()=>ecSend('showSettings'));
              bindSlot(firstSlots[3],'Abrir Audio Units',()=>window.ecOpenPlugins?.());
              bindSlot(firstSlots[4],'Activar o desactivar envío al Aux',()=>{const state=trackState('1'),enabled=!(Number(state.send)>0);state.send=enabled?.35:0;firstSlots[4].classList.toggle('effect-on',enabled);ecSend('trackSendLevel',{trackID:'1',value:state.send});saveMainMixerState();});
              bindSlot(firstSlots[5],'Cambiar salida de pista',()=>cycleOutput(firstSlots[5]));
              bindSlot(firstSlots[6],'Cambiar grupo de pista',()=>cycleOutput(firstSlots[6]));
              bindSlot(firstSlots[7],'Leer/escribir automatización',()=>{const enabled=window.ecToggleAutomation?.('1');firstSlots[7].classList.toggle('effect-on',!!enabled);});
              const masterSlots=masterStrip?.querySelectorAll('.slot')||[];
              bindSlot(masterSlots[0],'Ajustes de audio',()=>ecSend('showSettings'));
              bindSlot(masterSlots[1],'Ecualizador Master',()=>toggleMasterEffect('eq','masterEQ',masterSlots[1]));
              bindSlot(masterSlots[2],'Audio Units',()=>window.ecOpenPlugins?.());
              bindSlot(masterSlots[3],'Ajustes de salida',()=>ecSend('showSettings'));
              bindSlot(masterSlots[4],'Automatización Master',()=>{const enabled=window.ecToggleAutomation?.('master');masterSlots[4].classList.toggle('effect-on',!!enabled);});
              const bounceButton=masterStrip?.querySelector('.ms-row button:nth-child(2)');
              if(bounceButton){bounceButton.title='Exportar mezcla completa';bounceButton.onclick=()=>ecSend('bounceProject');}
              window.ecOpenPlugins=function(trackID){
                const panel=document.getElementById('ecVstPanel');if(!panel)return;
                const target=String(trackID||window.ecSelectedTrack||'1');
                if(typeof window.ecOpenPluginsUI==='function'){window.ecOpenPluginsUI(target);return;}
                panel.style.display='block';ecSend('listAudioUnits');ecSend('getPluginChain',{trackID:target});
              };
              window.addEventListener('message',event=>{
                if(event.source!==document.getElementById('mixerFrame')?.contentWindow||event.data?.source!=='ecMixer')return;
                if(event.data.type==='openPlugins')window.ecOpenPlugins(window.ecSelectedTrack||'1');
              });
              document.querySelectorAll('.channel-area .slot').forEach(slot=>{
                if(slot.textContent.trim()==='Audio FX'||slot.textContent.trim()==='Ecualizador'){
                  slot.style.cursor='pointer';slot.title='Abrir Audio Units';slot.addEventListener('click',window.ecOpenPlugins);
                }
              });
            """
        case "settings":
            pageSpecific = """
              window.closeSettings = function() { window.__ecAudioSend('showInterface'); };
              window.ecAudioError = function(data) {
                const status=document.getElementById('saveMsg');
                if(status){status.textContent='● No se pudo aplicar: '+(data.message||'Error de audio');status.style.color='#ff5b72';}
                alert('EC Audio 29: '+(data.message||'No se pudo aplicar el ajuste.'));
              };
              window.ecAudioSettingsApplied = function() {
                const status=document.getElementById('saveMsg');
                if(status){status.textContent='✓ Preferencias aplicadas y guardadas';status.style.color='#39ff88';}
              };
              window.ecAudioOutputLevel = function(data) {
                const left=Math.max(0,Math.min(1,Number(data.left)||0))*100;
                const right=Math.max(0,Math.min(1,Number(data.right)||0))*100;
                const meterL=document.getElementById('meterL'),meterR=document.getElementById('meterR');
                if(meterL)meterL.style.width=left+'%';
                if(meterR)meterR.style.width=right+'%';
              };
              window.ecAudioDevicesLoaded = function(data) {
                const devices = JSON.parse(data.json || '{}');
                const fill = (id, list, selected) => {
                  const select = document.getElementById(id); if (!select) return;
                  select.innerHTML = '';
                  if(id==='inputDevice'){
                    const none=document.createElement('option');none.value='none';none.textContent='Sin entrada';select.appendChild(none);
                  }
                  list.forEach(device => {
                    const option = document.createElement('option');
                    option.value = device.uid; option.textContent = device.name;
                    select.appendChild(option);
                  });
                  if (selected && Array.from(select.options).some(o => o.value === selected)) select.value = selected;
                  else if(select.options.length)select.selectedIndex=(id==='inputDevice'&&select.options.length>1)?1:0;
                };
                fill('outputDevice', devices.output || [], window.__ecAudioSettings.outputDevice || '');
                fill('inputDevice', devices.input || [], window.__ecAudioSettings.inputDevice || '');
                window.updateInfo?.();
              };
              window.__ecAudioSend('getAudioDevices');
            """
        default: pageSpecific = ""
        }
        let stored = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        let data = (try? JSONSerialization.data(withJSONObject: stored, options: [.fragmentsAllowed])) ?? Data("{}".utf8)
        let json = String(data: data, encoding: .utf8) ?? "{}"
        return "window.__ecAudioProject = \(json);\n" + common + pageSpecific + "})();"
    }

    private func sendToWeb(_ function: String, values: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("\(function)(\(json));", completionHandler: nil)
    }

    private func saveProjectFile() {
        var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        guard !project.isEmpty else {
            sendToWeb("window.ecAudioError", values: ["message": "No hay un proyecto para guardar."])
            return
        }
        project["modifiedAt"] = ISO8601DateFormatter().string(from: Date())
        let destination = UserDefaults.standard.string(forKey: "ECAudio29.ProjectFilePath").map(URL.init(fileURLWithPath:))
        if let destination {
            writeProject(project, to: destination)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\((project["name"] as? String ?? "EC Audio Project").replacingOccurrences(of: "/", with: "-")).json"
        panel.canCreateDirectories = true
        panel.begin { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.writeProject(project, to: url)
        }
    }

    private func writeProject(_ project: [String: Any], to url: URL) {
        do {
            let data = try JSONSerialization.data(withJSONObject: project, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
            UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
            UserDefaults.standard.set(url.path, forKey: "ECAudio29.ProjectFilePath")
            sendToWeb("window.ecAudioProjectSaved", values: ["path": url.path, "name": url.lastPathComponent])
        } catch {
            sendToWeb("window.ecAudioError", values: ["message": "No se pudo guardar el proyecto: " + error.localizedDescription])
        }
    }

    private func openProjectFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                guard let project = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      project["name"] is String else {
                    throw NSError(domain: "ECAudio", code: 61, userInfo: [NSLocalizedDescriptionKey: "El archivo no contiene un proyecto EC Audio válido."])
                }
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                UserDefaults.standard.set(url.path, forKey: "ECAudio29.ProjectFilePath")
                self.restoreAudioFiles()
                self.showScreen("interface")
            } catch {
                self.sendToWeb("window.ecAudioError", values: ["message": "No se pudo abrir el proyecto: " + error.localizedDescription])
            }
        }
    }

    private func persistPluginState() {
        var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        project["audioUnitChains"] = audioEngine.pluginSnapshot()
        UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
    }

    private func sendPluginChain(trackID: String) {
        let chain = audioEngine.pluginChain(trackID: trackID)
        if let data = try? JSONSerialization.data(withJSONObject: chain),
           let json = String(data: data, encoding: .utf8) {
            sendToWeb("window.ecAudioPluginChainLoaded", values: ["trackID": trackID, "json": json])
        }
    }

    private func restoreAudioFiles() {
        audioEngine.clearAllAudioRegions()
        audioEngine.clearAllPlugins()
        let settings = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
        do {
            try audioEngine.applySettings(settings)
            if let monitor = settings["monitor"] as? Bool {
                let hasInput = (settings["inputDevice"] as? String) != "none"
                try audioEngine.setInputMonitoring(monitor && hasInput)
            }
        } catch { NSLog("Could not restore audio settings: %@", error.localizedDescription) }
        let project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        if let mixerState = project["mixerState"] as? [String: Any] { audioEngine.applyMixerState(mixerState) }
        let savedPluginChains = project["audioUnitChains"] as? [String: [[String: Any]]] ?? [:]
        if !savedPluginChains.isEmpty {
            audioEngine.restorePluginChain(savedPluginChains) { [weak self] in
                for trackID in savedPluginChains.keys { self?.sendPluginChain(trackID: trackID) }
            }
        }
        let regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
        let legacyFiles = project["audioFiles"] as? [String: String] ?? [:]
        let legacyOffsets = project["audioOffsets"] as? [String: Double] ?? [:]
        for (trackID, clips) in regions {
            for clip in clips {
                guard let path = clip["path"] as? String, FileManager.default.fileExists(atPath: path) else { continue }
                let url = URL(fileURLWithPath: path)
                do {
                    let regionID = try audioEngine.importAudio(url: url, trackID: trackID,
                        startSeconds: clip["startSeconds"] as? Double ?? 0,
                        sourceStartSeconds: clip["sourceStartSeconds"] as? Double ?? 0,
                        durationSeconds: clip["duration"] as? Double,
                        regionID: clip["id"] as? String ?? UUID().uuidString)
                audioEngine.setRegionPitchSemitones(Float(clip["pitch"] as? Double ?? 0), trackID: trackID, regionID: regionID)
                } catch { NSLog("Could not restore audio region %@: %@", path, error.localizedDescription) }
            }
        }
        for (trackID, path) in legacyFiles where regions[trackID] == nil || regions[trackID]?.isEmpty == true {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            do {
                let url = URL(fileURLWithPath: path)
                let start = legacyOffsets[trackID] ?? 0
                let regionID = try audioEngine.importAudio(url: url, trackID: trackID, startSeconds: start)
                let file = try AVAudioFile(forReading: url)
                let duration = Double(file.length) / file.processingFormat.sampleRate
                let region: [String: Any] = ["id": regionID, "name": url.lastPathComponent, "duration": duration, "startSeconds": start, "sourceStartSeconds": 0, "path": path]
                var migrated = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var migratedRegions = migrated["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                migratedRegions[trackID] = [region]
                migrated["audioRegions"] = migratedRegions
                var metadata = migrated["audioMeta"] as? [String: [String: Any]] ?? [:]
                metadata[trackID] = region
                migrated["audioMeta"] = metadata
                UserDefaults.standard.set(migrated, forKey: "ECAudio29.Project")
            } catch { NSLog("Could not restore audio %@: %@", path, error.localizedDescription) }
        }
    }

    private func bounceProject() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.audio]
        panel.nameFieldStringValue = "EC-Audio-Mix.wav"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.audioEngine.bounce(to: url) { result in
                switch result {
                case .success:
                    self.sendToWeb("window.ecAudioBounceFinished", values: ["success": "true", "path": url.path, "message": "Mezcla exportada correctamente."])
                case .failure(let error):
                    self.sendToWeb("window.ecAudioBounceFinished", values: ["success": "false", "message": error.localizedDescription])
                }
            }
        }
    }

    private func chooseAudioFile(trackID: String, startSeconds: Double = 0) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                let regionID = try self.audioEngine.importAudio(url: url, trackID: trackID, startSeconds: startSeconds)
                let importedFile = try AVAudioFile(forReading: url)
                let duration = Double(importedFile.length) / importedFile.processingFormat.sampleRate
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var files = project["audioFiles"] as? [String: String] ?? [:]; files[trackID] = url.path; project["audioFiles"] = files
                var offsets = project["audioOffsets"] as? [String: Double] ?? [:]; offsets[trackID] = startSeconds; project["audioOffsets"] = offsets
                let region: [String: Any] = ["id": regionID, "name": url.lastPathComponent, "duration": duration, "startSeconds": startSeconds, "sourceStartSeconds": 0, "path": url.path]
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]; regions[trackID, default: []].append(region); project["audioRegions"] = regions
                var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata[trackID] = region; project["audioMeta"] = metadata
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                self.sendToWeb("window.ecAudioFileImported", values: ["path": url.path, "name": url.lastPathComponent, "trackID": trackID, "duration": String(duration), "startSeconds": String(startSeconds), "sourceStartSeconds": "0", "regionID": regionID])
            } catch {
                self.sendToWeb("window.ecAudioError", values: ["message": error.localizedDescription])
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        let payload = body["payload"] as? [String: Any] ?? [:]
        if let project = payload["project"] as? [String: Any] { UserDefaults.standard.set(project, forKey: "ECAudio29.Project") }
        do {
            switch action {
            case "saveProject":
                if let project = payload["project"] as? [String: Any] { UserDefaults.standard.set(project, forKey: "ECAudio29.Project") }
            case "saveProjectFile": saveProjectFile()
            case "openProjectFile": openProjectFile()
            case "getAudioDevices":
                let devices = audioEngine.availableAudioDevices()
                if let data = try? JSONSerialization.data(withJSONObject: devices), let json = String(data: data, encoding: .utf8) {
                    sendToWeb("window.ecAudioDevicesLoaded", values: ["json": json])
                }
            case "testAudio":
                try audioEngine.testOutput()
            case "applySettings":
                var preferences = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
                for (key, value) in payload { preferences[key] = value }
                try audioEngine.applySettings(preferences)
                if let enabled = preferences["monitor"] as? Bool {
                    let hasInput = (preferences["inputDevice"] as? String) != "none"
                    try audioEngine.setInputMonitoring(enabled && hasInput)
                }
                UserDefaults.standard.set(preferences, forKey: "ECAudio29.Settings")
                sendToWeb("window.ecAudioSettingsApplied", values: [:])
            case "metronomeSetting":
                var preferences = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
                preferences["swMetro"] = payload["enabled"] as? Bool ?? false
                UserDefaults.standard.set(preferences, forKey: "ECAudio29.Settings")
            case "createTrack":
                audioEngine.ensureTrack(payload["trackID"] as? String ?? "1")
            case "bounceProject":
                bounceProject()
            case "createTracks":
                let count = max(1, min(64, payload["count"] as? Int ?? 1))
                let setup = payload["trackSetup"] as? [String: Any] ?? (UserDefaults.standard.dictionary(forKey: "ECAudio29.Project")?["trackSetup"] as? [String: Any] ?? [:])
                let configs = payload["tracks"] as? [[String: Any]] ?? []
                for id in 1...count {
                    let trackID = String(id)
                    audioEngine.ensureTrack(trackID)
                    let config = configs.first { ($0["id"] as? String ?? String($0["id"] as? Int ?? -1)) == trackID } ?? setup
                    let inputName = config["input"] as? String ?? "Input 1"
                    let inputNumber = Int(inputName.split(whereSeparator: { !$0.isNumber }).last ?? "1") ?? 1
                    audioEngine.setInputChannel(max(0, inputNumber - 1), trackID: trackID)
                    let output = config["output"] as? String ?? "Stereo Out"
                    if output != "Stereo Out" { audioEngine.setGroup(output, trackID: trackID) }
                }
            case "showProject": showScreen("project")
            case "showTrackType":
                if let project = payload["project"] as? [String: Any] {
                    if (project["tracks"] as? [[String: Any]] ?? []).isEmpty { audioEngine.clearAllAudioRegions() }
                    UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                    UserDefaults.standard.removeObject(forKey: "ECAudio29.ProjectFilePath")
                }
                showScreen("trackType")
            case "showInterface":
                if let project = payload["project"] as? [String: Any] { UserDefaults.standard.set(project, forKey: "ECAudio29.Project") }
                showScreen("interface")
            case "showSettings": showScreen("settings")
            case "toggleMixer":
                if currentScreen == "interface" {
                    webView.evaluateJavaScript("window.toggleMixerPanel && window.toggleMixerPanel()", completionHandler: nil)
                } else if currentScreen == "mixer" {
                    showScreen("interface")
                }
            case "importAudio": chooseAudioFile(trackID: payload["trackID"] as? String ?? "1", startSeconds: payload["startSeconds"] as? Double ?? 0)
            case "importAudioFromPath", "addAudioRegion":
                let trackID = payload["trackID"] as? String ?? "1"
                let path = payload["path"] as? String ?? ""
                let startSeconds = max(0, payload["startSeconds"] as? Double ?? 0)
                let sourceStartSeconds = max(0, payload["sourceStartSeconds"] as? Double ?? 0)
                let durationSeconds = payload["durationSeconds"] as? Double
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: path) else {
                    throw NSError(domain: "ECAudio", code: 16, userInfo: [NSLocalizedDescriptionKey: "El archivo de audio copiado ya no está disponible."])
                }
                let regionID = try audioEngine.importAudio(url: url, trackID: trackID, startSeconds: startSeconds, sourceStartSeconds: sourceStartSeconds, durationSeconds: durationSeconds, regionID: payload["regionID"] as? String ?? UUID().uuidString)
                let file = try AVAudioFile(forReading: url)
                let duration = durationSeconds ?? Double(file.length) / file.processingFormat.sampleRate - sourceStartSeconds
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var files = project["audioFiles"] as? [String: String] ?? [:]; files[trackID] = path; project["audioFiles"] = files
                var offsets = project["audioOffsets"] as? [String: Double] ?? [:]; offsets[trackID] = startSeconds; project["audioOffsets"] = offsets
                let pitch = payload["pitch"] as? Double ?? 0
                audioEngine.setRegionPitchSemitones(Float(pitch), trackID: trackID, regionID: regionID)
                let region: [String: Any] = ["id": regionID, "name": payload["name"] as? String ?? url.lastPathComponent, "duration": duration, "startSeconds": startSeconds, "sourceStartSeconds": sourceStartSeconds, "path": path, "pitch": pitch]
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                regions[trackID, default: []].append(region)
                project["audioRegions"] = regions
                var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata[trackID] = region; project["audioMeta"] = metadata
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                sendToWeb("window.ecAudioFileImported", values: ["path":path,"name":region["name"] as? String ?? url.lastPathComponent,"trackID":trackID,"duration":String(duration),"startSeconds":String(startSeconds),"sourceStartSeconds":String(sourceStartSeconds),"regionID":regionID,"pitch":String(pitch)])
            case "removeAudioRegion":
                let trackID = payload["trackID"] as? String ?? "1"
                let regionID = payload["regionID"] as? String ?? ""
                audioEngine.removeAudioRegion(trackID: trackID, regionID: regionID)
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                regions[trackID]?.removeAll { ($0["id"] as? String) == regionID }
                project["audioRegions"] = regions
                if regions[trackID]?.isEmpty == true {
                    var files = project["audioFiles"] as? [String: String] ?? [:]; files.removeValue(forKey: trackID); project["audioFiles"] = files
                    var offsets = project["audioOffsets"] as? [String: Double] ?? [:]; offsets.removeValue(forKey: trackID); project["audioOffsets"] = offsets
                    var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata.removeValue(forKey: trackID); project["audioMeta"] = metadata
                } else if let last = regions[trackID]?.last {
                    var files = project["audioFiles"] as? [String: String] ?? [:]; files[trackID] = last["path"] as? String; project["audioFiles"] = files
                    var offsets = project["audioOffsets"] as? [String: Double] ?? [:]; offsets[trackID] = last["startSeconds"] as? Double ?? 0; project["audioOffsets"] = offsets
                    var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata[trackID] = last; project["audioMeta"] = metadata
                }
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
            case "updateAudioRegion":
                let trackID = payload["trackID"] as? String ?? "1"
                let regionID = payload["regionID"] as? String ?? ""
                let startSeconds = max(0, payload["startSeconds"] as? Double ?? 0)
                let durationSeconds = max(0, payload["durationSeconds"] as? Double ?? 0)
                let actualDuration = try audioEngine.updateAudioRegion(trackID: trackID, regionID: regionID, startSeconds: startSeconds, durationSeconds: durationSeconds)
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                if var clips = regions[trackID], let index = clips.firstIndex(where: { ($0["id"] as? String) == regionID }) {
                    clips[index]["startSeconds"] = startSeconds
                    clips[index]["duration"] = actualDuration
                    regions[trackID] = clips; project["audioRegions"] = regions
                    var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]
                    metadata[trackID] = clips[index]; project["audioMeta"] = metadata
                }
                project["modifiedAt"] = ISO8601DateFormatter().string(from: Date())
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                sendToWeb("window.ecAudioRegionUpdated", values: ["trackID":trackID,"regionID":regionID,"startSeconds":String(startSeconds),"durationSeconds":String(actualDuration)])
            case "splitAudioRegion":
                let trackID = payload["trackID"] as? String ?? "1"
                let regionID = payload["regionID"] as? String ?? ""
                let offset = max(0, payload["offsetSeconds"] as? Double ?? 0)
                let newIDs = try audioEngine.splitAudioRegion(trackID: trackID, regionID: regionID, offsetSeconds: offset)
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                if var clips = regions[trackID], let index = clips.firstIndex(where: { ($0["id"] as? String) == regionID }) {
                    let original = clips[index]
                    let start = original["startSeconds"] as? Double ?? 0
                    let sourceStart = original["sourceStartSeconds"] as? Double ?? 0
                    let duration = original["duration"] as? Double ?? 0
                    var left = original; left["id"] = newIDs[0]; left["duration"] = offset
                    var right = original; right["id"] = newIDs[1]; right["startSeconds"] = start + offset; right["sourceStartSeconds"] = sourceStart + offset; right["duration"] = max(0, duration - offset)
                    clips.replaceSubrange(index...index, with: [left, right])
                    regions[trackID] = clips; project["audioRegions"] = regions
                    var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata[trackID] = left; project["audioMeta"] = metadata
                }
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                sendToWeb("window.ecAudioRegionSplit", values: ["trackID":trackID,"regionID":regionID,"leftID":newIDs[0],"rightID":newIDs[1],"offsetSeconds":String(offset)])
            case "removeTrackAudio":
                let trackID = payload["trackID"] as? String ?? "1"
                audioEngine.removeTrackAudio(trackID: trackID)
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var files = project["audioFiles"] as? [String: String] ?? [:]; files.removeValue(forKey: trackID); project["audioFiles"] = files
                var offsets = project["audioOffsets"] as? [String: Double] ?? [:]; offsets.removeValue(forKey: trackID); project["audioOffsets"] = offsets
                var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata.removeValue(forKey: trackID); project["audioMeta"] = metadata
                var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]; regions.removeValue(forKey: trackID); project["audioRegions"] = regions
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
            case "play": try audioEngine.play(fromSeconds: payload["startSeconds"] as? Double ?? 0)
            case "seek":
                let seconds = max(0, payload["seconds"] as? Double ?? 0)
                audioEngine.stopPlayback()
                if payload["playing"] as? Bool == true { try audioEngine.play(fromSeconds: seconds) }
            case "stop": audioEngine.stopPlayback()
            case "inputMonitor": try audioEngine.setInputMonitoring(payload["enabled"] as? Bool ?? false)
            case "startRecording": try audioEngine.startRecording(trackID: payload["trackID"] as? String ?? "1", startSeconds: payload["startSeconds"] as? Double ?? 0)
            case "stopRecording": audioEngine.stopRecording()
            case "listAudioUnits":
                let units = audioEngine.availableAudioUnits()
                if let data = try? JSONSerialization.data(withJSONObject: units), let json = String(data: data, encoding: .utf8) {
                    sendToWeb("window.ecAudioUnitsLoaded", values: ["json": json])
                }
            case "loadAudioUnit":
                let manufacturer = UInt32(payload["manufacturer"] as? UInt64 ?? 0)
                let subtype = UInt32(payload["subtype"] as? UInt64 ?? 0)
                let trackID = payload["trackID"] as? String ?? "1"
                audioEngine.loadAudioUnit(manufacturer: manufacturer, subtype: subtype, trackID: trackID) { [weak self] result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success(let name):
                            self?.persistPluginState()
                            self?.sendToWeb("window.ecAudioPluginLoaded", values: ["name": name, "trackID": trackID])
                            self?.sendPluginChain(trackID: trackID)
                        case .failure(let error): self?.sendToWeb("window.ecAudioError", values: ["message": error.localizedDescription])
                        }
                    }
                }
            case "getPluginChain":
                sendPluginChain(trackID: payload["trackID"] as? String ?? "1")
            case "openPluginEditor":
                let trackID = payload["trackID"] as? String ?? "1"
                let index = payload["index"] as? Int ?? 0
                audioEngine.requestPluginViewController(trackID: trackID, index: index) { [weak self] controller in
                    DispatchQueue.main.async {
                        guard let self, let controller else {
                            self?.sendToWeb("window.ecAudioError", values: ["message": "Este Audio Unit no proporciona una interfaz gráfica propia. Puedes ajustar sus parámetros disponibles desde el panel de EC Audio."])
                            return
                        }
                        let key = trackID + ":" + String(index)
                        if let existing = self.pluginEditorWindows[key] {
                            existing.makeKeyAndOrderFront(nil)
                            return
                        }
                        let window = NSWindow(contentViewController: controller)
                        window.title = "Audio Unit · Pista " + trackID
                        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
                        window.setContentSize(NSSize(width: 620, height: 460))
                        window.center()
                        window.isReleasedWhenClosed = false
                        window.makeKeyAndOrderFront(nil)
                        self.pluginEditorWindows[key] = window
                    }
                }
            case "getPluginParameters":
                let trackID = payload["trackID"] as? String ?? "1"
                let index = payload["index"] as? Int ?? 0
                let parameters = audioEngine.pluginParameters(trackID: trackID, index: index)
                if let data = try? JSONSerialization.data(withJSONObject: parameters),
                   let json = String(data: data, encoding: .utf8) {
                    sendToWeb("window.ecAudioPluginParametersLoaded", values: ["trackID": trackID, "index": String(index), "json": json])
                }
            case "setPluginParameter":
                audioEngine.setPluginParameter(trackID: payload["trackID"] as? String ?? "1",
                    index: payload["index"] as? Int ?? 0,
                    address: AUParameterAddress(payload["address"] as? UInt64 ?? 0),
                    value: Float(payload["value"] as? Double ?? 0))
            case "commitPluginParameters":
                persistPluginState()
            case "setPluginBypass":
                let trackID = payload["trackID"] as? String ?? "1"
                audioEngine.setPluginBypass(trackID: trackID, index: payload["index"] as? Int ?? 0,
                    bypassed: payload["bypassed"] as? Bool ?? false)
                persistPluginState()
                sendPluginChain(trackID: trackID)
            case "removePlugin":
                let trackID = payload["trackID"] as? String ?? "1"
                audioEngine.removePlugin(trackID: trackID, index: payload["index"] as? Int ?? 0)
                persistPluginState()
                sendPluginChain(trackID: trackID)
            case "movePlugin":
                let trackID = payload["trackID"] as? String ?? "1"
                audioEngine.movePlugin(trackID: trackID, from: payload["from"] as? Int ?? 0, to: payload["to"] as? Int ?? 0)
                persistPluginState()
                sendPluginChain(trackID: trackID)
            case "setLoop": audioEngine.setLoop(startSeconds: payload["startSeconds"] as? Double ?? 0, endSeconds: payload["endSeconds"] as? Double ?? 1)
            case "clearLoop": audioEngine.clearLoop()
            case "trackPitch":
                let trackID = payload["trackID"] as? String ?? "1"
                let semitones = Float(payload["semitones"] as? Double ?? 0)
                if let regionID = payload["regionID"] as? String, !regionID.isEmpty {
                    audioEngine.setRegionPitchSemitones(semitones, trackID: trackID, regionID: regionID)
                    var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                    var regions = project["audioRegions"] as? [String: [[String: Any]]] ?? [:]
                    if var clips = regions[trackID], let index = clips.firstIndex(where: { ($0["id"] as? String) == regionID }) {
                        clips[index]["pitch"] = Double(semitones); regions[trackID] = clips; project["audioRegions"] = regions
                        var metadata = project["audioMeta"] as? [String: [String: Any]] ?? [:]; metadata[trackID] = clips[index]; project["audioMeta"] = metadata
                        UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                    }
                } else { audioEngine.setPitchSemitones(semitones, trackID: trackID) }
            case "trackVolume": audioEngine.setVolume(Float(payload["value"] as? Double ?? 1), trackID: payload["trackID"] as? String ?? "1")
            case "trackSendLevel": audioEngine.setSendLevel(Float(payload["value"] as? Double ?? 0), trackID: payload["trackID"] as? String ?? "1")
            case "trackGroup": audioEngine.setGroup(payload["group"] as? String ?? "Stereo Out", trackID: payload["trackID"] as? String ?? "1")
            case "auxVolume": audioEngine.setAuxVolume(Float(payload["value"] as? Double ?? 1))
            case "auxPan": audioEngine.setAuxPan(Float(payload["value"] as? Double ?? 0))
            case "auxReverb": audioEngine.setAuxReverb(payload["enabled"] as? Bool ?? false)
            case "masterEQ": audioEngine.setMasterEQEnabled(payload["enabled"] as? Bool ?? false)
            case "masterLimiter": audioEngine.setMasterLimiterEnabled(payload["enabled"] as? Bool ?? false)
            case "resetMixer": audioEngine.resetMixer()
            case "applyMixerState":
                if let state = payload["state"] as? [String: Any] {
                    audioEngine.applyMixerState(state)
                    var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                    project["mixerState"] = state
                    UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                }
            case "trackMute":
                let trackID = payload["trackID"] as? String ?? "1"
                if trackID == "master" { audioEngine.setMasterMuted(payload["muted"] as? Bool ?? false) }
                else if trackID == "aux" { audioEngine.setAuxMuted(payload["muted"] as? Bool ?? false) }
                else { audioEngine.setMuted(payload["muted"] as? Bool ?? false, trackID: trackID) }
            case "trackPan":
                let trackID = payload["trackID"] as? String ?? "1"
                if trackID == "master" { audioEngine.setMasterPan(Float(payload["value"] as? Double ?? 0)) }
                else { audioEngine.setPan(Float(payload["value"] as? Double ?? 0), trackID: trackID) }
            case "masterPan": audioEngine.setMasterPan(Float(payload["value"] as? Double ?? 0))
            case "masterMute": audioEngine.setMasterMuted(payload["muted"] as? Bool ?? false)
            case "masterVolume": audioEngine.setMasterVolume(Float(payload["value"] as? Double ?? 0.85))
            case "trackEQ": audioEngine.setEQEnabled(payload["enabled"] as? Bool ?? false, trackID: payload["trackID"] as? String ?? "1")
            case "trackCompressor": audioEngine.setCompressorEnabled(payload["enabled"] as? Bool ?? false, trackID: payload["trackID"] as? String ?? "1")
            case "trackEQBand": audioEngine.setEQBand(payload["band"] as? Int ?? 0, frequency: Float(payload["frequency"] as? Double ?? 1000), gain: Float(payload["gain"] as? Double ?? 0), trackID: payload["trackID"] as? String ?? "1")
            default: break
            }
        } catch {
            sendToWeb("window.ecAudioError", values: ["message": error.localizedDescription])
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }
}
