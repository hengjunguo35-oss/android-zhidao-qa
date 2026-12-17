# 排查清单

## A. 手机与 ADB

| 现象 | 原因 / 处理 |
|---|---|
| `adb devices` 列表为空 | USB 线只能充电、USB 调试未开、驱动未安装。换数据线；确认“开发者选项 → USB 调试”已开；解锁手机后重插。 |
| 显示 `unauthorized` | 手机上尚未允许。解锁手机，在“允许 USB 调试吗？”里勾“始终允许”并点允许；必要时执行 `adb kill-server` 后重启。 |
| 显示 `offline` | 重插数据线或 `adb reconnect`；仍不行则在开发者选项里关闭再打开 USB 调试。 |
| 多台设备 | `adb devices -l` 确认型号/序列号；给 adb 加 `-s <序列号>`，不要对错误设备执行。 |
| 找不到 `adb` | 用 Android SDK 的 platform-tools；本机可用 `D:\Program Files\Oppo Connect\daemon\bin\adb.exe`（OPPO 互联自带）。 |
| 手机锁屏后操作无效 | 先 `adb shell input keyevent 82` 或唤醒屏幕，解开锁屏。 |
| 运行 `zhidao-qa.ps1` 提示“未对文件进行数字签名”/无法加载脚本 | 这是 PowerShell 执行策略拦截。直接使用 `scripts\zhidao-qa.cmd`（内部自动 `-ExecutionPolicy Bypass`），或显式执行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\zhidao-qa.ps1 <命令>`。 |

### 快速自检

```powershell
$adb = "D:\Program Files\Oppo Connect\daemon\bin\adb.exe"
& $adb devices -l
& $adb shell wm size
& $adb shell "dumpsys window | grep mCurrentFocus"
& $adb shell "settings get secure default_input_method"
```

## B. ADB Keyboard / 中文输入

| 现象 | 处理 |
|---|---|
| 安装后 `ime enable` 报 `Unknown input method` | 等 1–2 秒再试。检查包：`adb shell pm list packages | findstr adbkeyboard`。OPPO 应用安装器若弹出“检测到新版本 → 下载并更新”，点取消/按 Back，再启用。 |
| 输入框没反应 | 确认已执行 `ime set com.android.adbkeyboard/.AdbIME`，并且点过输入框使其聚焦。输入框获得焦点后，底部应出现 `ADB Keyboard {ON}` 窄条。 |
| 中文变成乱码 | 不要用 `adb shell input text 中文`；用 `ADB_INPUT_B64` + UTF-8 Base64。 |
| 文字输入一半 | 可发送 `adb shell am broadcast -a ADB_CLEAR_TEXT` 清空当前输入框（先确认输入框已聚焦）。 |
| 键盘不收起来 | 点窄条左下向下箭头（本机约 `(112, 2735)`），而不是系统 Back。 |
| 用户不想卸载输入法 | 仅切回原输入法，保留安装。先用 `adb shell "settings get secure default_input_method"` 记录原输入法 ID，结束时切回该 ID。 |

## C. 页面与坐标

| 现象 | 处理 |
|---|---|
| 进问答后弹出“欢迎来到问答版块！” | 点“下次再说”（本机约 `(286, 2011)`），不要点“去看看”。 |
| 出现“检测到VPN环境，请调整网络”小胶囊 | 只是 toast，不阻塞操作；用户说忽略就忽略。 |
| 点标题后底部没有“我来回答” | 本账号已经回答过该题，或这是本账号自己发布的提问。返回换一题，不要硬点。 |
| 输入了文字但找不到发布按钮 | 键盘挡住或按钮在键盘下。点 ADB Keyboard 的向下箭头收起键盘，再点右下发布按钮。 |
| 按系统 Back 后整个面板消失 | 不要按 Back；返回上一页重来。面板消失后不要继续按旧坐标点，否则容易误触。 |
| 误跳到浏览器、电池设置或其他 Activity | 先回到知到 App；如需重开，可 `adb shell am start -n com.able.wisdomtree/.jpush.OutLineActivity` 或 `adb shell monkey -p com.able.wisdomtree -c android.intent.category.LAUNCHER 1`。重新进课程问答，确认坐标后再继续。 |
| 点击坐标失效 | 屏幕分辨率/DPI、弹窗、滚动位置变化。用 `adb shell wm size` 和最新截图重新定位，不能死记坐标。 |
| 问答列表数字一直是“0 回答” | 列表数据缓存；以“我参与的 → 我的回答”为准。 |
| 我的提问太多、滚动找不到 | “我参与的 → 我的提问”按发布时间倒序；顶部就是最新的。也可以直接使用课程问答列表核对。 |

## D. 安全验证（图形验证码）

1. 焦点变成 `CheckImgDialogActivity` 时，不要把它当作发布失败。
2. 截图并读题面。按题面找目标图形并点一次。
3. 点正确后焦点会回到 `CourseWenCreditDaH5Activity`，待发布的回答/提问会自动提交；不要重新输入或重复点发布。
4. 点错或超时后，同一弹窗会换成新题面；重新截图按新题面点。
5. 如果 3 次都仍未通过，先截图给用户，请用户在手机上完成验证，再继续；不要持续乱点。

## E. 任务完成后的核对

- `我参与的 → 我的回答`：确认 N 条本次回答，时间正确；
- `我参与的 → 我的提问`：确认 N 条本次问题，全部以“？”结尾；
- 回复用户数量，不夸大为“已提交到课程成绩”或“老师已收到”；
- 保留 ADB Keyboard 已安装状态，但把默认输入法切回原来的；
- 不要把手机留在输入面板、验证码、浏览器、系统设置或锁屏状态。

## F. 危险操作边界

- 不点“卸载/删除/清空数据/恢复出厂/退出登录”等按钮；
- 不修改系统设置中与任务无关的选项；
- 不回答、不发布与课程无关的敏感或违法内容；
- 不确定某个图标是什么时，先截图判断，不盲点；真实手机上乱点可能产生真实后果。
