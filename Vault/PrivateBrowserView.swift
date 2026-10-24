import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A private browser that lives only inside Memory. Tabs, history, and cookies are dropped when it closes.
struct PrivateBrowserView: View {
    let store: VaultStore
    let folderID: UUID?
    var onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var model = PrivateBrowserModel()
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            chrome
            hairline
            page
            hairline
            tabStrip
        }
        .background(theme.vaultBackground)
        .buttonStyle(.plain)
        .tint(theme.vaultAccent)
        .overlay {
            if model.isDownloading {
                downloadCover
            }
        }
        .alert(String(localized: "Close a tab first."), isPresented: tabLimit) {
            Button(role: .cancel) {} label: {
                Text(String(localized: "OK"))
            }
        }
        .onAppear {
            model.address = model.selected?.webView.url?.absoluteString ?? ""
        }
        .onDisappear {
            let browser = model
            Task { await browser.wipe() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            dismiss()
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var tabLimit: Binding<Bool> {
        Binding(
            get: { model.tabLimitReached },
            set: { if !$0 { model.tabLimitReached = false } }
        )
    }

    private var hairline: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private var chrome: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Button(action: { dismiss() }) {
                    Text(String(localized: "Done"))
                }
                .font(.body)
                .frame(minWidth: 44, minHeight: 44)

                addressField

                Button(action: go) {
                    Text(String(localized: "Go"))
                }
                .font(.body)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(model.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 0) {
                iconButton(String(localized: "Back"), systemImage: "chevron.backward", enabled: model.selected?.canGoBack == true) {
                    model.selected?.webView.goBack()
                }
                iconButton(String(localized: "Forward"), systemImage: "chevron.forward", enabled: model.selected?.canGoForward == true) {
                    model.selected?.webView.goForward()
                }
                iconButton(String(localized: "Reload"), systemImage: "arrow.clockwise", action: reload)
                Spacer(minLength: 8)
                if let status = model.statusMessage {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(theme.vaultSecondary)
                        .lineLimit(1)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(theme.vaultBackground)
    }

    private var addressField: some View {
        TextField(
            "",
            text: $model.address,
            prompt: Text(String(localized: "Address")).foregroundStyle(theme.vaultSecondary)
        )
        .accessibilityLabel(String(localized: "Address"))
        .textFieldStyle(.plain)
        .font(.body)
        .foregroundStyle(theme.primaryText)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.URL)
        .textContentType(.URL)
        .submitLabel(.go)
        .focused($addressFocused)
        .onSubmit(go)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(theme.vaultCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        }
    }

    private var page: some View {
        ZStack {
            theme.vaultBackground
            if let tab = model.selected {
                BrowserSurface(
                    webView: tab.webView,
                    peers: model.tabs.map(\.webView),
                    onSave: save,
                    onNavigate: { source, update in
                        guard let owner = model.tabs.first(where: { $0.webView === source }) else { return }
                        owner.apply(update)
                        guard owner.id == model.selectedID, !addressFocused else { return }
                        if let address = update.address {
                            model.address = address
                        }
                    },
                    onLoading: { loading, progress in
                        model.isPageLoading = loading
                        model.pageProgress = progress
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if model.isPageLoading {
                ProgressView(value: model.pageProgress)
                    .progressViewStyle(.linear)
                    .tint(theme.vaultAccent)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(String(localized: "Loading"))
            }
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.tabs) { tab in
                    tabChip(tab)
                }
                iconButton(String(localized: "New tab"), systemImage: "plus", action: addTab)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .background(theme.vaultBackground)
    }

    private func tabChip(_ tab: BrowserTab) -> some View {
        let selected = tab.id == model.selectedID
        return HStack(spacing: 0) {
            Button {
                select(tab)
            } label: {
                Text(tab.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(selected ? theme.vaultAccent : theme.primaryText)
                    .frame(maxWidth: 112, minHeight: 44, alignment: .leading)
                    .padding(.leading, 10)
            }
            .accessibilityAddTraits(selected ? .isSelected : [])

            if model.tabs.count > 1 {
                iconButton(String(localized: "Close \(tab.title)"), systemImage: "xmark") {
                    model.close(tab.id)
                }
            } else {
                Color.clear
                    .frame(width: 10, height: 44)
                    .accessibilityHidden(true)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? theme.vaultAccent.opacity(0.18) : theme.vaultCard)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? theme.vaultAccent : theme.hairline, lineWidth: selected ? 1.5 : 1)
        }
    }

    private var downloadCover: some View {
        ZStack {
            theme.vaultBackground.opacity(0.88).ignoresSafeArea()
            VStack(spacing: 16) {
                if let progress = model.downloadProgress {
                    ProgressView(value: progress) {
                        Text(String(localized: "Saving to Memory"))
                    }
                } else {
                    ProgressView {
                        Text(String(localized: "Saving to Memory"))
                    }
                }
                Button(action: model.cancelDownload) {
                    Text(String(localized: "Cancel"))
                }
                .font(.body)
                .frame(minWidth: 44, minHeight: 44)
            }
            .padding(24)
            .frame(maxWidth: 280)
            .background(theme.vaultCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            }
            .foregroundStyle(theme.primaryText)
        }
        .accessibilityElement(children: .contain)
    }

    private func iconButton(
        _ title: String,
        systemImage: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
            }
        }
        .labelStyle(.iconOnly)
        .font(.body)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .disabled(!enabled)
    }

    private func select(_ tab: BrowserTab) {
        addressFocused = false
        model.select(tab.id)
    }

    private func addTab() {
        addressFocused = false
        model.addTab()
    }

    private func go() {
        addressFocused = false
        model.loadCurrentAddress()
    }

    private func reload() {
        addressFocused = false
        model.reload()
    }

    private func save(_ url: URL) {
        model.statusMessage = nil
        model.isDownloading = true
        model.downloadProgress = nil
        model.downloadTask?.cancel()
        model.downloadTask = Task {
            var downloaded: RemoteFileDownloader.File?
            do {
                let file = try await RemoteFileDownloader.download(url.absoluteString, policy: .anyFile) { progress in
                    Task { @MainActor in
                        model.downloadProgress = progress
                    }
                }
                downloaded = file
                try Task.checkCancellation()
                _ = try await store.importFile(
                    from: file.url,
                    displayName: file.displayName,
                    uti: file.contentType,
                    sourceLocalIdentifier: nil,
                    folderID: folderID
                )
                await VaultTemporaryFiles.shared.remove(file.url)
                downloaded = nil
                model.statusMessage = String(localized: "Saved to Memory.")
                Haptics.success()
                CalcAccessibility.announce(String(localized: "Saved to Memory."))
                await onSaved()
            } catch is CancellationError {
                if let downloaded {
                    await VaultTemporaryFiles.shared.remove(downloaded.url)
                }
                model.statusMessage = nil
            } catch {
                if let downloaded {
                    await VaultTemporaryFiles.shared.remove(downloaded.url)
                }
                model.statusMessage = error.localizedDescription
                Haptics.error()
            }
            model.isDownloading = false
            model.downloadProgress = nil
        }
    }
}

@MainActor
@Observable
final class PrivateBrowserModel {
    static let tabLimit = 8

    private let dataStore = WKWebsiteDataStore.nonPersistent()
    private(set) var tabs: [BrowserTab] = []
    var selectedID: UUID
    var address = ""
    var tabLimitReached = false
    var isDownloading = false
    var downloadProgress: Double?
    var isPageLoading = false
    var pageProgress = 0.0
    var statusMessage: String?
    var downloadTask: Task<Void, Never>?

    var selected: BrowserTab? {
        tabs.first { $0.id == selectedID }
    }

    init() {
        let tab = BrowserTab(dataStore: dataStore)
        tabs = [tab]
        selectedID = tab.id
    }

    func select(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selectedID = id
        address = tab.webView.url?.absoluteString ?? ""
        syncPageLoad(tab.webView)
    }

    func addTab() {
        guard tabs.count < Self.tabLimit else {
            tabLimitReached = true
            return
        }
        let tab = BrowserTab(dataStore: dataStore)
        tabs.append(tab)
        selectedID = tab.id
        address = ""
        statusMessage = nil
        isPageLoading = false
        pageProgress = 0
    }

    func close(_ id: UUID) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if selectedID == id {
            let next = min(index, tabs.count - 1)
            let tab = tabs[next]
            selectedID = tab.id
            address = tab.webView.url?.absoluteString ?? ""
            syncPageLoad(tab.webView)
        }
    }

    func loadCurrentAddress() {
        guard let webView = selected?.webView else { return }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let url = Self.pageURL(from: trimmed) else {
            statusMessage = String(localized: "Enter a web address.")
            return
        }
        statusMessage = nil
        webView.load(URLRequest(url: url))
    }

    func reload() {
        guard let webView = selected?.webView else { return }
        if webView.url == nil {
            loadCurrentAddress()
            return
        }
        statusMessage = nil
        webView.reload()
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    func wipe() async {
        downloadTask?.cancel()
        downloadTask = nil
        tabs.removeAll()
        await dataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
    }

    private func syncPageLoad(_ webView: WKWebView) {
        isPageLoading = webView.isLoading
        pageProgress = webView.estimatedProgress
    }

    private static func pageURL(from raw: String) -> URL? {
        if let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            return url
        }
        if raw.contains("."), !raw.contains(" ") {
            return URL(string: "https://\(raw)")
        }
        return nil
    }
}

@MainActor
@Observable
final class BrowserTab: Identifiable {
    let id = UUID()
    let webView: WKWebView
    var title = String(localized: "New Tab")
    var canGoBack = false
    var canGoForward = false

    init(dataStore: WKWebsiteDataStore) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let script = WKUserScript(
            source: BrowserTouchScript.source,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        configuration.userContentController.addUserScript(script)
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // Chrome is a sibling of this view, so the scroll view must not add a second safe-area inset.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
    }

    func apply(_ update: BrowserNavigationUpdate) {
        if let title = update.title, !title.isEmpty {
            self.title = title
        }
        canGoBack = update.canGoBack
        canGoForward = update.canGoForward
    }
}

struct BrowserNavigationUpdate {
    var title: String?
    var address: String?
    var canGoBack: Bool
    var canGoForward: Bool
}

private enum BrowserTouchScript {
    static let source = """
    (function() {
      if (window.__calcVaultTouch) return;
      window.__calcVaultTouch = true;
      function urlFor(node) {
        while (node && node !== document) {
          var tag = (node.tagName || "").toUpperCase();
          if (tag === "IMG") return node.currentSrc || node.src || "";
          if (tag === "VIDEO" || tag === "SOURCE") {
            var src = node.currentSrc || node.src || "";
            if (!src && node.querySelector) {
              var source = node.querySelector("source");
              if (source) src = source.src || "";
            }
            return src || "";
          }
          if (tag === "A" && node.href) return node.href;
          node = node.parentElement;
        }
        return "";
      }
      function remember(event) {
        window.__calcVaultLastURL = urlFor(event.target) || "";
      }
      document.addEventListener("touchstart", remember, true);
      document.addEventListener("pointerdown", remember, true);
    })();
    """
}

/// One container attaches the selected tab. A ForEach of representables reparents that same WKWebView and blanks the page.
private final class BrowserContainerView: UIView {
    private(set) weak var hosted: WKWebView?

    func host(_ webView: WKWebView?) {
        guard hosted !== webView else { return }
        hosted?.navigationDelegate = nil
        hosted?.uiDelegate = nil
        hosted?.removeFromSuperview()
        hosted = webView
        guard let webView else { return }
        webView.removeFromSuperview()
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.frame = bounds
        addSubview(webView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hosted?.frame = bounds
    }
}

private struct BrowserSurface: UIViewRepresentable {
    let webView: WKWebView
    var peers: [WKWebView]
    var onSave: (URL) -> Void
    var onNavigate: (WKWebView, BrowserNavigationUpdate) -> Void
    var onLoading: (Bool, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> BrowserContainerView {
        let container = BrowserContainerView()
        container.backgroundColor = .clear
        container.clipsToBounds = true
        return container
    }

    func updateUIView(_ container: BrowserContainerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSave = onSave
        coordinator.onNavigate = onNavigate
        coordinator.onLoading = onLoading
        container.host(webView)
        for peer in peers {
            peer.navigationDelegate = coordinator
        }
        webView.uiDelegate = coordinator
        coordinator.track(webView)
    }

    static func dismantleUIView(_ uiView: BrowserContainerView, coordinator: Coordinator) {
        coordinator.stop()
        uiView.host(nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var onSave: (URL) -> Void = { _ in }
        var onNavigate: (WKWebView, BrowserNavigationUpdate) -> Void = { _, _ in }
        var onLoading: (Bool, Double) -> Void = { _, _ in }

        private weak var tracked: WKWebView?
        private var timer: Timer?
        private var lastLoading: Bool?
        private var lastProgress: Double?

        func track(_ webView: WKWebView) {
            let changed = tracked !== webView
            tracked = webView
            if timer == nil {
                // KVO's change handler is @Sendable, and WKWebView is not. Sample on the main run loop instead.
                let timer = Timer(timeInterval: 1.0 / 12.0, target: self, selector: #selector(sampleProgress), userInfo: nil, repeats: true)
                timer.tolerance = 1.0 / 30.0
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
            guard changed else { return }
            lastLoading = nil
            lastProgress = nil
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(flushAfterSwap), object: nil)
            perform(#selector(flushAfterSwap), with: nil, afterDelay: 0)
        }

        func stop() {
            timer?.invalidate()
            timer = nil
            NSObject.cancelPreviousPerformRequests(withTarget: self)
            tracked = nil
        }

        @objc private func flushAfterSwap() {
            guard let webView = tracked else { return }
            publish(webView)
            sampleProgress()
        }

        @objc private func sampleProgress() {
            guard let webView = tracked else { return }
            let loading = webView.isLoading
            let progress = webView.estimatedProgress
            if lastLoading == loading, let lastProgress, abs(lastProgress - progress) < 0.01 {
                return
            }
            lastLoading = loading
            lastProgress = progress
            onLoading(loading, progress)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            publish(webView)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            publish(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            publish(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            publish(webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            publish(webView)
        }

        private func publish(_ webView: WKWebView) {
            onNavigate(webView, BrowserNavigationUpdate(
                title: webView.title,
                address: webView.url?.absoluteString,
                canGoBack: webView.canGoBack,
                canGoForward: webView.canGoForward
            ))
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let request = navigationAction.request.url {
                webView.load(URLRequest(url: request))
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
            completionHandler: @escaping (UIContextMenuConfiguration?) -> Void
        ) {
            webView.evaluateJavaScript("window.__calcVaultLastURL || ''") { [weak self] result, _ in
                let scriptURL = (result as? String).flatMap(URL.init(string:))
                let url = Self.saveURL(link: elementInfo.linkURL, touched: scriptURL)
                let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                    guard let url, let self else { return UIMenu(children: []) }
                    let save = UIAction(
                        title: String(localized: "Save to Memory"),
                        image: UIImage(systemName: "square.and.arrow.down")
                    ) { _ in
                        self.onSave(url)
                    }
                    return UIMenu(children: [save])
                }
                if Thread.isMainThread {
                    completionHandler(configuration)
                } else {
                    DispatchQueue.main.async {
                        completionHandler(configuration)
                    }
                }
            }
        }

        /// Prefer the element under the finger when it is a file, image, or video. Otherwise use the link.
        private static func saveURL(link: URL?, touched: URL?) -> URL? {
            if let touched, isSaveable(touched) { return touched }
            if let link { return link }
            return touched
        }

        private static func isSaveable(_ url: URL) -> Bool {
            let ext = url.pathExtension.lowercased()
            if ext.isEmpty { return false }
            guard let type = UTType(filenameExtension: ext) else { return true }
            if type.conforms(to: .html) { return false }
            return true
        }
    }
}
