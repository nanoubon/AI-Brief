# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

AI Brief: a macOS 15+ SwiftUI news reader that aggregates AI-lab RSS/Atom feeds, extracts article text into a native reader, and translates cards/articles on-device (Apple Intelligence / Apple Translation). Swift 6 toolchain (`swift-tools-version: 6.0`), no third-party dependencies.

## Commands

The active developer dir on this machine is Command Line Tools, which lack the Swift Testing macros, so `swift test` fails to build unless it uses Xcode's toolchain (as `build-app.sh` does):

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build                          # debug build
swift test                           # all tests (Swift Testing, not XCTest)
swift test --filter FeedParserTests  # one suite; use Suite/method name, e.g. FeedParserTests/parsesRSS2Feed
./scripts/build-app.sh               # release build → build/AI Brief.app (generates icon, Info.plist, ad-hoc signs)
./scripts/build-app.sh --debug       # same, debug config
open "build/AI Brief.app"
```

`build-app.sh` writes its own Info.plist (bundle id `com.aibrief.app`, ATS arbitrary loads on); `AppConfig/Info.plist` is only used by the Xcode project.

## Two build systems

`Package.swift` is the primary build (SPM picks up files automatically). `AIBrief.xcodeproj` lists every source file explicitly, so a new or renamed `.swift` file must also be added to the Xcode project or the Xcode build breaks.

## Architecture

Two targets:

- **AIBriefCore** (library, testable, no SwiftUI): models, networking, reader extraction, persistence, translation. Services are `actor`s; models are `Codable & Sendable` value types.
- **AIBrief** (executable): SwiftUI app. Depends on Core.

Data flow centers on `NewsStore` (`Sources/AIBrief/State/NewsStore.swift`), a single `@MainActor @Observable` object that owns all app state and all Core services:

- **Feed sync**: `refreshAll()` consumes `FeedAggregator.streamArticles(from:)`, an `AsyncStream<FeedSyncEvent>` (`sourceStarted/Completed/Failed/finished`) fetched concurrently per source via a task group. On cold start the store commits early once ~8 articles arrive, then merges everything with `FeedAggregator.merge(_:keepingSourceIDs:)` (drops disabled sources, then `deduplicateAndSort`). `MetadataEnricher` fills missing images/metadata afterward.
- **Reader**: `ReaderContentExtractor.loadDocument(for:)` turns article HTML into a `ReaderDocument` of `ReaderBlock`s; the reader pane renders blocks natively, with `ArticleWebView` as the web fallback (`ReaderDisplayMode`).
- **Translation**: `OfflineTranslationService` streams `ReaderTranslationEvent` / `CardTranslationEvent`. Engine choice (`OfflineTranslationEngine`) picks Foundation Models (LLM) first with Apple Translation (NMT) as fallback, or NMT only. Both paths are gated by `#if canImport(...)` and `#available(macOS 26.0, *)`, so on older systems they return `nil` and the UI must handle "no engine".
- **Persistence**: `LocalStore` writes JSON (ISO-8601 dates) to `~/Library/Application Support/AIBrief/` for cached articles, bookmarks, read IDs and sources (auto-migrating legacy `AnimaNews` data if present). UI preferences live in `UserDefaults` under `anima.*` keys, set from `didSet` on the store's properties.
- Long-running work is held in `Task` properties on the store (`refreshTask`, `readerTask`, translation tasks) and cancelled before restarting; follow that pattern for new async work.
- Derived/filtered feed state is recomputed in `didSet` via `recomputeDerivedState()` rather than computed properties.

Feed sources are hardcoded in `Sources/AIBriefCore/Sources/DefaultSources.swift` (id, feed URL, `FeedFormat`, `NewsCategory`, brand color); user changes are persisted by `LocalStore`.

UI styling goes through the design system in `Sources/AIBrief/DesignSystem/`: `AnimaPalette`, `AnimaTypography`, surface modifiers (`ThemeTokens.swift`) and `AnimaMotion` (`MotionTokens.swift`).

## Tests

`Tests/AIBriefCoreTests` cover Core only (parser, aggregator dedupe, reader extraction, `LocalStore` with a temp `baseDirectory`, translation models). They use inline XML/HTML fixtures and don't hit the network. The app target has no tests.
