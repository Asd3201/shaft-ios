import UIKit
import WebKit

/// 工程算量：用 WKWebView 承载本地网页，计算全在 JS 里做。
final class WebViewController: UIViewController {

    private var webView: WKWebView!

    private let bg = UIColor(red: 0.949, green: 0.957, blue: 0.969, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg

        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.websiteDataStore = WKWebsiteDataStore.default()
        let ucc = WKUserContentController()
        ucc.add(self, name: "shareImage")
        ucc.add(self, name: "shareFile")
        ucc.add(self, name: "backup")
        conf.userContentController = ucc

        let wv = WKWebView(frame: view.bounds, configuration: conf)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.uiDelegate = self
        wv.navigationDelegate = self
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsBackForwardNavigationGestures = false
        wv.isOpaque = false
        wv.backgroundColor = bg
        wv.scrollView.backgroundColor = bg
        wv.scrollView.bounces = false
        view.addSubview(wv)
        webView = wv

        loadLocalPage()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    private func loadLocalPage() {
        let bundle = Bundle.main
        let url = bundle.url(forResource: "index", withExtension: "html", subdirectory: "www")
            ?? bundle.url(forResource: "index", withExtension: "html")
        guard let fileURL = url else {
            let label = UILabel(frame: view.bounds)
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .darkGray
            label.text = "资源缺失：www/index.html"
            view.addSubview(label)
            return
        }
        webView.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
    }

    // MARK: - 分享

    private func presentShare(_ url: URL) {
        let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = ac.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        }
        present(ac, animated: true)
    }

    private func alert(_ title: String, _ body: String) {
        let a = UIAlertController(title: title, message: body, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }

    /// 出图：base64 → 临时文件 → 分享面板（发微信 / 存文件）
    private func exportImage(dataUrl: String, filename: String) {
        var b64 = dataUrl
        if let range = b64.range(of: "base64,") { b64 = String(b64[range.upperBound...]) }
        guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
              let image = UIImage(data: data) else {
            alert("出图失败", "图片数据无法解析")
            return
        }
        let isJPEG = data.count > 2 && data[0] == 0xFF && data[1] == 0xD8
        var base = filename
        if let dot = base.lastIndex(of: ".") { base = String(base[base.startIndex..<dot]) }
        let safeName = (base.isEmpty ? "算量单" : base).replacingOccurrences(of: "/", with: "-")
            + "." + (isJPEG ? "jpg" : "png")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        do {
            try data.write(to: url, options: .atomic)
            _ = image
            presentShare(url)
        } catch {
            alert("保存失败", error.localizedDescription)
        }
    }

    /// 导出文本文件（CSV），原生补 BOM，Excel 打开不乱码
    private func exportText(text: String, filename: String) {
        var base = filename
        if let dot = base.lastIndex(of: ".") { base = String(base[base.startIndex..<dot]) }
        let safeName = (base.isEmpty ? "导出" : base).replacingOccurrences(of: "/", with: "-") + ".csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        var body = text
        if !body.hasPrefix("\u{FEFF}") { body = "\u{FEFF}" + body }
        do {
            try body.data(using: .utf8)?.write(to: url, options: .atomic)
            presentShare(url)
        } catch {
            alert("导出失败", error.localizedDescription)
        }
    }

    private func exportBackup(_ json: String) {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyyMMdd-HHmm"
        let name = "算量备份-\(df.string(from: Date())).json"
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent(name)
        do {
            try json.data(using: .utf8)?.write(to: url, options: .atomic)
            presentShare(url)
        } catch {
            alert("备份失败", error.localizedDescription)
        }
    }
}

// MARK: - JS -> 原生

extension WebViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        let body = message.body as? [String: Any]
        switch message.name {
        case "shareImage":
            if let dataUrl = body?["dataUrl"] as? String {
                exportImage(dataUrl: dataUrl, filename: (body?["filename"] as? String) ?? "算量单.png")
            }
        case "shareFile":
            if let text = body?["text"] as? String {
                exportText(text: text, filename: (body?["filename"] as? String) ?? "算量明细.csv")
            }
        case "backup":
            if let json = message.body as? String { exportBackup(json) }
        default:
            break
        }
    }
}

// MARK: - alert / confirm / prompt

extension WebViewController: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "好", style: .default) { _ in
            completionHandler(a.textFields?.first?.text)
        })
        present(a, animated: true)
    }
}

// MARK: - 只允许本地页面

extension WebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL || url.scheme == "about" {
            decisionHandler(.allow)
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        decisionHandler(.cancel)
    }
}