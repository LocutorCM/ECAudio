import AppKit
import WebKit

@main
struct ECAudio29App {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var currentScreen = "logo"
    private var webDirectory: URL {
        Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.userContentController.add(self, name: "ecAudio")

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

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

        // The HTML artwork already contains its own Logic-style traffic lights.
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
        let files = [
            "logo": "logo.html",
            "project": "proyecto.html",
            "trackType": "tipo-pista.html",
            "interface": "interfaz.html",
            "mixer": "mixer.html",
            "settings": "ajustes.html"
        ]
        guard let file = files[screen] else { return }

        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        let script = bridgeScript(for: screen)
        controller.addUserScript(WKUserScript(
            source: script,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))

        let url = webDirectory.appendingPathComponent(file)
        webView.loadFileURL(url, allowingReadAccessTo: webDirectory)
    }

    private func bridgeScript(for screen: String) -> String {
        let common = """
        (() => {
          const send = (action, payload = {}) => {
            try { window.webkit.messageHandlers.ecAudio.postMessage({action, payload}); } catch (_) {}
          };
          window.__ecAudioSend = send;
          document.addEventListener('keydown', (event) => {
            if (event.key && event.key.toLowerCase() === 'x' &&
                !['INPUT','TEXTAREA','SELECT'].includes((document.activeElement && document.activeElement.tagName) || '')) {
              event.preventDefault();
              event.stopImmediatePropagation();
              send('toggleMixer');
            }
            if (event.key === 'Escape' && \(screen == "settings" ? "true" : "false")) {
              event.preventDefault();
              send('showInterface');
            }
          }, true);
        """
        let pageSpecific: String
        switch screen {
        case "project":
            pageSpecific = """
              window.closeWindow = function() { window.__ecAudioSend('showProject'); };
            """
        case "trackType":
            pageSpecific = """
              window.closeWindow = function() { window.__ecAudioSend('showProject'); };
            """
        case "interface":
            pageSpecific = """
              window.openSettings = function() { window.__ecAudioSend('showSettings'); };
              window.openMixer = function() { window.__ecAudioSend('toggleMixer'); };
            """
        case "mixer":
            pageSpecific = """
              window.closeMixer = function() { window.__ecAudioSend('toggleMixer'); };
            """
        case "settings":
            pageSpecific = """
              window.saveSettings = function() { window.__ecAudioSend('showInterface'); };
            """
        default:
            pageSpecific = ""
        }
        let storedProject = UserDefaults.standard.dictionary(forKey: "ECAudio29.Project") ?? [:]
        let projectData = (try? JSONSerialization.data(withJSONObject: storedProject, options: [.fragmentsAllowed])) ?? Data("{}".utf8)
        let projectJSON = String(data: projectData, encoding: .utf8) ?? "{}"
        let bootstrap = "window.__ecAudioProject = \(projectJSON);\n"
        return bootstrap + common + pageSpecific + "})();"
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        let payload = body["payload"] as? [String: Any] ?? [:]
        if let project = payload["project"] as? [String: Any] {
            UserDefaults.standard.set(project, forKey: "ECAudio29.Project")
        }
        switch action {
        case "saveProject": break
        case "showProject": showScreen("project")
        case "showTrackType": showScreen("trackType")
        case "showInterface": showScreen("interface")
        case "showSettings": showScreen("settings")
        case "toggleMixer":
            if currentScreen == "interface" { showScreen("mixer") }
            else if currentScreen == "mixer" { showScreen("interface") }
        default: break
        }
    }
}
