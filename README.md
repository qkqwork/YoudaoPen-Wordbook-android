# 词典笔单词本（Youdao Wordbook）

一个 Flutter Android 应用：登录有道账号，管理词典笔同步上来的单词本，并导出成 PDF / Word。

## 功能

| 模块 | 说明 |
| --- | --- |
| 登录 | 内置 WebView 打开有道官方登录页 `c.youdao.com/common-login-web`（桌面 UA），登录后自动抓取并持久化 Cookie；也支持手动粘贴 Cookie |
| 单词本 | 账号下**只有一个**单词本时直接进列表，不再多一层选择页；多个时展示分组 |
| 单词 | 分页加载、下拉刷新、本地搜索（单词 / 释义）、左滑删除 |
| 排序 | 默认顺序 / 字母 A→Z / 时间新→旧 / 时间旧→新，列表与导出共用同一套排序 |
| 增 | 底部「添加单词」按钮，写入当前单词本 |
| 删 | 左滑或点击条目 → 删除（二次确认） |
| 改 | 点击条目 → 移动到其他单词本 |
| 查 | 顶部搜索框实时过滤 |
| 导出 | 先选排序、再选格式：PDF（系统打印引擎渲染，中文用系统字体）/ Word `.docx`（手写 OOXML），表头会记录排序方式 |
| 分享 | 生成文件后调起系统分享面板，可存到文件 / 发微信 / 打印 |

## 数据来源

全部走有道网页版接口（`https://dict.youdao.com`），用登录后的 Cookie 鉴权：

| 用途 | 接口 |
| --- | --- |
| 校验登录态 | `GET /profile/nickname/my` |
| 单词本列表 | `GET /wordbook/webapi/books` |
| 单词列表 | `GET /wordbook/webapi/words?limit=&offset=&bookId=` |
| 添加 | `GET /wordbook/webapi/add?word=&bookId=`（失败时回退旧接口 `/wordbook/ajax?action=addword`） |
| 删除 | `GET /wordbook/webapi/delete?itemId=` |
| 移动 | `GET /wordbook/webapi/modify?itemId=&bookId=` |

## 项目结构

```
lib/
├── main.dart            # 入口 + 主题
├── core.dart            # 模型（Book / WordItem）、YoudaoApi、SessionStore
├── login_screen.dart    # WebView 登录 + Cookie 抓取
├── books_screen.dart    # 单词本列表、导出全部、退出登录
├── words_screen.dart    # 单词列表、搜索、增删改
├── export.dart          # DOCX 生成（手写 OOXML）+ PDF（Printing.convertHtml）
└── export_ui.dart       # 导出格式选择、进度、分享
```

## 构建

```powershell
flutter pub get
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

本机构建时用到的环境：

```
JDK 17
Android SDK 36（platforms;android-36 / build-tools;36.0.0 / cmake）
Gradle 9.5.0（AGP 9.3.1 要求，走腾讯镜像下载后指向本地文件）
```

### 国内网络下的构建坑（都已在本项目里处理）

| 问题 | 处理方式 |
| --- | --- |
| `services.gradle.org` 下载超时 | Gradle 发行包放本地，`gradle-wrapper.properties` 用 `file:///` 指向 |
| Maven / Google 仓库慢 | `settings.gradle.kts` 里加阿里云镜像，仓库统一在 `dependencyResolutionManagement` 声明 |
| Flutter 引擎产物（`io.flutter:*_release`）卡住 | 用官方中国镜像 `https://storage.flutter-io.cn/download.flutter.io`；构建时设 `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn` |
| 全局 `~/.gradle/init.gradle` 注入 `mavenLocal` 与 Flutter 冲突 | 构建时用独立 `GRADLE_USER_HOME`，不要用默认目录 |
| AGP 9 不支持 `proguard-android.txt` / `lintOptions` | `third_party/flutter_inappwebview_android` 是打了补丁的 vendored 副本 |
| AGP 9 在 Windows 上 CMake 配置 JSON 转义 bug | 把 `path_provider_android` / `shared_preferences_android` 固定到不带 `jni` 的旧版本 |
| Kotlin 增量编译缓存报错 | `android/gradle.properties` 里 `kotlin.incremental=false` |
| 登录页 `http://account.youdao.com` 被系统拦截（`ERR_CLEARTEXT_NOT_PERMITTED`） | `res/xml/network_security_config.xml` + Manifest 的 `usesCleartextTraffic`，放行明文 |

完整构建命令（本机验证过）：

```powershell
$env:JAVA_HOME='C:\Program Files\Java\jdk-17.0.3.1'
$env:ANDROID_HOME='C:\Android\sdk'
$env:GRADLE_USER_HOME='C:\dev\gradle-home'
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
flutter build apk --release
```

## 安装

```powershell
adb install -r "D:\DSHworkspace\dist\词典笔单词本-v0.2.0.apk"
```

或把 APK 传到手机，允许「安装未知来源应用」后点击安装。

> 版本策略：正式发布前一律 `0.x.y`，`versionCode` 递增，保证能覆盖安装。

## 已知限制（v1）

- **不能改释义**：有道接口没有提供编辑释义的能力，「改」目前实现为移动到其它单词本。
- **Cookie 以明文存在 SharedPreferences**，没有做加密；如果手机丢失，建议在网页版退出登录让 Cookie 失效。
- **release 用 debug 签名**，自己装着玩没问题；对外分发需要生成自己的 keystore。
- 登录依赖网页版，如果哪天有道改了登录方式或接口，需要跟着改。
- PDF 走 Android 系统打印引擎（WebView 渲染），个别机型上首屏可能稍慢。
- 增删改接口是照着网页版同族接口实现的，**没有在真实账号上验证过**；首次用建议先添加一个测试词、删掉、再移动一次，确认三条链路都通。

## 版本号规则（预发布期统一 0.x）

| 场景 | 规则 | 示例 |
| --- | --- | --- |
| 大需求 | minor +1，patch 归零 | `0.2.2` → `0.3.0` |
| 小 bug 修复 | patch +1 | `0.3.0` → `0.3.1` |
| 同一次修复的中间包 | patch 号后面追加一位 `1` | `0.3.1` → `0.3.11` |

`versionCode` 与版本名无关，**每次构建都 +1**，保证能直接覆盖安装。
APK 文件名跟 `versionName` 一致，旧的构建产物随手删掉，`dist/` 里只留最新一版。

## 仓库

本地已经 `git init` 并完成首次提交，**还没有配置 remote**。建好远程仓库后：

```powershell
git remote add origin <你的仓库地址>
git branch -M main
git push -u origin main
```

`.gitignore` 已排除 `build/`、`android/build/`、`.dart_tool/`；`third_party/flutter_inappwebview_android` 是打了补丁的依赖副本，需要一起提交。
