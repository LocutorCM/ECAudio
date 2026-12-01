import AppKit
import WebKit
import AVFoundation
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
        audioEngine.onRecordingFinished = { [weak self] path, name, trackID in
            guard let self else { return }
            var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
            var files = project["audioFiles"] as? [String: String] ?? [:]
            files[trackID] = path
            project["audioFiles"] = files
            UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
            DispatchQueue.main.async {
                self.sendToWeb("window.ecAudioRecordingFinished", values: ["path": path, "name": name, "trackID": trackID])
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
          try { localStorage.setItem('ecAudio29.project', JSON.stringify(window.__ecAudioProject)); localStorage.setItem('ecAudio29.settings', JSON.stringify(window.__ecAudioSettings)); } catch (_) {}
          document.addEventListener('keydown', (event) => {
            if (event.key && event.key.toLowerCase() === 'x' && !['INPUT','TEXTAREA','SELECT'].includes((document.activeElement && document.activeElement.tagName) || '')) {
              event.preventDefault(); event.stopImmediatePropagation(); send('toggleMixer');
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
                const project={
                  name,templateName,template,
                  tempo:Math.max(40,Math.min(300,Number(document.getElementById('bpm')?.value||120))),
                  key:document.getElementById('tono')?.value||'Do mayor',
                  createdAt:new Date().toISOString()
                };
                window.__ecAudioProject=project;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));localStorage.setItem('ecAudio29.recentProject',JSON.stringify(project));}catch(_){}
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
                project.trackSetup=setup;project.trackCount=1;
                window.__ecAudioProject=project;
                try{localStorage.setItem('ecAudio29.project',JSON.stringify(project));}catch(_){}
                window.__ecAudioSend('createTracks',{count:1,trackSetup:setup});
                window.__ecAudioSend('showInterface',{project});
              };
              window.closeWindow=function(){window.__ecAudioSend('showProject');};
            """
        case "interface":
            pageSpecific = """
              let ecPlaying = false, ecRecording = false, ecTimer = 0, ecLastFrame = 0, ecPosition = 0, ecArmedTrack = '1';
              const ecSend = (action, payload = {}) => window.__ecAudioSend(action, payload);
              window.ecSetArmedTrack = id => { ecArmedTrack = String(id || '1'); };
              const projectTempo = Math.max(40,Math.min(300,Number(window.__ecAudioProject?.tempo)||120));
              const bpmControl = document.getElementById('ecBpm');
              if (bpmControl) { bpmControl.value=String(projectTempo); bpmControl.dispatchEvent(new Event('change',{bubbles:true})); }
              window.toggleLoop = function() { document.getElementById('ecLoop')?.click(); };
              const cycleButton = document.querySelector('.transport .tbtn:last-of-type');
              if (cycleButton) cycleButton.onclick = window.toggleLoop;
              window.togglePlay = function() {
                ecPlaying = !ecPlaying;
                document.getElementById('btnPlay')?.classList.toggle('on-play', ecPlaying);
                if (ecPlaying) {
                  ecSend('play');
                  ecLastFrame = 0;
                  const tick = (now) => {
                    if (!ecPlaying) return;
                    if (ecLastFrame) {
                      const delta = Math.min(50, now - ecLastFrame);
                      ecPosition = (ecPosition + delta * 0.05) % 900;
                      const head = document.getElementById('playhead');
                      if (head) head.style.transform = 'translate3d(' + ecPosition + 'px,0,0)';
                      if (window.ecApplyAutomationAt) window.ecApplyAutomationAt(ecPosition);
                      const bar = document.getElementById('lcdBar');
                      if (bar) bar.textContent = String(Math.floor(ecPosition / 80) + 1).padStart(3, '0') + ' 1 1';
                    }
                    ecLastFrame = now;
                    ecTimer = requestAnimationFrame(tick);
                  };
                  ecTimer = requestAnimationFrame(tick);
                } else { cancelAnimationFrame(ecTimer); ecSend('stop'); }
              };
              window.stop = function() {
                ecPlaying = false; cancelAnimationFrame(ecTimer); ecSend('stop');
                document.getElementById('btnPlay')?.classList.remove('on-play');
                ecPosition = 0;
                const head = document.getElementById('playhead'); if (head) head.style.left = '0px';
                const bar = document.getElementById('lcdBar'); if (bar) bar.textContent = '001 1 1';
              };
              window.toStart = window.stop;
              window.back = function() { ecPosition = Math.max(0, ecPosition - 80); const h=document.getElementById('playhead'); if(h)h.style.left=ecPosition+'px'; };
              window.toggleRec = function() {
                ecRecording = !ecRecording;
                document.getElementById('btnRec')?.classList.toggle('on-rec', ecRecording);
                ecSend(ecRecording ? 'startRecording' : 'stopRecording', {trackID: ecArmedTrack});
              };
              window.toggleMS = function(id) {
                const el = document.getElementById(id); if (!el) return;
                if (id.startsWith('m')) {
                  el.classList.toggle('m-on');
                  ecSend('trackMute', {trackID:'1', muted:el.classList.contains('m-on')});
                } else if (id.startsWith('s')) {
                  el.classList.toggle('s-on');
                  document.querySelectorAll('.strip .ms[id^="m"]').forEach(m => {
                    const muted = el.classList.contains('s-on') && m.id !== 'm1';
                    m.classList.toggle('m-on', muted);
                    ecSend('trackMute', {trackID:m.id.slice(1), muted});
                  });
                }
              };
              window.openSettings = function() { ecSend('showSettings'); };
              window.openMixer = function() { ecSend('toggleMixer'); };
              const recordArm = document.querySelector('.th-left button:nth-of-type(3)');
              if (recordArm) { recordArm.title='Armar grabación'; recordArm.onclick=()=>{ecArmedTrack='1';recordArm.classList.toggle('r-on');}; }
              const setup = window.__ecAudioProject?.trackSetup || {};
              const initialCount = Math.max(1,Math.min(64,Number(setup.count||window.__ecAudioProject?.trackCount||1)));
              const firstTrack = document.querySelector('.track-head');
              if (firstTrack) {
                firstTrack.dataset.trackId='1';
                const title=firstTrack.querySelector('.th-name');
                if(title)title.textContent=setup.name||((setup.typeName||'Audio')+' 1');
                const subtitle=firstTrack.querySelector('.th-sub');
                if(subtitle)subtitle.textContent=(setup.typeName||'Audio')+' • '+(setup.input||'Input 1')+' • '+(setup.format||'Mono');
                if(setup.color)firstTrack.style.setProperty('--track-color',setup.color);
              }
              if (typeof window.ecAddTrackFromMixer === 'function') {
                for(let id=2;id<=initialCount;id++) window.ecAddTrackFromMixer({id:String(id),name:(setup.typeName||'Audio')+' '+id,input:setup.input||('Input '+id)});
              }
              if (setup.record && firstTrack) {
                const arm=firstTrack.querySelector('.th-left .ms:nth-child(3)');
                if(arm){ecArmedTrack='1';arm.classList.add('r-on');}
              }
              if (setup.monitor) ecSend('inputMonitor',{enabled:true});
              window.ecAudioFileImported = ({name, trackID}) => {
                const id = String(trackID || '1');
                const lane = document.querySelector('.track-head[data-track-id="' + id + '"] .lane') || document.getElementById('lane');
                if (!lane) return;
                const live = lane.querySelector('.live-recording-region');
                if (live) {
                  live.classList.remove('live-recording-region');
                  live.classList.add('imported-region');
                  const caption = live.querySelector('small');
                  if (caption) caption.textContent = name || 'Grabación terminada';
                } else {
                  const region = document.createElement('div'); region.className='region imported-region';
                  region.style.left='8px'; region.textContent=name || 'Audio importado';
                  lane.appendChild(region);
                }
                const row = lane.closest('.track-head');
                const sub=row?.querySelector('.th-sub'); if(sub)sub.textContent='Audio • '+(name||'archivo');
              };
              window.ecAudioRecordingFinished = ({name, path}) => {
                ecRecording=false; document.getElementById('btnRec')?.classList.remove('on-rec');
                window.ecAudioFileImported({name, path, trackID:ecArmedTrack});
              };
              window.ecAudioError = ({message}) => {
                alert('EC Audio 29: ' + message);
                ecRecording=false; document.getElementById('btnRec')?.classList.remove('on-rec');
              };
              const fader = document.getElementById('fCap1'), faderTrack = document.getElementById('fTrack1');
              if (fader && faderTrack) {
                let dragging=false;
                fader.addEventListener('mousedown', e=>{dragging=true;e.preventDefault();});
                window.addEventListener('mouseup',()=>dragging=false);
                window.addEventListener('mousemove',e=>{
                  if(!dragging)return;
                  const r=faderTrack.getBoundingClientRect(), y=Math.max(0,Math.min(r.height-33,e.clientY-r.top));
                  fader.style.top=y+'px'; ecSend('trackVolume',{trackID:'1',value:1.5*(1-y/(r.height-33))});
                });
              }
              const masterKnob=document.getElementById('masterKnob'), masterSlider=document.getElementById('masterSlider');
              if(masterKnob && masterSlider){
                let dragging=false;
                masterKnob.addEventListener('mousedown',e=>{dragging=true;e.preventDefault();});
                window.addEventListener('mouseup',()=>dragging=false);
                window.addEventListener('mousemove',e=>{
                  if(!dragging)return;
                  const r=masterSlider.getBoundingClientRect(),x=Math.max(0,Math.min(r.width-18,e.clientX-r.left));
                  masterKnob.style.left=x+'px';masterKnob.style.right='auto';ecSend('masterVolume',{value:1.5*x/(r.width-18)});
                });
              }
              const wireTrackControl = (id, action, min, max, scale) => {
                const el=document.getElementById(id); if(!el)return;
                let dragging=false,startY=0,startValue=0,value=0;
                el.addEventListener('mousedown',e=>{dragging=true;startY=e.clientY;startValue=value;e.preventDefault();});
                window.addEventListener('mouseup',()=>dragging=false);
                window.addEventListener('mousemove',e=>{
                  if(!dragging)return;
                  value=Math.max(min,Math.min(max,startValue+(startY-e.clientY)*scale));
                  el.style.transform='rotate('+(value*1.35)+'deg)';
                  const normalized=action==='trackPan'?value/100:Math.pow(10,((value/100)*6)/20);
                  ecSend(action,{trackID:'1',value:normalized});
                });
                el.addEventListener('dblclick',()=>{value=0;el.style.transform='rotate(0deg)';ecSend(action,{trackID:'1',value:action==='trackPan'?0:1});});
              };
              wireTrackControl('pan1','trackPan',-100,100,0.8);
            """
        case "mixer":
            pageSpecific = """
              window.closeMixer = function() { window.__ecAudioSend('toggleMixer'); };
              window.ecAudioError = ({message}) => alert('EC Audio 29: ' + message);
            """
        case "settings":
            pageSpecific = """
              window.closeSettings = function() { window.__ecAudioSend('showInterface'); };
              window.ecAudioDevicesLoaded = function(data) {
                const devices = JSON.parse(data.json || '{}');
                const fill = (id, list, selected) => {
                  const select = document.getElementById(id); if (!select) return;
                  select.innerHTML = '';
                  list.forEach(device => {
                    const option = document.createElement('option');
                    option.value = device.uid; option.textContent = device.name;
                    select.appendChild(option);
                  });
                  if (selected && Array.from(select.options).some(o => o.value === selected)) select.value = selected;
                };
                fill('outputDevice', devices.output || [], window.__ecAudioSettings.outputDevice || '');
                fill('inputDevice', devices.input || [], window.__ecAudioSettings.inputDevice || '');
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

    private func restoreAudioFiles() {
        let project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        let files = project["audioFiles"] as? [String: String] ?? [:]
        for (trackID, path) in files {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { continue }
            do { try audioEngine.importAudio(url: url, trackID: trackID) }
            catch { NSLog("Could not restore audio %@: %@", path, error.localizedDescription) }
        }
    }

    private func chooseAudioFile(trackID: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.audioEngine.importAudio(url: url, trackID: trackID)
                var project = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
                var files = project["audioFiles"] as? [String: String] ?? [:]
                files[trackID] = url.path
                project["audioFiles"] = files
                UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
                self.sendToWeb("window.ecAudioFileImported", values: ["path": url.path, "name": url.lastPathComponent, "trackID": trackID])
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
            case "getAudioDevices":
                let devices = audioEngine.availableAudioDevices()
                if let data = try? JSONSerialization.data(withJSONObject: devices), let json = String(data: data, encoding: .utf8) {
                    sendToWeb("window.ecAudioDevicesLoaded", values: ["json": json])
                }
            case "applySettings":
                var preferences = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
                for (key, value) in payload { preferences[key] = value }
                UserDefaults.standard.set(preferences, forKey: "ECAudio29.Settings")
                try audioEngine.applySettings(preferences)
                if let enabled = preferences["monitor"] as? Bool { try audioEngine.setInputMonitoring(enabled) }
            case "metronomeSetting":
                var preferences = UserDefaults.standard.dictionary(forKey: "ECAudio29.Settings") ?? [:]
                preferences["swMetro"] = payload["enabled"] as? Bool ?? false
                UserDefaults.standard.set(preferences, forKey: "ECAudio29.Settings")
            case "createTrack":
                audioEngine.ensureTrack(payload["trackID"] as? String ?? "1")
            case "createTracks":
                let count = max(1, min(64, payload["count"] as? Int ?? 1))
                for id in 1...count { audioEngine.ensureTrack(String(id)) }
            case "showProject": showScreen("project")
            case "showTrackType": showScreen("trackType")
            case "showInterface": showScreen("interface")
            case "showSettings": showScreen("settings")
            case "toggleMixer":
                if currentScreen == "interface" {
                    webView.evaluateJavaScript("window.toggleMixerPanel && window.toggleMixerPanel()", completionHandler: nil)
                } else if currentScreen == "mixer" {
                    showScreen("interface")
                }
            case "importAudio": chooseAudioFile(trackID: payload["trackID"] as? String ?? "1")
            case "play": try audioEngine.play()
            case "stop": audioEngine.stopPlayback()
            case "inputMonitor": try audioEngine.setInputMonitoring(payload["enabled"] as? Bool ?? false)
            case "startRecording": try audioEngine.startRecording(trackID: payload["trackID"] as? String ?? "1")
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
                        case .success(let name): self?.sendToWeb("window.ecAudioPluginLoaded", values: ["name": name])
                        case .failure(let error): self?.sendToWeb("window.ecAudioError", values: ["message": error.localizedDescription])
                        }
                    }
                }
            case "setLoop": audioEngine.setLoop(startSeconds: payload["startSeconds"] as? Double ?? 0, endSeconds: payload["endSeconds"] as? Double ?? 1)
            case "clearLoop": audioEngine.clearLoop()
            case "trackPitch": audioEngine.setPitchSemitones(Float(payload["semitones"] as? Double ?? 0), trackID: payload["trackID"] as? String ?? "1")
            case "trackVolume": audioEngine.setVolume(Float(payload["value"] as? Double ?? 1), trackID: payload["trackID"] as? String ?? "1")
            case "trackSendLevel": audioEngine.setSendLevel(Float(payload["value"] as? Double ?? 0), trackID: payload["trackID"] as? String ?? "1")
            case "trackGroup": audioEngine.setGroup(payload["group"] as? String ?? "Stereo Out", trackID: payload["trackID"] as? String ?? "1")
            case "auxVolume": audioEngine.setAuxVolume(Float(payload["value"] as? Double ?? 1))
            case "auxPan": audioEngine.setAuxPan(Float(payload["value"] as? Double ?? 0))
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
