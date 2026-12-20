import SwiftUI
import AppKit
import TokographCore

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot = DisplaySnapshot.initial
    @Published private(set) var isLoading = false
    @Published private(set) var lastRefreshFailed = false
    @Published private(set) var selectedWindowEnd: Date?
    private var running = false
    private var dirty = false
    private var loadingToday = Date.distantPast // the date changes at midnight, the load does not
    private let source = ClaudeCodeSource() // 変わっていないファイルの結果を、次の読み込みで使い回す

    init(snapshot: DisplaySnapshot = .initial, selectedWindowEnd: Date? = nil) {
        self.snapshot = snapshot
        self.selectedWindowEnd = selectedWindowEnd
    }

    var isCurrentWindow: Bool { selectedWindowEnd == nil }

    /// False for a day that is still on screen but leaves the window once the current load ends.
    func keepsShowing(_ day: Date) -> Bool {
        guard isLoading else { return true }
        let calendar = Calendar.current
        let end = selectedWindowEnd ?? loadingToday
        guard let start = calendar.date(byAdding: .day, value: -13, to: end) else { return true }
        return day >= start && day <= end
    }

    func showPreviousWeek() {
        guard !isLoading else { return }
        let calendar = Calendar.current
        let currentEnd = selectedWindowEnd ?? calendar.startOfDay(for: Date())
        guard let previousEnd = calendar.date(byAdding: .day, value: -7, to: currentEnd) else { return }
        selectedWindowEnd = previousEnd
        refresh()
    }

    func showNextWeek() {
        guard !isLoading, let currentEnd = selectedWindowEnd else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let nextEnd = calendar.date(byAdding: .day, value: 7, to: currentEnd) else { return }
        selectedWindowEnd = nextEnd >= today ? nil : nextEnd
        refresh()
    }

    func showToday() {
        // Unlike paging, this is safe while loading: refresh() runs once more for the new window.
        guard selectedWindowEnd != nil else { return }
        selectedWindowEnd = nil
        refresh()
    }

    func refresh() {
        if running { dirty = true; return } // coalesce
        running = true; isLoading = true
        let defaultsValue = UserDefaults.standard.string(forKey: "configRoot")
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        let now = Date()
        let calendar = Calendar.current
        let requestedWindowEnd = selectedWindowEnd
        loadingToday = calendar.startOfDay(for: now)
        // Cross-root rule: resolve synchronously and clear held data *before* detaching if the
        // resolved root differs from what's currently shown — the old root's data must never
        // remain visible while a different root's refresh is in flight.
        let resolution = ConfigRoot.resolve(defaultsValue: defaultsValue, env: env, home: home)
        let resolvedRootPath: String
        switch resolution {
        case .resolved(let root): resolvedRootPath = root.path
        case .configError: resolvedRootPath = ""
        }
        let previousRoot = snapshot.rootPath
        if !previousRoot.isEmpty && previousRoot != resolvedRootPath {
            snapshot = DisplaySnapshot.initial
        }
        Task.detached(priority: .userInitiated) { [weak self, source] in
            let snap = RefreshEngine.runRefresh(defaultsValue: defaultsValue, env: env, home: home,
                                                source: source, now: now,
                                                windowEnd: requestedWindowEnd, calendar: calendar)
            guard !Task.isCancelled else { return } // cancelled refresh publishes nothing
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard !Task.isCancelled else { return }
                if requestedWindowEnd != self.selectedWindowEnd {
                    // Another window was chosen meanwhile and its refresh is queued below: showing
                    // this one first would replace good data with a window nobody wants any more.
                } else if snap.state == .error, snap.rootPath == self.snapshot.rootPath,
                          snap.windowDays == self.snapshot.windowDays,
                          self.snapshot.state == .ok {
                    // Same-root failure: keep the last successful data on screen and surface a
                    // footer note instead of blanking a working grid over a transient error.
                    self.lastRefreshFailed = true
                } else {
                    self.snapshot = snap
                    self.lastRefreshFailed = false
                }
                self.isLoading = false
                self.running = false
                if self.dirty { self.dirty = false; self.refresh() } // exactly one follow-up
            }
        }
    }
}

@main
struct TokographApp: App {
    @StateObject private var store: UsageStore
    private let windowObserver: NSObjectProtocol?

    init() {
        MeasureMode.runIfRequested()
        let s = UsageStore()
        _store = StateObject(wrappedValue: s)
        // Refresh trigger fallback: key-window notification.
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in s.refresh() } // coalescing absorbs double-fires with onAppear
        }
    }

    var body: some Scene {
        MenuBarExtra("Tokograph", systemImage: "square.grid.3x3.middle.filled") {
            HeatmapPopover()
                .environmentObject(store)
                .onAppear { store.refresh() }
        }
        .menuBarExtraStyle(.window)
    }
}
