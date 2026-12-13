import SwiftUI
import AppKit
import Translation
import AIBriefCore

@MainActor
final class AIBriefAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct AIBriefApp: App {
    @NSApplicationDelegateAdaptor(AIBriefAppDelegate.self) private var appDelegate
    @State private var store = NewsStore()

    var body: some Scene {
        Window("AI Brief", id: "main") {
            MainContentShell(store: store)
                .preferredColorScheme(store.preferredColorScheme)
                .frame(minWidth: 1060, minHeight: 700)
                .task {
                    await store.bootstrap()
                }
                .sheet(isPresented: $store.isShowingSettings) {
                    SettingsSheetView(store: store)
                        .preferredColorScheme(store.preferredColorScheme)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1380, height: 860)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    store.openSettings(tab: .appearance)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu("Feed") {
                Button("Refresh All RSS Feeds") {
                    Task { await store.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Search Articles") {
                    store.requestSearchFocus()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button(store.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                    store.isSidebarVisible.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Divider()

                Button("All Stories") { selectCategory(.all) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Models & Labs") { selectCategory(.modelsAndLabs) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Research") { selectCategory(.research) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Industry") { selectCategory(.industry) }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Dev & Open Source") { selectCategory(.devOpenSource) }
                    .keyboardShortcut("5", modifiers: .command)
                Button("Saved") { selectCategory(.saved) }
                    .keyboardShortcut("6", modifiers: .command)

                Divider()

                Button("Translate Feed Offline") {
                    store.toggleFeedTranslation()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("Translate Open Article Offline") {
                    store.toggleReaderTranslation()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(store.selectedArticle == nil || store.isLoadingReader)

                Divider()

                Button("Next Story") {
                    store.selectAdjacentArticle(offset: 1)
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("Previous Story") {
                    store.selectAdjacentArticle(offset: -1)
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("Toggle Bookmark") {
                    if let article = store.selectedArticle {
                        store.toggleBookmark(article)
                    }
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(store.selectedArticle == nil)

                Button("Toggle Reader / Full Web") {
                    store.readerDisplayMode = store.readerDisplayMode == .reader ? .web : .reader
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(store.selectedArticle == nil)

                Button("Wider Reader Pane") {
                    store.adjustReaderPaneWidth(by: 40)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(store.selectedArticle == nil)

                Button("Narrower Reader Pane") {
                    store.adjustReaderPaneWidth(by: -40)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(store.selectedArticle == nil)

                Button("Reset Reader Width") {
                    store.resetReaderPaneWidth()
                }
                .keyboardShortcut("0", modifiers: [.command, .option])
                .disabled(store.selectedArticle == nil)

                Button("Close Reader") {
                    store.closeReader()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(
                    store.selectedArticle == nil
                        || store.isSearchFieldFocused
                        || store.isShowingSettings
                        || store.readerDisplayMode == .web
                )
            }
        }
    }

    private func selectCategory(_ category: NewsCategory) {
        store.selectFilter(category: category, sourceID: nil)
    }
}

private struct MainContentShell: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Bindable var store: NewsStore
    @State private var clock = AnimaClock()
    @State private var isWindowFullScreen = false
    @State private var translationDownloadConfig: TranslationSession.Configuration?

    var body: some View {
        let reduceMotion = systemReduceMotion || store.reduceMotionOverride

        ZStack {
            AmbientAuroraBackground()

            GeometryReader { geometry in
                let availableWidth = geometry.size.width
                let sidebarWidth: CGFloat = store.isSidebarVisible ? 258 : 0
                let dividerWidth: CGFloat = 8
                let maxReaderWidth = max(440, min(780, availableWidth - sidebarWidth - dividerWidth - 400))
                let effectiveReaderWidth = min(store.readerPaneWidth, maxReaderWidth)

                HStack(spacing: 0) {
                    if store.isSidebarVisible {
                        EditorialSidebarView(store: store)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    EditorialFeedView(store: store)
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)

                    if let article = store.selectedArticle {
                        ReaderResizeDivider(
                            width: $store.readerPaneWidth,
                            maxWidth: maxReaderWidth,
                            onCommitWidth: { store.persistReaderPaneWidth() }
                        )

                        ArticleReaderPane(store: store, article: article)
                            .frame(width: effectiveReaderWidth)
                            .frame(maxHeight: .infinity)
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .offset(x: 60).combined(with: .opacity)
                                )
                            )
                            .zIndex(10)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Sidebar can be toggled from several places; animate it here once instead of at each call site.
                .animation(
                    AnimaMotion.resolved(AnimaMotion.fluidSpring, reduceMotion: reduceMotion),
                    value: store.isSidebarVisible
                )
            }
        }
        .environment(\.animaClock, clock)
        .environment(\.animaReduceMotion, reduceMotion)
        .environment(\.isWindowFullScreen, isWindowFullScreen)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                clock.now = .now
            }
        }
        .task {
            for await fullScreen in Self.fullScreenEvents() {
                isWindowFullScreen = fullScreen
            }
        }
        .onChange(of: store.needsLanguagePackDownload) { _, newLang in
            guard let newLang else {
                translationDownloadConfig = nil
                return
            }
            guard !store.isShowingSettings else { return }
            translationDownloadConfig = TranslationSession.Configuration(
                source: Locale.Language(identifier: "en"),
                target: newLang.localeLanguage
            )
        }
        .translationTask(translationDownloadConfig) { @Sendable session in
            do {
                try await session.prepareTranslation()
            } catch {
                // User cancelled download or system declined
            }
            await store.finishLanguagePackDownload()
        }
    }

    private nonisolated static func fullScreenEvents() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let enterToken = NotificationCenter.default.addObserver(
                forName: NSWindow.willEnterFullScreenNotification,
                object: nil,
                queue: .main
            ) { _ in
                continuation.yield(true)
            }
            let exitToken = NotificationCenter.default.addObserver(
                forName: NSWindow.willExitFullScreenNotification,
                object: nil,
                queue: .main
            ) { _ in
                continuation.yield(false)
            }
            nonisolated(unsafe) let tokens = [enterToken, exitToken]
            continuation.onTermination = { _ in
                for token in tokens {
                    NotificationCenter.default.removeObserver(token)
                }
            }
        }
    }
}

private struct ReaderResizeDivider: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var reduceMotion
    @Binding var width: CGFloat
    let maxWidth: CGFloat
    let onCommitWidth: () -> Void

    @FocusState private var isFocused: Bool
    @State private var dragStartWidth: CGFloat?
    @State private var isHovered = false

    private var upperBound: CGFloat {
        max(440, min(780, maxWidth))
    }

    private var clampedWidth: CGFloat {
        min(max(width, 440), upperBound)
    }

    var body: some View {
        let isActive = dragStartWidth != nil || isFocused

        ZStack {
            Rectangle()
                .fill(isFocused || isActive ? AnimaPalette.accentPrimary(scheme) : AnimaPalette.divider(scheme))
                .frame(width: isFocused ? 2.5 : (isActive ? 2 : (isHovered ? 1.5 : 0.85)))
                .animation(AnimaMotion.resolved(AnimaMotion.hover, reduceMotion: reduceMotion), value: isHovered)
                .animation(AnimaMotion.resolved(AnimaMotion.hover, reduceMotion: reduceMotion), value: isActive)

            Color.clear
                .frame(width: 8)
                .contentShape(Rectangle())
        }
        .ignoresSafeArea()
        .pointerStyle(.columnResize)
        .onHover { isHovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let upper = upperBound
                    let base = dragStartWidth ?? clampedWidth
                    if dragStartWidth == nil {
                        dragStartWidth = base
                    }
                    width = min(max(base - value.translation.width, 440), upper)
                }
                .onEnded { _ in
                    dragStartWidth = nil
                    onCommitWidth()
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(AnimaMotion.resolved(AnimaMotion.fluidSpring, reduceMotion: reduceMotion)) {
                width = min(560, upperBound)
            }
            onCommitWidth()
        }
        .focusable()
        .focused($isFocused)
        .onKeyPress(.leftArrow) {
            nudgeWidth(by: 40)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            nudgeWidth(by: -40)
            return .handled
        }
        .accessibilityLabel("Resize reader pane")
        .accessibilityValue("\(Int(clampedWidth)) points")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                nudgeWidth(by: 40)
            case .decrement:
                nudgeWidth(by: -40)
            @unknown default:
                break
            }
        }
        .help("Drag to resize reader pane · Double-click to reset · ⌘⌥←/→")
    }

    private func nudgeWidth(by delta: CGFloat) {
        let upper = upperBound
        let base = clampedWidth
        width = min(max(base + delta, 440), upper)
        onCommitWidth()
    }
}
