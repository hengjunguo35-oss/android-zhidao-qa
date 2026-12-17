<#
SYNOPSIS
  Directly runnable ADB helper for the Android "zhidao" (WisdomTree) Q&A pages.

DESCRIPTION
  Works with ANY course inside the Zhidao/WisdomTree Android app; it is not tied to
  a particular course. The phone must be an authorized USB Android device with
  Developer options and USB debugging enabled. ADB Keyboard is the bundled
  Chinese-input helper (assets/ADBKeyboard.apk).

  The high-level "answer" and "post" commands automate the actual UI steps for
  the currently open page. Reading the question and deciding the answer text
  are intentionally left to the calling Agent (use the "shot" command to inspect
  a screenshot). If the app shows the graphical security check, the command
  exits with STATUS=captcha and a screenshot path; the Agent taps the right
  image using "tap", then continues. Do not re-submit the pending item.

  Coordinates are derived from the current screen size using ratios calibrated
  on a 1264x2780 device. On substantially different layouts, take a screenshot
  and use tap/swipe/type directly.

EXAMPLES
  .\zhidao-qa.cmd doctor
  .\zhidao-qa.cmd prepare
  .\zhidao-qa.cmd shot
  .\zhidao-qa.cmd answer -Text "A 40-120 character Chinese answer"
  .\zhidao-qa.cmd post -Text "A question ending with a question mark?"
  .\zhidao-qa.cmd post-batch -QuestionFile .\questions.txt
  .\zhidao-qa.cmd restore
#>

[CmdletBinding()]
param(
    [Parameter(Position = 0, Mandatory = $true)]
    [ValidateSet('doctor', 'prepare', 'restore', 'status', 'shot', 'tap', 'swipe',
                 'type', 'answer', 'post', 'post-batch', 'start', 'wait', 'home', 'back')]
    [string]$Command,

    [string]$Text,
    [string]$QuestionFile,
    [int]$X = -1,
    [int]$Y = -1,
    [int]$X2 = -1,
    [int]$Y2 = -1,
    [int]$Ms = 300,
    [int]$Start = 1,
    [int]$Count = 0,
    [double]$DelaySec = 3.0,
    [string]$Pattern = 'CourseWenCreditDaH5Activity',
    [int]$TimeoutSec = 30,
    [string]$AdbPath = 'D:\Program Files\Oppo Connect\daemon\bin\adb.exe',
    [string]$ApkPath = '',
    [string]$ImeId = '',
    [string]$Serial = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$script:Adb = $null
$script:SelectedSerial = $null
$script:SerialArgs = @()
$script:ScreenW = 0
$script:ScreenH = 0
$script:StatePath = Join-Path $env:TEMP 'zhidao-qa-state.json'
if (-not $ApkPath) {
    $ApkPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets\ADBKeyboard.apk'
}

function Resolve-Adb {
    if ($AdbPath -and (Test-Path -LiteralPath $AdbPath)) { return $AdbPath }
    $cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw 'adb not found. Install Android SDK Platform Tools or pass -AdbPath <path-to-adb.exe>.'
}

function Invoke-Adb {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    & $script:Adb @script:SerialArgs @Arguments 2>&1
}

function Resolve-Device {
    $raw = & $script:Adb devices -l 2>&1
    $lines = @($raw | ForEach-Object { "$_" })
    $online = @()
    foreach ($line in $lines) {
        if ($line -match '^(\S+)\s+device(\s|$)') { $online += $Matches[1] }
    }
    if ($Serial) {
        if ($online -notcontains $Serial) {
            throw "Device '$Serial' is not online/authorized. adb devices -l: $($lines -join '; ')"
        }
        $script:SelectedSerial = $Serial
    }
    else {
        if ($online.Count -eq 0) {
            throw "No authorized Android device. adb devices -l: $($lines -join '; '). Enable USB debugging and allow the RSA prompt on the phone."
        }
        if ($online.Count -gt 1) {
            throw "Multiple Android devices online: $($online -join ', '). Pass -Serial <id>."
        }
        $script:SelectedSerial = $online[0]
    }
    $script:SerialArgs = @('-s', $script:SelectedSerial)
}

function Initialize-Context {
    $script:Adb = Resolve-Adb
    Resolve-Device
    $raw = (& $script:Adb @script:SerialArgs shell wm size 2>&1) -join "`n"
    $sizeMatches = [regex]::Matches($raw, '(\d+)x(\d+)')
    if ($sizeMatches.Count -eq 0) { throw "Could not read screen size: $raw" }
    $m = $sizeMatches[$sizeMatches.Count - 1]
    $script:ScreenW = [int]$m.Groups[1].Value
    $script:ScreenH = [int]$m.Groups[2].Value
}

function Get-Focus {
    $raw = & $script:Adb @script:SerialArgs shell 'dumpsys window | grep mCurrentFocus' 2>&1
    return (($raw | ForEach-Object { "$_" }) -join ' ').Trim()
}

function Get-Ime {
    $raw = & $script:Adb @script:SerialArgs shell 'settings get secure default_input_method' 2>&1
    return (($raw | ForEach-Object { "$_" }) -join ' ').Trim()
}

function Test-AppFocus {
    $focus = Get-Focus
    return ($focus -match 'CourseWenCreditDaH5Activity')
}

function Wait-Focus {
    param([string]$TargetPattern, [int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        $focus = Get-Focus
        if ($focus -match $TargetPattern) { return $focus }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    return $null
}

function Save-Screen {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $path = Join-Path $env:TEMP "zhidao-screen-$stamp.png"
    & $script:Adb @script:SerialArgs shell 'screencap -p /sdcard/_zhidao_screen.png' 2>$null | Out-Null
    & $script:Adb @script:SerialArgs pull /sdcard/_zhidao_screen.png $path 2>$null | Out-Null
    return $path
}

function Tap-Fraction {
    param([double]$Fx, [double]$Fy)
    $px = [int][math]::Round($script:ScreenW * $Fx)
    $py = [int][math]::Round($script:ScreenH * $Fy)
    & $script:Adb @script:SerialArgs shell input tap $px $py 2>$null | Out-Null
}

function Send-AdbText {
    param([string]$Content)
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Content))
    & $script:Adb @script:SerialArgs shell am broadcast -a ADB_INPUT_B64 --es msg $b64 2>$null | Out-Null
}

function Fail-WithScreenshot {
    param([string]$Message)
    $shot = ''
    try { $shot = Save-Screen } catch { }
    if ($shot) { $Message = "$Message Screenshot: $shot" }
    throw $Message
}

function Test-ReadyForQuestion {
    if (-not (Test-AppFocus)) {
        Fail-WithScreenshot "Current focus is not the Zhidao/WisdomTree Q&A page. Focus: $(Get-Focus)"
    }
}

function Submit-AnswerText {
    param([string]$Answer)
    Test-ReadyForQuestion
    Tap-Fraction 0.498 0.971
    Start-Sleep -Milliseconds 800
    $focus = Get-Focus
    if ($focus -notmatch 'PopupWindow') {
        Fail-WithScreenshot "The answer sheet did not open. Make sure you are on a question detail page with the bottom Answer button, and this account has NOT already answered it. Focus: $focus"
    }
    Tap-Fraction 0.277 0.615
    Start-Sleep -Milliseconds 400
    Send-AdbText $Answer
    Start-Sleep -Milliseconds 450
    Tap-Fraction 0.089 0.984
    Start-Sleep -Milliseconds 450
    Tap-Fraction 0.854 0.979
    Start-Sleep -Seconds 2
    $focus = Get-Focus
    if ($focus -match 'CheckImgDialogActivity') {
        return @{ Status = 'captcha'; Focus = $focus; Screenshot = (Save-Screen) }
    }
    if ($focus -match 'CourseWenCreditDaH5Activity') {
        return @{ Status = 'submitted'; Focus = $focus }
    }
    return @{ Status = 'unexpected'; Focus = $focus; Screenshot = (Save-Screen) }
}

function Submit-PostText {
    param([string]$Question)
    Test-ReadyForQuestion
    if ($Question.Trim() -notmatch '[\uFF1F?]$') {
        throw 'A question must end with a Chinese/ASCII question mark.'
    }
    Tap-Fraction 0.902 0.822
    Start-Sleep -Milliseconds 800
    $focus = Get-Focus
    if ($focus -notmatch 'PopupWindow') {
        Fail-WithScreenshot "The question sheet did not open. Make sure you are on the course Q&A feed/list (not a question detail), then retry. Focus: $focus"
    }
    Tap-Fraction 0.277 0.615
    Start-Sleep -Milliseconds 400
    Send-AdbText $Question
    Start-Sleep -Milliseconds 450
    Tap-Fraction 0.089 0.984
    Start-Sleep -Milliseconds 450
    Tap-Fraction 0.854 0.979
    Start-Sleep -Seconds 2
    $focus = Get-Focus
    if ($focus -match 'CheckImgDialogActivity') {
        return @{ Status = 'captcha'; Focus = $focus; Screenshot = (Save-Screen) }
    }
    if ($focus -match 'CourseWenCreditDaH5Activity') {
        return @{ Status = 'submitted'; Focus = $focus }
    }
    return @{ Status = 'unexpected'; Focus = $focus; Screenshot = (Save-Screen) }
}

function Read-State {
    if (-not (Test-Path -LiteralPath $script:StatePath)) { return $null }
    try { return Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { return $null }
}

function Write-State {
    param([string]$PreviousIme)
    $obj = [ordered]@{
        previousInputMethod = $PreviousIme
        savedAt = (Get-Date).ToString('o')
        serial = $script:SelectedSerial
    }
    $obj | ConvertTo-Json | Set-Content -LiteralPath $script:StatePath -Encoding UTF8
}

function Close-OemInstallerUi {
    # OPPO/OnePlus/realme sometimes shows an app-installer update prompt after adb install.
    for ($i = 0; $i -lt 3; $i++) {
        $focus = Get-Focus
        if ($focus -notmatch 'InstallFinishActivity|PackageInstaller|com\.oplus\.appdetail') { break }
        & $script:Adb @script:SerialArgs shell input keyevent 4 2>$null | Out-Null
        Start-Sleep -Milliseconds 600
    }
}

function Write-Result {
    param($Result)
    Write-Output ("STATUS=" + $Result.Status)
    Write-Output ("FOCUS=" + $Result.Focus)
    if ($Result.Screenshot) { Write-Output ("SCREENSHOT=" + $Result.Screenshot) }
}

# ---------------------------------------------------------------------------
# Main dispatch
# ---------------------------------------------------------------------------

try {
    $script:Adb = Resolve-Adb

    switch ($Command) {
        'doctor' {
            $raw = & $script:Adb devices -l 2>&1
            $raw | ForEach-Object { Write-Output ("ADB_DEVICE_LINE=" + "$_") }
            Resolve-Device
            Initialize-Context
            $appPath = (& $script:Adb @script:SerialArgs shell 'pm path com.able.wisdomtree' 2>&1) -join ' '
            $kbdPath = (& $script:Adb @script:SerialArgs shell 'pm path com.android.adbkeyboard' 2>&1) -join ' '
            $ime = Get-Ime
            $focus = Get-Focus
            Write-Output "STATUS=ok"
            Write-Output "ADB=$($script:Adb)"
            Write-Output "SERIAL=$($script:SelectedSerial)"
            Write-Output "SCREEN=$($script:ScreenW)x$($script:ScreenH)"
            Write-Output "FOCUS=$focus"
            Write-Output "IME=$ime"
            if ($kbdPath -match 'package:') { Write-Output 'ADB_KEYBOARD=installed' } else { Write-Output 'ADB_KEYBOARD=not-installed' }
            if ($appPath -match 'package:') { Write-Output 'ZHIDAO_APP=installed' } else { Write-Output 'ZHIDAO_APP=not-installed' }
            Write-Output ("SCREENSHOT=" + (Save-Screen))
        }

        'prepare' {
            Initialize-Context
            if (-not (Test-Path -LiteralPath $ApkPath)) { throw "ADBKeyboard.apk not found: $ApkPath" }
            $current = Get-Ime
            $state = Read-State
            $previous = ''
            if ($current -notmatch 'com\.android\.adbkeyboard') {
                $previous = $current
            }
            elseif ($state -and $state.previousInputMethod -and $state.previousInputMethod -notmatch 'com\.android\.adbkeyboard') {
                $previous = $state.previousInputMethod
            }
            else {
                throw 'ADB Keyboard is already the current IME and no previous IME was recorded. Use restore -ImeId <original-ime-id>.'
            }
            if ($DryRun) {
                Write-Output "STATUS=dry-run"
                Write-Output "PREVIOUS_IME=$previous"
                Write-Output "APK=$ApkPath"
            }
            else {
                & $script:Adb @script:SerialArgs install -r $ApkPath 2>&1 | ForEach-Object { Write-Output ("INSTALL=" + "$_") }
                Start-Sleep -Seconds 2
                Close-OemInstallerUi
                & $script:Adb @script:SerialArgs shell 'ime enable com.android.adbkeyboard/.AdbIME' 2>&1 | Out-Null
                & $script:Adb @script:SerialArgs shell 'ime set com.android.adbkeyboard/.AdbIME' 2>&1 | Out-Null
                Start-Sleep -Milliseconds 500
                $newIme = Get-Ime
                if ($newIme -notmatch 'com\.android\.adbkeyboard') {
                    Fail-WithScreenshot "ADB Keyboard was not selected. Current IME: $newIme. Dismiss any installer/update popup and run prepare again."
                }
                Write-State $previous
                Write-Output 'STATUS=prepared'
                Write-Output "IME=$newIme"
                Write-Output "PREVIOUS_IME=$previous"
                Write-Output "STATE=$($script:StatePath)"
            }
        }

        'restore' {
            Initialize-Context
            $state = Read-State
            $target = $ImeId
            if (-not $target) {
                if ($state -and $state.previousInputMethod) { $target = $state.previousInputMethod }
            }
            if (-not $target) { throw 'No original IME recorded. Pass -ImeId "<input-method-id>".' }
            if ($DryRun) {
                Write-Output 'STATUS=dry-run'
                Write-Output "RESTORE_IME=$target"
            }
            else {
                & $script:Adb @script:SerialArgs shell "ime set $target" 2>&1 | Out-Null
                Start-Sleep -Milliseconds 400
                $now = Get-Ime
                if ($now -eq $target) { Write-Output 'STATUS=restored' }
                else {
                    Write-Output 'STATUS=restore-unverified'
                    Write-Output "TARGET_IME=$target"
                }
                Write-Output "IME=$now"
                Write-Output 'ADB_KEYBOARD_INSTALLED=kept'
                if ($now -ne $target) { exit 1 }
            }
        }

        'status' {
            Initialize-Context
            Write-Output 'STATUS=ok'
            Write-Output "SERIAL=$($script:SelectedSerial)"
            Write-Output "SCREEN=$($script:ScreenW)x$($script:ScreenH)"
            Write-Output "FOCUS=$(Get-Focus)"
            Write-Output "IME=$(Get-Ime)"
            Write-Output ("SCREENSHOT=" + (Save-Screen))
        }

        'shot' {
            Initialize-Context
            Write-Output ("SCREENSHOT=" + (Save-Screen))
        }

        'start' {
            Initialize-Context
            & $script:Adb @script:SerialArgs shell am start -n com.able.wisdomtree/.jpush.OutLineActivity 2>&1 | ForEach-Object { Write-Output ("START=" + "$_") }
            Start-Sleep -Seconds 2
            Write-Output ("FOCUS=" + (Get-Focus))
            Write-Output ("SCREENSHOT=" + (Save-Screen))
        }

        'tap' {
            Initialize-Context
            if ($X -lt 0 -or $Y -lt 0) { throw 'tap requires -X and -Y (pixels).' }
            & $script:Adb @script:SerialArgs shell input tap $X $Y 2>$null | Out-Null
            Start-Sleep -Milliseconds 300
            Write-Output 'STATUS=ok'
            Write-Output "TAP=$X,$Y"
            Write-Output "FOCUS=$(Get-Focus)"
        }

        'swipe' {
            Initialize-Context
            if ($X -lt 0 -or $Y -lt 0 -or $X2 -lt 0 -or $Y2 -lt 0) { throw 'swipe requires -X -Y -X2 -Y2 (pixels).' }
            & $script:Adb @script:SerialArgs shell input swipe $X $Y $X2 $Y2 $Ms 2>$null | Out-Null
            Start-Sleep -Milliseconds 500
            Write-Output 'STATUS=ok'
            Write-Output "SWIPE=$X,$Y->$X2,$Y2"
        }

        'type' {
            Initialize-Context
            if (-not $Text) { throw 'type requires -Text.' }
            Send-AdbText $Text
            Write-Output 'STATUS=sent'
            Write-Output "CHARS=$($Text.Length)"
        }

        'home' {
            Initialize-Context
            & $script:Adb @script:SerialArgs shell input keyevent 3 2>$null | Out-Null
            Write-Output 'STATUS=ok'
        }

        'back' {
            Initialize-Context
            & $script:Adb @script:SerialArgs shell input keyevent 4 2>$null | Out-Null
            Start-Sleep -Milliseconds 500
            Write-Output 'STATUS=ok'
            Write-Output "FOCUS=$(Get-Focus)"
        }

        'wait' {
            Initialize-Context
            $focus = Wait-Focus -TargetPattern $Pattern -Seconds $TimeoutSec
            if ($focus) {
                Write-Output 'STATUS=matched'
                Write-Output "FOCUS=$focus"
            }
            else {
                Write-Output 'STATUS=timeout'
                Write-Output "FOCUS=$(Get-Focus)"
                exit 1
            }
        }

        'answer' {
            Initialize-Context
            if (-not $Text) { throw 'answer requires -Text "the answer".' }
            if ($DryRun) {
                Write-Output 'STATUS=dry-run'
                Write-Output "FOCUS=$(Get-Focus)"
                Write-Output "ANSWER_CHARS=$($Text.Length)"
                break
            }
            $result = Submit-AnswerText $Text
            Write-Result $result
            if ($result.Status -eq 'captcha') { exit 2 }
            if ($result.Status -ne 'submitted') { exit 1 }
        }

        'post' {
            Initialize-Context
            if (-not $Text) { throw 'post requires -Text "the question".' }
            if ($DryRun) {
                Write-Output 'STATUS=dry-run'
                Write-Output "FOCUS=$(Get-Focus)"
                Write-Output "QUESTION_CHARS=$($Text.Length)"
                break
            }
            $result = Submit-PostText $Text
            Write-Result $result
            if ($result.Status -eq 'captcha') { exit 2 }
            if ($result.Status -ne 'submitted') { exit 1 }
        }

        'post-batch' {
            Initialize-Context
            if (-not $QuestionFile) { throw 'post-batch requires -QuestionFile <path>.' }
            if (-not (Test-Path -LiteralPath $QuestionFile)) { throw "Question file not found: $QuestionFile" }
            $all = @(Get-Content -LiteralPath $QuestionFile -Encoding UTF8 |
                ForEach-Object { $_.Trim() } |
                Where-Object { $_ -and -not $_.StartsWith('#') })
            if ($all.Count -eq 0) { throw 'Question file has no non-empty lines.' }
            for ($n = 0; $n -lt $all.Count; $n++) {
                if ($all[$n] -notmatch '[\uFF1F?]$') { throw "Line $($n + 1) does not end with a question mark: $($all[$n])" }
            }
            if ($Start -lt 1) { $Start = 1 }
            $end = $all.Count
            if ($Count -gt 0) { $end = [math]::Min($all.Count, $Start + $Count - 1) }
            Write-Output "TOTAL=$($all.Count)"
            Write-Output "RANGE=$Start-$end"
            if ($DryRun) {
                for ($i = $Start; $i -le $end; $i++) { Write-Output ("DRY_ITEM=$i " + $all[$i - 1]) }
                break
            }
            for ($i = $Start; $i -le $end; $i++) {
                $q = $all[$i - 1]
                $result = Submit-PostText $q
                if ($result.Status -eq 'captcha') {
                    Write-Output "ITEM=$i"
                    Write-Result $result
                    Write-Output "CAPTCHA_PENDING_ITEM=$i"
                    Write-Output "RESUME_START=$($i + 1)"
                    Write-Output 'NEXT=Use shot, identify the requested character, tap it, wait for CourseWenCreditDaH5Activity, then rerun post-batch with -Start RESUME_START. Do NOT resubmit this item.'
                    exit 2
                }
                if ($result.Status -ne 'submitted') {
                    Write-Output "ITEM=$i"
                    Write-Result $result
                    Write-Output "FAILED_ITEM=$i"
                    exit 1
                }
                Write-Output "POSTED_ITEM=$i"
                Write-Output ("POSTED_TEXT=" + $q)
                Start-Sleep -Milliseconds ([int]($DelaySec * 1000))
            }
            Write-Output 'STATUS=done'
        }

        default {
            throw "Unknown command: $Command"
        }
    }
}
catch {
    Write-Output 'STATUS=error'
    Write-Output ("ERROR=" + $_.Exception.Message)
    exit 1
}
