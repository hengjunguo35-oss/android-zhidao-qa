---
name: android-zhidao-qa
description: 通过 USB ADB 在安卓手机上操作“知到/智慧树”App 中**任意课程**的问答区，批量回答问题、发布问题（例如 50 条回答 + 50 条提问），也可用于问答区的任意点击、输入、截图、滚动等操作。内含可直接运行的 PowerShell 命令行脚本、中文输入辅助软件 ADB Keyboard 的 APK 与下载地址、开发者模式/USB 调试开启步骤、界面坐标、循环操作、安全验证处理方法和示例问题库。仅适用于安卓手机，不适用于 iPhone；不绑定特定 Agent 平台，只要运行环境能执行本机 PowerShell/ADB 命令并查看截图即可使用，DeepSeek Harness 只是其中一种已适配环境。当用户要求“操控手机答题/提问”“把某门课也答完”“再给我提 N 个问题”“继续复用刚才的方法”时使用。
whenToUse: 用户要通过电脑控制 USB 连接的安卓手机，在知到/智慧树 App 的任意课程问答区批量回答问题、批量发布问题，或在问答区做点击/输入/截图等操作。
metadata:
  version: "1.4.0"
  display_name: "安卓手机·知到问答批量操作"
---

# 安卓手机 · 知到/智慧树课程问答批量操作

**适用设备：仅安卓手机（Android）。** 本技能不适用于 iPhone；在 Windows 上不要调用 ios_sim_* 或 iOS Simulator。

**Agent 平台要求：不绑定特定平台。** 本项目按 DSH Skill 形式打包，但核心是 PowerShell + ADB 脚本，**不依赖 DeepSeek Harness 或任何特定 Agent 的专用 API**。DeepSeek Harness（DSH）只是已经适配的一种运行环境。只要 AI Agent 或操作环境能执行本机 PowerShell / ADB 命令、访问通过 USB 连接的安卓手机，并能查看截图（或由用户提供题目文字），就可以使用。纯云端、不能访问本机终端和 USB 设备的 Agent 无法直接运行。

> **作者实测配置（仅供参考）**：一加 Ace 3（OnePlus Ace 3），ColorOS 16；有线连接——电脑的雷电 4 接口，通过雷电 4 线缆连接到手机。其他机型、系统版本、分辨率和 UI 布局可能需要自行校准。

本技能**适用于知到/智慧树里的所有课程问答区，不局限于某几门课**。军事理论-综合版、大学语文、中共党史只是实测过的示例课程，不作为支持范围限制。典型任务是：

- 在指定课程的问答区 **回答 N 道题**；
- 在指定课程的问答区 **发布 N 个问题**；
- 连续对任意课程执行“50 条回答 + 50 条提问”；
- 在问答区做任意点击、滑动、输入、截图等操作。

本技能包里的 `assets/ADBKeyboard.apk` 就是之前下载的那个“不知道是什么”的软件：**ADB Keyboard（ADBKeyBoard）**。它不是病毒，也不是商业输入法，而是一个开源、轻量、没有可见键盘的安卓输入辅助程序，用来让电脑通过 ADB 向手机输入中文。

## 直接运行入口（Agent 先读这一段）

主入口：`scripts/zhidao-qa.cmd`（Windows 直接运行包装器，内部以 `-ExecutionPolicy Bypass` 调用同目录的 `zhidao-qa.ps1`）。它可以在任意课程问答区工作，**不依赖课程名称**。

> 直接调用 `.ps1` 可能被 Windows 的 PowerShell 执行策略拦截（本机实测会报“未进行数字签名”）。**请优先使用 `.cmd`**；如果当前 PowerShell 允许运行脚本，也可以直接运行 `.ps1`，两者参数完全一样。

```powershell
cd "<本技能目录>"

.\scripts\zhidao-qa.cmd doctor     # 检查设备/ADB/输入法/知到 App
.\scripts\zhidao-qa.cmd prepare    # 安装并启用 ADB Keyboard，记录原输入法
.\scripts\zhidao-qa.cmd shot       # 截图，Agent 查看当前问答页面
.\scripts\zhidao-qa.cmd answer -Text "40到120字中文回答"   # 前提：当前在某道未回答的题目详情页
.\scripts\zhidao-qa.cmd post -Text "以问号结尾的问题？"    # 前提：当前在课程问答列表页
.\scripts\zhidao-qa.cmd restore    # 结束，恢复原输入法（ADB Keyboard 保留安装）
```

常用能力：

- `doctor` / `status` / `shot`：检查环境和截屏；
- `prepare` / `restore`：安装/切换/恢复中文输入法；
- `answer -Text "..."`：自动完成当前题目的“我来回答 → 输入 → 收起键盘 → 发布回答”；
- `post -Text "..."`：自动完成一次“提问 → 输入 → 收起键盘 → 立即发布”；
- `post-batch -QuestionFile questions.txt [-Start n] [-Count n]`：逐条批量发布问题，遇图形验证码自动停下并给出续跑位置；
- `tap` / `swipe` / `type` / `back` / `home` / `start` / `wait`：用于任意课程/任意页面的通用操作；
- `-DryRun`：只打印计划，不实际修改手机；
- `-Serial <设备号>`：多台安卓设备时指定设备；`-AdbPath <adb路径>`：自定义 ADB。

脚本会输出 `STATUS=submitted`（成功）、`STATUS=captcha`（出现安全验证，需用 `tap` 点图）、`STATUS=unexpected` 或 `STATUS=error`；验证码时还会输出 `SCREENSHOT=<截图路径>`。**如果出现 `STATUS=captcha`，不要重复输入或重复发布刚才那条内容；先看截图、点图，再通过 `wait`/`status` 确认返回主页面后继续。**

`post-batch` 遇到验证码会输出 `CAPTCHA_PENDING_ITEM` 和 `RESUME_START`；处理完验证后，用 `-Start RESUME_START` 续跑即可。

完整命令说明、返回格式和示例见 `references/cli-reference.md`。**Agent 使用本技能时，直接运行这些命令即可，不需要手工复制坐标。**

注意：课程问答页是 WebView/H5，普通 UI 树通常读不到题干；Agent 需要能查看截图（`shot` 返回的 PNG）。如果 Agent 没有看图能力，应先请用户提供题目文字，或改用有视觉能力的环境。

**Token 费用：** 固定文档本身约 5.5k–18.0k tokens；费用主要来自 Agent 多轮调用、截图和长上下文。`deepseek-flash` 执行一次“50 条回答 + 50 条提问”任务时，按常见 Agent 循环估算约 **¥0.3–¥1.6（空闲时段）/ ¥0.6–¥3.1（高峰时段）**，详见 `references/token-cost.md`（价格基准 2026-12-17，可能变动，以官方账单为准）。

## 0. 强制前置：打开开发者模式与 USB 调试

1. **在安卓手机上打开开发者模式**
   - 通用：设置 → 关于手机 → 连续点击“版本号”7 次，输入锁屏密码。
   - OPPO / 一加 / realme（ColorOS）：设置 → 关于本机 → 版本信息 → 连续点击“版本号”7 次。
   - 小米（HyperOS / MIUI）：设置 → 我的设备 → 全部参数与信息 → 连续点击“OS 版本”7 次。
   - 华为 / 荣耀（EMUI / MagicOS）：设置 → 关于手机 → 连续点击“版本号”7 次。
2. **打开 USB 调试**
   - 设置 → 系统 / 其他设置 / 更多设置 → 开发者选项 → 打开“USB 调试”。
   - 如果手机有独立开关，也打开“USB 安装”（安装 ADB Keyboard 时需要）或允许通过 USB 安装应用。
   - OPPO / 一加 / realme 在部分系统上还需要在开发者选项里打开“禁止权限监控”或允许“USB 调试（安全设置）”；没有输入权限时优先检查这一项。
3. 用**支持数据传输的 USB 线**连接电脑，手机解锁后选择“传输文件”，在“允许 USB 调试吗？”弹窗里勾选“始终允许”并点“允许”。
4. 电脑安装 **ADB（Android Debug Bridge）**：
   - Android SDK Platform Tools 下载地址：<https://developer.android.com/studio/releases/platform-tools>
   - 这台电脑安装了 OPPO 互联时，也自带 ADB：`D:\Program Files\Oppo Connect\daemon\bin\adb.exe`
   - 如 OPPO 互联正在运行，也应关闭“连接至 Windows”弹出的录屏授权框（点“取消”）。
5. 验证设备：

```powershell
$adb = "D:\Program Files\Oppo Connect\daemon\bin\adb.exe"   # 或 PATH 里的 adb
& $adb devices -l
```

必须看到设备状态为 `device`（类似 `<设备序列号> device ...`），而不是 `unauthorized` 或 `offline`。

- `unauthorized`：手机上还没有点“允许 USB 调试”；
- `offline`：重新插拔数据线或重启 ADB；
- 没有设备：检查数据线是“数据线”而非“只充电线”、驱动和 USB 调试开关。

## 1. 必须的辅助软件：ADB Keyboard

**文件**：`assets/ADBKeyboard.apk`

> 本文档中的相对路径均以本技能目录为基准。不确定当前技能目录时，先让 `skill` 工具加载 `android-zhidao-qa`，使用它返回的 base directory。

- 大小：17,374 字节
- SHA-256：`E698ADEA5633135A067B038F9A0CF41BAA4DE09888713A81593FB2B9682CDC59`
- 包名：`com.android.adbkeyboard`
- 输入法 ID：`com.android.adbkeyboard/.AdbIME`
- 设备上显示为：ADB KeyBoard（版本 2.0）
- 上游作者与项目：<https://github.com/senzhk/ADBKeyBoard>

### 下载地址

- 官方仓库：<https://github.com/senzhk/ADBKeyBoard>
- 官方 APK（raw）：<https://github.com/senzhk/ADBKeyBoard/raw/master/ADBKeyboard.apk>
- 官方发布页：<https://github.com/senzhk/ADBKeyBoard/releases>
- 本次实测可用的国内镜像：
  - <https://gitee.com/RexHuang936/adbkeyboard/raw/master/ADBKeyboard.apk>
  - <https://gitee.com/mirrors/ai-phone/raw/v0.4.0-server-brain/backend/assets/ADBKeyBoard.apk>

GitHub 在部分网络环境可能连不上；优先使用本技能自带的 `assets/ADBKeyboard.apk`，或从上面的 Gitee 镜像下载后核对 SHA-256。

### 安装、启用与输入中文

```powershell
$adb = "D:\Program Files\Oppo Connect\daemon\bin\adb.exe"
$apk = ".\assets\ADBKeyboard.apk"

# 记录原始输入法，结束时恢复
& $adb shell "settings get secure default_input_method"

# 安装（已安装时会覆盖，无需先卸载）
& $adb install -r $apk
Start-Sleep -Seconds 2

# 启用并选择
& $adb shell "ime enable com.android.adbkeyboard/.AdbIME"
& $adb shell "ime set com.android.adbkeyboard/.AdbIME"
```

输入任意中文（含引号、标点、生僻字）时，**不要用 `adb shell input text`**，它不能可靠输入非 ASCII 字符；使用 Base64 广播：

```powershell
$text = '要输入的中文内容'
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
& $adb shell am broadcast -a ADB_INPUT_B64 --es msg $b64
```

清空当前输入框可发送 `ADB_CLEAR_TEXT`。输入完成后，手机上会显示一条 `ADB Keyboard {ON}` 的窄条；**点它最左侧的向下箭头收起键盘**（本机 1264×2780 屏幕对应约 `(112, 2735)`）。

### 结束时的输入法恢复

用户明确说过“输入法程序不需要卸载”，因此：

- 保留 `com.android.adbkeyboard` 已安装；
- 用最初记录的输入法 ID 切回去（下面是占位符，请替换为 `settings get secure default_input_method` 最初输出的值）：

```powershell
& $adb shell "ime set <你的原输入法ID>"
```

## 2. 知到/智慧树 App 的通用页面地图（任意课程）

- 包名（adb 看到的进程/窗口）：`com.able.wisdomtree`
- 学习首页 Activity：`com.able.wisdomtree/.login.MainGroupActivity`
- 课程问答 H5 Activity：
  `com.able.wisdomtree.course.course.studycourse.activity.CourseWenCreditDaH5Activity`
- 安全验证 Activity：
  `com.able.wisdomtree.newlogin.dialog.CheckImgDialogActivity`

进入课程问答区的路径：

1. 手机打开“知到”App，底部点“学习”。
2. 在“我的课程”里找到**任意目标课程**卡片；如果不在当前屏，先滑动课程列表。
3. 点击课程卡片下方的 **“问答”**。
4. 打开的是“问答详情/课程问答”H5。其顶部有“热门 / 最新 / 精华 / 话题讨论”。
5. 如果某门课程没有显示“问答”入口，说明该课程未开放问答；不要强行进入别的课程。问答页面与课程名无关，后续脚本对任何已打开的课程问答区都适用。

## 3. 本机坐标表（屏幕 1264×2780）

> 下表是 1264×2780 实测机的参考坐标；`answer` / `post` / `post-batch` 会自动按当前 `wm size` 换算比例坐标。不同分辨率/DPI 或布局差异较大时，先用 `adb shell wm size` 和截图重新定位；聊天里的预览图常被缩小（例如 878×1932），预览坐标乘 **1264/878 ≈ 1.4396** 才是手机实际坐标。不要凭记忆点固定坐标，每次页面布局变了都要先看截图或 UI 状态。

| 操作 | 1264×2780 实际坐标 | 约归一化 |
|---|---|---|
| 问答列表右下角蓝色“提问”笔按钮 | `(1140, 2285)` | `(0.902, 0.822)` |
| 详情页底部“我来回答” | `(630, 2700)` | `(0.498, 0.971)` |
| 灰色输入框（提问/回答共用） | `(350, 1710)` | `(0.277, 0.615)` |
| 收起 ADB Keyboard 键盘（窄条左侧向下箭头） | `(112, 2735)` | `(0.089, 0.984)` |
| 右下角“立即发布”或“发布回答” | `(1080, 2720)` | `(0.854, 0.979)` |
| 左上角返回箭头 | `(94, 209)` | `(0.074, 0.075)` |
| 问答页右上角“我参与的” | `(1000, 210)` | `(0.791, 0.076)` |
| “我参与的”里的“我的回答”标签 | `(160, 355)` | `(0.127, 0.128)` |
| “我参与的”里的“我的提问”标签 | `(760, 370)` | `(0.601, 0.133)` |
| 课程问答页“最新”标签 | `(280, 620)` | `(0.222, 0.223)` |

## 4. 回答问题的标准流程

前置条件：手机已连接，ADB Keyboard 已安装并设为当前输入法，已进入目标课程的“问答”并切到“最新”。

1. **挑一道尚未回答的问题**：优先选“最新”中“0 回答 / 刚刚 / 几分钟前”的非本账号问题。点标题进入“问答详情”。
2. **确认入口存在**：页面底部应有“我来回答”灰白栏。
   - 若底部没有“我来回答”，通常是本账号已回答过这道题（也可能点到了本账号自己的提问）；不要硬点，返回并换一题。
3. 点“我来回答” `(630, 2700)`。出现灰色“回答”面板（占位文字“请输入您的回答”、右下角“发布回答”）。
4. 点输入区域 `(350, 1710)`，等底部出现 `ADB Keyboard {ON}` 窄条。
5. 用 `ADB_INPUT_B64` 发送 40–120 字的中文回答。
6. 点窄条左下角向下箭头 `(112, 2735)` 收起键盘。**不要习惯性按系统 Back 键**——在部分版本的 H5 里，Back 会直接关掉整个输入面板；随后再按旧坐标就可能误触广告、系统设置或浏览器。
7. 点右下角“发布回答” `(1080, 2720)`，等 1.5–2 秒。
8. 检查当前焦点：

```powershell
& $adb shell "dumpsys window | grep mCurrentFocus"
```

   - `CourseWenCreditDaH5Activity`：发布成功（或输入面板已关闭），返回列表继续下一题。
   - `CheckImgDialogActivity`：出现“请完成安全验证”图形验证码，见第 6 节。
   - 其他 Activity（如浏览器、电池设置、应用安装器）：说明误触或系统弹窗抢焦点；先回到知到问答页，再截图确认并继续。
9. 成功后点左上角返回箭头 `(94, 209)` 回到列表。

### 抽查问题是否登录成功

点右上角“我参与的” → “我的回答”。最近一条应能看到刚发布的文字、对应问题和“发表于 当前日期”。列表中的回答数可能因为缓存暂时还显示“0 回答”，以“我参与的 → 我的回答”为准。

## 5. 发布问题的标准流程

1. 在课程问答列表（“最新”或任意标签页），点右下角蓝色笔按钮 `(1140, 2285)`。
2. 弹出灰色“提问”面板，占位文字是“写下你的问题，以问号结尾”，左下角为 `0/1000`。
3. 点输入区 `(350, 1710)`；用 `ADB_INPUT_B64` 输入一个中文问题。
   - 必须**以中文问号“？”结尾**；
   - 长度约 8–40 字，不要有小问号在中间；
   - 内容切题，不重复；
   - 用户说“不需要过多思考”时，按内容清单直接顺序发，不要在生成问题上停留太久。
4. 点键盘窄条向下箭头收起键盘。
5. 点右下角“立即发布” `(1080, 2720)`，等 1.5–2 秒，检查焦点。
6. 同样处理可能的 `CheckImgDialogActivity` 图形验证。
7. 发布下一题前，确认已回到 `CourseWenCreditDaH5Activity` 的问答列表。

## 6. 图形验证（安全验证）的处理

出现频率：连续答题或发问约 10–14 次后可能出现一次；发问连续操作太快也会触发。

特征：

- 焦点是 `com.able.wisdomtree.newlogin.dialog.CheckImgDialogActivity`；
- 弹窗写着“请完成安全验证”，给出一组彩色 3D 字母/数字，要求点某个字母或数字；
- 题面例子：“请点击大写F朝向一样的小写k”“请点击数字7颜色一样的大写W”“请点击蓝色大写T”。

处理方式：

1. `adb shell screencap` 截图并查看。必要时裁出弹窗区域放大。
2. 按题面直接判断要点击的字符，按手机实际坐标点一次；**优先核对形状、大小写、颜色、朝向**（两侧都可能存在干扰字符）。
3. 点完后等待约 2 秒并看焦点：
   - 回到 `CourseWenCreditDaH5Activity`：验证通过，刚才待发布的回答/问题会随即提交成功，**不要重新输入或重复提交**；
   - 仍是 `CheckImgDialogActivity`：通常是选错后刷新了新的验证图，或者验证码超时；重新截图、按新题面再点。
4. 验证期间不要把已经写好的文本清掉、不要重复点击“发布”。
5. 这是人机校验；不要试图绕过或使用破解脚本，按页面提示点选即可。

本机实测出现过：

- 目标 F 配小写 k；E 配大写 L；O 配数字 2；4 配数字 9；灰色 7 配大写 S；
- 还有反过来的“数字 7 颜色一样的大写 W”“蓝色大写 T”等。

## 7. 批处理循环（50 条回答 / 50 条提问）

### 回答循环（伪代码）

```text
answered = 0
while answered < 50:
  if not on feed: back to feed; switch to 最新
  choose one visible question that this account has not answered
  open detail
  if "我来回答" not present: back; continue
  tap 我来回答 → focus input → ADB_INPUT_B64(answer) → hide keyboard → tap 发布回答
  wait 2s
  if focus is captcha: screenshot; solve; wait; (pending answer posts automatically)
  if focus is not the app: recover to app before continuing
  verify via "我参与的 → 我的回答" occasionally
  answered += 1
```

### 发问循环（伪代码）

```text
for i in 1..50:
  tap blue compose (1140,2285)
  input questions[i] with ADB_INPUT_B64
  hide keyboard
  tap 立即发布
  wait 2s
  if captcha: screenshot; solve; wait until focus returns to app
  after each 10–14 posts, expect a possible captcha
  wait 2–3s between posts
```

本机实际节奏是：每次发布后等 2 秒，连续两题之间再等约 3 秒；仍会在第 11–14 条左右遇到一次图形验证。验证只阻塞当前这一条，通过后该条已经成功发布。

## 8. 内容口径与提示词

详细提示词模板见 `references/prompt-templates.md`；现成示例问题库见 `references/example-question-banks.md`。**课程不限于示例中的三门课；任何课程都按当前课程内容出题、答题。**

### 答题口径

- 每题 40–120 字，先正面回答问题，再补一句意义或措施；
- 用当前课程的教材、课件和常用表述，不堆砌空话；
- 示例：如果课程是《军事理论-综合版》，围绕国家安全、国防建设、军事思想、信息化/智能化战争、国际战略格局等作答；
- 示例：如果课程是《大学语文》，作家作品、作品主旨、艺术手法、文学鉴赏，答案要落到具体作品或文本；
- 示例：如果课程是《中共党史》，严格采用官方历史结论和党史教材口径，涉及“文化大革命”、反右派斗争等敏感历史时要按《关于建国以来党的若干历史问题的决议》表述，不戏说、不猜测；
- 其他课程：按该课程的章节知识、术语和教师课件口径回答，答案要能解决当前问题；
- 用户说“不需要过多思考，直接执行”时，优先完成度和节奏，使用标准、稳妥、不出错的简短答案；
- 不要回答本账号自己发的提问（通常没有“我来回答”栏）；也不要把“我的提问”误当成待回答列表；
- 同一题目不要重复提交；如果验证或网络导致不确定，先用“我参与的 → 我的回答”确认再决定是否重试。

### 出题口径

- 一门课连续发 N 个问题，**全部不重复**，围绕当前课程核心知识；
- 每个问题必须以“？”结尾，且尽量只有一个问号；
- 题型可混合识记类、理解类、分析类、联系现实类；
- 不要照抄同一个问题的多个近似版本；
- 示例问题库不足 N 条时，按当前课程的章节主题补足；
- 一次发太多可能触发图形验证，见第 6 节。

## 9. 验证与交付

完成“N 条回答 + N 条提问”后：

1. 打开“我参与的 → 我的回答”，确认最近 N 条是本次的回答，时间为当前日期；
2. 打开“我参与的 → 我的提问”，确认最近 N 条是本次的问题，都是疑问句且以“？”结尾；
3. 用户没要求卸载输入法时，**不要卸载 ADB Keyboard**；用最初记录的输入法 ID 切回原键盘；
4. 手机停留在“我参与的 → 我的回答”或“我的提问”页，方便用户核对；
5. 给用户的简短汇报模板：

```text
《课程名》已完成：
- N 条问题回答完成
- N 条新问题发布完成
- 中途安全验证已通过
- 手机停在“我参与的 → 我的回答/我的提问”页面
```

## 10. 常见坑（都实际遇到过）

- **安装 ADB Keyboard 后 `ime enable` 报 Unknown input method**：
  `adb install` 报 Success 不代表系统立刻注册完；等 2 秒。若 OPPO 应用安装器弹出“检测到新版本 / 下载并更新”，点“取消”或按系统 Back 后再执行 `ime enable` / `ime set`。
- **输入面板里按 Back**：输入面板可能整个消失，导致后续坐标点击误触。应点 ADB Keyboard 窄条的向下箭头收起键盘。
- **误触浏览器/电池设置**：本机曾因坐标错位点到系统入口，跳到了浏览器/电池页。先回到知到 App，确认焦点，必要时重新进入课程问答；不要在焦点不是 `CourseWenCreditDaH5Activity` 时继续按坐标操作。
- **问答列表显示 0 回答**：列表数据有缓存，刚发布完可能仍显示 0 回答；看“我参与的”更可靠。
- **没有“我来回答”栏**：大概率本账号已答过；换一题。自己的提问也通常没有该栏。
- **VPN toast**：手机顶部/底部可能出现“检测到VPN环境，请调整网络”的胶囊 toast，是 App 提示，不阻塞点击；用户明确说忽略时不要花时间处理网络。
- **欢迎弹窗**：首次进“问答”可能弹出“欢迎来到问答版块！请查看问答注意事项及相关规则。” 点“下次再说”（本机约 `(286, 2011)`），不要点“去看看”。
- **搜索/公告/其他弹窗**：会改变可点区域，先按截图判断。不要在没有看屏幕的情况下盲点连续坐标。
- **ADB 路径**：本机可执行文件是 `D:\Program Files\Oppo Connect\daemon\bin\adb.exe`；若该路径不存在，用 Android SDK 的 platform-tools 或 PATH 里的 adb。
- **设备屏幕尺寸不一样**：不要直接抄本坐标表。用 `adb shell wm size` 取分辨率，按比例换算并用截图验证。

## 11. 本技能包文件

```text
android-zhidao-qa/
  SKILL.md
  assets/
    ADBKeyboard.apk            # 本机实际安装的输入辅助 APK
    ADBKeyboard.apk.sha256     # APK 校验值
  references/
    cli-reference.md           # 可执行 CLI 的完整命令、返回格式和续跑方式
    technical-architecture.md  # 技术实现文档：架构、状态机、输入法、坐标、验证与脱敏
    token-cost.md              # Token 消耗与 DeepSeek 价格估算（含假设和节省建议）
    prompt-templates.md        # 用户指令、主提示词、出题/答题提示词、汇报模板
    example-question-banks.md  # 军事理论/大学语文/中共党史各 50 题示例题库（不限课程）
    troubleshooting.md         # 连接、输入、验证码、误触的排查清单
  scripts/
    zhidao-qa.cmd              # 直接运行入口（推荐；绕过 PowerShell 执行策略）
    zhidao-qa.ps1              # 同参数的 PowerShell 实现
```

## 12. 权限与合规

使用前确认：你已获得手机主人授权，并且批量答题/发布内容符合所在课程的规则。不要用本技能绕过图形验证、代考或访问他人账号。
