# 微信 Muse 插件（MusePlugin）

在微信里点一下就能打开 Muse（meta.ai）的 dylib 插件。

## 效果

- 微信启动后，右下角出现一个 56pt 的渐变 sparkles 悬浮球
- 可拖动，松手自动吸附左右边缘
- 点击 → 全屏 WKWebView 打开 https://meta.ai/（带顶部栏：关闭 / 刷新 / Safari）
- 关闭后回到微信，悬浮球重新出现
- 登录态走系统 WebKit 存储（和 Safari 无关，首次需登录）
- 支持深色模式

## 安装

### 1. 巨魔 / TrollStore（推荐）
用 [TrollFools](https://github.com/Lessica/TrollFools)（巨魔注入工具）：
1. 打开 TrollFools → 选「微信」
2. 注入 `MusePlugin.dylib`
3. 重新打开微信

### 2. 自签（Sideloadly 等）
1. 准备一个微信 IPA（需解密版）
2. Sideloadly 选微信 IPA，在 "Tweak" 里选择 `MusePlugin.dylib`
3. 用你的证书签名安装

### 3. 越狱
- 安装对应 deb：rootless 用 `com.yg.museplugin-rootless_...deb`，rootful 用 `com.yg.museplugin_...deb`
- 或者手动把 `MusePlugin.dylib` + `MusePlugin.plist` 放到：
  - rootful: `/Library/MobileSubstrate/DynamicLibraries/`
  - rootless: `/var/jb/Library/MobileSubstrate/DynamicLibraries/`
- respring

## 注意

- 插件按 `com.tencent.xin`（微信）过滤加载
- 打开 meta.ai 需要网络能访问它（小火箭等代理）
- 只在 iOS 15.0+ arm64 上编译测试
