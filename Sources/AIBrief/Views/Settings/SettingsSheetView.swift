import SwiftUI
import Translation
import AIBriefCore

public struct SettingsSheetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dismiss) private var dismiss

    @Bindable var store: NewsStore
    @State private var selectedTab: SettingsTab

    @State private var customURLInput = ""
    @State private var customCategory: NewsCategory = .industry
    @State private var isAddingFeed = false
    @State private var addFeedError: String?
    @State private var addFeedSuccess: String?
    @State private var sourcePendingDeletion: NewsSource?
    @State private var localDownloadConfig: TranslationSession.Configuration?
    @FocusState private var isFeedURLFocused: Bool

    private var reduced: Bool {
        systemReduceMotion || store.reduceMotionOverride
    }

    public init(store: NewsStore) {
        self.store = store
        self._selectedTab = State(initialValue: store.settingsInitialTab)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: AnimaSpacing.md) {
                HStack(spacing: AnimaSpacing.xs) {
                    AnimaAppIconMark(size: 24, showsShadow: false)
                    Text("Settings")
                        .font(AnimaTypography.sectionHeading)
                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }

                Spacer(minLength: AnimaSpacing.xs)

                Picker("Settings Section", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Label(tab.displayName, systemImage: tab.symbolName)
                            .tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(minWidth: 280, maxWidth: 380)

                Spacer(minLength: AnimaSpacing.xs)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AnimaPalette.textSecondary(scheme))
                }
                .buttonStyle(AnimaIconButtonStyle(size: 30, reduceMotion: reduced))
                .animaGlassSurface(cornerRadius: AnimaRadius.pill, interactive: true)
                .accessibilityLabel("Close settings")
                .keyboardShortcut(.escape, modifiers: [])
                .help("Close Settings (Esc)")
            }
            .padding(AnimaSpacing.lg)

            Divider()
                .overlay(AnimaPalette.divider(scheme))

            ScrollView(.vertical, showsIndicators: true) {
                Group {
                    switch selectedTab {
                    case .appearance:
                        appearanceSection
                    case .translation:
                        translationSection
                    case .sources:
                        sourcesSection
                    }
                }
                .padding(AnimaSpacing.xl)
            }
        }
        .frame(minWidth: 680, idealWidth: 740, minHeight: 520, idealHeight: 580)
        .background(AmbientAuroraBackground(reduceMotion: true))
        .onAppear {
            selectedTab = store.settingsInitialTab
            Task { await store.refreshOfflineEngineStatus() }
        }
        .onChange(of: store.needsLanguagePackDownload, initial: true) { _, newLang in
            if let newLang {
                localDownloadConfig = TranslationSession.Configuration(
                    source: Locale.Language(identifier: "en"),
                    target: newLang.localeLanguage
                )
            } else {
                localDownloadConfig = nil
            }
        }
        .translationTask(localDownloadConfig) { @Sendable session in
            do {
                try await session.prepareTranslation()
            } catch {
                // User cancelled download or system declined
            }
            await MainActor.run {
                localDownloadConfig = nil
            }
            await store.finishLanguagePackDownload()
        }
        .confirmationDialog(
            "Remove Custom RSS Feed?",
            isPresented: Binding(
                get: { sourcePendingDeletion != nil },
                set: { if !$0 { sourcePendingDeletion = nil } }
            ),
            presenting: sourcePendingDeletion
        ) { source in
            Button("Remove \(source.name)", role: .destructive) {
                store.removeCustomSource(source.id)
                sourcePendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                sourcePendingDeletion = nil
            }
        } message: { source in
            Text("This removes \(source.feedURL.absoluteString) from your RSS sources list.")
        }
    }

    // MARK: - Appearance & Motion

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: AnimaSpacing.lg) {
            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Theme")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: AnimaSpacing.sm) {
                    ForEach(AppAppearance.allCases) { option in
                        let isSelected = store.appearance == option
                        Button {
                            store.appearance = option
                        } label: {
                            VStack(spacing: AnimaSpacing.xs) {
                                Image(systemName: option.symbolName)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(isSelected ? AnimaPalette.accentPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                                    .accessibilityHidden(true)
                                Text(option.displayName)
                                    .font(AnimaTypography.caption)
                                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .animaCardSurface(cornerRadius: AnimaRadius.sm, isHighlighted: isSelected, isSelected: isSelected)
                            .contentShape(RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous))
                        }
                        .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                        .accessibilityLabel(option.displayName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Default Feed Layout")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: AnimaSpacing.sm) {
                    ForEach(FeedLayoutMode.allCases) { mode in
                        let isSelected = store.layoutMode == mode
                        Button {
                            store.layoutMode = mode
                        } label: {
                            HStack(spacing: AnimaSpacing.xs) {
                                Image(systemName: mode.symbolName)
                                    .accessibilityHidden(true)
                                Text(mode.displayName)
                            }
                            .font(AnimaTypography.subheadline)
                            .foregroundStyle(AnimaPalette.textPrimary(scheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, AnimaSpacing.sm)
                            .animaCardSurface(cornerRadius: AnimaRadius.sm, isHighlighted: isSelected, isSelected: isSelected)
                            .contentShape(RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous))
                        }
                        .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                        .accessibilityLabel(mode.displayName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                HStack {
                    Text("Reader Typography Size")
                        .font(AnimaTypography.subheadline)
                        .foregroundStyle(AnimaPalette.textSecondary(scheme))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(Int(store.readerFontSize)) pt")
                        .font(AnimaTypography.meta)
                        .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                }
                Slider(value: $store.readerFontSize, in: 14...23, step: 1)
                    .tint(AnimaPalette.accentPrimary(scheme))
                    .accessibilityLabel("Reader typography size")
                    .accessibilityValue("\(Int(store.readerFontSize)) points")

                Text("The quick brown fox jumps over the lazy dog — ตัวอย่างขนาดตัวอักษรในหน้าอ่านบทความ")
                    .font(AnimaTypography.readerProse(size: store.readerFontSize))
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    .padding(AnimaSpacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animaCardSurface(cornerRadius: AnimaRadius.sm)
            }

            Toggle(isOn: $store.reduceMotionOverride) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reduced Motion Mode")
                        .font(AnimaTypography.subheadline)
                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    Text("Disables spring transitions, shimmer sweeps, hover lift, and continuous symbol motion.")
                        .font(AnimaTypography.caption)
                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                }
            }
            .toggleStyle(.switch)
            .padding(AnimaSpacing.md)
            .animaCardSurface(cornerRadius: AnimaRadius.sm)
        }
    }

    // MARK: - Offline Mac AI Translation

    private var translationSection: some View {
        VStack(alignment: .leading, spacing: AnimaSpacing.lg) {
            // Live On-Device Status
            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Mac On-Device AI Status (100% Offline)")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: AnimaSpacing.sm) {
                    statusCard(
                        title: "Apple Intelligence",
                        subtitle: store.offlineEngineStatus?.appleIntelligenceDetail ?? "Checking…",
                        isReady: store.offlineEngineStatus?.appleIntelligenceAvailable ?? false,
                        symbol: "cpu"
                    )

                    let trStatus = store.offlineEngineStatus?.appleTranslationStatus ?? .unsupported
                    statusCard(
                        title: "Apple Translation (EN → \(store.translationLanguage.shortBadge))",
                        subtitle: trStatus.displayName,
                        isReady: trStatus == .installed,
                        symbol: "character.bubble"
                    )
                }

                if store.offlineEngineStatus?.appleTranslationStatus == .downloadRequired {
                    Button {
                        store.requestLanguagePackDownload()
                    } label: {
                        Label(
                            "Download \(store.translationLanguage.englishName) Offline Pack",
                            systemImage: "arrow.down.circle.fill"
                        )
                        .font(AnimaTypography.subheadline)
                        .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                        .padding(.horizontal, AnimaSpacing.md)
                        .padding(.vertical, AnimaSpacing.xs)
                        .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                }
            }

            // Target Language Picker
            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Target Translation Language")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 140), spacing: AnimaSpacing.xs)],
                    spacing: AnimaSpacing.xs
                ) {
                    ForEach(TranslationTargetLanguage.allCases) { lang in
                        let isSelected = store.translationLanguage == lang
                        Button {
                            store.changeTranslationLanguage(lang)
                        } label: {
                            HStack(spacing: AnimaSpacing.xs) {
                                Text(lang.shortBadge)
                                    .font(AnimaTypography.badge)
                                    .foregroundStyle(isSelected ? AnimaPalette.accentPrimary(scheme) : AnimaPalette.textMuted(scheme))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(lang.nativeName)
                                        .font(AnimaTypography.subheadline)
                                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                                    Text(lang.englishName)
                                        .font(AnimaTypography.caption)
                                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                                }
                                Spacer()
                            }
                            .padding(AnimaSpacing.sm)
                            .animaCardSurface(cornerRadius: AnimaRadius.sm, isHighlighted: isSelected, isSelected: isSelected)
                            .contentShape(RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous))
                        }
                        .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                        .accessibilityLabel("\(lang.englishName) (\(lang.nativeName))")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            // Offline Engine Mode
            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Offline Engine Mode")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: AnimaSpacing.xs) {
                    ForEach(OfflineTranslationEngine.allCases) { engine in
                        let isSelected = store.translationEngine == engine
                        Button {
                            store.translationEngine = engine
                        } label: {
                            HStack(alignment: .top, spacing: AnimaSpacing.sm) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(isSelected ? AnimaPalette.accentPrimary(scheme) : AnimaPalette.textMuted(scheme))
                                    .padding(.top, 2)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(engine.displayName)
                                        .font(AnimaTypography.subheadline)
                                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                                    Text(engine.descriptionText)
                                        .font(AnimaTypography.caption)
                                        .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                            }
                            .padding(AnimaSpacing.sm)
                            .animaCardSurface(cornerRadius: AnimaRadius.sm, isHighlighted: isSelected, isSelected: isSelected)
                            .contentShape(RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous))
                        }
                        .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                        .accessibilityLabel(engine.displayName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func statusCard(title: String, subtitle: String, isReady: Bool, symbol: String) -> some View {
        HStack(spacing: AnimaSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isReady ? AnimaPalette.statusSuccess(scheme) : AnimaPalette.statusWarning(scheme))
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill((isReady ? AnimaPalette.statusSuccess(scheme) : AnimaPalette.statusWarning(scheme)).opacity(0.15))
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                Text(subtitle)
                    .font(AnimaTypography.caption)
                    .foregroundStyle(isReady ? AnimaPalette.statusSuccess(scheme) : AnimaPalette.statusWarning(scheme))
            }
            Spacer()
        }
        .padding(AnimaSpacing.sm)
        .frame(maxWidth: .infinity)
        .animaCardSurface(cornerRadius: AnimaRadius.sm)
    }

    // MARK: - RSS Sources

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: AnimaSpacing.lg) {
            VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                Text("Add Custom RSS / Atom Feed")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                HStack(alignment: .bottom, spacing: AnimaSpacing.sm) {
                    VStack(alignment: .leading, spacing: AnimaSpacing.xxs) {
                        Text("Feed URL")
                            .font(AnimaTypography.caption)
                            .foregroundStyle(AnimaPalette.textMuted(scheme))
                        TextField("https://example.com/feed.xml", text: $customURLInput)
                            .textFieldStyle(.plain)
                            .focused($isFeedURLFocused)
                            .padding(.horizontal, AnimaSpacing.sm)
                            .frame(height: 34)
                            .animaCardSurface(cornerRadius: AnimaRadius.xs)
                            .onSubmit {
                                if !isAddingFeed && !customURLInput.trimmingCharacters(in: .whitespaces).isEmpty {
                                    addCustomFeed()
                                }
                            }
                            .onChange(of: customURLInput) { _, newValue in
                                addFeedError = nil
                                if !newValue.isEmpty {
                                    addFeedSuccess = nil
                                }
                            }
                            .accessibilityLabel("RSS or Atom feed URL")
                    }

                    VStack(alignment: .leading, spacing: AnimaSpacing.xxs) {
                        Text("Category")
                            .font(AnimaTypography.caption)
                            .foregroundStyle(AnimaPalette.textMuted(scheme))
                        Picker("Category", selection: $customCategory) {
                            ForEach(NewsCategory.feedCategories) { cat in
                                Text(cat.displayName).tag(cat)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155, height: 34)
                    }

                    Button {
                        addCustomFeed()
                    } label: {
                        Group {
                            if isAddingFeed {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(width: 78)
                            } else {
                                Text("Add Feed")
                                    .font(AnimaTypography.subheadline)
                                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                            }
                        }
                        .padding(.horizontal, AnimaSpacing.md)
                        .frame(height: 34)
                        .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle(reduceMotion: reduced))
                    .disabled(isAddingFeed || customURLInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Text("Supports RSS 2.0 and Atom feeds · Validated live before adding")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.textMuted(scheme))

                if let error = addFeedError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(AnimaTypography.caption)
                        .foregroundStyle(AnimaPalette.statusDanger(scheme))
                } else if let success = addFeedSuccess {
                    Label(success, systemImage: "checkmark.circle.fill")
                        .font(AnimaTypography.caption)
                        .foregroundStyle(AnimaPalette.statusSuccess(scheme))
                }
            }

            VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                Text("Active & Built-in RSS Feeds (\(store.sources.count))")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: AnimaSpacing.xs) {
                    ForEach(store.sources) { source in
                        HStack(spacing: AnimaSpacing.sm) {
                            PublisherMonogramBadge(
                                sourceName: source.name,
                                brandHex: source.brandHex,
                                size: 22
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(source.name)
                                        .font(AnimaTypography.subheadline)
                                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                                    Text(source.format.rawValue.uppercased())
                                        .font(AnimaTypography.badge)
                                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(AnimaPalette.skeletonBase(scheme)))
                                    if source.isCustom {
                                        Text("CUSTOM")
                                            .font(AnimaTypography.badge)
                                            .foregroundStyle(AnimaPalette.accentGlow(scheme))
                                    }
                                }
                                Text(source.feedURL.absoluteString)
                                    .font(AnimaTypography.caption)
                                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                                    .lineLimit(1)

                                if let syncError = store.sourceErrors[source.id] {
                                    Label(syncError, systemImage: "exclamationmark.triangle.fill")
                                        .font(AnimaTypography.caption)
                                        .foregroundStyle(AnimaPalette.statusDanger(scheme))
                                        .lineLimit(2)
                                        .padding(.top, 2)
                                }
                            }

                            Spacer()

                            if source.isCustom {
                                Button {
                                    sourcePendingDeletion = source
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AnimaPalette.statusDanger(scheme))
                                }
                                .buttonStyle(AnimaIconButtonStyle(size: 30, reduceMotion: reduced))
                                .accessibilityLabel("Remove \(source.name)")
                                .help("Remove custom feed")
                            }

                            Toggle("Enable \(source.name)", isOn: Binding(
                                get: { source.isEnabled },
                                set: { _ in store.toggleSourceEnabled(source.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                        .padding(AnimaSpacing.sm)
                        .animaCardSurface(cornerRadius: AnimaRadius.sm)
                    }
                }
            }
        }
    }

    private func addCustomFeed() {
        addFeedError = nil
        addFeedSuccess = nil
        isAddingFeed = true

        let urlToTry = customURLInput
        let categoryToUse = customCategory

        Task {
            do {
                let added = try await store.addCustomSource(urlString: urlToTry, category: categoryToUse)
                customURLInput = ""
                addFeedSuccess = "Added \(added.name)!"
                AccessibilityNotification.Announcement("Added \(added.name)").post()
            } catch {
                addFeedError = error.localizedDescription
                isFeedURLFocused = true
                AccessibilityNotification.Announcement("Could not add feed: \(error.localizedDescription)").post()
            }
            isAddingFeed = false
        }
    }
}

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case appearance
    case translation
    case sources

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appearance: return "Appearance"
        case .translation: return "Translation"
        case .sources: return "RSS Sources"
        }
    }

    public var symbolName: String {
        switch self {
        case .appearance: return "paintbrush"
        case .translation: return "character.bubble"
        case .sources: return "dot.radiowaves.left.and.right"
        }
    }
}
