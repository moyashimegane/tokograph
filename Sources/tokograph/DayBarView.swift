import AppKit
import SwiftUI
import TokographCore

struct DayBarView: View {
    @EnvironmentObject private var store: UsageStore

    let snapshot: DisplaySnapshot
    @Binding var selectedDay: Date?
    @Binding var selectedHour: DayHour?

    @State private var scrollGeneration = 0
    @State private var animatesScroll = true
    /// Where the pointer rested when the chart last appeared or moved by itself.
    @State private var restingPointer: NSPoint?

    private let pageWidth: CGFloat = 448
    private let plotHeight: CGFloat = 250
    private let hourAxisHeight: CGFloat = 18
    private let dateAxisHeight: CGFloat = 18
    private let calendar = Calendar.current

    private var chartHeight: CGFloat { plotHeight + hourAxisHeight + dateAxisHeight }

    private var currentDay: Date? { selectedDay ?? snapshot.windowDays.last }

    /// True until the window that contains the selected day has loaded.
    private var isWaitingForSelectedDay: Bool { selectedDay.map { !isLoaded($0) } ?? false }

    private var currentPage: Int {
        guard let currentDay else { return 0 }
        return snapshot.windowDays.firstIndex(where: {
            calendar.isDate($0, inSameDayAs: currentDay)
        }) ?? max(0, snapshot.windowDays.count - 1)
    }

    private var maximumHourlyTotal: WideUInt {
        snapshot.windowDays.flatMap { day in
            (0..<24).map { snapshot.cells[DayHour(day: day, hour: $0)] ?? WideUInt(0) }
        }.max() ?? WideUInt(0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            navigationHeader
            dayPicker
            HStack(alignment: .top, spacing: 4) {
                TimelineYAxis(maximum: maximumHourlyTotal, plotHeight: plotHeight,
                              axisHeight: hourAxisHeight + dateAxisHeight)
                SmoothHorizontalScrollView(
                    contentSize: CGSize(width: pageWidth * CGFloat(snapshot.windowDays.count),
                                        height: chartHeight),
                    pageWidth: pageWidth,
                    scrollTarget: TimelineScrollTarget(page: currentPage,
                                                       generation: scrollGeneration,
                                                       animated: animatesScroll),
                    onCenteredPage: centeredPageChanged,
                    onArrow: moveSelection
                ) {
                    HStack(spacing: 0) {
                        ForEach(snapshot.windowDays, id: \.self) { day in
                            TimelineDayPage(
                                day: day,
                                snapshot: snapshot,
                                maximum: maximumHourlyTotal,
                                selectedHour: selectedHour,
                                pageWidth: pageWidth,
                                plotHeight: plotHeight,
                                hourAxisHeight: hourAxisHeight,
                                dateAxisHeight: dateAxisHeight,
                                onSelect: { pickHour($0) },
                                onHover: hoverHour
                            )
                        }
                    }
                    .frame(width: pageWidth * CGFloat(snapshot.windowDays.count),
                           height: chartHeight, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
                .frame(height: chartHeight)
            }
            hourDetail
            totalsFooter
        }
        .onAppear {
            restingPointer = NSEvent.mouseLocation
            selectInitialHour()
            replaceMissingSelection()
        }
        .onChange(of: snapshot.windowDays) { _ in
            replaceMissingSelection()
            // The same scroll offset shows another day once the window changes.
            scrollToSelection(animated: false)
        }
        .onChange(of: store.isLoading) { isLoading in
            if !isLoading { replaceMissingSelection() }
        }
    }

    private var navigationHeader: some View {
        HStack(spacing: 6) {
            Button { navigateDay(by: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(store.isLoading || currentDay == nil)
            .help("Show previous day")
            .accessibilityLabel("Show previous day")

            Spacer()
            if let day = currentDay {
                let total = snapshot.dailyTotals[day] ?? WideUInt(0)
                Text("\(day.formatted(.dateTime.year().month(.abbreviated).day())) · "
                     + (isWaitingForSelectedDay
                        ? "Loading…" : "\(TokenCountFormatter.abbreviated(total)) tokens"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()

            Button { navigateDay(by: 1) } label: {
                Image(systemName: "chevron.right").frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(store.isLoading || !canNavigateForward)
            .help("Show next day")
            .accessibilityLabel("Show next day")
        }
    }

    private var canNavigateForward: Bool {
        guard let currentDay else { return false }
        return currentDay < calendar.startOfDay(for: snapshot.now)
    }

    private var dayPicker: some View {
        HStack(spacing: 2) {
            ForEach(snapshot.windowDays, id: \.self) { day in
                let isSelected = currentDay.map {
                    calendar.isDate($0, inSameDayAs: day)
                } ?? false
                let isToday = calendar.isDate(day, inSameDayAs: snapshot.now)
                let weekday = calendar.component(.weekday, from: day)
                Button {
                    if pickHour(DayHour(day: day, hour: selectedHour?.hour ?? 0)) {
                        scrollToSelection(animated: true)
                    }
                } label: {
                    VStack(spacing: 0) {
                        Text(showsMonth(day) ? day.formatted(.dateTime.month(.abbreviated)) : " ")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Text(calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                            .font(.system(size: 10, weight: isToday ? .bold : .regular))
                            .foregroundStyle(dayColor(weekday: weekday, isToday: isToday))
                        Text("\(calendar.component(.day, from: day))")
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(dayColor(weekday: weekday, isToday: isToday))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.year().month().day().weekday(.wide)))
                .accessibilityValue(isSelected ? "Selected" : "")
            }
        }
    }

    private func showsMonth(_ day: Date) -> Bool {
        day == snapshot.windowDays.first || calendar.component(.day, from: day) == 1
    }

    private func dayColor(weekday: Int, isToday: Bool) -> Color {
        if isToday { return .accentColor }
        if weekday == 1 { return .red }
        if weekday == 7 { return .blue }
        return .secondary
    }

    private var totalsFooter: some View {
        HStack {
            Text("Drag or scroll horizontally · Arrow keys move by hour · Shift moves by day")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer()
            if !store.isCurrentWindow {
                Button("Today") {
                    let now = Date() // the day may have changed since the snapshot was taken
                    selectHour(DayHour(day: calendar.startOfDay(for: now),
                                       hour: calendar.component(.hour, from: now)))
                    store.showToday()
                }
                .font(.caption)
                .disabled(store.isLoading)
            }
        }
    }

    private var hourDetail: some View {
        VStack(alignment: .leading, spacing: 1) {
            if isWaitingForSelectedDay {
                Text("Loading…")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else if let key = selectedHour {
                let value = snapshot.cells[key] ?? WideUInt(0)
                Text(hourTooltip(key, value: value))
                    .font(.caption)
                    .monospacedDigit()
                if let breakdown = modelBreakdown(for: key) {
                    Text(breakdown)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(4)
                        .truncationMode(.tail)
                } else {
                    Text("No model usage")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text("Hover a bar for details")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(height: 72, alignment: .topLeading)
    }

    private func selectInitialHour() {
        guard selectedHour == nil, let day = currentDay else { return }
        let isToday = calendar.isDate(day, inSameDayAs: snapshot.now)
        let hour = isToday ? calendar.component(.hour, from: snapshot.now) : 0
        selectedDay = day
        selectedHour = DayHour(day: day, hour: hour)
    }

    private func selectHour(_ key: DayHour) {
        selectedDay = key.day
        selectedHour = key
    }

    /// Selects an hour the user points at or moves to, unless its day is about to leave the window.
    @discardableResult
    private func pickHour(_ key: DayHour) -> Bool {
        guard store.keepsShowing(key.day) else { return false }
        selectHour(key)
        return true
    }

    /// Bars that slide under a resting pointer report a hover too. Only a pointer that has moved
    /// since may change the selection, or it would undo the click or key press that moved the chart.
    private func hoverHour(_ key: DayHour) {
        guard NSEvent.mouseLocation != restingPointer, !isWaitingForSelectedDay else { return }
        pickHour(key)
    }

    private func scrollToSelection(animated: Bool) {
        restingPointer = NSEvent.mouseLocation
        animatesScroll = animated
        scrollGeneration += 1
    }

    private func isLoaded(_ day: Date, in days: [Date]? = nil) -> Bool {
        (days ?? snapshot.windowDays).contains { calendar.isDate($0, inSameDayAs: day) }
    }

    /// Selects the last loaded day when the selected one is missing and no load is under way
    /// that could still bring it.
    private func replaceMissingSelection() {
        let days = store.snapshot.windowDays // `snapshot` may still be the previous one in onChange
        guard !store.isLoading, let last = days.last,
              !(selectedDay.map { isLoaded($0, in: days) } ?? false) else { return }
        selectHour(DayHour(day: last, hour: selectedHour?.hour ?? 0))
        scrollToSelection(animated: false)
    }

    private func centeredPageChanged(_ page: Int) {
        guard !isWaitingForSelectedDay, snapshot.windowDays.indices.contains(page) else { return }
        let day = snapshot.windowDays[page]
        guard currentDay.map({ !calendar.isDate($0, inSameDayAs: day) }) ?? true else { return }
        pickHour(DayHour(day: day, hour: selectedHour?.hour ?? 0))
    }

    private func navigateDay(by delta: Int) {
        guard let day = currentDay else { return }
        move(from: DayHour(day: day, hour: selectedHour?.hour ?? 0), byHours: delta * 24)
    }

    private func moveSelection(_ direction: Int, _ byDay: Bool) {
        guard let day = currentDay else { return }
        move(from: selectedHour ?? DayHour(day: day, hour: 0),
             byHours: direction * (byDay ? 24 : 1))
    }

    private func move(from base: DayHour, byHours delta: Int) {
        switch DayHourNavigation.destination(from: base, byHours: delta, in: snapshot.windowDays,
                                             today: snapshot.now, calendar: calendar) {
        case .loaded(let key):
            // Scrolls within a day too: the bar may be out of view.
            if pickHour(key) { scrollToSelection(animated: true) }
        case .needsLoading(let key):
            // The store ignores paging while it loads; selecting the day anyway would leave the
            // selection on a day that never arrives.
            guard !store.isLoading else { return }
            selectHour(key)
            if delta < 0 { store.showPreviousWeek() } else { store.showNextWeek() }
        case nil:
            break
        }
    }

    private func hourTooltip(_ key: DayHour, value: WideUInt) -> String {
        let date = key.day.formatted(.dateTime.year().month(.abbreviated).day())
        return "\(date), \(key.hour):00, \(TokenCountFormatter.exact(value)) tokens"
    }

    private func modelBreakdown(for key: DayHour) -> String? {
        guard let models = snapshot.perModel[key], !models.isEmpty else { return nil }
        return models.sorted {
            $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
        }.map {
            "\($0.key) \(TokenCountFormatter.abbreviated($0.value))"
        }.joined(separator: "\n")
    }
}

private struct TimelineYAxis: View {
    let maximum: WideUInt
    let plotHeight: CGFloat
    let axisHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                ForEach(0...4, id: \.self) { tick in
                    Text(label(for: 4 - tick))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .offset(y: CGFloat(tick) * plotHeight / 4 - 6)
                }
            }
            .frame(width: 40, height: plotHeight, alignment: .topTrailing)
            Color.clear.frame(width: 40, height: axisHeight)
        }
    }

    private func label(for numerator: Int) -> String {
        guard numerator > 0, maximum > WideUInt(0) else { return "0" }
        let value = UInt64(maximum.saturatedInt64)
        let divided = value / 4 * UInt64(numerator)
            + value % 4 * UInt64(numerator) / 4
        return TokenCountFormatter.abbreviated(WideUInt(divided))
    }
}

private struct TimelineDayPage: View {
    let day: Date
    let snapshot: DisplaySnapshot
    let maximum: WideUInt
    let selectedHour: DayHour?
    let pageWidth: CGFloat
    let plotHeight: CGFloat
    let hourAxisHeight: CGFloat
    let dateAxisHeight: CGFloat
    let onSelect: (DayHour) -> Void
    let onHover: (DayHour) -> Void

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                TimelineGridLines()
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
                    .frame(width: pageWidth, height: plotHeight)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<24, id: \.self) { hour in
                        bar(hour: hour)
                    }
                }
                .padding(.horizontal, 4)
                .frame(width: pageWidth, height: plotHeight, alignment: .bottom)
            }
            HStack(spacing: 2) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour.isMultiple(of: 3) ? "\(hour)" : " ")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 4)
            .frame(width: pageWidth, height: hourAxisHeight)
            HStack {
                Text(day.formatted(.dateTime.year().month(.abbreviated).day()))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(calendar.isDate(day, inSameDayAs: snapshot.now)
                                     ? Color.accentColor : Color.secondary)
                    .monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 5)
            .frame(width: pageWidth, height: dateAxisHeight)
        }
        .frame(width: pageWidth, height: plotHeight + hourAxisHeight + dateAxisHeight)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1)
        }
    }

    private func bar(hour: Int) -> some View {
        let key = DayHour(day: day, hour: hour)
        let value = snapshot.cells[key] ?? WideUInt(0)
        let ratio = CGFloat(value.scaled(to: 10_000, relativeTo: maximum)) / 10_000
        let selected = selectedHour == key
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 3)
                .fill(selected ? Color.accentColor.opacity(0.12) : Color.clear)
            if value > WideUInt(0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(selected ? Color.accentColor : Color.teal.opacity(0.82))
                    .frame(height: max(1, plotHeight * ratio))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { onHover(key) }
        }
        .onTapGesture { onSelect(key) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(key: key, value: value))
    }

    private func accessibilityLabel(key: DayHour, value: WideUInt) -> String {
        let date = day.formatted(.dateTime.year().month(.abbreviated).day())
        return "\(date), \(key.hour):00, \(TokenCountFormatter.exact(value)) tokens"
    }
}

private struct TimelineGridLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for tick in 0...4 {
            let y = rect.height * CGFloat(tick) / 4
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: rect.width, y: y))
        }
        return path
    }
}

private struct TimelineScrollTarget: Equatable {
    let page: Int
    let generation: Int
    let animated: Bool
}

private struct SmoothHorizontalScrollView<Content: View>: NSViewRepresentable {
    let contentSize: CGSize
    let pageWidth: CGFloat
    let scrollTarget: TimelineScrollTarget
    let onCenteredPage: (Int) -> Void
    let onArrow: (Int, Bool) -> Void
    let content: Content

    init(contentSize: CGSize, pageWidth: CGFloat, scrollTarget: TimelineScrollTarget,
         onCenteredPage: @escaping (Int) -> Void,
         onArrow: @escaping (Int, Bool) -> Void,
         @ViewBuilder content: () -> Content) {
        self.contentSize = contentSize
        self.pageWidth = pageWidth
        self.scrollTarget = scrollTarget
        self.onCenteredPage = onCenteredPage
        self.onArrow = onArrow
        self.content = content()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> DraggingScrollView {
        let scrollView = DraggingScrollView()
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .automatic
        scrollView.verticalScrollElasticity = .none
        scrollView.usesPredominantAxisScrolling = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.arrowHandler = onArrow

        let hostingView = NSHostingView(rootView: content)
        hostingView.frame = NSRect(origin: .zero, size: contentSize)
        scrollView.documentView = hostingView
        context.coordinator.hostingView = hostingView
        context.coordinator.scrollView = scrollView
        context.coordinator.appliedGeneration = scrollTarget.generation
        context.coordinator.observeBounds(of: scrollView.contentView)

        let coordinator = context.coordinator
        scrollView.onFirstLayout = { [weak coordinator] in coordinator?.moveToRequestedPage(animated: false) }
        DispatchQueue.main.async { scrollView.takeFocusIfUnclaimed() }
        return scrollView
    }

    func updateNSView(_ scrollView: DraggingScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.hostingView?.rootView = content
        context.coordinator.hostingView?.frame.size = contentSize
        scrollView.arrowHandler = onArrow
        if context.coordinator.appliedGeneration != scrollTarget.generation {
            context.coordinator.scrollToRequestedPage(animated: scrollTarget.animated)
        }
    }

    final class Coordinator: NSObject {
        var parent: SmoothHorizontalScrollView
        var hostingView: NSHostingView<Content>?
        weak var scrollView: DraggingScrollView?
        var boundsObserver: NSObjectProtocol?
        var lastCenteredPage: Int?
        var appliedGeneration: Int?
        var hasAppliedInitialPosition = false
        var runningPageAnimations = 0

        init(parent: SmoothHorizontalScrollView) {
            self.parent = parent
        }

        deinit {
            if let boundsObserver { NotificationCenter.default.removeObserver(boundsObserver) }
        }

        func observeBounds(of clipView: NSClipView) {
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
            ) { [weak self] _ in
                self?.boundsChanged()
            }
        }

        func scrollToRequestedPage(animated: Bool) {
            scrollView?.layoutSubtreeIfNeeded()
            hostingView?.layoutSubtreeIfNeeded()
            moveToRequestedPage(animated: animated)
        }

        func moveToRequestedPage(animated: Bool) {
            guard let scrollView else { return }
            appliedGeneration = parent.scrollTarget.generation
            let pageCount = max(1, Int(parent.contentSize.width / parent.pageWidth))
            let page = min(pageCount - 1, max(0, parent.scrollTarget.page))
            let maximumX = max(0, parent.contentSize.width - scrollView.contentView.bounds.width)
            let destination = NSPoint(x: min(CGFloat(page) * parent.pageWidth, maximumX), y: 0)
            lastCenteredPage = page
            if animated, abs(scrollView.contentView.bounds.origin.x - destination.x) > 1 {
                runningPageAnimations += 1
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.18
                    scrollView.contentView.animator().setBoundsOrigin(destination)
                }, completionHandler: { [weak self] in
                    guard let self else { return }
                    self.runningPageAnimations -= 1
                    self.boundsChanged() // the user may have scrolled elsewhere meanwhile
                })
            } else {
                if hasAppliedInitialPosition {
                    // Ends a scroll animation still under way, which would override this position.
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0
                        scrollView.contentView.animator().setBoundsOrigin(destination)
                    }
                }
                scrollView.contentView.scroll(to: destination)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            hasAppliedInitialPosition = true
        }

        private func boundsChanged() {
            // Pages passed on the way to a requested day are not a selection by the user.
            guard hasAppliedInitialPosition, runningPageAnimations == 0,
                  let scrollView, parent.pageWidth > 0 else { return }
            let midpoint = scrollView.contentView.bounds.midX
            let pageCount = max(1, Int(parent.contentSize.width / parent.pageWidth))
            let page = min(pageCount - 1, max(0, Int(midpoint / parent.pageWidth)))
            // A bar of a day beside the centered one can be selected too; let go of it once that
            // day has left the view. The viewport is a few points wider than a page.
            let selectedX = CGFloat(parent.scrollTarget.page) * parent.pageWidth
            let visible = scrollView.contentView.bounds.insetBy(dx: 8, dy: 0)
            let showsSelectedDay = visible.maxX > selectedX && visible.minX < selectedX + parent.pageWidth
            guard page != lastCenteredPage || !showsSelectedDay else { return }
            lastCenteredPage = page
            parent.onCenteredPage(page)
        }
    }
}

private final class DraggingScrollView: NSScrollView {
    var arrowHandler: ((Int, Bool) -> Void)?
    /// Runs once, before the first draw: positioning any later would show the first day for a
    /// moment and let the pointer select one of its bars.
    var onFirstLayout: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        installPanRecognizer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installPanRecognizer()
    }

    override func layout() {
        super.layout()
        guard contentView.bounds.width > 0, let onFirstLayout else { return }
        self.onFirstLayout = nil
        onFirstLayout()
    }

    override var acceptsFirstResponder: Bool { true }

    /// NSScrollView passes focus on to its document view, which does not handle the arrow keys.
    override func becomeFirstResponder() -> Bool { true }

    /// Lets the arrow keys work right away, without taking focus from a focused control.
    func takeFocusIfUnclaimed() {
        guard let window, window.firstResponder === window else { return }
        window.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        let direction: Int
        switch event.keyCode {
        case 123: direction = -1
        case 124: direction = 1
        default:
            super.keyDown(with: event)
            return
        }
        arrowHandler?(direction, event.modifierFlags.contains(.shift))
    }

    private func installPanRecognizer() {
        let pan = FocusPanGestureRecognizer(target: self, action: #selector(handleMousePan(_:)))
        pan.buttonMask = 0x1
        pan.delaysPrimaryMouseButtonEvents = true
        pan.onMouseDown = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
        addGestureRecognizer(pan)
    }

    @objc private func handleMousePan(_ recognizer: NSPanGestureRecognizer) {
        guard let documentView else { return }
        switch recognizer.state {
        case .began:
            window?.makeFirstResponder(self)
        case .changed:
            // Relative to the current position, which a finished load may have moved meanwhile.
            let translation = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            scroll(toX: contentView.bounds.origin.x - translation.x,
                   documentWidth: documentView.bounds.width)
        case .ended:
            let velocity = recognizer.velocity(in: self).x
            let projectedX = contentView.bounds.origin.x - velocity * 0.12
            animate(toX: projectedX, documentWidth: documentView.bounds.width)
        default:
            break
        }
    }

    private func scroll(toX proposedX: CGFloat, documentWidth: CGFloat) {
        let maximumX = max(0, documentWidth - contentView.bounds.width)
        contentView.scroll(to: NSPoint(x: min(max(0, proposedX), maximumX), y: 0))
        reflectScrolledClipView(contentView)
    }

    private func animate(toX proposedX: CGFloat, documentWidth: CGFloat) {
        let maximumX = max(0, documentWidth - contentView.bounds.width)
        let destination = NSPoint(x: min(max(0, proposedX), maximumX), y: 0)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            contentView.animator().setBoundsOrigin(destination)
        }
    }
}

private final class FocusPanGestureRecognizer: NSPanGestureRecognizer {
    var onMouseDown: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }
}
