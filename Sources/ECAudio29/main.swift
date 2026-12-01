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
        audioEngine.onRecordingFinished = { [weak self] path, name in
            DispatchQueue.main.async {
                self?.sendToWeb("window.ecAudioRecordingFinished", values: ["path": path, "name": name])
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

        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        let common = """
        (() => {
          const send = (action, payload = {}) => {
            try { window.webkit.messageHandlers.ecAudio.postMessage({action, payload}); } catch (_) {}
          };
          window.__ecAudioSend = send;
          document.addEventListener('keydown', (event) => {
            if (event.key && event.key.toLowerCase() === 'x' && !['INPUT','TEXTAREA','SELECT'].includes((document.activeElement && document.activeElement.tagName) || '')) {
              event.preventDefault(); event.stopImmediatePropagation(); send('toggleMixer');
            }
            if (event.key === 'Escape' && \(screen == "settings" ? "true" : "false")) { event.preventDefault(); send('showInterface'); }
          }, true);
        """
        let pageSpecific: String
        switch screen {
        case "project", "trackType":
            pageSpecific = "window.closeWindow = function() { window.__ecAudioSend('showProject'); };"
        case "interface":
            pageSpecific = """
              window.openSettings = function() { window.__ecAudioSend('showSettings'); };
              window.openMixer = function() { window.__ecAudioSend('toggleMixer'); };
            """
        case "mixer":
            pageSpecific = "window.closeMixer = function() { window.__ecAudioSend('toggleMixer'); };"
        case "settings":
            pageSpecific = "window.saveSettings = function() { window.__ecAudioSend('showInterface'); };"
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

    private func chooseAudioFile(trackID: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.audioEngine.importAudio(url: url, trackID: trackID)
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
            case "saveProject": break
            case "showProject": showScreen("project")
            case "showTrackType": showScreen("trackType")
            case "showInterface": showScreen("interface")
            case "showSettings": showScreen("settings")
            case "toggleMixer":
                if currentScreen == "interface" { showScreen("mixer") }
                else if currentScreen == "mixer" { showScreen("interface") }
            case "importAudio": chooseAudioFile(trackID: payload["trackID"] as? String ?? "1")
            case "play": try audioEngine.play()
            case "stop": audioEngine.stopPlayback()
            case "startRecording": try audioEngine.startRecording(trackID: payload["trackID"] as? String ?? "1")
            case "stopRecording": audioEngine.stopRecording()
            case "trackVolume": audioEngine.setVolume(Float(payload["value"] as? Double ?? 1), trackID: payload["trackID"] as? String ?? "1")
            case "trackPan": audioEngine.setPan(Float(payload["value"] as? Double ?? 0), trackID: payload["trackID"] as? String ?? "1")
            case "trackMute": audioEngine.setMuted(payload["muted"] as? Bool ?? false, trackID: payload["trackID"] as? String ?? "1")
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
