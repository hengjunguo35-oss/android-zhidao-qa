# 技术实现说明：知到/智慧树问答区自动化

文档版本：1.4.0（随 Skill `android-zhidao-qa` 1.4.0 提供）

## 1. 文档范围

本文解释 `android-zhidao-qa` Skill 的实现方式。它面向**知到/智慧树 Android App 内任意课程的问答区**，不是只为某几门课编写，也不依赖课程名称。

典型任务：

- 批量回答问题；
- 批量发布问题；
- 在问答区内进行点击、滑动、输入、截图等操作。

本 Skill 不尝试破解图形验证码；图形验证码出现时，由能看图的 Agent 或用户按页面提示点选。

本实现**不绑定特定 Agent 平台**。它按 DSH Skill 的形式打包，但核心运行入口是独立的 PowerShell + ADB 脚本；DeepSeek Harness 只是已经适配的一种环境。任何能执行本机命令、访问 USB 安卓设备并查看截图（或由用户提供文本）的 AI Agent 都可以使用。

## 2. 作者实测配置（仅供参考）

- 手机：**一加 Ace 3（OnePlus Ace 3）**
- 系统：**ColorOS 16**
- 连接方式：**有线连接**——电脑的 **雷电 4（Thunderbolt 4）接口**，通过**雷电 4 线缆**连接到手机
- 电脑：Windows，使用 PowerShell + Android ADB

> **以上配置仅为作者实测环境，仅供参考。** 其他 Android 手机、ColorOS/其他系统版本、不同分辨率、不同接口或普通 USB 数据线也可以使用 ADB；本 Skill 的坐标、弹窗时机和权限路径可能需要按实际设备重新校准。雷电 4 不是本方案的功能要求，只是作者使用的物理连接方式。

## 3. 总体架构

```text
┌──────────────────────────────────────────────────────────┐
│ 调用方：能看图的 Agent 或操作者                          │
│  - 查看截图，读取问题/验证码题面                         │
│  - 生成 40–120 字回答 / 以问号结尾的问题                 │
│  - 调用 CLI，解析 STATUS / SCREENSHOT 输出               │
└──────────────────────────┬───────────────────────────────┘
                           │ PowerShell 命令
                           ▼
┌──────────────────────────────────────────────────────────┐
│ 本 Skill CLI：scripts/zhidao-qa.cmd → zhidao-qa.ps1     │
│  - doctor / prepare / restore / status / shot            │
│  - answer / post / post-batch                            │
│  - tap / swipe / type / wait / start / back / home       │
└──────────────────────────┬───────────────────────────────┘
                           │ ADB（USB）
                           ▼
┌──────────────────────────────────────────────────────────┐
│ 安卓手机                                                │
│  - 知到/智慧树 App（com.able.wisdomtree）                 │
│  - 课程问答 H5 / WebView（任意课程）                     │
│  - ADB Keyboard（com.android.adbkeyboard）               │
└──────────────────────────────────────────────────────────┘
```

职责划分：

| 层 | 作用 | 为什么放在这一层 |
|---|---|---|
| 调用方（Agent/人） | 看截图、理解题目、写答案/问题、识别验证码题面 | 这些需要语义理解和视觉判断，不能靠固定的 ADB 命令完成 |
| Skill CLI | 点击、输入、滑动、截图、等待、焦点检查、批量循环 | 把易错的界面操作封装成可重复命令 |
| ADB | 通过 USB 向手机发送输入事件、读取窗口状态、截图 | 不依赖手机端安装额外自动化服务（输入法除外） |
| 知到 H5 | 实际问答页面 | 页面在 Android WebView/H5 中，由原生 Activity 承载 |

## 4. 前置条件与连接

### 4.1 安卓手机设置

1. 打开开发者模式（通用：设置 → 关于手机 → 连点版本号 7 次；ColorOS：设置 → 关于本机 → 版本信息 → 连点版本号 7 次）。
2. 打开 **USB 调试**。
   一加/OPPO/realme 设备可能要额外允许“USB 安装”，或在开发者选项中打开“禁止权限监控”/“USB 调试（安全设置）”。
3. 用支持数据传输的连接线连接电脑；解锁手机；允许 USB 调试并勾选“始终允许”。
4. `adb devices -l` 中设备状态必须是 `device`，不是 `unauthorized` 或 `offline`。

### 4.2 为什么必须是有线 ADB

本实现依赖持续、可重复的 `adb shell input`、`am broadcast`、`screencap` 和 `dumpsys` 调用。USB 线连接比无线调试更稳定，且能避免配对/端口变化导致的中断。

作者使用电脑雷电 4 接口 + 雷电 4 线连接一加 Ace 3；这是一套已经实际跑通的物理连接配置。其他设备用普通 USB 数据线同样可以，前提是 ADB 能识别为 `device`。

## 5. 中文输入实现：ADB Keyboard

### 5.1 问题

`adb shell input text` 对中文、中文标点、引号和其他非 ASCII 字符并不可靠，且 shell 转义容易出错。

### 5.2 方案

使用开源项目 **ADBKeyBoard**（包名 `com.android.adbkeyboard`，IME ID `com.android.adbkeyboard/.AdbIME`）：

1. `prepare` 命令安装 `assets/ADBKeyboard.apk`：

   ```powershell
   adb install -r assets\ADBKeyboard.apk
   adb shell ime enable com.android.adbkeyboard/.AdbIME
   adb shell ime set com.android.adbkeyboard/.AdbIME
   ```

2. 先记录原输入法：

   ```powershell
   adb shell "settings get secure default_input_method"
   ```

   原输入法 ID 写入 `%TEMP%\zhidao-qa-state.json`，结束后通过 `ime set` 切回。ADB Keyboard 默认**不卸载**，符合“输入法程序不需要卸载”的要求。

3. 键盘启用后，手机底部会出现 `ADB Keyboard {ON}` 窄条。点击输入框使其获得焦点，然后发送 Unicode Base64 广播：

   ```powershell
   $text = '要输入的中文'
   $b64 = [Convert]::ToBase64String(
       [Text.Encoding]::UTF8.GetBytes($text)
   )
   adb shell am broadcast -a ADB_INPUT_B64 --es msg $b64
   ```

4. 输入框填完后，用窄条左侧的“向下”箭头收起键盘。**不按系统 Back 键**，因为部分 H5 版本中 Back 会直接关闭整个回答/提问面板，后续再点旧坐标可能误触别的界面。

### 5.3 兼容性细节

- 新安装或覆盖安装后，系统注册输入法有短暂延迟；脚本等待 2 秒再执行 `ime enable`。
- 部分 ColorOS 会弹出应用安装器的“检测到新版本”提示。脚本尝试向安装器界面发送 Back 关闭它；如未关闭，需要手动取消后重跑 `prepare`。
- 输入法状态通过 `settings get secure default_input_method` 实时核对，而不是只相信命令返回码。
- 脚本本身只含 ASCII 字符；中文文本通过 Unicode 命令行参数、UTF-8 问题文件或 Base64 广播传入。这样 Windows PowerShell 5.1 不会把无 BOM 的 UTF-8 脚本误读成 ANSI，导致中文正则或消息损坏。

## 6. 页面识别与状态机

### 6.1 当前窗口

通过：

```powershell
adb shell "dumpsys window | grep mCurrentFocus"
```

读取当前焦点窗口/Activity。本 Skill 用到的关键状态：

| 焦点特征 | 含义 | 处理 |
|---|---|---|
| `CourseWenCreditDaH5Activity` | 知到课程问答 H5 的外壳 Activity；可能是列表、题目详情或“我参与的” | 正常操作页；由调用方用截图确定具体页面 |
| `PopupWindow` | 点“我来回答”或蓝色提问按钮后出现的输入面板 | 输入、收起键盘、点发布 |
| `CheckImgDialogActivity` | “请完成安全验证”图形验证 | 截图、看题面、`tap` 点选；不要重复提交 |
| 其他 Activity（浏览器、电池、安装器、考试页等） | 误触、系统弹窗或外部应用抢焦点 | 停止连续点击；回到知到，再用截图确认 |

为什么在同为 `CourseWenCreditDaH5Activity` 时还要额外判断 `PopupWindow`？

因为列表和题目详情在同一个 H5 Activity 中。仅凭 Activity 名称无法知道输入面板是否打开。执行 `answer`/`post` 时，脚本点开面板后检查是否进入 `PopupWindow`；如果没有进入，会报错并保存截图，而不是继续在错误页面输入文字。

### 6.2 截图

```powershell
adb shell screencap -p /sdcard/_zhidao_screen.png
adb pull /sdcard/_zhidao_screen.png <本机临时路径>.png
```

截图写入本机临时目录，不打包、不上传。课程问答在 WebView/H5 中，`uiautomator dump` 通常拿不到题干文字，因此设计上由能看图的 Agent 读取 `SCREENSHOT=...` 指向的 PNG。若执行环境不能看图，应请用户提供文字题目或改用有视觉能力的执行环境。

### 6.3 等待与焦点检查

脚本在多处固定等待（例如输入框聚焦 400 ms、输入后 450 ms、发布后 2 秒）之外，还提供 `wait -Pattern <正则> [-TimeoutSec <秒>]` 来轮询窗口焦点。发布后检查焦点：

- 返回 `CourseWen...` → 视为提交完成；
- 进入 `CheckImgDialogActivity` → 返回 `STATUS=captcha` 和截图路径；
- 进入其他 Activity → 返回 `STATUS=unexpected`、焦点和截图路径，要求调用方恢复。

## 7. 坐标与适配

### 7.1 归一化坐标

CLI 不直接使用 1264×2780 的像素值，而是通过 `adb shell wm size` 读取当前屏幕分辨率，再按比例换算：

```text
px = round(screenWidth  * fx)
py = round(screenHeight * fy)
```

在作者的一加 Ace 3 / ColorOS 16 实测中，问答 H5 的关键比例：

| 动作 | 归一化坐标（fx, fy） |
|---|---|
| 问答列表蓝色提问按钮 | (0.902, 0.822) |
| 题目详情“我来回答” | (0.498, 0.971) |
| 输入框 | (0.277, 0.615) |
| 收起 ADB Keyboard | (0.089, 0.984) |
| “立即发布 / 发布回答” | (0.854, 0.979) |
| 返回箭头 | (0.074, 0.075) |

用 1264×2780 验证时，这些比例换算出的像素与手工操作使用的像素一致（通常相差 1–2 px）。

### 7.2 适配边界

- 不同分辨率或 DPI 会自动换算，但不同屏幕比例、全面屏手势条、字体大小、应用版本可能改变组件位置；
- 如果布局变化导致 `answer`/`post` 失败，脚本输出截图路径；Agent 可用 `shot`、`tap -X -Y` 重新定位并用 `answer` 重新提交；
- `tap`/`swipe` 接收的是**手机当前实际像素**，不是聊天预览图尺寸；
- 聊天中看到 878×1932 预览图时，乘约 1.4396 才是 1264×2780 手机的像素；这只是调试时的换算技巧，不应写死为通用规则。

## 8. CLI 的实现

### 8.1 入口与执行策略

Windows 上 PowerShell 默认会拒绝执行未签名的 `.ps1`（本机实际报过“未对文件进行数字签名”）。因此：

- `scripts/zhidao-qa.ps1` 是主要实现，参数齐全；
- `scripts/zhidao-qa.cmd` 是推荐入口，内容本质上是：

  ```bat
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0zhidao-qa.ps1" %*
  ```

- Agent 应调用 `.cmd`，不必修改系统执行策略；
- `.cmd` 中的 `%~dp0` 保证无论从哪个工作目录调用都能找到同目录的 `.ps1`。

### 8.2 子命令

- 环境/设备：`doctor`、`status`
- 输入法：`prepare`、`restore`
- 通用操作：`shot`、`tap`、`swipe`、`type`、`start`、`wait`、`back`、`home`
- 高层业务：`answer`、`post`、`post-batch`

高层业务命令实现的是固定一致的 UI 流程；内容（答案/问题）由调用方通过 `-Text` 或问题文件提供。

### 8.3 多设备与状态文件

- `adb devices -l` 会列出设备；只有一台在线设备时可自动选择；
- 多台在线设备必须传 `-Serial <设备序列号>`，脚本通过 `adb -s <serial>` 操作指定设备；
- `prepare` 把原输入法 ID、设备序列号、保存时间写入 `%TEMP%\zhidao-qa-state.json`，供 `restore` 恢复输入法；不存储密码、Token 或账号信息。

### 8.4 `post-batch` 的断点续跑

1. 读取 UTF-8 文本文件，忽略空行和 `#` 开头行；
2. 校验每行是否以 `？` 或 `?` 结尾；
3. 从 `-Start` 开始，循环发布，默认 `-Count 0` 表示到文件末尾；
4. 每次发布后检查焦点，并在每两条之间等待 `-DelaySec`（默认 3 秒）；
5. 遇到图形验证码时立即停止，打印：

   ```text
   ITEM=<当前条目行号>
   CAPTCHA_PENDING_ITEM=<当前条目行号>
   RESUME_START=<当前条目行号 + 1>
   ```

6. 调用方解决验证码、等待焦点回到 `CourseWenCreditDaH5Activity` 后，使用 `-Start RESUME_START` 续跑。当前被验证码阻塞的那一条在验证通过时已自动提交，因此不要再发一次。

## 9. 高层业务命令

### 9.1 `answer -Text "..."`

前提：手机当前在**某道未回答的题目详情页**，底部显示“我来回答”。

```text
点击“我来回答” (0.498, 0.971)
  → 等 800 ms
  → 检查焦点是否为 PopupWindow
点击输入框 (0.277, 0.615)
  → 等 400 ms
广播 ADB_INPUT_B64（回答文本）
  → 等 450 ms
点击 ADB Keyboard 收起箭头 (0.089, 0.984)
  → 等 450 ms
点击“发布回答” (0.854, 0.979)
  → 等 2 s
检查焦点
```

若在第一步后焦点不是 `PopupWindow`，可能原因：

- 已经回答过这道题（底部没有“我来回答”）；
- 这是本账号自己发布的提问；
- 当前不是题目详情页；
- 点击坐标不再匹配当前版本/布局。

脚本在这种情况下停止并保存截图，不会继续输入内容。

### 9.2 `post -Text "..."`

前提：手机当前在课程问答列表页。

```text
点击右下角蓝色提问按钮 (0.902, 0.822)
  → 等 800 ms → 检查 PopupWindow
点击输入框 (0.277, 0.615) → 等 400 ms
广播问题文本（要求以问号结尾）
点击收键盘箭头 → 点击“立即发布” → 等 2 s → 检查焦点
```

脚本会在进入 `Submit-PostText` 时检查问题是否以中文/英文问号结尾。

### 9.3 为什么 `answer` 不自动读取题目

读取题目需要视觉/语义能力；CLI 若内置 OCR 或固定题库，就不适用于任意的知到课程。Skill 采用职责分离：

- Agent 用 `shot` 看截图、理解题目、生成答案；
- CLI 只负责执行界面操作并报告状态。

这样 `answer`/`post` 与课程无关，只要当前页面是知到问答 H5 就能工作。

## 10. 图形验证码的处理

触发点：

- 焦点变成 `com.able.wisdomtree.newlogin.dialog.CheckImgDialogActivity`；
- 页面显示“请完成安全验证”，要求点击某个字母/数字（例如“大写 F 朝向一样的小写 k”“数字 7 颜色一样的大写 W”）。

流程：

1. CLI 检测到该 Activity，停止后续动作，返回：

   ```text
   STATUS=captcha
   SCREENSHOT=<路径>
   ```

2. Agent 查看截图，按题面（大小写、颜色、朝向、字符形状）用 `tap -X -Y` 点击目标；
3. 用 `wait -Pattern CourseWenCreditDaH5Activity -TimeoutSec 60` 等待；
4. 如果焦点回到问答页面：验证通过，刚才待提交的回答/问题自动完成，**不要重新调用 answer/post 提交同一条内容**；
5. 如果仍是 `CheckImgDialogActivity`：可能是点错后刷新了新题面或验证超时；重新 `shot`、按新题面点选；
6. 脚本不实现绕过、不调用第三方打码服务。

## 11. 与课程无关的设计

- CLI 代码不含任何课程名称或课程 ID；
- 所有判断都基于当前 Activity、焦点和屏幕比例，而不是“假设是军事理论/大学语文/中共党史”；
- 进入哪门课程的问答区由调用方决定：知到 → 学习 → 任意课程卡片 →“问答”；
- 当前页面打开问答 H5 后，`answer`/`post`/`post-batch` 对任何课程都使用同一套流程；
- 示例题库仅作为出题参考；`references/example-question-banks.md` 不是能力边界。

## 12. 内容生成

Skill 内置 `references/prompt-templates.md`，用于让调用方按统一规则生成内容。核心约束：

- 回答 40–120 字，先给结论，再补充原因/意义；
- 问题不重复，8–40 字，以“？”结尾；
- 用当前课程的教材/课件语言；
- 对历史、政治类内容采用官方结论和教材口径，不编造史料、不戏说；
- 用户说“不需要过多思考、直接执行”时，优先完成数量与操作节奏。

CLI 不调用外部大模型，也不保存账号凭据。内容质量由调用方（Agent）和其使用的模型负责。

## 13. 测试与验证

实际验证记录：

1. PowerShell 语法解析：`ParseErrors=0`；
2. PowerShell 脚本仅含 ASCII 字符，避免 Windows PowerShell 5.1 的 UTF-8 编码误解；
3. `.cmd` 入口通过 `powershell.exe -ExecutionPolicy Bypass` 可以执行；
4. 真机 `doctor`：识别到一台已授权 Android 设备、屏幕 1264×2780、知到 App 与 ADB Keyboard 已安装；
5. 含中文的 `-Text` 参数传递通过；`post -DryRun` 的字符数正确；
6. 含中文路径和中文内容的 UTF-8 问题文件通过 `post-batch -DryRun` 解析；
7. `prepare -DryRun`、`restore -DryRun` 正确读取并显示原输入法；
8. 制作过程中，真实设备上的回答和提问流程曾按相同 ADB 操作跑通；公开包重建后额外做了环境检查、中文参数和 DryRun 验证，没有为了测试再向真实账号提交额外内容。

## 14. 已知限制

- **依赖截图**：课程问答在 WebView 中，传统 UI 树拿不到题干；Agent 应具备看图能力。
- **需要人工点验证码**：CLI 只检测并停下；图形验证需要能看图的 Agent 或用户完成。
- **页面版本变化**：如果知到更新 H5、改变组件位置或 Activity 名，需要重新校准坐标和状态匹配；`shot`/`doctor` 用于排查。
- **输入面板不同版本行为**：部分版本按系统 Back 会关闭面板；统一按 ADB Keyboard 的向下箭头收起键盘。
- **合规边界**：仅获得账号主人授权、符合课程平台规则的场景使用；不用于绕过验证、代考或访问他人账号。

## 15. 隐私与脱敏

本 Skill 包不包含：

- 真实姓名、手机号、邮箱、账号、学号或头像；
- 设备真实序列号、完整设备标识符（用户要求保留的“一加 Ace 3 / ColorOS 16 / 雷电 4 连接”配置除外）；
- 原输入法 ID（文档中用占位符 `<你的原输入法ID>`）；
- 真实的回答/提问截图或账号页面截图；
- 任何密码、Token、Cookie 或登录凭据。

公开包中保留的你要求的设备配置信息仅为：

> 一加 Ace 3（OnePlus Ace 3）、ColorOS 16、电脑雷电 4 接口通过雷电 4 线缆连接手机。

这组配置是本文档明确要求保留的“作者实测配置”，并已标注“仅供参考”。打包后会对压缩包和解压内容做个人标识扫描。

## 16. 文件结构

```text
android-zhidao-qa/
  SKILL.md
  assets/
    ADBKeyboard.apk
    ADBKeyboard.apk.sha256
  references/
    cli-reference.md
    example-question-banks.md
    prompt-templates.md
    technical-architecture.md
    token-cost.md
    troubleshooting.md
  scripts/
    zhidao-qa.cmd
    zhidao-qa.ps1
```
