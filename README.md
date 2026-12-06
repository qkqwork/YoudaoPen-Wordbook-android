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
- PDF 由纯 Dart 生成（内置 Noto Sans SC 子集），APK 因此多约 17MB；生僻字可能缺字。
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

远程仓库：<https://github.com/qkqwork/YoudaoPen-Wordbook-android>

本机 HTTPS 访问 GitHub 会被重置，仓库配的是 SSH 443 端口：

```powershell
git remote add origin ssh://git@ssh.github.com:443/qkqwork/YoudaoPen-Wordbook-android.git
git push -u origin main
```

`.gitignore` 已排除 `build/`、`android/build/`、`.dart_tool/`；`third_party/flutter_inappwebview_android` 是打了补丁的依赖副本，需要一起提交。

## 更新日志

### v1.0.3（2026-12-06）

- **范围选择改为按钮触发**：多选时点击「范围选择」按钮，取「刚选中的」和「上一次选中的」两项，把两者之间的全部条目一次性加入选区
  - 修正上一版「点第二项就自动扩展」过于激进的问题，普通勾选不再触发区间
  - 生词本、已背本、云端/本地单词列表全部适用

### v1.0.2（2026-12-06）

- 生词本 / 已背本补齐普通本子的能力：**排序**（默认 / A→Z / 时间新→旧 / 时间旧→新）与**导出**（PDF / Word / Markdown，走同一套导出流程）
  - 生词本导出时间列用「最近添加时间」，已背本用「最近已背时间」
  - 已背本在默认排序下按日期分组展示，切换到其它排序时自动改为平铺，保证顺序与多选一致
- 新增**范围选择**：多选中先点一项作为起点，再点另一项即可一次选中两者之间的全部条目（正向、反向都支持），点已选中项则是取消
  - 生词本、已背本、云端/本地单词列表都已支持
  - 多选标题栏会提示「再点一项可选中区间」

### v1.0.1（2026-12-06）

- 时间记录改为**分类标签**，按类型着色：
  - 🔵 单词笔添加（云端同步进来的时间）
  - 🟢 标记已背
  - 🔴 重新标为未读（从已背本移回，或云端重新出现）
- 单词详情弹窗：顶部统计摘要（三类各多少次）+ 按时间倒序的彩色事件标签；ⓘ 说明同步更新
- 列表卡片右下角除「已加入 N 次」外，补充「已背 N 次」「移回未读 N 次」
- 已背本也支持右滑移回生词本（带滑出动画）
- 新增**数据备份 / 导入**：导出 JSON（含账号 Cookie、本地单词本、生词本/已背本全部时间记录、主题与提醒设置），导入时可选合并或覆盖

### v1.0.0（2026-12-05）

首个正式版。

- **每日复习提醒**：设置里开启后，每天固定时间用系统通知提醒背单词，内容带生词本剩余数量
- **内置生词本 / 已背本**：
  - 云端新单词自动进入生词本（会去重，重复出现的词不会重复添加）
  - 生词本右滑 → 移入已背本（带滑出动画）
  - 已背本按日期分组，灰色小字显示日期标题
  - 两本都不参与云端同步，也不能删除或改名
- **加入次数统计**：每词记录每次加入的日期，列表右下角显示「已加入 N 次」+ ⓘ 说明；基于本地增量数据计算，首次加入记为首次使用日期
- **单词详情**：点击任意单词查看释义与加入日期标签（每个日期一个 chip）
- **导出 Markdown**：`.md` 表格，方便贴给 AI 做个性化分析
- **关于页**：新增 GitHub 项目地址与「检查更新」（对比最新 Release）
- **离线降级**：刷新失败时自动使用缓存并切到「本地模式」，顶部提示条 + 弹窗告知

### v0.7.1（2026-11-30）

- 收紧列表右边距（40px → 20px），卡片延伸到滚动条旁，右侧不再留大片空白
- 滚动条触发区调整为 28px、滑块 12px，兼顾可拖动范围与内容宽度
- 新增本地缓存：单词本列表持久化，冷启动先用缓存渲染
- 刷新策略：每次启动刷新一次；之后 5 分钟内重进不重新拉取；单词本页与列表页都加了刷新按钮
- 进入单词本改为一次性拉全量单词（不再是首屏 100 条），保证搜索覆盖全部

### v0.7.0（2026-11-30）

- 滚动条重做：14px 胶囊滑块 + 凹槽底轨，右侧 34px 整条触发区，点击跳转 / 拖动均可
- 导出排版美化：PDF/Word 加主题色标题块、分节标题色条；正文与表头字号加大，行距加宽
- Word 表头跨页自动重复（tblHeader），单元格内边距加大

### v0.6.2（2026-11-29）

- 滚动条改为自定义实现：右侧 24px 宽触发区，点击/拖动都能控制滚动，不再要求精准按住细滑块

### v0.6.1（2026-11-29）

- 首屏加载提速：复用 HTTP 连接、`/books` 与 `/words` 并发、返回首页静默刷新
- 滚动条改为可拖动（track + 加粗 + interactive）

### v0.6.0（2026-11-29）

- 恢复单词本选择页（取消单本直达）
- 云端词典笔本：云图标 + 「默认」标记、底色略灰、禁止改名删除
- 首页搜索：按名称过滤单词本，并可全库搜词，结果显示所属单词本标签
- 多选操作改为右侧竖排圆形按钮，新增取消（X）与系统返回手势退出

### v0.5.0（2026-11-29）

- 新增本地单词本：新建 / 重命名 / 删除，完全离线
- 多选：批量复制、批量移动（云端仅支持单个）、批量删除
- 新增「非单词优先」排序，疑似误加条目置顶并加分割线
- 导出按排序分表：字母分组（中文单独一表）；日期分组（单日 >10 词单独成表，满 7 天或 30 词换表）
- 修复 PDF 跨页表头错行
- 修复深色主题下单词卡片背景消失

### v0.4.0（2026-11-29）

- 新增设置页：主题模式（跟随系统 / 浅色 / 深色）+ 6 种主题色
- 账号管理、调试信息移入设置页
- 新增关于页
- PDF 改为纯 Dart 生成并带进度条（原 WebView 打印引擎会卡住）
- 列表新增滚动条

### v0.3.0（2026-11-29）

- 单词本只有一个时直接进入列表
- 新增排序：默认 / A→Z / 时间新→旧 / 时间旧→新，导出时可选
- 初始化 Git 仓库

### v0.2.4（2026-11-29）

- 修复 `/books` 返回空导致「没有单词本」：改为从 `/words` 反推分组

### v0.2.0 – v0.2.3（2026-11-29）

- 修复登录页 `ERR_CLEARTEXT_NOT_PERMITTED`
- 登录页改为有道官方登录组件（`c.youdao.com`），使用桌面 UA
- 标题栏展示当前账号；Cookie 去重；新增调试信息面板

### 初版（0.1.x）

- WebView 登录 + Cookie 持久化
- 单词本 / 单词浏览、添加、删除、移动、搜索
- 导出 PDF 与 Word
