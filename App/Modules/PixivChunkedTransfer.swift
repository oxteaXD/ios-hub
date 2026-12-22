import Foundation

/// 按系统收到的整块数据接收一次网络请求，给 Pixiv 下载文件用（动图的压缩包、保存原图）。
///
/// 上游用的是 `URLSession.bytes(for:)`，一个字节一个字节地取，而且取的循环跑在主线程上：
/// 每取一个字节都可能要在主线程和后台之间切换一次，速度卡在这里，网络再快也没有用。
/// 这里改成系统每收到一块就整块交出去。
nonisolated final class PixivChunkedTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    typealias Chunks = AsyncThrowingStream<Data, any Error>

    private let lock = NSLock()
    private var responseWaiter: CheckedContinuation<URLResponse, any Error>?
    private let chunks: Chunks.Continuation

    private init(chunks: Chunks.Continuation) {
        self.chunks = chunks
        super.init()
    }

    /// 发出请求，等第一块数据到了（或者没有内容、直接结束了）返回。
    ///
    /// 返回的数据流不再被持有时，请求会自动取消。所在的任务被取消时数据流会直接结束、不报错，
    /// 所以取完之后要自己检查一次任务有没有被取消。
    static func start(_ request: URLRequest, in session: URLSession) async throws -> (Chunks, URLResponse) {
        let (stream, continuation) = Chunks.makeStream()
        let transfer = PixivChunkedTransfer(chunks: continuation)
        let task = session.dataTask(with: request)
        task.delegate = transfer
        continuation.onTermination = { _ in task.cancel() }

        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<URLResponse, any Error>) in
                transfer.lock.withLock { transfer.responseWaiter = waiter }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        return (stream, response)
    }

    private func answer(_ result: Result<URLResponse, any Error>) {
        let waiter = lock.withLock {
            let waiter = responseWaiter
            responseWaiter = nil
            return waiter
        }
        waiter?.resume(with: result)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if let response = dataTask.response {
            answer(.success(response))
        }
        chunks.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            answer(.failure(error))
            chunks.finish(throwing: error)
        } else {
            if let response = task.response {
                answer(.success(response))
            } else {
                answer(.failure(URLError(.badServerResponse)))
            }
            chunks.finish()
        }
    }
}
