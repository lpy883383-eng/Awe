<p align="center">
  <img src="docs/icon.png" alt="Awe" width="112" height="112">
</p>

<h1 align="center">Awe</h1>

[![Version](https://img.shields.io/badge/version-1.1.3-161823)](https://github.com/lpy883383-eng/Awe/actions/workflows/build.yml)
[![Platform](https://img.shields.io/badge/iOS-26%2B-161823?logo=apple)](#安装)
[![SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift)](https://github.com/huami1314/Awe)
[![License](https://img.shields.io/badge/license-GPLv3-blue)](LICENSE)

第三方抖音客户端，适配 iPhone Duo 与普通 iPhone。

> **测试环境**：iPhone Duo、iPhone 18 Pro Max · iOS `27.2`

## 功能

- **视频流**：推荐、关注、同城、直播，左右滑切换，可排序、可隐藏；支持图文和实况照片。
- **弹幕倍速**：弹幕显示与发送，倍速、清晰度选档，长按加速可左右换挡、下滑锁定。
- **清屏**：双指放大进入清屏，返回桌面转为画中画。
- **听抖音**：将视频流或搜索结果当作歌单播放，跳过直播和图文，锁屏切换上下条，支持定时停止。
- **互动**：评论、回复、表情、配图、@，点赞、收藏、火花，私信与互动消息，分享给好友可多选。需登录抖音。
- **折叠屏**：外屏、内屏、半折分别适配布局。

## 自定义解析接口

在「我的 → 设置 → 下载设置 → 自定义解析接口」添加、编辑或删除多个接口，并选择默认解析接口。每个接口可单独设置 GET/POST、JSON 参数、Headers、JSON 返回字段路径，以及 API Key 或 Bearer Token。参数和凭据保存在本机钥匙串；自定义接口请求不会携带抖音登录 Cookie。

编辑接口时可输入视频分享链接进行解析测试，并查看返回的可下载媒体地址。视频长按轮盘和作品菜单可选择“原生下载”或“自定义解析下载”。

参数值可用 `{{url}}`、`{{aweme_id}}`、`{{type}}` 引用当前作品信息。例如 POST 参数：

```json
{"url":"{{url}}","aweme_id":"{{aweme_id}}","type":"{{type}}"}
```

可将返回字段路径设为 `data.video.url` 或 `data.images[*].url`。接口需要返回可直接下载的 HTTP(S) 媒体地址。

## 安装

从本仓库 [GitHub Actions build 工作流](https://github.com/lpy883383-eng/Awe/actions/workflows/build.yml) 的成功运行工件下载 `Awe.ipa`，用自己的证书签名安装，需要 iOS 26 以上。工件内版本号应为 1.1.3。

## 自定义解析接口

在「设置 → 自定义解析接口」中添加一个或多个接口，可以编辑、删除、测试并选择默认接口；选择「原生接口」可随时切回原有下载方式。解析测试填写分享链接后会显示返回的媒体地址和失败原因。接口凭据、地址、参数和 Headers 保存在本机 Keychain；请求不携带抖音登录 Cookie。

接口参数 JSON 支持 `{{url}}`、`{{aweme_id}}`、`{{type}}` 占位符，其中 `type` 为 `video` 或 `gallery`。GET 会把参数追加到地址的查询字符串，POST 会发送 JSON 请求体。

GET 示例（请求参数 JSON）：

```json
{"url":"{{url}}","aweme_id":"{{aweme_id}}","type":"{{type}}"}
```

POST 示例（请求参数 JSON）：

```json
{"share_url":"{{url}}","id":"{{aweme_id}}","media_type":"{{type}}"}
```

在「JSON 返回字段路径」填写接口响应中媒体地址的路径，例如视频填写 `data.video.url`，图集填写 `data.images[*].url`。留空时会尝试常见字段名。可按接口要求配置字符串形式的 Headers，并在身份验证中选择 API Key 或 Bearer Token；不要把凭据写进分享链接或普通参数。

## 编译

需要 Xcode 27.1 以上和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
brew install xcodegen
scripts/build-ipa.sh      # 产物是未签名的 build/Awe.ipa（内部校验版本、构建号和 Bundle ID）
```

## 反馈

有问题或建议可以在 [Issues](https://github.com/huami1314/Awe/issues) 提出。

## 鸣谢

部分接口参考了 [DouDuo](https://github.com/81199000/DouDuo) 和 [douyin-tv](https://github.com/Amor5207/douyin-tv)。

## 免责

核心功能基于抖音 Web 端实现，抖音改版后可能出现功能失效、异常等情况，会视情况尽力维护。

使用第三方客户端存在相应风险，不排除账号被封禁、封控等情况。使用即视为同意自行承担全部风险，作者不负任何责任。

## 许可

[GPL-3.0](LICENSE)。与抖音、字节跳动无关，仅供学习研究。
