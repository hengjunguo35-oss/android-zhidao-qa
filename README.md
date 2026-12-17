# android-zhidao-qa

一个安卓自动化工具/Agent Skill：通过 USB ADB 操作 **知到/智慧树** App 中**任意课程**的问答区。

它不局限于某几门课程。军事理论-综合版、大学语文、中共党史只是实测用过的示例课程；只要打开的是知到课程问答 H5，同样适用。

**它也不绑定特定 Agent 平台。** 本项目按 DeepSeek Harness（DSH）Skill 格式打包，DSH 只是已经适配的一种运行环境；核心是 PowerShell + ADB 脚本，不依赖 DSH 专用 API。只要 AI Agent 或操作环境能执行本机 PowerShell / ADB 命令、访问 USB 连接的安卓手机，并能查看截图（或由用户提供题目文字），就可以运行。纯云端、不能访问本机终端和 USB 设备的 Agent 无法直接使用。

## 能做什么

- 批量回答问题（例如一次回答 50 道）；
- 批量发布问题（例如一次提问 50 个）；
- 在问答区执行点击、滑动、输入、截图等通用操作；
- 自动处理输入法切换、中文输入、输入面板展开、焦点检查；
- 检测图形验证码并暂停，由能看图的 Agent 或用户点选后继续；
- 批量发问遇到验证码时给出断点位置，验证后可以续跑；
- 完全不依赖课程名称或课程 ID。

## 环境要求

- **安卓手机**（不适用于 iPhone / iOS）
- 手机已开启**开发者模式**和 **USB 调试**，并允许电脑 USB 调试
- 电脑安装 **ADB（Android Debug Bridge）**
- Windows PowerShell
- 已安装 ADB Keyboard（本项目自带 APK）
- 能执行本机命令并访问 USB 设备；读取题目/验证码需要截图视觉能力（或人工提供）

作者的实测环境见下方“实测配置”，仅作参考。

## 安装与运行

### 方式一：在 DeepSeek Harness（DSH）中作为 Skill 使用（已适配，可选）

将 `android-zhidao-qa/` 目录复制到工作区的 `.dsh/skills/` 下：

```powershell
Copy-Item -Recurse .\android-zhidao-qa "<你的工作区>\.dsh\skills\"
```

然后在 DSH 会话中加载技能 `android-zhidao-qa`。

也可以直接使用仓库根目录的 [android-zhidao-qa-skill.zip](./android-zhidao-qa-skill.zip)，解压后得到同名目录。

### 方式二：在其他 AI Agent 或普通终端中使用（不依赖 DSH）

不需要 DSH 的 Skill 加载器，直接进入仓库的 `android-zhidao-qa/` 目录，调用 `.cmd` 脚本即可：

```powershell
cd .\android-zhidao-qa
.\scripts\zhidao-qa.cmd doctor
```

Agent 读取 [SKILL.md](./android-zhidao-qa/SKILL.md) 和 [CLI 参考](./android-zhidao-qa/references/cli-reference.md) 后，可以执行同一套命令。任何能运行 PowerShell、调用 ADB、查看截图的 Agent 都可以按这套逻辑操作；本项目的脚本不依赖 DSH 运行时。

## 快速开始

```powershell
cd .\android-zhidao-qa

.\scripts\zhidao-qa.cmd doctor     # 检查设备、ADB、知到 App、输入法
.\scripts\zhidao-qa.cmd prepare    # 安装并启用 ADB Keyboard，记录原输入法
.\scripts\zhidao-qa.cmd shot       # 截图，Agent 查看当前问答页面
.\scripts\zhidao-qa.cmd answer -Text "40到120字的中文回答"
.\scripts\zhidao-qa.cmd post -Text "以问号结尾的问题？"
.\scripts\zhidao-qa.cmd restore    # 结束，恢复原输入法
```

> Windows 可能阻止直接执行未签名的 `.ps1`，请使用 `.cmd` 入口。`zhidao-qa.cmd` 会以 `-ExecutionPolicy Bypass` 调用同目录的 `zhidao-qa.ps1`。

批量发布问题：

```powershell
.\scripts\zhidao-qa.cmd post-batch -QuestionFile .\questions.txt -Count 50
```

问题文件为 UTF-8，一行一题，以问号结尾。连续操作 10–14 条左右可能遇到图形验证；脚本会停下并输出续跑位置。

## Token 消耗与费用（估算）

按 **2026-12-17** 的 DeepSeek 官方价格，使用 `deepseek-flash` 完成一次“50 条回答 + 50 条提问”的估算（详见 [Token 消耗与费用估算](./android-zhidao-qa/references/token-cost.md)）：

官方单价（人民币 / 百万 tokens，空闲 / 高峰）：输入缓存命中 **¥0.02 / ¥0.04**，输入缓存未命中 **¥1 / ¥2**，输出 **¥4 / ¥8**。

| 场景 | 累计输入 | 其中新输入 | 输出 | 空闲时段 | 高峰时段 |
|---|---:|---:|---:|---:|---:|
| 轻量批处理 | 约 2.4M | 约 0.15M | 约 25k | 约 ¥0.3 | 约 ¥0.6 |
| 常规 | 约 9M | 约 0.25M | 约 60k | 约 ¥0.7 | 约 ¥1.3 |
| 重度长会话 | 约 30M | 约 0.5M | 约 120k | 约 ¥1.6 | 约 ¥3.1 |

- 累计输入包含每轮重新发送的上下文；DeepSeek 可能自动缓存命中，实际费用主要由 Agent 循环次数、截图数量、缓存命中率和峰谷时段决定。
- Skill 自身文档：`SKILL.md` 约 5.5k tokens；全部 references 合计约 18.0k tokens（按官方“中文字符 ≈ 0.6 token”粗估）。
- `deepseek-v4-pro` 同 Token 结构的空闲价格约为 `deepseek-flash` 的 4.5–5.3 倍；但官方目前只标注 `deepseek-flash` 支持图像理解，模型直接读截图/验证码应使用 Flash。
- 以上为估算，不是官方报价；实际以 DeepSeek API 的 `usage` 和账单为准，价格可能有变。

## 常用命令

| 命令 | 说明 |
|---|---|
| `doctor` / `status` | 检查环境与当前界面 |
| `prepare` / `restore` | 安装、切换到 ADB Keyboard；恢复原输入法 |
| `shot` | 截图，供 Agent 读取画面 |
| `answer -Text "..."` | 当前在某道未回答的题目详情页时，提交回答 |
| `post -Text "..."` | 当前在问答列表页时，发布一个问题 |
| `post-batch -QuestionFile q.txt` | 批量发布问题；支持 `-Start`、`-Count`、`-DelaySec` |
| `tap` / `swipe` / `type` / `wait` | 通用界面操作 |
| `start` / `back` / `home` | 启动知到、系统返回、回到桌面 |

所有命令支持 `-Serial <设备序列号>`、`-AdbPath <adb路径>` 和若干 `-DryRun` 开关。完整说明见 [CLI 参考](./android-zhidao-qa/references/cli-reference.md)。

## 文档

- [SKILL.md](./android-zhidao-qa/SKILL.md)：Skill 的完整说明与操作流程（含平台无关说明）
- [技术实现文档](./android-zhidao-qa/references/technical-architecture.md)：架构、ADB/输入法、状态机、坐标、验证与限制
- [CLI 参考](./android-zhidao-qa/references/cli-reference.md)：命令、参数、返回值与断点续跑
- [Token 消耗与费用估算](./android-zhidao-qa/references/token-cost.md)：DeepSeek 官方价格、任务估算与省 Token 建议
- [提示词模板](./android-zhidao-qa/references/prompt-templates.md)：操作提示词、答题/出题提示词
- [示例问题库](./android-zhidao-qa/references/example-question-banks.md)：三门课程的示例题（不是范围限制）
- [排查清单](./android-zhidao-qa/references/troubleshooting.md)
- [打包后隐私检查](./android-zhidao-qa-privacy-check.md)

## 中文输入与 ADB Keyboard

`assets/ADBKeyboard.apk` 是之前使用的输入辅助软件 **ADB Keyboard（ADBKeyBoard）**：

- 包名：`com.android.adbkeyboard`
- 输入法 ID：`com.android.adbkeyboard/.AdbIME`
- 上游项目：<https://github.com/senzhk/ADBKeyBoard>
- 官方 APK：<https://github.com/senzhk/ADBKeyBoard/raw/master/ADBKeyboard.apk>

它让电脑通过 ADB 广播输入 Unicode 文本（中文通过 `ADB_INPUT_B64` + UTF-8 Base64），比 `adb shell input text` 更适合中文输入。

APK 校验值见 [ADBKeyboard.apk.sha256](./android-zhidao-qa/assets/ADBKeyboard.apk.sha256)。

## 作者实测配置（仅供参考）

- 手机：**一加 Ace 3（OnePlus Ace 3）**
- 系统：**ColorOS 16**
- 连接：**有线连接**——电脑的 **雷电 4（Thunderbolt 4）接口**，通过**雷电 4 线缆**连接到手机
- 电脑：Windows + PowerShell + ADB

> 以上仅为作者实际使用的环境，仅供参考。其他安卓手机、系统版本、分辨率、接口或普通 USB 数据线仍可使用 ADB；坐标、安装弹窗和关键比例可能需要按实际设备重新校准。雷电 4 不是本 Skill 的功能要求，只是作者使用的物理连接方式。

## 隐私

Skill 包不含：

- 真实姓名、手机号、邮箱、账号、学号或头像；
- 设备真实序列号、完整设备标识符；
- 原输入法 ID（示例已替换为占位符）；
- 真实回答/提问截图、账号页面截图、Cookie、Token 或密码。

打包后的二次扫描结果见 [android-zhidao-qa-privacy-check.md](./android-zhidao-qa-privacy-check.md)。

> 分享仓库前请注意：Git 提交元数据会包含提交者配置的姓名/邮箱（本仓库使用的是 GitHub noreply 邮箱）；如需公开，请先确认提交者信息符合你的要求。

## 使用声明

- 本 Skill 需要手机主人授权，仅用于符合课程平台规则的场景；
- 不用于绕过图形验证码、代考或访问他人账号；
- 图形验证码出现时，需要能看图的 Agent 或用户按页面提示点选；
- 课程问答页面是 WebView/H5，读取题干依赖截图，因此执行环境需要具备看图能力。
