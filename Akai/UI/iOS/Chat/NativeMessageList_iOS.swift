#if os(iOS)
import SwiftUI
import UIKit

struct NativeRowState: Equatable {
    let message: ChatMessage
    let queued: Bool
    let joining: Bool
    let canRegenerate: Bool
    let editing: Bool
    let width: CGFloat
}

struct NativeListRow {
    let id: String
    let state: NativeRowState
    let view: () -> AnyView
}

@Observable
final class NativeListModel {
    var following = true
    var near = true
    @ObservationIgnored weak var controller: NativeListController?
    @ObservationIgnored var mark: ChatScrollMark?
}

struct NativeMessageList: View {
    static let enabled = UserDefaults.standard.object(forKey: "AkaiNativeList") == nil || UserDefaults.standard.bool(forKey: "AkaiNativeList")

    let chatKey: String
    let savedMark: ChatScrollMark?
    let onLeave: (ChatScrollMark?, String) -> Void
    let rows: [NativeListRow]
    @State private var model = NativeListModel()

    private var showsJump: Bool {
        !model.following && !model.near
    }

    var body: some View {
        GeometryReader { proxy in
            NativeMessageScroll(chatKey: chatKey, rows: rows, savedMark: savedMark, insets: proxy.safeAreaInsets, model: model)
                .ignoresSafeArea(edges: .vertical)
        }
        .overlay(alignment: .bottom) {
            ZStack {
                if showsJump {
                    ScrollToLatestButton {
                        model.controller?.jump()
                    }
                    .transition(.opacity.combined(with: .offset(y: 10)))
                }
            }
            .offset(y: 20)
            .animation(.interpolatingSpring(mass: 1, stiffness: 380, damping: 39), value: showsJump)
        }
        .onDisappear {
#if DEBUG
            ScrollLog.note("leave \(chatKey) following \(model.following) mark \(model.mark.map { "\($0)" } ?? "none")")
#endif
            onLeave(model.following ? nil : model.mark, chatKey)
        }
    }
}

private struct NativeMessageScroll: UIViewControllerRepresentable {
    let chatKey: String
    let rows: [NativeListRow]
    let savedMark: ChatScrollMark?
    let insets: EdgeInsets
    let model: NativeListModel

    func makeUIViewController(context: Context) -> NativeListController {
        let controller = NativeListController(chatKey: chatKey, model: model, mark: savedMark)
        model.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: NativeListController, context: Context) {
        controller.update(rows: rows, environment: context.environment, insets: insets, transaction: context.transaction)
    }
}

private struct NativeRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let row = subviews.first else { return .zero }
        let size = row.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let width = proposal.width ?? size.width
        guard let height = proposal.height, height > 0, height < 1_000_000 else {
            return CGSize(width: width, height: size.height)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private struct NativeRowShell: View {
    let content: AnyView
    let environment: EnvironmentValues
    let onHeight: (CGFloat) -> Void

    var body: some View {
        NativeRowLayout {
            content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { value in
                    onHeight(value)
                }
        }
        .environment(\.self, environment)
    }
}

final class NativeChatScroll: UIScrollView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

@MainActor
final class NativeListController: UIViewController, UIScrollViewDelegate {
    private final class Host {
        let controller: UIHostingController<NativeRowShell>
        var state: NativeRowState
        var dirty = true

        init(controller: UIHostingController<NativeRowShell>, state: NativeRowState) {
            self.controller = controller
            self.state = state
        }
    }

    private struct Plan {
        var tops: [CGFloat] = [0]
        var ids: [String] = []
        var index: [String: Int] = [:]

        var total: CGFloat {
            tops[ids.count]
        }

        func row(at y: CGFloat) -> Int {
            var low = 0
            var high = ids.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if tops[middle] <= y {
                    low = middle
                } else {
                    high = middle - 1
                }
            }
            return low
        }

        func rows(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
            guard !ids.isEmpty, bottom > 0, top < total else { return 0..<0 }
            return row(at: max(top, 0))..<(row(at: min(bottom, total)) + 1)
        }
    }

    private let scroll = NativeChatScroll()
    private let model: NativeListModel
    private let chatKey: String
    private var savedMark: ChatScrollMark?
    private var rows: [NativeListRow] = []
    private var hosts: [String: Host] = [:]
    private var heights: [String: CGFloat] = [:]
    private var guesses: [String: CGFloat] = [:]
    private var plan = Plan()
    private var stale = true
    private var environment = EnvironmentValues()
    private var insets = UIEdgeInsets.zero
    private var width: CGFloat = 0
    private var placed: (offset: CGFloat, height: CGFloat) = (0, 0)
    private var positioned = false
    private var following = true
    private var touching = false
    private var rising = false
    private var arranging = false
    private var measuring = false

    init(chatKey: String, model: NativeListModel, mark: ChatScrollMark?) {
        self.chatKey = chatKey
        self.model = model
        self.savedMark = mark
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func loadView() {
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.automaticallyAdjustsScrollIndicatorInsets = false
        scroll.alwaysBounceVertical = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.keyboardDismissMode = .interactive
        scroll.delegate = self
        scroll.onLayout = { [weak self] in
            self?.arrange()
        }
        view = scroll
#if DEBUG
        ScrollSampler.shared.start(native: scroll) { [weak self] in
            self?.hosts.mapValues { $0.controller.view.frame } ?? [:]
        }
#endif
    }

    private var moving: Bool {
        scroll.isTracking || scroll.isDragging || scroll.isDecelerating
    }

    private var distanceToEnd: CGFloat {
        plan.total + insets.bottom - scroll.contentOffset.y - scroll.bounds.height
    }

    func update(rows new: [NativeListRow], environment: EnvironmentValues, insets edges: EdgeInsets, transaction: Transaction) {
        self.environment = environment
        let old = rows
        rows = new
        stale = true
        if positioned {
            follow(old)
        }
        for row in new {
            guard let host = hosts[row.id] else { continue }
            if host.state != row.state {
                host.state = row.state
                host.dirty = true
            }
            withTransaction(transaction) {
                host.controller.rootView = shell(row)
            }
        }
        inset(UIEdgeInsets(top: edges.top + 16, left: 0, bottom: edges.bottom, right: 0))
        scroll.setNeedsLayout()
    }

    func jump() {
        Haptics.shared.selection()
        halt()
        following = true
        scroll.setNeedsLayout()
    }

    private func halt() {
        rising = false
        touching = false
        if scroll.isDecelerating {
            scroll.setContentOffset(scroll.contentOffset, animated: false)
        }
    }

    private func follow(_ old: [NativeListRow]) {
        let sent = rows.suffix(max(0, rows.count - old.count)).contains { $0.state.message.isUser && $0.id.hasPrefix("local-") }
        let asked = (rows.last?.state.message.prompts.count ?? 0) > (old.last?.state.message.prompts.count ?? 0) && distanceToEnd < 120
        guard !following, sent || asked || rows.count < old.count else { return }
        halt()
        following = true
    }

    private func inset(_ new: UIEdgeInsets) {
        guard new != insets else { return }
        insets = new
        let apply = { [self] in
            let offset = scroll.contentOffset
            arranging = true
            scroll.contentInset = new
            scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: new.top - 16, left: 0, bottom: new.bottom, right: 0)
            scroll.contentOffset = offset
            arranging = false
        }
        let field = following ? nil : focused(in: scroll)
        guard positioned, following || field != nil, scroll.window != nil else {
            apply()
            return
        }
        UIView.animate(withDuration: 0.25, delay: 0, options: [UIView.AnimationOptions(rawValue: 7 << 16), .beginFromCurrentState, .allowUserInteraction]) {
            apply()
            if let field {
                self.reveal(field)
            }
            self.arrange()
        }
    }

    private func focused(in view: UIView) -> UIView? {
        if view.isFirstResponder {
            return view
        }
        for child in view.subviews {
            if let found = focused(in: child) {
                return found
            }
        }
        return nil
    }

    private func reveal(_ field: UIView) {
        let frame = field.convert(field.bounds, to: scroll).insetBy(dx: 0, dy: -16)
        let offset = scroll.contentOffset.y
        let target = min(max(offset, frame.maxY + insets.bottom - scroll.bounds.height), frame.minY - insets.top)
        if abs(target - offset) > 0.5 {
            scroll.contentOffset = CGPoint(x: 0, y: target)
        }
    }

    private func arrange() {
        let size = scroll.bounds.size
        guard !arranging, size.width > 1, size.height > 1, !rows.isEmpty || !hosts.isEmpty else { return }
        arranging = true
        defer { arranging = false }
        if rising, scroll.isTracking {
            rising = false
        }
        if positioned, following, !moving, abs(size.height - placed.height) < 0.5, abs(scroll.contentOffset.y - placed.offset) > 0.5 {
            following = distanceToEnd < 4
        }
        if abs(size.width - width) > 0.5 {
            width = size.width
            guesses.removeAll()
            stale = true
            hosts.values.forEach { $0.dirty = true }
        }
        var restored: ChatScrollMark?
        if !positioned {
            positioned = true
            restored = savedMark.flatMap { mark in rows.contains { $0.id == mark.id } ? mark : nil }
            following = restored == nil
#if DEBUG
            ScrollLog.note("position \(chatKey) messages \(rows.count) mark \(restored.map { "\($0)" } ?? "none")")
#endif
        }
        let anchors = visible()
        var next = stale ? measured() : plan
        var target = aim(next, size, anchors, restored)
        for _ in 0..<12 {
            guard ready(next.rows(from: target, to: target + size.height)) else { break }
            next = measured()
            target = aim(next, size, anchors, restored)
        }
        let shown = next.rows(from: target, to: target + size.height)
        let waiting = next.rows(from: target - size.height, to: target + size.height * 2)
            .filter { index in !shown.contains(index) && hosts[next.ids[index]].map { $0.dirty } ?? true }
            .sorted { max(shown.lowerBound - $0, $0 - shown.upperBound) < max(shown.lowerBound - $1, $1 - shown.upperBound) }
        if waiting.prefix(2).reduce(false, { ready($1..<($1 + 1)) || $0 }) {
            next = measured()
            target = aim(next, size, anchors, restored)
        }
        if waiting.count > 2 {
            DispatchQueue.main.async { [weak self] in
                self?.scroll.setNeedsLayout()
            }
        }
        UIView.performWithoutAnimation {
            place(next, keeping: next.rows(from: target - size.height * 2, to: target + size.height * 3))
        }
        plan = next
        stale = false
        if scroll.contentSize != CGSize(width: size.width, height: next.total) {
            scroll.contentSize = CGSize(width: size.width, height: next.total)
        }
        if abs(scroll.contentOffset.y - target) > 0.25 {
            scroll.contentOffset = CGPoint(x: 0, y: target)
        }
        placed = (scroll.contentOffset.y, size.height)
        report()
    }

    private func aim(_ plan: Plan, _ size: CGSize, _ anchors: [(id: String, top: CGFloat)], _ restored: ChatScrollMark?) -> CGFloat {
        let lowest = -insets.top
        let highest = max(lowest, plan.total + insets.bottom - size.height)
        if let restored, let index = plan.index[restored.id] {
            return min(max(plan.tops[index] + restored.offset - insets.top, lowest), highest)
        }
        if following, !scroll.isTracking {
            return highest
        }
        var target = scroll.contentOffset.y
        if rising {
            return target
        }
        if let anchor = anchors.first(where: { plan.index[$0.id] != nil }), let index = plan.index[anchor.id] {
            target += plan.tops[index] - anchor.top
        }
        return moving ? target : min(max(target, lowest), highest)
    }

    private func visible() -> [(id: String, top: CGFloat)] {
        let top = scroll.contentOffset.y + insets.top
        let bottom = scroll.contentOffset.y + scroll.bounds.height
        return plan.rows(from: top, to: bottom).map { (plan.ids[$0], plan.tops[$0]) }
    }

    private func measured() -> Plan {
        var next = Plan()
        next.ids.reserveCapacity(rows.count)
        next.tops.reserveCapacity(rows.count + 1)
        var top: CGFloat = 0
        for (index, row) in rows.enumerated() {
            next.ids.append(row.id)
            next.index[row.id] = index
            top += height(row)
            next.tops.append(top)
        }
        return next
    }

    private func height(_ row: NativeListRow) -> CGFloat {
        if let known = heights[row.id] ?? guesses[row.id] {
            return known
        }
        let message = row.state.message
        let text = message.isUser ? message.content : message.visibleContent
        let perLine = max(30, min(max(width, 320), 740) / 8.8)
        let breaks = CGFloat(text.reduce(0) { $1 == "\n" ? $0 + 1 : $0 })
        let lines = ceil(CGFloat(text.count) / perLine) + breaks * 0.5
        let media = CGFloat((message.isUser ? message.attachments : message.allAttachments).count) * 240
        let guess = (message.isUser ? 72 : 80) + lines * 24 + media
        guesses[row.id] = guess
        return guess
    }

    private func ready(_ indexes: Range<Int>) -> Bool {
        var changed = false
        for index in indexes {
            let row = rows[index]
            let host = hosts[row.id] ?? host(row)
            guard host.dirty else { continue }
            host.dirty = false
            let value = measure(host)
            if abs(value - height(row)) > 0.5 {
                changed = true
            }
            heights[row.id] = value
        }
        return changed
    }

    private func measure(_ host: Host) -> CGFloat {
        measuring = true
        defer { measuring = false }
        var value: CGFloat = 0
        for _ in 0..<4 {
            UIView.performWithoutAnimation {
                host.controller.view.layoutIfNeeded()
            }
            let next = max(1, ceil(host.controller.sizeThatFits(in: CGSize(width: width, height: .infinity)).height))
            guard next != value else { break }
            value = next
        }
        return value
    }

    private func host(_ row: NativeListRow) -> Host {
        let controller = UIHostingController(rootView: shell(row))
        controller.safeAreaRegions = []
        controller.view.backgroundColor = .clear
        let host = Host(controller: controller, state: row.state)
        hosts[row.id] = host
        UIView.performWithoutAnimation {
            addChild(controller)
            controller.view.frame = CGRect(x: 0, y: 0, width: width, height: height(row))
            scroll.insertSubview(controller.view, at: 0)
            controller.didMove(toParent: self)
        }
        return host
    }

    private func shell(_ row: NativeListRow) -> NativeRowShell {
        let id = row.id
        return NativeRowShell(content: row.view(), environment: environment) { [weak self] value in
            self?.reported(id, value)
        }
    }

    private func reported(_ id: String, _ value: CGFloat) {
        let value = max(1, ceil(value))
        guard !measuring, let host = hosts[id] else { return }
        host.dirty = false
        guard abs((heights[id] ?? 0) - value) > 0.5 else { return }
#if DEBUG
        ScrollLog.note("reported \(id) \(heights[id] ?? -1) -> \(value)")
#endif
        heights[id] = value
        guard arranging else {
            stale = true
            scroll.setNeedsLayout()
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.stale = true
            self?.scroll.setNeedsLayout()
        }
    }

    private func place(_ next: Plan, keeping range: Range<Int>) {
        var order: [(index: Int, view: UIView)] = []
        for (id, host) in hosts {
            guard let index = next.index[id], range.contains(index) || !host.state.message.done || host.state.message.prompts.contains(where: { $0.isOpen }) else {
                host.controller.willMove(toParent: nil)
                host.controller.view.removeFromSuperview()
                host.controller.removeFromParent()
                hosts[id] = nil
                continue
            }
            let frame = CGRect(x: 0, y: next.tops[index], width: width, height: next.tops[index + 1] - next.tops[index])
            if host.controller.view.frame != frame {
                host.controller.view.frame = frame
            }
            order.append((index, host.controller.view))
        }
        order.sort { $0.index < $1.index }
        for (position, item) in order.enumerated() where scroll.subviews[position] !== item.view {
            scroll.insertSubview(item.view, at: position)
        }
    }

    private func report() {
        guard scroll.window != nil, scroll.bounds.height > 40 else { return }
        if touching, !moving, !rising {
            touching = false
        }
        let distance = distanceToEnd
        if !touching, !following, distance < 4 {
            following = true
        }
        if !plan.ids.isEmpty {
            let top = scroll.contentOffset.y + insets.top
            let index = plan.row(at: max(0, top))
            model.mark = ChatScrollMark(id: plan.ids[index], offset: top - plan.tops[index])
        }
#if DEBUG
        ScrollLog.note(String(format: "geo o=%.1f c=%.1f t=%.1f v=%.1f", scroll.contentOffset.y, plan.total, scroll.contentOffset.y + insets.top, scroll.bounds.height - insets.top - insets.bottom))
        if let last = plan.ids.last {
            ScrollLog.note(String(format: "last %@ min=%.1f max=%.1f", last, plan.tops[plan.ids.count - 1], plan.total))
        }
#endif
        let near = distance < 120
        let following = following
        guard model.following != following || model.near != near else { return }
        let model = model
        Task { @MainActor in
            if model.following != following {
                model.following = following
            }
            if model.near != near {
                model.near = near
            }
        }
    }

    private func rest() {
        touching = false
        rising = false
        following = distanceToEnd < 4
        report()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        touching = true
        rising = false
        following = false
        report()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            rest()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        rest()
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        touching = true
        rising = true
        following = false
        return true
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        rest()
    }
}
#endif
