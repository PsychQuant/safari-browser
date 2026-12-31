import AppKit
import WebKit
import XCTest
@testable import SafariBrowser

/// Public WKUIDelegate supplies an owned URL without displaying a chooser.
/// This exercises real WebKit File metadata, not Safari's AX/menu pipeline.
@MainActor
final class NativeUploadWebKitTests: XCTestCase {
    func testRealFileMetadataPassesProductionValidator() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(".upload-webkit-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        for seconds in [1_700_000_000.001, 1_700_000_000.627, 1_700_000_000.999, -1.999, -1.9995, -0.9995] {
            let file = directory.appendingPathComponent(".檔案 ' café.txt")
            try Data("owned fixture".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path)
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let size = try XCTUnwrap(attributes[.size] as? NSNumber).int64Value
            let date = try XCTUnwrap(attributes[.modificationDate] as? Date)
            let expected = try NativeUploadFile.milliseconds(date)
            let probe = UploadWebKitMetadataProbe(file: file, size: size, milliseconds: expected)
            let text = try await probe.run()
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertEqual(result["verdict"] as? String, probe.receiptToken, "actual WebKit metadata: \(text), expected mtime=\(expected)")
            XCTAssertEqual(result["name"] as? String, file.lastPathComponent)
            XCTAssertEqual((result["size"] as? NSNumber)?.int64Value, size)
            XCTAssertEqual(result["trusted"] as? Bool, true)
        }
    }

    /// WebKit says so when a dialog closes without a new file, also when the file is the one that the field holds.
    // spectra-scenario: file-upload / The file dialog is cancelled
    // spectra-scenario: file-upload / Cancel with an already matching file
    func testAClosedDialogWithoutANewFileIsSaid() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(".upload-cancel-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        try Data("owned fixture".utf8).write(to: file)
        let chosen = try NativeUploadFile(path: file.path)
        for holdsIt in [false, true] {
            let probe = UploadWebKitMetadataProbe(file: file, size: chosen.size, milliseconds: chosen.modificationTimeMilliseconds, holdsIt: holdsIt, cancels: !holdsIt)
            let text = try await probe.run()
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertEqual(result["verdict"] as? String, "CANCELLED", "the field holds it: \(holdsIt): \(text)")
            XCTAssertEqual(result["trusted"] as? Bool, true)
        }
    }

    // spectra-scenario: file-upload / Application consumes the selected file immediately
    // spectra-scenario: file-upload / Input event precedes change
    func testPageConsumptionAfterTrustedDelivery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(".upload-consumption-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        try Data("owned fixture".utf8).write(to: file)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        let date = try XCTUnwrap(attrs[.modificationDate] as? Date)
        let expected = try NativeUploadFile.milliseconds(date)
        for pageEvent in ["input", "change"] {
        for mutation in ["event.target.value='';", "event.target.replaceWith(event.target.cloneNode());", "history.pushState({},'', '#received');"] {
            let probe = UploadWebKitMetadataProbe(file: file, size: 13, milliseconds: expected, afterSelection: mutation, pageEvent: pageEvent)
            let text = try await probe.run()
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertEqual(result["verdict"] as? String, probe.receiptToken, "page consumption must preserve delivery evidence: \(mutation) → \(text)")
            XCTAssertEqual(result["trusted"] as? Bool, true)
        }
        }
    }

    func testRealNativeMetadataGettersIgnoreAfterInitializationOverrides() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(".upload-captured-getter-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        try Data("owned fixture".utf8).write(to: file) // 13 bytes, not expected 14.
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let date = try XCTUnwrap(attributes[.modificationDate] as? Date)
        let milliseconds = try NativeUploadFile.milliseconds(date)
        let probe = UploadWebKitMetadataProbe(file: file, size: 14, milliseconds: milliseconds, afterInitialization: """
        Object.defineProperty(Blob.prototype,'size',{get:function(){return 14;},configurable:true});
        Object.defineProperty(document.getElementById('fixture'),'files',{get:function(){return [{name:'owned.txt',size:14,lastModified:\(milliseconds)}];},configurable:true});
        """)
        let text = try await probe.run()
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(result["verdict"] as? String, "MISMATCH_SIZE", text)
        XCTAssertEqual(result["trusted"] as? Bool, true)
        XCTAssertNotEqual(result["verdict"] as? String, probe.receiptToken)
    }

    /// Characterizes a measured boundary, not a fixed vulnerability: a trusted
    /// DOM event has no immutable FileList payload. An earlier page listener can
    /// replace the real list before our observer. Native AX path authorization is
    /// independent; the receipt only binds metadata visible to this observer.
    // spectra-scenario: file-upload / Earlier capture listener replaces the genuine FileList
    func testReceiptObservesFileListAfterEarlierCaptureListener() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(".upload-prior-capture-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        try Data("owned fixture".utf8).write(to: file) // Delegate really delivers 13 bytes.
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let date = try XCTUnwrap(attributes[.modificationDate] as? Date)
        let milliseconds = try NativeUploadFile.milliseconds(date)
        let probe = UploadWebKitMetadataProbe(file: file, size: 14, milliseconds: milliseconds, beforeInitialization: """
        window.addEventListener('input', function(event){
          if(event.target.id!=='fixture' || !event.isTrusted) return;
          const original=event.target.files[0];
          const transfer=new DataTransfer();
          transfer.items.add(new File([new Uint8Array(14)],'owned.txt',{lastModified:\(milliseconds)}));
          event.target.files=transfer.files;
          window.fixturePriorCapture={nativeSize:original.size,replacementSize:event.target.files[0].size};
        }, true);
        """)
        let text = try await probe.run()
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let prior = try XCTUnwrap(result["priorCapture"] as? [String: Any])
        XCTAssertEqual((prior["nativeSize"] as? NSNumber)?.intValue, 13, text)
        XCTAssertEqual((prior["replacementSize"] as? NSNumber)?.intValue, 14, text)
        XCTAssertEqual(result["trusted"] as? Bool, true, text)
        XCTAssertEqual(result["verdict"] as? String, probe.receiptToken, text)
        // This must never be presented as proof of the delegate-delivered bytes.
        XCTAssertNotEqual(prior["nativeSize"] as? Int, prior["replacementSize"] as? Int)
    }

}

@MainActor
private final class UploadWebKitMetadataProbe: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private let file: URL
    private let size: Int64
    private let milliseconds: Int64
    private let afterSelection: String
    private let pageEvent: String
    private let afterInitialization: String
    private let beforeInitialization: String
    /// The field got the file before the upload begins.
    private let holdsIt: Bool
    private let cancels: Bool
    private let nonce = UUID().uuidString
    let receiptToken = "SB_UPLOAD_RECEIPT:" + UUID().uuidString
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<String, Error>?

    init(file: URL, size: Int64, milliseconds: Int64, afterSelection: String = "", pageEvent: String = "change", afterInitialization: String = "", beforeInitialization: String = "", holdsIt: Bool = false, cancels: Bool = false) {
        self.holdsIt = holdsIt; self.cancels = cancels
        self.file = file; self.size = size; self.milliseconds = milliseconds
        self.afterSelection = afterSelection; self.pageEvent = pageEvent; self.afterInitialization = afterInitialization
        self.beforeInitialization = beforeInitialization
    }

    func run() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let configuration = WKWebViewConfiguration()
            configuration.userContentController.add(self, name: "result")
            let view = WKWebView(frame: .zero, configuration: configuration)
            view.uiDelegate = self; view.navigationDelegate = self
            webView = view
            view.loadHTMLString("<!doctype html><input type=file id=fixture>", baseURL: URL(string: "https://fixture.invalid/"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                self?.finish(.failure(NSError(domain: "NativeUploadWebKitTests", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "WebKit did not deliver the owned selection"])))
            }
        }
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        let initialize = NativeUploadScript.initializeJS(selector: "#fixture", nonce: nonce, fileName: file.lastPathComponent, fileSize: size, modificationTimeMilliseconds: milliseconds, receiptToken: receiptToken)
        let validate = NativeUploadScript.completionJS(selector: "#fixture", nonce: nonce)
        let begins = holdsIt ? "const field=document.getElementById('fixture'); field.addEventListener('change', () => window.webkit.messageHandlers.result.postMessage('begin'), {once:true}); field.click();" : "upload();"
        let script = """
        function upload() {
        \(beforeInitialization)
        document.getElementById('fixture').addEventListener('\(pageEvent)', event => { \(afterSelection) });
        if (\(initialize) !== 'OK') throw new Error('initialization failed');
        \(afterInitialization)
        document.addEventListener('\(pageEvent)', event => {
          const f=event.target.files[0];
          setTimeout(() => window.webkit.messageHandlers.result.postMessage(JSON.stringify({
            verdict:\(validate), trusted:event.isTrusted, name:f.name, size:f.size, lastModified:f.lastModified,
            priorCapture:window.fixturePriorCapture
          })), 0);
        }, true);
        document.addEventListener('cancel', event => window.webkit.messageHandlers.result.postMessage(JSON.stringify({
          verdict:\(validate), trusted:event.isTrusted})), true);
        \(NativeUploadScript.openJS(selector: "#fixture", nonce: nonce));
        }
        \(begins)
        """
        view.evaluateJavaScript(script) { [weak self] _, error in
            if let error { self?.finish(.failure(error)) }
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        completionHandler(cancels ? nil : [file])
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else {
            finish(.failure(NSError(domain: "NativeUploadWebKitTests", code: 2))); return
        }
        // From here and not from the page: a second dialog needs a user gesture, which a script of the app has.
        if text == "begin" {
            webView?.evaluateJavaScript("upload()") { [weak self] _, error in if let error { self?.finish(.failure(error)) } }
            return
        }
        finish(.success(text))
    }

    private func finish(_ result: Result<String, Error>) {
        guard let pending = continuation else { return }
        continuation = nil
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "result")
        webView?.uiDelegate = nil; webView?.navigationDelegate = nil
        webView = nil
        pending.resume(with: result)
    }
}
