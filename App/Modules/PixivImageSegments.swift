import Foundation

/// 大图分段加载时怎么切。
///
/// 上游把段数限制在「线程数 × 2」，每段又固定 1 MB，更大的图片后面那一截没有人去取，留成了空白。
/// 这里按文件大小切满。同时加载几段由上游的线程数限制管着，段数多了也不会多占连接。
nonisolated enum PixivImageSegments {
    /// 从头到尾依次相连、首尾都包含在内的字节范围，最后一段可能短一些。
    static func ranges(totalLength: Int64, segmentSize: Int64) -> [(start: Int64, end: Int64)] {
        stride(from: 0, to: totalLength, by: Int64.Stride(segmentSize)).map { start in
            (start: start, end: min(totalLength, start + segmentSize) - 1)
        }
    }
}
