# 可执行 CLI 参考

入口脚本：`scripts/zhidao-qa.cmd`。它是本技能的**主运行入口**，适用于知到/智慧树任意课程的问答区。

> 本机 PowerShell 默认会拦截未签名 `.ps1`。`.cmd` 只是包装器，内部执行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File zhidao-qa.ps1 %*`，所以**不要省略 `.cmd`**。如果必须直接调用 `.ps1`，使用：`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\zhidao-qa.ps1 <命令> ...`。本机已实测 `doctor`、`status`、`post -DryRun`、`post-batch -DryRun` 可运行。

> 在 Agent 中先加载 `android-zhidao-qa` 技能，取得技能目录（base directory），然后在 PowerShell 中把该目录作为当前目录，或使用脚本绝对路径。

## 1. 最小可用流程

```powershell
cd "<技能目录>"

# 1. 检查设备、ADB、知到 App、输入法
.\scripts\zhidao-qa.cmd doctor

# 2. 安装/启用 ADB Keyboard（会记录原输入法）
.\scripts\zhidao-qa.cmd prepare

# 3. 用截图导航到任意课程的问答列表或题目详情
.\scripts\zhidao-qa.cmd shot

# 4. 把手机导航到某道“未回答”的题目详情页后，提交回答
.\scripts\zhidao-qa.cmd answer -Text "40到120字的中文回答"

# 5. 把手机导航回问答列表后，发布一个问题
.\scripts\zhidao-qa.cmd post -Text "要以问号结尾的问题？"

# 6. 批量发布文本文件中的问题
.\scripts\zhidao-qa.cmd post-batch -QuestionFile .\questions.txt

# 7. 结束，恢复原输入法（ADB Keyboard 保留安装）
.\scripts\zhidao-qa.cmd restore
```

所有命令默认使用本机 ADB 路径 `D:\Program Files\Oppo Connect\daemon\bin\adb.exe`，找不到时会从 PATH 找 `adb.exe`。可以给任何命令加：

```powershell
-AdbPath "C:\platform-tools\adb.exe"
-Serial "<设备序列号>"      # 多台安卓设备时必须指定
```

## 2. 命令表

| 命令 | 作用 | 必要条件/状态 |
|---|---|---|
| `doctor` | 输出设备、序列号、屏幕、焦点、当前输入法、App/ADB Keyboard 是否安装，并截图 | 需要手机已连接并授权 USB 调试 |
| `prepare` | 安装/启用 ADB Keyboard，保存原输入法到状态文件 | 需要 APK；OPPO 安装器弹窗会自动尝试关闭 |
| `restore` | 恢复最初记录的输入法；不卸载 ADB Keyboard | 需要先前执行过 `prepare`，或传 `-ImeId` |
| `status` | 显示当前焦点、屏幕、输入法并截图 | 页面/输入法诊断 |
| `shot` | 只截图并打印 `SCREENSHOT=<路径>` | 用来读取题目/页面 |
| `tap -X n -Y n` | 点击手机像素坐标 | 适用于验证码、导航、自定义 UI 操作 |
| `swipe -X n -Y n -X2 n -Y2 n -Ms 300` | 滑动 | 内容滚动、换题 |
| `type -Text "..."` | 向当前已聚焦的输入框发送中文/任意 Unicode 文本 | 需先点输入框；底层使用 ADB_INPUT_B64 |
| `start` | 启动知到 App 并截图 | 之后需由 Agent 导航到目标课程“问答” |
| `wait -Pattern <regex> [-TimeoutSec 30]` | 等窗口焦点出现指定 Activity | 用于等待验证码消失或页面切换 |
| `back` | 发送系统返回键 | **输入面板打开时不要用**；用 `tap` 点收起键盘箭头 |
| `home` | 回到安卓桌面 | 导航辅助 |
| `answer -Text "..."` | **假设已在某道未回答的题目详情页**：点“我来回答”→输入→收键盘→发布回答；检查焦点 | 成功：`STATUS=submitted`；验证码：`STATUS=captcha` + 截图；其他：`STATUS=unexpected` |
| `post -Text "..."` | **假设已在课程问答列表页**：点蓝色提问按钮→输入→收键盘→立即发布；检查焦点 | `STATUS=submitted/captcha/unexpected` |
| `post-batch -QuestionFile <path> [-Start 1] [-Count 0] [-DelaySec 3.0]` | 逐条发布文件中的问题 | 一行一题，文件 UTF-8；遇到验证码会停止并给出续跑位置 |

额外开关：

- `-DryRun`：`answer` / `post` / `post-batch` / `prepare` / `restore` 只打印计划和当前页面信息，不执行修改操作（批处理会列出将要发的题目）；
- `-QuestionFile` 也支持绝对路径；文件里空行和以 `#` 开头的行会被忽略；
- `post-batch` 会在开始前检查每行是否以 `？` 或 `?` 结尾；不满足会直接报错，不操作手机；
- `-AdbPath`、`-Serial` 适用于所有命令；
- 坐标参数 `-X -Y -X2 -Y2` 是**当前手机实际像素**，不是截图预览像素。

## 3. 返回格式与退出码

`answer` / `post` 的成功或中间状态使用固定的几行输出，方便 Agent 解析：

```text
STATUS=submitted
FOCUS=mCurrentFocus=Window{... com.able.wisdomtree...CourseWenCreditDaH5Activity}
```

```text
STATUS=captcha
FOCUS=mCurrentFocus=Window{... CheckImgDialogActivity}
SCREENSHOT=%TEMP%\zhidao-screen-....png
```

退出码：

- `0`：成功（`STATUS=submitted`、`STATUS=ok`、`STATUS=ready` 等）；
- `2`：已出现图形验证码，当前这条内容待验证后自动提交；**不要重复调用 post/answer 同一条内容**；
- `1`：设备/输入/页面异常，查看 `ERROR=` 和截图路径。

`post-batch` 遇验证码时会额外输出：

```text
ITEM=<当前从 1 开始的行号>
CAPTCHA_PENDING_ITEM=<同上>
RESUME_START=<当前行号 + 1>
```

处理完验证后，用 `-Start <RESUME_START>` 继续，避免重复发布。

示例：

```powershell
.\scripts\zhidao-qa.cmd post-batch -QuestionFile .\q.txt -Start 1 -Count 50
# 输出了 RESUME_START=12
.\scripts\zhidao-qa.cmd shot
# 查看截图，确认题面后：
.\scripts\zhidao-qa.cmd tap -X 600 -Y 1500
.\scripts\zhidao-qa.cmd wait -Pattern CourseWenCreditDaH5Activity -TimeoutSec 60
.\scripts\zhidao-qa.cmd post-batch -QuestionFile .\q.txt -Start 12 -Count 50
```

## 4. Agent 的答题循环

CLI 负责操作界面；**读取题目、生成答案由 Agent 负责**（`shot` 给截图）。每一道：

```text
1. Agent 在问答列表点一道未答问题（tap/swipe），进入详情。
2. Agent 用 shot 查看题目，确认底部有“我来回答”。
3. Agent 生成 40–120 字答案，运行：
   .\scripts\zhidao-qa.cmd answer -Text "<答案>"
4. 若 STATUS=submitted：点左上返回（tap 约 0.074W,0.075H）回列表。
   若 STATUS=captcha：shot → 识别题面 → tap → wait → 确认 STATUS 后继续；
   不要重发这道回答。
5. 重复直到达到用户要求数量，查看“我参与的 → 我的回答”核对。
```

## 5. 发布问题的循环

两种方式：

### 方式 A：逐条 `post`

Agent 自己生成每条问题，调用 `post -Text "..."`，每次发布间隔至少约 3 秒。出现验证码的处理同上。

### 方式 B：`post-batch`（最接近“直接运行”）

把问题保存为 UTF-8 文本文件，一行一个，末尾全角问号：

```text
问题一？
问题二？
……
```

运行：

```powershell
.\scripts\zhidao-qa.cmd post-batch -QuestionFile .\questions.txt -Count 50 -DelaySec 3
```

脚本会自动循环；唯一需要 Agent 人工介入的是图形验证码（`STATUS=captcha`）。验证后按 `RESUME_START` 续跑即可。连续操作 10–14 条后通常会出现一次验证码。

## 6. 任意课程通用

脚本一点都不依赖课程名；只要手机当前打开的是知到/智慧树的“课程问答”H5（`CourseWenCreditDaH5Activity`），`answer`、`post`、`post-batch` 就能工作。

进入任意课程的问答区由 Agent 用截图/`tap`/`swipe` 完成：

```text
知到 App → 学习 → 我的课程 → 找到任意目标课程卡片 → 点该卡片的“问答”
```

`prepare` / `restore` / `shot` / `tap` / `swipe` / `type` / `wait` 等命令与课程无关，可以用于问答区里的任何操作。示例题库里的军事理论/大学语文/中共党史不是限制条件。

## 7. 状态文件

`prepare` 会把原输入法、设备序列号写入：

```text
%TEMP%\zhidao-qa-state.json
```

`restore` 会读取它；如果需要手动指定原输入法：

```powershell
.\scripts\zhidao-qa.cmd restore -ImeId "<你的原输入法ID>"
```

ADB Keyboard 不需要卸载，保留安装即可。

## 8. 已知限制

- Agent 必须能查看截图（视觉能力），因为课程题库在 WebView/H5 中，普通 UI 树通常拿不到题干文本；
- 图形验证码需要 Agent 或用户按页面提示点选，脚本只检测并停下来，不绕过验证；
- 站点的 Activity 名/弹窗文案如果大版本更新，`CourseWenCreditDaH5Activity` 和坐标比例可能需要重新校准；用 `doctor`、`status`、`shot` 诊断；
- 屏幕比例差异过大时，请以截图坐标使用 `tap` 命令，不要依赖比例坐标。
