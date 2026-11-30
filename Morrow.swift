import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
final class ReaderModel: ObservableObject {
    @Published private(set) var fileURL: URL?
    @Published private(set) var markdown = """
        # Welcome to Morrow

        A quiet place to read your `.md` files.

        ## Get started

        - Click the folder control or press **⌘O** to open a file.
        - Select text and press **⌘C** to copy it.
        - Use **Paste Markdown** to preview text from your clipboard.
        - Click **Edit** to change the source and see a live preview.
        - Click a task box to check it off, then save the file.
        - Switch between light and dark mode in the top right.

        - [ ] Try a task
        - [x] Enjoy the result

        > A little more room to think, one page at a time.

        ```rust
        fn main() {
            println!("Happy reading!");
        }
        ```
        """
    @Published var isDark = false
    @Published var isEditing = false
    @Published var fontSize = UserDefaults.standard.object(forKey: "MorrowFontSize") as? Double ?? 17 {
        didSet { UserDefaults.standard.set(fontSize, forKey: "MorrowFontSize") }
    }
    @Published var lineSpacing = UserDefaults.standard.object(forKey: "MorrowLineSpacing") as? Double ?? 1.78 {
        didSet { UserDefaults.standard.set(lineSpacing, forKey: "MorrowLineSpacing") }
    }
    @Published var contentWidth = UserDefaults.standard.object(forKey: "MorrowContentWidth") as? Double ?? 790 {
        didSet { UserDefaults.standard.set(contentWidth, forKey: "MorrowContentWidth") }
    }
    @Published var focusMode = UserDefaults.standard.bool(forKey: "MorrowFocusMode") {
        didSet {
            UserDefaults.standard.set(focusMode, forKey: "MorrowFocusMode")
            if focusMode { isEditing = false }
        }
    }
    @Published private(set) var isCheckingUpdates = false
    @Published private(set) var isDownloadingUpdate = false
    @Published var errorMessage: String?
    @Published private(set) var isPasted = false
    @Published private(set) var isUntitled = false
    @Published private(set) var isDirty = false
    @Published private(set) var hasExternalConflict = false
    @Published private(set) var recentFiles: [URL] = []
    @Published private(set) var historySnapshots: [HistorySnapshot] = []
    @Published var isHistoryVisible = false
    @Published var isFindVisible = false
    @Published var findQuery = ""
    @Published private(set) var findRequest = 0
    @Published private(set) var findBackwards = false
    @Published private(set) var headingTarget: String?
    @Published private(set) var headingRequest = 0
    private var checkedOnLaunch = false
    private var savedMarkdown: String?
    private var autosaveTask: Task<Void, Never>?
    private var fileMonitor: Timer?
    private let historyStore = VersionHistoryStore()
    weak var webView: WKWebView?

    init() {
        recentFiles = (UserDefaults.standard.stringArray(forKey: "MorrowRecentFiles") ?? [])
            .map(URL.init(fileURLWithPath:))
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        fileMonitor = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkExternalChanges() }
        }
    }

    var title: String {
        let name = fileURL?.lastPathComponent ?? (isUntitled ? "Untitled.md" : isPasted ? "Pasted Markdown" : "Welcome.md")
        return name + (isDirty ? " •" : "")
    }

    var pageHTML: String {
        let foreground = isDark ? "#e8e9ed" : "#252934"
        let muted = isDark ? "#a7adb8" : "#687180"
        let background = isDark ? "#17191e" : "#f5f3ee"
        let paper = focusMode ? background : (isDark ? "#202329" : "#fffdf9")
        let border = focusMode ? background : (isDark ? "#363b45" : "#e8e3da")
        let code = isDark ? "#2b3038" : "#f3f1ec"
        let accent = isDark ? "#a8c7ff" : "#285c9a"

        return """
        <!doctype html><html lang="en"><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: data:; style-src 'unsafe-inline'">
        <style>
        :root { color-scheme: \(isDark ? "dark" : "light"); }
        * { box-sizing: border-box; }
        html { background: \(background); }
        body { margin: 0; padding: 36px 30px 100px; color: \(foreground); background: \(background);
               font: \(fontSize)px/\(lineSpacing) -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; }
        article { max-width: \(contentWidth)px; min-height: 80vh; margin: 0 auto; padding: 54px 66px 80px;
                  background: \(paper); border: 1px solid \(border); border-radius: 16px;
                  box-shadow: 0 12px 42px rgba(0,0,0,\(focusMode ? "0" : isDark ? "0.12" : "0.045")); }
        h1, h2, h3, h4, h5, h6 { line-height: 1.24; letter-spacing: -0.025em; margin: 1.8em 0 .55em; }
        h1 { font-size: 2.3em; margin-top: 0; padding-bottom: .35em; border-bottom: 1px solid \(border); }
        h2 { font-size: 1.65em; padding-bottom: .25em; border-bottom: 1px solid \(border); }
        h3 { font-size: 1.25em; }
        p { margin: 0 0 1.15em; }
        a { color: \(accent); text-decoration: none; border-bottom: 1px solid currentColor; }
        a:hover { opacity: .75; }
        strong { font-weight: 650; }
        ul, ol { padding-left: 1.55em; margin: 0 0 1.3em; }
        li { padding-left: .15em; margin: .28em 0; }
        li > p { margin: .3em 0; }
        .taskbox { display: inline-flex; width: 1.15em; height: 1.15em; margin-right: .35em;
                   align-items: center; justify-content: center; vertical-align: -0.12em;
                   border: 1.5px solid \(accent); border-radius: 4px; color: \(paper);
                   background: transparent; font: 600 .8em/1 -apple-system, sans-serif;
                   text-decoration: none; cursor: pointer; }
        .taskbox[aria-checked="true"] { background: \(accent); }
        .taskbox:hover { box-shadow: 0 0 0 3px \(border); opacity: 1; }
        blockquote { margin: 1.6em 0; padding: .1em 1.3em; color: \(muted);
                     border-left: 3px solid \(accent); background: \(code); border-radius: 0 8px 8px 0; }
        blockquote p { margin: .7em 0; }
        code, pre { font: .88em/1.55 ui-monospace, SFMono-Regular, Menlo, monospace; }
        :not(pre) > code { padding: .15em .35em; background: \(code); border-radius: 5px; }
        pre { overflow: auto; padding: 1.25em 1.4em; background: \(code); border: 1px solid \(border); border-radius: 10px; }
        pre code { padding: 0; background: transparent; }
        .code-block { margin: 1.5em 0; border: 1px solid \(border); border-radius: 10px; overflow: hidden; background: \(code); }
        .code-header { display: flex; justify-content: space-between; padding: .45em 1em; border-bottom: 1px solid \(border); color: \(muted); font: 600 11px/1.5 -apple-system, sans-serif; letter-spacing: .05em; }
        .code-header a { color: \(accent); border: 0; letter-spacing: 0; }
        .code-block pre { margin: 0; border: 0; border-radius: 0; }
        .syntax-keyword { color: \(isDark ? "#b9a1ff" : "#7b3fc5"); font-weight: 600; }
        .syntax-string { color: \(isDark ? "#a9d58e" : "#26723a"); }
        .syntax-comment { color: \(muted); font-style: italic; }
        .syntax-number { color: \(isDark ? "#f0bb87" : "#a75615"); }
        hr { border: 0; border-top: 1px solid \(border); margin: 2.3em 0; }
        img { max-width: 100%; height: auto; border-radius: 8px; }
        table { display: block; overflow-x: auto; border-collapse: collapse; width: 100%; margin: 1.5em 0; }
        th, td { border: 1px solid \(border); padding: .5em .8em; text-align: left; }
        th { background: \(code); }
        @media (max-width: 680px) { body { padding: 12px 10px 50px; } article { padding: 32px 26px 50px; } }
        </style></head><body><article>\(preparedMarkdown(markdown, relativeTo: fileURL).html)</article></body></html>
        """
    }

    var headings: [MarkdownHeading] { preparedMarkdown(markdown, relativeTo: nil).headings }
    var codeBlocks: [String] { preparedMarkdown(markdown, relativeTo: nil).codeBlocks }

    func toggleFocusMode() {
        focusMode.toggle()
        if focusMode { isEditing = false }
    }

    func resetReadingSettings() {
        fontSize = 17
        lineSpacing = 1.78
        contentWidth = 790
        focusMode = false
    }

    func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!, .init(filenameExtension: "markdown")!]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    func load(_ url: URL) {
        guard confirmDiscardChanges() else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            autosaveTask?.cancel()
            markdown = text
            fileURL = url.standardizedFileURL
            savedMarkdown = text
            isPasted = false
            isUntitled = false
            isDirty = false
            hasExternalConflict = false
            errorMessage = nil
            rememberRecentFile(url)
            refreshHistory()
        } catch {
            errorMessage = "Could not open file: \(error.localizedDescription)"
        }
    }

    func pasteMarkdown() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            errorMessage = "The clipboard does not contain text."
            return
        }
        guard confirmDiscardChanges() else { return }
        markdown = text
        fileURL = nil
        historySnapshots = []
        savedMarkdown = nil
        autosaveTask?.cancel()
        hasExternalConflict = false
        isPasted = true
        isUntitled = false
        isDirty = true
        errorMessage = nil
    }

    func editMarkdown(_ text: String) {
        guard markdown != text else { return }
        markdown = text
        isDirty = true
        scheduleAutosave()
    }

    func toggleTask(at index: Int) {
        guard let updated = toggledMarkdownTask(in: markdown, at: index) else { return }
        editMarkdown(updated)
    }

    func newDocument() {
        guard confirmDiscardChanges() else { return }
        markdown = "# Untitled\n\n- [ ] First task\n"
        fileURL = nil
        historySnapshots = []
        savedMarkdown = nil
        autosaveTask?.cancel()
        hasExternalConflict = false
        isPasted = false
        isUntitled = true
        isDirty = true
        errorMessage = nil
    }

    @discardableResult
    func save() -> Bool {
        guard let fileURL else { return saveAs() }
        return write(to: fileURL, interactively: true)
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        panel.nameFieldStringValue = hasExternalConflict
            ? "\(fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled") copy.md"
            : fileURL?.lastPathComponent ?? "Untitled.md"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return write(to: url, interactively: true)
    }

    private func write(to url: URL, interactively: Bool) -> Bool {
        let previousContent = try? String(contentsOf: url, encoding: .utf8)
        if url.standardizedFileURL == fileURL?.standardizedFileURL,
           let savedMarkdown,
           previousContent != savedMarkdown {
            hasExternalConflict = true
            guard interactively else { return false }
            let alert = NSAlert()
            alert.messageText = "This file changed outside Morrow"
            alert.informativeText = "Saving now would replace those changes. You can save your version to another file instead."
            alert.addButton(withTitle: "Save a Copy…")
            alert.addButton(withTitle: "Overwrite")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: return saveAs()
            case .alertSecondButtonReturn: break
            default: return false
            }
        }
        do {
            if let previousContent, previousContent != markdown {
                try historyStore.record(previousContent, for: url)
            }
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            fileURL = url.standardizedFileURL
            savedMarkdown = markdown
            isPasted = false
            isUntitled = false
            isDirty = false
            hasExternalConflict = false
            errorMessage = nil
            rememberRecentFile(url)
            refreshHistory()
            return true
        } catch {
            errorMessage = "Could not save file: \(error.localizedDescription)"
            return false
        }
    }

    private func confirmDiscardChanges() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \(title.replacingOccurrences(of: " •", with: ""))?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        guard fileURL != nil, !hasExternalConflict else { return }
        autosaveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let fileURL, isDirty, !hasExternalConflict else { return }
            _ = write(to: fileURL, interactively: false)
        }
    }

    private func checkExternalChanges() {
        guard let fileURL, let savedMarkdown else { return }
        guard let diskText = try? String(contentsOf: fileURL, encoding: .utf8) else {
            hasExternalConflict = true
            return
        }
        guard diskText != savedMarkdown else {
            hasExternalConflict = false
            return
        }
        if isDirty {
            hasExternalConflict = true
        } else {
            markdown = diskText
            self.savedMarkdown = diskText
            hasExternalConflict = false
        }
    }

    func reloadFromDisk() {
        guard let fileURL else { return }
        if isDirty {
            let alert = NSAlert()
            alert.messageText = "Discard your unsaved changes?"
            alert.informativeText = "Morrow will load the version currently on disk."
            alert.addButton(withTitle: "Reload")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        autosaveTask?.cancel()
        do {
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            markdown = text
            savedMarkdown = text
            isDirty = false
            hasExternalConflict = false
        } catch {
            errorMessage = "Could not reload file: \(error.localizedDescription)"
        }
    }

    private func rememberRecentFile(_ url: URL) {
        let url = url.standardizedFileURL
        recentFiles.removeAll { $0 == url }
        recentFiles.insert(url, at: 0)
        recentFiles = Array(recentFiles.prefix(10))
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: "MorrowRecentFiles")
    }

    func clearRecentFiles() {
        recentFiles = []
        UserDefaults.standard.removeObject(forKey: "MorrowRecentFiles")
    }

    private func refreshHistory() {
        guard let fileURL else {
            historySnapshots = []
            return
        }
        historySnapshots = (try? historyStore.snapshots(for: fileURL)) ?? []
    }

    func showHistory() {
        guard fileURL != nil else {
            errorMessage = "Save this document before opening its version history."
            return
        }
        refreshHistory()
        isHistoryVisible = true
    }

    func historyContent(_ snapshot: HistorySnapshot) -> String {
        (try? historyStore.content(of: snapshot)) ?? "This version could not be read."
    }

    func restore(_ snapshot: HistorySnapshot) {
        do {
            let content = try historyStore.content(of: snapshot)
            editMarkdown(content)
            if save() { isHistoryVisible = false }
        } catch {
            errorMessage = "Could not restore version: \(error.localizedDescription)"
        }
    }

    func showFind() { isFindVisible = true }

    func findNext(backwards: Bool = false) {
        guard !findQuery.isEmpty else { return }
        findBackwards = backwards
        findRequest += 1
    }

    func navigate(to heading: MarkdownHeading) {
        headingTarget = heading.id
        headingRequest += 1
    }

    func exportPDF() {
        guard let webView else {
            errorMessage = "The preview is not ready yet."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? "Morrow") + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        webView.createPDF(configuration: WKPDFConfiguration()) { [weak self] result in
            do {
                let data = try result.get()
                try data.write(to: url, options: .atomic)
            } catch {
                self?.errorMessage = "Could not export PDF: \(error.localizedDescription)"
            }
        }
    }

    func copyMarkdownSource() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
    }

    func reload() {
        reloadFromDisk()
    }

    func checkOnLaunch() {
        guard !checkedOnLaunch else { return }
        checkedOnLaunch = true
        checkForUpdates(silent: true)
    }

    func showAbout() {
        let alert = NSAlert()
        alert.messageText = "About Morrow"
        alert.informativeText = "Morrow \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")\nA calm Markdown reader and editor for macOS.\n\nSource code and releases are available on GitHub."
        alert.addButton(withTitle: "View on GitHub")
        alert.addButton(withTitle: "Close")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "https://github.com/erwinbierens/Morrow") {
            NSWorkspace.shared.open(url)
        }
    }

    func checkForUpdates(silent: Bool = false) {
        guard !isCheckingUpdates, !isDownloadingUpdate else { return }
        isCheckingUpdates = true
        Task {
            defer { isCheckingUpdates = false }
            do {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
                if let update = try await UpdateService.newestUpdate(currentVersion: version) {
                    let alert = NSAlert()
                    alert.messageText = "Morrow \(update.version) is available"
                    alert.informativeText = "Download the verified installer from GitHub and open it now? Save your work before updating."
                    alert.addButton(withTitle: "Download and Install")
                    alert.addButton(withTitle: "Later")
                    if alert.runModal() == .alertFirstButtonReturn {
                        install(update)
                    }
                } else if !silent {
                    let alert = NSAlert()
                    alert.messageText = "Morrow is up to date"
                    alert.informativeText = "No newer GitHub release is available."
                    alert.runModal()
                }
            } catch {
                if !silent { errorMessage = "Could not check for updates: \(error.localizedDescription)" }
            }
        }
    }

    private func install(_ update: MorrowUpdate) {
        guard confirmDiscardChanges() else { return }
        isDownloadingUpdate = true
        Task {
            defer { isDownloadingUpdate = false }
            do {
                let installer = try await UpdateService.downloadInstaller(for: update)
                guard NSWorkspace.shared.open(installer) else {
                    throw UpdateServiceError.invalidResponse
                }
                NSApp.terminate(nil)
            } catch {
                errorMessage = "Could not open update: \(error.localizedDescription)"
            }
        }
    }
}

private struct MarkdownWebView: NSViewRepresentable {
    let html: String
    let codeBlocks: [String]
    let baseURL: URL?
    let findQuery: String
    let findRequest: Int
    let findBackwards: Bool
    let headingTarget: String?
    let headingRequest: Int
    let onToggleTask: (Int) -> Void
    let onOpenMarkdown: (URL) -> Void
    let onWebViewReady: (WKWebView) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onToggleTask: onToggleTask, onOpenMarkdown: onOpenMarkdown)
    }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        onWebViewReady(view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onToggleTask = onToggleTask
        context.coordinator.onOpenMarkdown = onOpenMarkdown
        context.coordinator.codeBlocks = codeBlocks
        onWebViewReady(view)
        let needsLoad = context.coordinator.lastHTML != html || context.coordinator.lastBaseURL != baseURL
        if needsLoad {
            context.coordinator.lastHTML = html
            context.coordinator.lastBaseURL = baseURL
            view.loadHTMLString(html, baseURL: baseURL)
        }
        if context.coordinator.lastHeadingRequest != headingRequest {
            context.coordinator.lastHeadingRequest = headingRequest
            context.coordinator.pendingHeading = headingTarget
            if !needsLoad { context.coordinator.scrollToHeading(in: view) }
        }
        if context.coordinator.lastFindQuery != findQuery || context.coordinator.lastFindRequest != findRequest {
            context.coordinator.lastFindQuery = findQuery
            context.coordinator.lastFindRequest = findRequest
            context.coordinator.pendingFind = (findQuery, findBackwards)
            if !needsLoad { context.coordinator.find(in: view) }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML = ""
        var lastBaseURL: URL?
        var lastFindQuery = ""
        var lastFindRequest = 0
        var lastHeadingRequest = 0
        var pendingHeading: String?
        var pendingFind: (query: String, backwards: Bool)?
        var onToggleTask: (Int) -> Void
        var onOpenMarkdown: (URL) -> Void
        var codeBlocks: [String] = []

        init(onToggleTask: @escaping (Int) -> Void, onOpenMarkdown: @escaping (URL) -> Void) {
            self.onToggleTask = onToggleTask
            self.onOpenMarkdown = onOpenMarkdown
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            scrollToHeading(in: webView)
            find(in: webView)
        }

        func scrollToHeading(in webView: WKWebView) {
            guard let id = pendingHeading else { return }
            pendingHeading = nil
            webView.evaluateJavaScript("document.getElementById('\(id)')?.scrollIntoView({behavior:'smooth'})")
        }

        func find(in webView: WKWebView) {
            guard let pendingFind else { return }
            self.pendingFind = nil
            let configuration = WKFindConfiguration()
            configuration.backwards = pendingFind.backwards
            configuration.wraps = true
            webView.find(pendingFind.query, configuration: configuration) { _ in }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                if url.scheme == "morrow-task", let index = Int(url.lastPathComponent) {
                    onToggleTask(index)
                    decisionHandler(.cancel)
                    return
                }
                if url.scheme == "morrow-code", let index = Int(url.lastPathComponent),
                   codeBlocks.indices.contains(index) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(codeBlocks[index], forType: .string)
                    decisionHandler(.cancel)
                    return
                }
                if url.isFileURL {
                    if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                        onOpenMarkdown(url)
                    } else {
                        NSWorkspace.shared.open(url)
                    }
                    decisionHandler(.cancel)
                    return
                }
                if ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

private struct ReaderView: View {
    @ObservedObject var model: ReaderModel
    @Environment(\.openSettings) private var openSettings
    @State private var showOutline = false
    @State private var isDropTargeted = false
    @FocusState private var findFocused: Bool

    private var preview: some View {
        MarkdownWebView(
            html: model.pageHTML,
            codeBlocks: model.codeBlocks,
            baseURL: model.fileURL?.deletingLastPathComponent(),
            findQuery: model.isFindVisible ? model.findQuery : "",
            findRequest: model.findRequest,
            findBackwards: model.findBackwards,
            headingTarget: model.headingTarget,
            headingRequest: model.headingRequest,
            onToggleTask: model.toggleTask,
            onOpenMarkdown: model.load,
            onWebViewReady: { model.webView = $0 }
        )
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MORROW")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.secondary)
                Text(model.title)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            if model.focusMode {
                Button("Exit Focus", action: model.toggleFocusMode)
            } else {
                ControlGroup {
                    Button(action: model.open) { Image(systemName: "folder") }
                        .accessibilityLabel("Open File")
                        .help("Open File… (⌘O)")
                    Button(action: model.pasteMarkdown) { Image(systemName: "doc.on.clipboard") }
                        .accessibilityLabel("Paste Markdown")
                        .help("Paste Markdown (⌘⇧V)")
                    Button { _ = model.save() } label: { Image(systemName: "square.and.arrow.down") }
                        .accessibilityLabel("Save")
                        .disabled(!model.isDirty)
                        .help("Save (⌘S)")
                }
                ControlGroup {
                    Button { showOutline.toggle() } label: { Image(systemName: "sidebar.left") }
                        .accessibilityLabel("Toggle Outline")
                        .help("Show or hide outline")
                    Button { model.isEditing.toggle() } label: {
                        Image(systemName: model.isEditing ? "eye" : "square.and.pencil")
                    }
                    .accessibilityLabel(model.isEditing ? "Read" : "Edit")
                    .help(model.isEditing ? "Read" : "Edit")
                }
                ControlGroup {
                    Button(action: model.toggleFocusMode) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .accessibilityLabel("Focus Mode")
                        .help("Focus mode (⌘⇧F)")
                    Button { openSettings() } label: { Image(systemName: "textformat.size") }
                        .accessibilityLabel("Reading Settings")
                        .help("Reading settings")
                    Button { model.isDark.toggle() } label: {
                        Image(systemName: model.isDark ? "sun.max" : "moon")
                    }
                    .accessibilityLabel(model.isDark ? "Light Mode" : "Dark Mode")
                    .help(model.isDark ? "Light mode" : "Dark mode")
                }
                Menu {
                    Button("Copy Markdown Source", action: model.copyMarkdownSource)
                    if model.fileURL != nil {
                        Button("Reload from Disk", action: model.reload)
                        Button("Version History…", action: model.showHistory)
                    }
                    Divider()
                    Button("Export as PDF…", action: model.exportPDF)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("More document actions")
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if model.isFindVisible {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("Find in document", text: $model.findQuery)
                        .textFieldStyle(.roundedBorder)
                        .focused($findFocused)
                        .onSubmit { model.findNext() }
                    Button("Previous") { model.findNext(backwards: true) }
                    Button("Next") { model.findNext() }
                    Button("Done") { model.isFindVisible = false; model.findQuery = "" }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
            }
            if model.hasExternalConflict {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                    Text("This file changed outside Morrow. Your edits are still here.")
                    Spacer()
                    Button("Reload from Disk", action: model.reloadFromDisk)
                    Button("Save a Copy…") { _ = model.saveAs() }
                }
                .padding(10)
                .background(.yellow.opacity(0.15))
            }
            HStack(spacing: 0) {
                if showOutline && !model.focusMode {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            Text("OUTLINE")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 8)
                            ForEach(model.headings) { heading in
                                Button {
                                    model.navigate(to: heading)
                                } label: {
                                    Text(heading.title)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.leading, CGFloat(heading.level - 1) * 12)
                                }
                                .buttonStyle(.plain)
                                .padding(.vertical, 4)
                            }
                        }
                        .padding(16)
                    }
                    .frame(width: 230)
                    Divider()
                }
                if model.isEditing {
                    HSplitView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("MARKDOWN SOURCE")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                            Divider()
                            TextEditor(text: Binding(
                                get: { model.markdown },
                                set: { model.editMarkdown($0) }
                            ))
                            .font(.system(size: 14, design: .monospaced))
                            .padding(12)
                        }
                        .frame(minWidth: 310)
                        preview.frame(minWidth: 400)
                    }
                } else {
                    preview
                }
            }
        }
        .frame(minWidth: 900, minHeight: 520)
        .onChange(of: model.isFindVisible) { _, visible in
            if visible { findFocused = true }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            provider.loadObject(ofClass: NSURL.self) { item, _ in
                let url = item as? URL
                guard let url, ["md", "markdown"].contains(url.pathExtension.lowercased()) else { return }
                DispatchQueue.main.async { model.load(url) }
            }
            return true
        }
        .preferredColorScheme(model.isDark ? .dark : .light)
        .alert("Morrow", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: $model.isHistoryVisible) {
            HistoryView(model: model)
        }
    }
}

private struct HistoryView: View {
    @ObservedObject var model: ReaderModel
    @State private var selectedID: String?

    private var selectedSnapshot: HistorySnapshot? {
        model.historySnapshots.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Version History").font(.title2.bold())
            Text("Morrow keeps up to 30 previous versions of this file on this Mac.")
                .foregroundStyle(.secondary)
            HSplitView {
                List(selection: $selectedID) {
                    ForEach(model.historySnapshots) { snapshot in
                        Text(snapshot.date, format: .dateTime.year().month().day().hour().minute().second())
                            .tag(snapshot.id)
                    }
                }
                .frame(minWidth: 220)
                ScrollView {
                    Text(selectedSnapshot.map(model.historyContent) ?? "No earlier versions yet.")
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(16)
                }
                .frame(minWidth: 350)
            }
            HStack {
                Spacer()
                Button("Close") { model.isHistoryVisible = false }
                Button("Restore This Version") {
                    if let selectedSnapshot { model.restore(selectedSnapshot) }
                }
                .disabled(selectedSnapshot == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 700, minHeight: 480)
        .onAppear { selectedID = model.historySnapshots.first?.id }
    }
}

private struct ReadingSettingsView: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        Form {
            HStack {
                Text("Font size")
                Slider(value: $model.fontSize, in: 13...24, step: 1)
                Text("\(Int(model.fontSize)) pt").frame(width: 55, alignment: .trailing)
            }
            HStack {
                Text("Line spacing")
                Slider(value: $model.lineSpacing, in: 1.3...2.2, step: 0.05)
                Text(model.lineSpacing.formatted(.number.precision(.fractionLength(2))))
                    .frame(width: 55, alignment: .trailing)
            }
            HStack {
                Text("Page width")
                Slider(value: $model.contentWidth, in: 560...1000, step: 20)
                Text("\(Int(model.contentWidth)) px").frame(width: 65, alignment: .trailing)
            }
            Toggle("Focus mode", isOn: $model.focusMode)
            HStack {
                Spacer()
                Button("Restore Defaults", action: model.resetReadingSettings)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

@main
struct MorrowApp: App {
    @StateObject private var model = ReaderModel()

    var body: some Scene {
        WindowGroup {
            ReaderView(model: model)
                .onOpenURL { model.load($0) }
                .onAppear { model.checkOnLaunch() }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Morrow", action: model.showAbout)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { model.checkForUpdates() }
                    .disabled(model.isCheckingUpdates || model.isDownloadingUpdate)
            }
            CommandGroup(replacing: .newItem) {
                Button("New Document", action: model.newDocument)
                    .keyboardShortcut("n", modifiers: .command)
                Button("Open File…", action: model.open)
                    .keyboardShortcut("o", modifiers: .command)
                Button("Paste Markdown", action: model.pasteMarkdown)
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Button("Copy Markdown Source", action: model.copyMarkdownSource)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Menu("Open Recent") {
                    ForEach(model.recentFiles, id: \.path) { url in
                        Button(url.lastPathComponent) { model.load(url) }
                    }
                    if !model.recentFiles.isEmpty {
                        Divider()
                        Button("Clear Menu", action: model.clearRecentFiles)
                    }
                }
                Button("Save") { _ = model.save() }
                    .keyboardShortcut("s", modifiers: .command)
                Button("Save As…") { _ = model.saveAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Version History…", action: model.showHistory)
                    .disabled(model.fileURL == nil)
                Button("Export as PDF…", action: model.exportPDF)
                Divider()
                Button("Reload", action: model.reload)
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.fileURL == nil)
            }
            CommandMenu("Navigate") {
                Button("Find…", action: model.showFind)
                    .keyboardShortcut("f", modifiers: .command)
                Button("Find Next") { model.findNext() }
                    .keyboardShortcut("g", modifiers: .command)
                Button("Find Previous") { model.findNext(backwards: true) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
            CommandMenu("Reading") {
                Button(model.focusMode ? "Exit Focus Mode" : "Enter Focus Mode", action: model.toggleFocusMode)
                    .keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }
        .defaultSize(width: 1100, height: 760)
        Settings {
            ReadingSettingsView(model: model)
        }
    }
}
