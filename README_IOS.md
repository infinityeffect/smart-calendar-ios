# 苹果日历文字规划插件（iOS Share Extension + Siri AppIntents）

这是一个专门寄生在 **iPhone 原装「日历」与「提醒事项」** 上的原生 iOS 插件，不需要替代你手机自带的苹果日历。

---

## 插件效果

1. **微信 / Safari / 邮件 / 备忘录 原地共享弹窗（Share Extension）**
   - 看到群里的多段活动通知或腾讯会议邀请 → 选中文字（或点网页分享）→ 点系统 **「共享」** → 选择 **「规划到苹果日历」**。
   - **原地弹出毛玻璃卡片**：自动拆分会议/活动（日程）与作业/DDL（提醒事项），实时对比你原装苹果日历的现有安排、标红冲突并给出一键空档推荐。
   - 点 **「写入原装苹果日历与提醒」**，直接写进 iPhone 系统日历（带可点击的腾讯会议链接和提前提醒）与提醒事项，自动通过 iCloud 同步到你所有苹果设备。
2. **原生 Siri 语音 / 剪贴板插件（AppIntents）**
   - 喊 **「嘿 Siri，用日程规划插件规划日程」** 或 **「嘿 Siri，用日程规划插件解析剪贴板」**，无需打开任何 App 即可自动解析、避开冲突并写入系统日历。
3. **双引擎识别（离线也能用）**
   - **Apple / Siri 端侧离线识别**：内置苹果原生 `NSDataDetector` + 腾讯会议/飞书/钉钉模板 + 中文多段通知规则，不配 Key 也能离线用。
   - **可选大模型增强**：在宿主 App「插件配置」页填入 DeepSeek / OpenAI / Kimi / 通义千问 Key，获得更强的模糊长文本理解能力。

---

## 如何在 Windows 上免 Mac 打包并安装到 iPhone

因为苹果规定 `.ipa` 必须在 macOS 的 Xcode 中编译，本目录已经内置了免费的 **GitHub Actions 云端 macOS 打包脚本**（`.github/workflows/build-ios-ipa.yml`）：

### 第 1 步：云端免费编译 `.ipa`
1. 在 GitHub 上新建一个仓库（公开或私有均可）。
2. 将整个 **`ios-app/` 文件夹里的所有文件**（注意包含隐藏目录 `.github/`、`project.yml`、`Shared/`、`SmartCalendarPlugin/`、`ShareCalendarExtension/`）上传/推送到该仓库根目录。
3. 打开仓库顶部的 **Actions** 页面，等待 `Build iOS Calendar Share Plugin (.ipa)` 自动跑完（约 2–3 分钟）。
4. 点进构建记录，在底部 **Artifacts** 中下载 **`SmartCalendarPlugin-unsigned-ipa`** 并解压得到 `SmartCalendarPlugin-unsigned.ipa`。

### 第 2 步：在 Windows 上用 Sideloadly 安装到 iPhone
1. 在 Windows 安装免费签名工具 [Sideloadly](https://sideloadly.io/)（同时确保电脑已装 iTunes 或 Apple Devices 驱动）。
2. 用数据线连接 iPhone，把 `SmartCalendarPlugin-unsigned.ipa` 拖入 Sideloadly。
3. 输入你的 Apple ID，点击 **Start** 即可自动签名并安装到 iPhone（主工程与共享扩展会自动一起签发）。
4. 安装完成后，在 iPhone 打开 **设置 → 通用 → VPN 与设备管理**，信任你的 Apple ID 开发者证书。
5. 首次打开桌面上的 **「日程规划插件」**，授予「苹果日历」和「提醒事项」完整权限，之后就能在微信/Safari 分享菜单和 Siri 中直接使用了！

> **关于免费 Apple ID 的 7 天签名限制**：使用个人免费 Apple ID 侧载的应用每 7 天需要续签一次（Sideloadly 支持同 Wi-Fi 自动续签）；如果手头有 Mac 或 \$99/年苹果开发者账号，可签发 1 年或在 Xcode 中直接运行。

---

## 如果手头有 Mac（Xcode 直接安装）

```bash
brew install xcodegen
cd ios-app
xcodegen generate
open SmartCalendarPlugin.xcodeproj
```
在 Xcode 中分别选中 `SmartCalendarPlugin` 和 `ShareCalendarExtension` 两个 Target → `Signing & Capabilities` 选择你的 Team（付费账号可顺便为两个 Target 勾选同一个 App Group `group.com.smartcalendar.plugin` 以共享大模型 Key）→ 连接 iPhone 按 `⌘R` 运行即可。
