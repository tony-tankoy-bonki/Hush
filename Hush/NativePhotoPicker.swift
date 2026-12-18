import PhotosUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// Instagram's uploads (Post, Story, a chat's photo button) open a file input
/// in the page, and WebKit would show its small Photo Library / Take Photo /
/// Choose File menu beside it. In the app hush.js asks for this instead: the
/// full-screen iOS photo picker. The chosen photos and videos go back to that
/// input (window.__instahushPicked in hush.js), as if picked in the page.
///
/// No photo library permission is needed: the picker runs out of process and
/// hands over only what the person chose.
final class NativePhotoPicker: NSObject, PHPickerViewControllerDelegate {
    /// Bytes per evaluateJavaScript call (a multiple of 3, so each piece is
    /// whole base64 on its own).
    static let chunkBytes = 384 * 1024
    /// Instagram takes at most 10 items in one post.
    static let maxItems = 10

    struct PickedFile {
        let name: String
        let type: String
        let data: Data
    }

    private weak var webView: WKWebView?
    private var open = false

    func present(for webView: WKWebView, accept: String, multiple: Bool) {
        guard !open else { return }
        var config = PHPickerConfiguration()
        config.selectionLimit = multiple ? Self.maxItems : 1
        config.filter = Self.filter(accept: accept)
        // Formats Instagram's web upload takes (JPEG, H.264) where needed.
        config.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        guard let top = Self.topController(of: webView) else {
            webView.evaluateJavaScript("window.__instahushPicked && window.__instahushPicked.cancel()")
            return
        }
        self.webView = webView
        open = true
        top.present(picker, animated: true)
    }

    /// The kinds of media the input accepts ("image/*", "video/mp4,…").
    static func filter(accept: String) -> PHPickerFilter {
        let a = accept.lowercased()
        let images = a.contains("image") || a.contains(".jpg") || a.contains(".jpeg") || a.contains(".png") || a.contains(".heic")
        let videos = a.contains("video") || a.contains(".mp4") || a.contains(".mov")
        if images && !videos { return .images }
        if videos && !images { return .videos }
        return .any(of: [.images, .videos])
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { finish([]); return }
        Task {
            var files: [PickedFile] = []
            for (i, r) in results.enumerated() {
                if let f = await Self.load(r, index: i) { files.append(f) }
            }
            await MainActor.run { self.finish(files) }
        }
    }

    private static func load(_ result: PHPickerResult, index: Int) async -> PickedFile? {
        let p = result.itemProvider
        let movie = UTType.movie.identifier
        if p.hasItemConformingToTypeIdentifier(movie) {
            return await withCheckedContinuation { (c: CheckedContinuation<PickedFile?, Never>) in
                p.loadFileRepresentation(forTypeIdentifier: movie) { url, _ in
                    // The file is removed once this returns: read it now.
                    guard let url, let data = try? Data(contentsOf: url) else { c.resume(returning: nil); return }
                    let ext = url.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
                    c.resume(returning: PickedFile(name: "video\(index + 1).\(ext)",
                                                   type: ext == "mp4" ? "video/mp4" : "video/quicktime", data: data))
                }
            }
        }
        if p.canLoadObject(ofClass: UIImage.self) {
            return await withCheckedContinuation { (c: CheckedContinuation<PickedFile?, Never>) in
                p.loadObject(ofClass: UIImage.self) { object, _ in
                    guard let image = object as? UIImage,
                          let data = image.jpegData(compressionQuality: 0.92) else { c.resume(returning: nil); return }
                    c.resume(returning: PickedFile(name: "photo\(index + 1).jpg", type: "image/jpeg", data: data))
                }
            }
        }
        return nil
    }

    /// Sends the files to the page piece by piece, then hands them to the input.
    private func finish(_ files: [PickedFile]) {
        open = false
        guard let wv = webView, !files.isEmpty else {
            webView?.evaluateJavaScript("window.__instahushPicked && window.__instahushPicked.cancel()")
            return
        }
        var calls: [() -> String] = []
        for (i, f) in files.enumerated() {
            calls.append { "window.__instahushPicked.file(\(i), '\(f.name)', '\(f.type)')" }
            var offset = 0
            repeat {
                let start = offset
                let end = min(start + Self.chunkBytes, f.data.count)
                calls.append { "window.__instahushPicked.add(\(i), '\(f.data.subdata(in: start..<end).base64EncodedString())')" }
                offset = end
            } while offset < f.data.count
        }
        calls.append { "window.__instahushPicked.finish()" }
        run(calls, at: 0, in: wv)
    }

    private func run(_ calls: [() -> String], at index: Int, in webView: WKWebView) {
        guard index < calls.count else { return }
        webView.evaluateJavaScript("window.__instahushPicked && " + calls[index]()) { [weak self, weak webView] _, error in
            guard let self, let webView else { return }
            if error != nil {
                webView.evaluateJavaScript("window.__instahushPicked && window.__instahushPicked.cancel()")
                return
            }
            self.run(calls, at: index + 1, in: webView)
        }
    }

    static func topController(of view: UIView) -> UIViewController? {
        var top = view.window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
