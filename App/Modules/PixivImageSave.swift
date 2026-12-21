#if os(iOS)
import Foundation

/// [Hub] Pixiv 详情页、全屏看图的长按菜单里的「保存到本地」：只存长按的那一张，直接存进相册。
///
/// 上游只在右上角「…」菜单里有「保存到相册」，存的是整部作品（多图时一页一页排进下载队列），
/// 长按图片只有「翻译图片」。这里补上存单张：先找看图时已经缓存的数据，没有再按地址下载
/// （带上 Pixiv 图片要的请求头，见 `ImageSaver.downloadImage`），存完弹一个提示。
enum PixivImageSave {
    static func saveSingle(urlString: String, toast: ToastPresenter?) {
        Task {
            do {
                let data: Data
                if let cached = await ImageSaver.getCachedImageData(for: urlString) {
                    data = cached
                } else {
                    data = try await ImageSaver.downloadImage(from: urlString)
                }
                let pathExtension = URL(string: urlString)?.pathExtension.lowercased() ?? ""
                try await ImageSaver.saveToPhotosAlbum(data: data, fileExtension: pathExtension.isEmpty ? "jpg" : pathExtension)
                toast?.show("已保存到本地")
            } catch {
                toast?.show("没有保存成功：\(error.localizedDescription)")
            }
        }
    }
}
#endif
