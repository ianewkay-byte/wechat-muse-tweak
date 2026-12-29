# 微信 Muse 插件（MusePlugin）

在微信里点悬浮球就能以**悬浮小窗**打开 Muse（meta.ai）的 dylib 插件。

## 用法

- 微信启动后，右侧会出现悬浮球（可拖动，松手吸附左右边缘）
- **点击悬浮球** → 弹出悬浮小窗打开 meta.ai（不是全屏）
  - 小窗顶部可拖动，右上角有 全屏 / 设置 / 关闭
  - 点「全屏」才会切成整页 Muse
- **长按悬浮球** → 打开「Muse 插件设置」

## 设置项

- 图标：默认 sparkles / Emoji（可输入任意 emoji 或 1~2 个字）/ 相册图片
- 形状：圆形 / 圆角 / 方形
- 大小：44–72 pt
- 恢复默认

## 安装

### 巨魔 / TrollStore
用 [TrollFools](https://github.com/Lessica/TrollFools)：
1. 打开 TrollFools → 选「微信」
2. 注入 `MusePlugin.dylib`
3. 重新打开微信

### 自签（Sideloadly 等）
微信 IPA + Sideloadly 的 "Tweak" 里选择 `MusePlugin.dylib` → 签名安装

### 越狱
- rootless 用 `com.yg.museplugin-rootless_...deb`，rootful 用 `com.yg.museplugin_...deb`
- 或手动把 `MusePlugin.dylib` + `MusePlugin.plist` 放到 `/Library/MobileSubstrate/DynamicLibraries/`（rootless 为 `/var/jb/...`）→ respring

## 注意

- 按 `com.tencent.xin` 过滤加载
- 打开 meta.ai 需要网络能访问（小火箭代理）
- iOS 15.0+ arm64
