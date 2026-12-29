import WebKit

/// Přečte data, která dosavadní webová verze appky uložila v telefonu (localStorage stránky kcal-topaz.vercel.app).
/// Jen čte, nic v nich nemění ani nemaže.
@MainActor
enum WebImport {
    static let mealsKey = "kalorie-personal-v1"
    static let weightsKey = "eternity:weights:v1"
    private static let profileKey = "kalorie:profile:v2"
    private static let reviewKey = "eternity:review-seen"
    private static let origin = URL(string: "https://kcal-topaz.vercel.app/")!

    /// nil = nepodařilo se přečíst, prázdné = stará data v telefonu nejsou
    static func read(in view: UIView) async -> [String: String]? {
        let page = Page(in: view)
        defer { page.close() }
        // prázdná stránka se stejnou adresou má přístup ke stejnému úložišti a nepotřebuje internet
        let local = await page.storage { $0.loadHTMLString("<html><body></body></html>", baseURL: origin) }
        if let local, local[mealsKey] != nil { return local }
        // pojistka: skutečný soubor z webu
        let online = await page.storage { $0.load(URLRequest(url: origin.appending(path: "apple-touch-icon.png"), timeoutInterval: 6)) }
        if let online, !online.isEmpty { return online }
        return local ?? online
    }

    static func parse(_ web: [String: String]) -> AppData? {
        struct Saved: Decodable { let state: AppData }
        func decode<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            guard let raw = web[key]?.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(type, from: raw)
        }
        var out = AppData()
        if web[mealsKey] != nil {
            guard let saved = decode(mealsKey, Saved.self) else { return nil }
            out = saved.state
        }
        out.weights = (decode(weightsKey, [Lossy<WeightEntry>].self) ?? []).compactMap(\.value).sorted { $0.date < $1.date }
        out.profile = decode(profileKey, Profile.self)
        out.reviewSeen = web[reviewKey]
        return out
    }

    /// Nezměněná kopie toho, co se přečetlo.
    static func backUp(_ web: [String: String]) {
        guard let raw = try? JSONEncoder().encode(web) else { return }
        try? raw.write(to: URL.applicationSupportDirectory.appending(path: "eternity-web-zaloha.json"), options: .atomic)
    }

    /// Jen pro test převodu v simulátoru: uloží ukázková data do skutečné stránky, jako by je tam nechala stará appka.
    static func seedForTest(in view: UIView) async -> Bool {
        struct Saved: Encodable { let state: AppData; let version = 3 }
        let demo = Demo.data("typical")
        guard let state = try? JSONEncoder().encode(Saved(state: demo)), let weights = try? JSONEncoder().encode(demo.weights) else { return false }
        let page = Page(in: view)
        defer { page.close() }
        var ready = false
        for _ in 0..<3 where !ready {
            ready = await page.storage({ $0.load(URLRequest(url: origin.appending(path: "apple-touch-icon.png"))) }) != nil
        }
        guard ready else { return false }
        let js = "localStorage.setItem('\(mealsKey)', atob64('\(state.base64EncodedString())')); localStorage.setItem('\(weightsKey)', atob64('\(weights.base64EncodedString())')); true"
        let helper = "function atob64(t){return new TextDecoder().decode(Uint8Array.from(atob(t),c=>c.charCodeAt(0)))};"
        let ok = (try? await page.web.evaluateJavaScript(helper + js)) as? Bool
        try? await Task.sleep(for: .seconds(2))
        return ok == true
    }

    private final class Page: NSObject, WKNavigationDelegate {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        private var waiting: CheckedContinuation<Bool, Never>?
        private var turn = 0

        init(in view: UIView) {
            super.init()
            web.navigationDelegate = self
            web.alpha = 0.01
            web.isUserInteractionEnabled = false
            view.insertSubview(web, at: 0)
        }

        func close() { web.stopLoading(); web.removeFromSuperview() }

        func storage(_ start: (WKWebView) -> Void) async -> [String: String]? {
            turn += 1
            let mine = turn
            let loaded = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                waiting = c
                start(web)
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                    if self?.turn == mine { self?.finish(false) }
                }
            }
            guard loaded else { return nil }
            let js = "JSON.stringify(Object.fromEntries(Object.keys(localStorage).map(k => [k, localStorage.getItem(k)])))"
            guard let text = (try? await web.evaluateJavaScript(js)) as? String, let raw = text.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode([String: String].self, from: raw)
        }

        private func finish(_ ok: Bool) {
            let c = waiting
            waiting = nil
            c?.resume(returning: ok)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
    }
}
