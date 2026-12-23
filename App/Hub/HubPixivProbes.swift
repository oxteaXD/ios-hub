#if DEBUG
import Kingfisher
import SwiftUI
import UIKit

/// Pixiv 那一侧的测试页面，界面测试用启动参数 `-hub.probe <名字>` 打开（见 `HubProbe`）。
/// 用的都是假数据：色块代替图片，不联网、不登录。
enum HubPixivProbes {
    /// 详情页多图翻页右下角的页码列表。`imageHeight` 是图片区的高度：够高时列表往上开，很矮时往下开。
    static func pageJump(imageHeight: CGFloat) -> AnyView {
        AnyView(PageJumpProbe(imageHeight: imageHeight))
    }

    /// 全屏看图：三页图片的宽高比各不相同，传进去的比例却都是第一页的（多页作品就是这样），
    /// 用来看每一页是不是按自己的比例显示、没有被拉变形。
    static func fullscreenAspect() -> AnyView {
        FullscreenAspectProbe.prepareImages()
        return AnyView(FullscreenAspectProbe())
    }

    /// 动图压缩包的读取速度：拿一份本地假文件，比较上游原来的逐字节读取和现在的整块读取。
    static func transfer() -> AnyView {
        AnyView(TransferProbe())
    }
}

/// 读的是本地文件，没有网络的影响，量出来的是代码本身的上限。
private struct TransferProbe: View {
    @State private var result = ""

    var body: some View {
        Text(verbatim: result)
            .accessibilityIdentifier("probe.pixiv.transfer")
            .task {
                do {
                    result = try await Self.run()
                } catch {
                    result = "整块读取：不对，出错了（\(error)）"
                }
            }
    }

    private static func run() async throws -> String {
        let folder = FileManager.default.temporaryDirectory
        let source = folder.appendingPathComponent("hub-probe-transfer.bin")
        let destination = folder.appendingPathComponent("hub-probe-transfer.out")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination)
        }
        // 每段长度是质数，不和读取的块大小对齐，少一块、多一块、顺序错了都看得出来。
        let block = Data((0..<65_521).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ ($0 >> 8)) })
        var content = Data()
        while content.count < 2 * 1024 * 1024 {
            content.append(block)
        }
        try content.write(to: source)

        // 上游原来的写法。
        let clock = ContinuousClock()
        let byteStart = clock.now
        let (bytes, _) = try await URLSession.shared.bytes(for: URLRequest(url: source))
        var byByte = Data()
        for try await byte in bytes {
            byByte.append(byte)
        }
        let byteTime = byteStart.duration(to: clock.now)

        // 现在的写法，走的就是动图加载用的那个函数。
        let chunkStart = clock.now
        let (file, _) = try await NetworkClient.shared.urlSessionDownloadWithByteProgress(
            from: source,
            headers: [:],
            destinationURL: destination
        )
        let chunkTime = chunkStart.duration(to: clock.now)
        let isSame = try Data(contentsOf: file) == content && byByte == content

        return "逐字节读取：\(speed(content.count, byteTime))；整块读取：\(speed(content.count, chunkTime))；"
            + "整块读取更快：\(chunkTime < byteTime ? "是" : "不对")；内容一致：\(isSame ? "是" : "不对")；"
            + "大图切片没有漏：\(segmentsCoverEverything() ? "是" : "不对")"
    }

    /// 各种大小的文件切出来的段，都应该从头到尾首尾相连，既不漏也不重叠。超过 16 MB 的是原来会漏的。
    private static func segmentsCoverEverything() -> Bool {
        let segment: Int64 = 1024 * 1024
        let totals: [Int64] = [1, segment, segment + 1, 16 * segment, 16 * segment + 1, 33 * segment - 7, 100 * segment]
        return totals.allSatisfy { total in
            var next: Int64 = 0
            for range in PixivImageSegments.ranges(totalLength: total, segmentSize: segment) {
                guard range.start == next, range.end >= range.start, range.end - range.start < segment else { return false }
                next = range.end + 1
            }
            return next == total
        }
    }

    private static func speed(_ count: Int, _ time: Duration) -> String {
        "每秒 \(Int(Double(count) / 1024 / max(time / .seconds(1), 0.000_001))) KB"
    }
}

/// 和 Pixiv 插画详情页同样的结构：导航栈里推入一页，页面上下滚动，顶部是左右翻页的图片区。
/// 图片区有和「翻译图片」一样的长按菜单，页码放在菜单外面，图片区画在下面内容的上层。
private struct PageJumpProbe: View {
    let imageHeight: CGFloat
    /// 一打开就停在推入的那一页上，和详情页一样有上一级可回。
    @State private var path: [Int] = [1]

    var body: some View {
        NavigationStack(path: $path) {
            Text(verbatim: "测试首页")
                .accessibilityIdentifier("probe.root")
                .navigationDestination(for: Int.self) { _ in
                    PageJumpProbeDetail(imageHeight: imageHeight)
                }
        }
    }
}

private struct PageJumpProbeDetail: View {
    static let pageCount = 40
    let imageHeight: CGFloat
    @State private var page = 0
    @State private var imageTaps = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                pager
                    .frame(height: imageHeight)
                    .clipped()
                    .contextMenu {
                        Button {
                        } label: {
                            Text(verbatim: "测试菜单")
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        PixivPageJumpIndicator(currentPage: $page, pageCount: Self.pageCount)
                    }
                    .zIndex(1)

                VStack(alignment: .leading, spacing: 12) {
                    // 界面测试靠这两个数字判断发生了什么。
                    Text(verbatim: "\(page + 1)")
                        .accessibilityIdentifier("probe.page")
                    Text(verbatim: "\(imageTaps)")
                        .accessibilityIdentifier("probe.imageTaps")

                    // 让页面能上下滚动，和详情页一样。
                    ForEach(0..<30, id: \.self) { row in
                        Text(verbatim: "第 \(row + 1) 行")
                    }
                }
                .padding()
            }
        }
        .navigationTitle(Text(verbatim: "测试详情"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var pager: some View {
        TabView(selection: $page) {
            ForEach(0..<Self.pageCount, id: \.self) { index in
                Button {
                    imageTaps += 1
                } label: {
                    Color(hue: Double(index % 10) / 10, saturation: 0.45, brightness: 0.85)
                }
                .buttonStyle(.plain)
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
}

/// 一打开就是全屏看图，停在第 2 页（很宽的长条图）。
private struct FullscreenAspectProbe: View {
    /// 三页图片的尺寸：和传进去的比例一样的竖图、很宽的长条图、很高的长条图。
    static let imageSizes = [
        CGSize(width: 600, height: 800),
        CGSize(width: 900, height: 300),
        CGSize(width: 400, height: 1200),
    ]
    static let imageURLs = imageSizes.indices.map { "hub-probe://pixiv/fullscreen/\($0)" }

    /// 把三页图片放进图片的内存缓存。全屏看图先拿内存缓存里的图来显示，所以不会去联网。
    static func prepareImages() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for (index, size) in imageSizes.enumerated() {
            let hue = CGFloat(index) / CGFloat(imageSizes.count)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(hue: hue, saturation: 0.5, brightness: 0.85, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            ImageCache.default.store(image, forKey: imageURLs[index], toDisk: false)
        }
    }

    @State private var page = 1
    @State private var isPresented = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: "全屏看图测试")
                .accessibilityIdentifier("probe.root")

            if isPresented {
                FullscreenImageView(
                    imageURLs: Self.imageURLs,
                    fallbackImageURLs: [],
                    // 多页作品传进来的每一页都是第一页的比例。
                    aspectRatios: Array(repeating: 0.75, count: Self.imageURLs.count),
                    initialPage: $page,
                    isPresented: $isPresented
                )
            }

            // 界面测试靠它知道翻到了第几页。
            Text(verbatim: "\(page + 1)")
                .foregroundStyle(.white)
                .padding(.top, 70)
                .padding(.leading, 20)
                .allowsHitTesting(false)
                .accessibilityIdentifier("probe.page")
        }
    }
}
#endif
