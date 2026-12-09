import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 插画详情页多图翻页右下角的页码，可以拿来快速跳页。
///
/// - 轻点：在页码旁边弹出一列页码，停在当前页（高亮），点哪一页跳到哪一页；点列表外面（图片上）收起。
/// - 按住约 0.3 秒后不松手上下拖：高亮跟着手指上下走（手指每移动一行的高度换一页），每换一页轻震一下，
///   松手跳到高亮的那一页。拖出列表的上下边缘会接着往前、往后翻，越往外翻得越快。
///   按住了没拖就松手，列表留着，和轻点一样。
///
/// 图片区够高时列表在页码上方；图片很矮（比如很宽的长条图）时改到页码下方，盖在下面的信息区上，
/// 所以详情页给图片区加了 `zIndex`。这个组件要放在图片区「翻译图片」长按菜单的外面，
/// 否则长按页码会弹出那个菜单。接入的改动见 `patches/pixiv/hub-page-jump.patch`。
struct PixivPageJumpIndicator: View {
    @Binding var currentPage: Int
    let pageCount: Int

    @State private var model = PixivPageJumpModel()

    /// 页码外面一圈的留白，也算在按得到的范围里，比页码本身好按。
    private static let blockPadding: CGFloat = 8
    /// 列表和页码之间的空隙。
    private static let listGap: CGFloat = 6
    /// 列表的宽度，三位数的页码也放得下。
    private static let listWidth: CGFloat = 64
    /// 列表的圆角。
    private static let listCornerRadius: CGFloat = 14

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                if model.isOpen {
                    // 列表开着时盖住整个图片区：点列表外面收起，不会翻页，也不会打开大图。
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            model.close()
                        }
                        .accessibilityLabel(Text(verbatim: "收起页码列表"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("pixiv.pageJump.dismiss")
                }
                indicator(sectionHeight: proxy.size.height)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomTrailing)
        }
        .sensoryFeedback(.selection, trigger: model.selectionTick)
        .sensoryFeedback(.impact(weight: .light), trigger: model.pressTick)
        .onChange(of: currentPage) { _, _ in
            model.close()
        }
        .onDisappear {
            model.close()
        }
    }

    private func indicator(sectionHeight: CGFloat) -> some View {
        let shownPage = model.isDragging ? model.highlighted : currentPage
        let label = "\(shownPage + 1) / \(pageCount)"
        // 列表摆在页码旁边：往上开时列表底边离页码顶边 listGap，往下开时列表顶边离页码底边 listGap。
        // 对齐的参照是连同外圈留白的一整块，所以要扣掉留白。
        let verticalShift = Self.listGap - Self.blockPadding
        let trailingShift = Self.blockPadding

        return Text(verbatim: label)
            .font(.caption)
            .fontWeight(.medium)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.clear)
                    .glassEffect(.regular, in: .rect(cornerRadius: 12))
            }
            .padding(Self.blockPadding)
            .contentShape(Rectangle())
            .gesture(
                PixivPageJumpPressGesture(
                    onTap: {
                        toggle(sectionHeight: sectionHeight)
                    },
                    onPressBegan: { y in
                        model.beginDrag(
                            at: y,
                            currentPage: currentPage,
                            pageCount: pageCount,
                            sectionHeight: sectionHeight
                        )
                    },
                    onPressMoved: { y in
                        model.drag(to: y)
                    },
                    onPressEnded: { cancelled in
                        if let target = model.endDrag(cancelled: cancelled) {
                            jump(to: target)
                        }
                    }
                )
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "页码"))
            .accessibilityValue(Text(verbatim: label))
            .accessibilityHint(Text(verbatim: "轻点展开页码列表；长按后上下拖动选页，松手跳到那一页"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("pixiv.pageJump.indicator")
            .accessibilityAction {
                toggle(sectionHeight: sectionHeight)
            }
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    jump(to: currentPage + 1)
                case .decrement:
                    jump(to: currentPage - 1)
                @unknown default:
                    break
                }
            }
            .overlay(alignment: model.opensUpward ? .topTrailing : .bottomTrailing) {
                if model.isOpen {
                    pageList
                        .alignmentGuide(.top) { dimensions in dimensions[.bottom] + verticalShift }
                        .alignmentGuide(.bottom) { dimensions in dimensions[.top] - verticalShift }
                        .alignmentGuide(.trailing) { dimensions in dimensions[.trailing] + trailingShift }
                }
            }
    }

    private var pageList: some View {
        let rowHeight = PixivPageJumpModel.rowHeight
        return Group {
            if model.isDragging {
                // 按住拖动时列表不自己滚动：显示哪几页由拖动决定。
                VStack(spacing: 0) {
                    ForEach(model.windowTop..<(model.windowTop + model.visibleRows), id: \.self) { page in
                        pageRow(page)
                            .modifier(PageRowAccessibility(page: page, isHighlighted: page == model.highlighted))
                    }
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            ForEach(0..<pageCount, id: \.self) { page in
                                Button {
                                    jump(to: page)
                                } label: {
                                    pageRow(page)
                                }
                                .buttonStyle(.plain)
                                .modifier(PageRowAccessibility(page: page, isHighlighted: page == model.highlighted))
                                .id(page)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        let top = model.windowTop
                        proxy.scrollTo(top, anchor: .top)
                        // 排完版之后再对一次位置，免得刚出现时还没排好、没滚过去。
                        Task { @MainActor in
                            await Task.yield()
                            proxy.scrollTo(top, anchor: .top)
                        }
                    }
                }
            }
        }
        .frame(width: Self.listWidth, height: CGFloat(model.visibleRows) * rowHeight)
        .background(.regularMaterial, in: .rect(cornerRadius: Self.listCornerRadius))
        .clipShape(.rect(cornerRadius: Self.listCornerRadius))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pixiv.pageJump.list")
    }

    private func pageRow(_ page: Int) -> some View {
        let isHighlighted = page == model.highlighted
        let isCurrent = page == currentPage
        let foreground: Color = isHighlighted ? .white : (isCurrent ? .accentColor : .primary)
        return Text(verbatim: "\(page + 1)")
            .font(.subheadline)
            .fontWeight(isHighlighted || isCurrent ? .semibold : .regular)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: PixivPageJumpModel.rowHeight)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.accentColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                }
            }
            .contentShape(Rectangle())
    }

    private func toggle(sectionHeight: CGFloat) {
        if model.isOpen {
            model.close()
        } else {
            model.open(currentPage: currentPage, pageCount: pageCount, sectionHeight: sectionHeight, dragging: false)
        }
    }

    private func jump(to page: Int) {
        model.close()
        guard pageCount > 0 else { return }
        let target = min(max(page, 0), pageCount - 1)
        if target != currentPage {
            currentPage = target
        }
    }
}

/// 列表里每一行的无障碍信息；界面测试也靠它找到某一页、读出哪一页高亮。
private struct PageRowAccessibility: ViewModifier {
    let page: Int
    let isHighlighted: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text(verbatim: "第 \(page + 1) 页"))
            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
            .accessibilityIdentifier("pixiv.pageJump.page.\(page + 1)")
    }
}

/// 页码列表的状态：开没开、往哪边开、显示哪几页、高亮哪一页，以及按住拖动时手指位置到页码的换算。
@MainActor @Observable
final class PixivPageJumpModel {
    /// 每一行的高度；按住拖动时手指每移动这么多换一页。
    static let rowHeight: CGFloat = 36
    /// 最多同时显示几行。
    static let maxRows = 7
    /// 页码上方至少放得下几行才往上开，否则往下开。
    static let minRowsAbove = 4
    /// 页码本身连同外圈留白、和列表的空隙、列表上方留的边，一共占掉的高度。
    static let reservedHeight: CGFloat = 46

    private(set) var isOpen = false
    private(set) var isDragging = false
    private(set) var opensUpward = true
    private(set) var visibleRows = 7
    /// 列表最上面一行是第几页（从 0 数）。
    private(set) var windowTop = 0
    /// 高亮的是第几页（从 0 数）。
    private(set) var highlighted = 0
    /// 每换一次高亮加一，用来触发轻震。
    private(set) var selectionTick = 0
    /// 每开始一次按住拖动加一，用来触发轻震。
    private(set) var pressTick = 0

    @ObservationIgnored private var pageCount = 1
    /// 按住拖动开始时手指的纵坐标（窗口坐标）。
    @ObservationIgnored private var startY: CGFloat = 0
    /// 按住拖动开始时手指对应列表里的哪个位置（以行为单位，0 是最上面一行的上沿）。
    @ObservationIgnored private var startSlot: CGFloat = 0
    /// 这次按住拖动有没有换过高亮；没换过就松手，列表留着。
    @ObservationIgnored private var didMove = false
    @ObservationIgnored private var autoDirection = 0
    @ObservationIgnored private var autoSpeed: Double = 0
    @ObservationIgnored private var autoCarry: Double = 0
    @ObservationIgnored private var autoScrollTask: Task<Void, Never>?

    /// 打开列表，停在当前页。`sectionHeight` 是图片区的高度，用来决定往上开还是往下开、显示几行。
    func open(currentPage: Int, pageCount: Int, sectionHeight: CGFloat, dragging: Bool) {
        guard pageCount > 0 else { return }
        stopAutoScroll()
        self.pageCount = pageCount
        let current = min(max(currentPage, 0), pageCount - 1)
        let wanted = min(Self.maxRows, pageCount)
        let usableHeight = sectionHeight.isFinite ? max(sectionHeight - Self.reservedHeight, 0) : 0
        let rowsAbove = Int(min((usableHeight / Self.rowHeight).rounded(.down), CGFloat(Self.maxRows)))
        if rowsAbove >= min(Self.minRowsAbove, wanted) {
            opensUpward = true
            visibleRows = min(wanted, rowsAbove)
        } else {
            opensUpward = false
            visibleRows = wanted
        }
        windowTop = clampedTop(current - visibleRows / 2)
        highlighted = current
        didMove = false
        isDragging = dragging
        isOpen = true
    }

    func close() {
        stopAutoScroll()
        if isDragging {
            isDragging = false
        }
        if isOpen {
            isOpen = false
        }
    }

    /// 按住页码够久了：打开列表进入拖动选页。`y` 是手指的纵坐标（窗口坐标）。
    func beginDrag(at y: CGFloat, currentPage: Int, pageCount: Int, sectionHeight: CGFloat) {
        open(currentPage: currentPage, pageCount: pageCount, sectionHeight: sectionHeight, dragging: true)
        guard isOpen else { return }
        startY = y
        // 手指的起点对应当前页那一行的正中，往上下各移动半行才换页。
        startSlot = CGFloat(highlighted - windowTop) + 0.5
        pressTick &+= 1
    }

    /// 手指移到了 `y`：高亮跟着走；出了列表的上下边缘就接着往前、往后翻。
    func drag(to y: CGFloat) {
        guard isDragging else { return }
        let slot = startSlot + (y - startY) / Self.rowHeight
        let rows = CGFloat(visibleRows)
        if slot < 0 {
            autoScroll(direction: -1, overshoot: -slot)
            highlight(windowTop)
        } else if slot >= rows {
            autoScroll(direction: 1, overshoot: slot - rows)
            highlight(windowTop + visibleRows - 1)
        } else {
            autoScroll(direction: 0, overshoot: 0)
            highlight(windowTop + Int(slot))
        }
    }

    /// 松手。返回要跳到的页（从 0 数）；不用跳时是 nil。
    func endDrag(cancelled: Bool) -> Int? {
        guard isDragging else { return nil }
        stopAutoScroll()
        isDragging = false
        if cancelled {
            close()
            return nil
        }
        // 按住了没拖：列表留着，接下来可以滚动、点选。
        guard didMove else { return nil }
        let target = highlighted
        close()
        return target
    }

    /// 手指出了列表边缘之后每秒翻几页：刚出边缘时 6 页，越往外越快，最多每秒 48 页。
    static func autoScrollSpeed(overshoot: CGFloat) -> Double {
        6 + 14 * Double(min(max(overshoot, 0), 3))
    }

    private func highlight(_ page: Int) {
        let clamped = min(max(page, 0), pageCount - 1)
        guard clamped != highlighted else { return }
        highlighted = clamped
        didMove = true
        selectionTick &+= 1
    }

    private func clampedTop(_ top: Int) -> Int {
        min(max(top, 0), max(pageCount - visibleRows, 0))
    }

    private func autoScroll(direction: Int, overshoot: CGFloat) {
        guard direction != 0 else {
            stopAutoScroll()
            return
        }
        autoDirection = direction
        autoSpeed = Self.autoScrollSpeed(overshoot: overshoot)
        guard autoScrollTask == nil else { return }
        autoCarry = 0
        autoScrollTask = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = clock.now
                let elapsed = last.duration(to: now) / .seconds(1)
                last = now
                guard let self, !Task.isCancelled else { return }
                self.advanceAutoScroll(by: elapsed)
            }
        }
    }

    private func advanceAutoScroll(by elapsed: Double) {
        guard isDragging, autoDirection != 0 else { return }
        autoCarry += autoSpeed * max(elapsed, 0)
        while autoCarry >= 1 {
            autoCarry -= 1
            let newTop = clampedTop(windowTop + autoDirection)
            if newTop != windowTop {
                windowTop = newTop
            }
            highlight(autoDirection < 0 ? windowTop : windowTop + visibleRows - 1)
        }
    }

    private func stopAutoScroll() {
        autoScrollTask?.cancel()
        autoScrollTask = nil
        autoDirection = 0
        autoSpeed = 0
        autoCarry = 0
    }
}

/// 把 `PixivPageJumpPressRecognizer` 接到 SwiftUI 上。纵坐标一律用窗口坐标。
private struct PixivPageJumpPressGesture: UIGestureRecognizerRepresentable {
    let onTap: () -> Void
    let onPressBegan: (CGFloat) -> Void
    let onPressMoved: (CGFloat) -> Void
    /// 参数表示是不是被系统打断了（打断时不跳页）。
    let onPressEnded: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> PixivPageJumpPressRecognizer {
        PixivPageJumpPressRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: PixivPageJumpPressRecognizer, context: Context) {
        let y = recognizer.currentLocation.y
        switch recognizer.state {
        case .began:
            onPressBegan(y)
        case .changed:
            onPressMoved(y)
        case .ended:
            if recognizer.isTap {
                onTap()
            } else {
                onPressMoved(y)
                onPressEnded(false)
            }
        case .cancelled:
            onPressEnded(true)
        default:
            break
        }
    }
}

/// 页码上的触摸：没按够时间就松开算轻点；按住约 0.3 秒、手指没怎么动，才开始拖动选页。
/// 开始拖动之前手指一动（超过 10 点）就放弃，让页面照常滚动、翻页。
final class PixivPageJumpPressRecognizer: UIGestureRecognizer {
    static let pressDuration: Duration = .milliseconds(300)
    static let allowableMovement: CGFloat = 10

    /// 这一次是不是轻点。
    private(set) var isTap = false
    /// 跟踪的那根手指现在的位置（窗口坐标）。
    private(set) var currentLocation: CGPoint = .zero
    private var trackedTouch: UITouch?
    private var startLocation: CGPoint = .zero
    private var pressTask: Task<Void, Never>?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard trackedTouch == nil else {
            // 又放上来一根手指：还没开始拖就放弃；已经在拖了就不理它。
            if state == .possible {
                state = .failed
            } else {
                for touch in touches {
                    ignore(touch, for: event)
                }
            }
            return
        }
        guard touches.count == 1, let touch = touches.first else {
            state = .failed
            return
        }
        trackedTouch = touch
        isTap = false
        startLocation = touch.location(in: nil)
        currentLocation = startLocation
        pressTask = Task { [weak self] in
            try? await Task.sleep(for: PixivPageJumpPressRecognizer.pressDuration)
            guard !Task.isCancelled, let self, self.state == .possible else { return }
            self.stopOuterScrolling()
            self.state = .began
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        currentLocation = touch.location(in: nil)
        switch state {
        case .possible:
            let distance = hypot(currentLocation.x - startLocation.x, currentLocation.y - startLocation.y)
            if distance > Self.allowableMovement {
                state = .failed
            }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        currentLocation = touch.location(in: nil)
        switch state {
        case .possible:
            isTap = true
            state = .ended
        case .began, .changed:
            state = .ended
        default:
            break
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        switch state {
        case .possible:
            state = .failed
        case .began, .changed:
            state = .cancelled
        default:
            break
        }
    }

    override func reset() {
        super.reset()
        pressTask?.cancel()
        pressTask = nil
        trackedTouch = nil
    }

    /// 开始拖动时，让外面的滚动视图放开这次触摸：把它们的拖动手势关掉再打开，
    /// 这次触摸接下来就不会再滚动页面了。
    private func stopOuterScrolling() {
        var view = trackedTouch?.view
        while let current = view {
            if let scrollView = current as? UIScrollView, scrollView.panGestureRecognizer.isEnabled {
                scrollView.panGestureRecognizer.isEnabled = false
                scrollView.panGestureRecognizer.isEnabled = true
            }
            view = current.superview
        }
    }
}

#Preview("页码列表") {
    Color.gray
        .frame(height: 360)
        .overlay(alignment: .bottomTrailing) {
            PixivPageJumpIndicator(currentPage: .constant(3), pageCount: 40)
        }
}
