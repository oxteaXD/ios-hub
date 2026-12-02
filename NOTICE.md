# 第三方声明

本仓库把 Pixiv-SwiftUI 和 EhPanda 这两个开源项目整合进同一个 App。它们的源码以 git 子模块的形式放在 `upstream/` 下，
子模块里是上游的原样代码；本仓库对它们做的全部改动在 [`patches/`](patches)（补丁）、[`bridges/`](bridges)
（构建前复制进上游的新文件）和 [`scripts/prepare.py`](scripts/prepare.py)（构建前做的替换）里，改动处用 `[Hub]` 标出。

App 里还有一个自己写的哔咔客户端，它的接口部分是参照开源项目 Pica 写的，见下面 Pica 一节。

整合后的整体按 [GNU AGPL-3.0](LICENSE) 发布。

## 源码

每个发行版的说明里有一个链接，指向这个文件在那一版对应的提交处的样子。那个提交处的本仓库内容，
加上它记下的各个子模块（`upstream/` 下）在各自提交处的内容，就是那个安装包的全部源码。

发行版下面 GitHub 自动附带的 Source code 压缩包只有本仓库自己的文件，不含子模块。要连子模块一起取，
用 `git clone --recursive` 取下来，切到那个发行版的标签之后再跑一次 `git submodule update --init`。

## Pixiv-SwiftUI

- 仓库：https://github.com/Eslzzyl/Pixiv-SwiftUI
- 许可证：GNU Affero General Public License v3.0（全文见 [LICENSE](LICENSE)）
- 构建时还会从它的发行包里取出标签翻译数据 `tags.json`，随 App 一起打包。

## EhPanda

- 仓库：https://github.com/EhPanda-Team/EhPanda
- 许可证：MIT

```
MIT License

Copyright (c) 2023 EhPanda Team

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Pica

- 仓库：https://github.com/fanyuecheng/Pica
- 许可证：MIT
- 本仓库**没有**包含它的代码。App 里的哔咔界面是自己写的（`App/Modules/Bika`），其中服务器地址、请求头、
  请求签名的算法和参数、各接口的路径和数据的字段名，是照着它的源码（提交 `74696dc`）写出来的。
  早先的版本曾经把它整个编进 App，见提交历史。

```
MIT License

Copyright (c) 2020 Fan Yuecheng

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 其余依赖

EhPanda 和 Pixiv-SwiftUI 各自依赖的 Swift 包（Kingfisher、Kanna、The Composable Architecture、SDWebImage 等）
在构建时由 Swift Package Manager 拉取，各自的许可证见它们的仓库。
