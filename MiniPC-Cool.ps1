<#
  미니PC 발열관리 v1.3 - Firebat F1 (Ryzen 5 7640HS / Ryzen 7 H 255) 와 그 밖의 AMD·인텔 CPU
  MIT License (LICENSE.txt). 제조사 공식 프로그램이 아니며, 사용에 따른 책임은 사용자에게 있다.

  미니PC 발열을 줄이는 윈도우 전원 설정을 버튼 하나로 적용한다. 방법은 두 가지.
  - 부스트 끄기 (99%)  : 부스트를 끄고 최대 프로세서 상태 99% → 기본 클럭 근처까지만
  - 최대 클럭 제한     : 최대 프로세서 주파수(MHz)만 낮춘다. 값은 직접 정할 수 있다
  윈도우 전원 계획만 바꾼다(드라이버·외부 프로그램 없음). '원래대로'로 언제든 되돌린다.
  전력 제한(W)은 바이오스에서 거는 게 확실해서 방법 안내와 '바이오스로 재부팅' 버튼만 둔다.

  사용: 같은 폴더의 '발열관리 실행.bat' 더블클릭
  명령줄(관리자 PowerShell): -RunAction boostoff | quiet | base(=balance) | game | clock -Clock <MHz> | restore | status | check
  (status = 지금 상태 보기, check = 12초 동안 부하를 걸고 실제 클럭 재기. 이 둘은 관리자가 아니어도 된다)
  시험: -DryRun 을 붙이면 실제로 바꾸지 않고 실행할 명령만 출력한다
#>
param(
    [switch]$DryRun,
    [ValidateSet('', 'boostoff', 'recommend', 'quiet', 'base', 'balance', 'game', 'clock', 'restore', 'status', 'check')]
    [string]$RunAction = '',
    [int]$Clock = 0,            # -RunAction clock 일 때 최대 클럭(MHz)
    [switch]$Elevated,          # 내부용: 관리자 권한으로 다시 띄운 창임을 표시
    [string]$UserDesktop = '',  # 내부용: 처음 실행한 사용자의 바탕화면 경로
    [string]$Snapshot = '',     # 시험용: 화면을 그림 파일로 저장하고 끝낸다
    [string]$FakeCpu = '',      # 시험용: 다른 PC에서 화면을 미리 볼 때 CPU 이름을 대신 넣는다
    [int]$FakeMHz = -1          # 시험용: -FakeCpu 와 함께, 윈도우가 알려 주는 기본 클럭(MHz)을 대신 넣는다
)

$ErrorActionPreference = 'Stop'
# 숫자 표기를 윈도우 언어·지역 설정과 상관없이 같게 한다(4,600 MHz, 4.3GHz)
try { [System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture } catch { }
$ScriptPath = $MyInvocation.MyCommand.Path
$AppDir = Split-Path -Parent $ScriptPath
$AppName = '미니PC 발열관리'   # 전원 계획·바로가기 이름에도 쓰므로 버전은 넣지 않는다
$AppVersion = 'v1.3'
$Disclaimer = '제조사 공식 프로그램이 아니에요. 있는 그대로 제공되며, 사용에 따른 책임은 사용자에게 있어요.'
$ReleaseUrl = 'https://github.com/sellingpp/minipc-cool/releases/latest'   # '새 버전 확인'이 여는 주소

# 관리자 권한으로 도는 프로그램이라 윈도우에 들어 있는 실행 파일은 경로째로 부른다
$SysDir = Join-Path $env:SystemRoot 'System32'
$PowerCfgExe = Join-Path $SysDir 'powercfg.exe'
$ShutdownExe = Join-Path $SysDir 'shutdown.exe'
$NotepadExe = Join-Path $SysDir 'notepad.exe'
$ExplorerExe = Join-Path $env:SystemRoot 'explorer.exe'
$PsExe = Join-Path $SysDir 'WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $PsExe)) { $PsExe = Join-Path $PSHOME 'powershell.exe' }
$ShowSignalName = 'Local\MiniPCCool_Show'   # 창이 켜져 있다는 표시이자, 다시 실행했을 때 그 창을 앞으로 부르는 신호

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 프로그램 창이 켜져 있거나 막 켜지는 중인지
function Test-WindowOpen {
    $h = $null
    try {
        if (-not [System.Threading.EventWaitHandle]::TryOpenExisting($ShowSignalName, [ref]$h)) { return $false }
        $h.Dispose()
    } catch { }   # 관리자 창이 만든 표시라 열 권한이 없어서 실패한 것이면, 있다는 뜻이다
    return $true
}

# ---------- 관리자 권한으로 다시 실행 ----------
if ($RunAction) {
    if (-not (Test-Admin) -and -not $DryRun -and $RunAction -ne 'status' -and $RunAction -ne 'check') {
        # 명령줄에서는 숨은 창으로 넘기지 않는다(결과가 안 보이게 되므로)
        Write-Host '전원 설정을 바꾸려면 관리자 PowerShell에서 실행해 주세요. (-DryRun 을 붙이면 바꾸지 않고 명령만 볼 수 있어요)'
        exit 1
    }
} elseif (-not $DryRun -and -not $Snapshot -and (-not $Elevated -or -not (Test-Admin))) {
    # 창으로 쓸 때는 늘 숨은 콘솔에서 새로 띄운다(관리자가 아니면 권한을 받아서).
    # 그래야 프로그램을 켜 둔 동안 검은 창이나 터미널 창이 작업 표시줄에 남지 않는다.
    # 안내 창을 띄운 경우도 종료 코드는 0 으로 둔다('발열관리 실행.bat'은 1 일 때만 '실행이 막혔다'고 알린다).
    Add-Type -AssemblyName System.Windows.Forms
    $isAdmin = Test-Admin
    if ($Elevated) {
        # 관리자 권한으로 다시 띄웠는데도 관리자가 아니면 계속 되풀이하지 않고 멈춘다
        [void][System.Windows.Forms.MessageBox]::Show("관리자 권한을 얻지 못했어요.`n관리자 계정으로 로그인한 뒤 다시 실행해 주세요.", $AppName)
        exit 0
    }
    # 네트워크 위치(공유 폴더, 네트워크 드라이브)에 있으면 관리자 권한 쪽에서 파일을 찾지 못할 수 있다
    $onNetwork = $false
    if (-not $isAdmin) {
        try {
            $root = [System.IO.Path]::GetPathRoot($ScriptPath)
            if ($root -and $root.StartsWith('\\')) { $onNetwork = $true }
            elseif ($root) { $onNetwork = ((New-Object System.IO.DriveInfo($root)).DriveType -eq [System.IO.DriveType]::Network) }
        } catch { }
    }
    if ($onNetwork) {
        [void][System.Windows.Forms.MessageBox]::Show("네트워크 위치에서는 실행할 수 없어요.`n폴더를 이 PC(바탕화면 등)로 복사한 뒤 다시 실행해 주세요.", $AppName)
        exit 0
    }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$ScriptPath`"", '-Elevated')
    # 바로가기는 처음 실행한 사용자의 바탕화면에 만들어야 하므로 그 경로를 넘긴다
    $desk = ''
    try { $desk = ([Environment]::GetFolderPath('Desktop')).TrimEnd('\') } catch { }
    if ($desk -and $desk -notmatch '"') { $argList += @('-UserDesktop', "`"$desk`"") }
    $start = @{ FilePath = $PsExe; ArgumentList = $argList; WindowStyle = 'Hidden' }
    if (-not $isAdmin) { $start.Verb = 'RunAs' }
    try {
        $child = Start-Process @start -PassThru
    } catch {
        $why = if ($isAdmin) { "프로그램 창을 띄우지 못했어요.`n$($_.Exception.Message)" } else { '관리자 권한을 허용해야 전원 설정을 바꿀 수 있어요.' }
        [void][System.Windows.Forms.MessageBox]::Show($why, $AppName)
        exit 0
    }
    # 로그인한 사용자에게만 보이는 드라이브(구글 드라이브의 가상 드라이브, subst 로 만든 드라이브 등)에서 열면, 관리자 권한으로 새로
    # 띄운 쪽은 파일을 못 찾고 아무 말 없이 끝난다. 그때만 나오는 종료 코드를 보고 알려 준다. 창이 켜지기 시작하면 바로 물러난다.
    $lost = $false
    try {
        for ($i = 0; $i -lt 300 -and -not (Test-WindowOpen); $i++) {   # 다른 일로 바쁜 PC에서는 새로 띄운 쪽이 늦게 끝날 수 있어 30초까지 본다
            if ($child.WaitForExit(100)) { $lost = ($child.ExitCode -eq -196608); break }
        }
    } catch { }
    if ($lost) {
        [void][System.Windows.Forms.MessageBox]::Show("관리자 권한으로는 이 폴더를 열 수 없어서 창을 띄우지 못했어요.`n(구글 드라이브처럼 로그인한 사용자에게만 보이는 드라이브면 이럴 수 있어요.)`n`n폴더를 이 PC(바탕화면 등)로 복사한 뒤 다시 실행해 주세요.", $AppName)
    }
    exit 0
}

# ---------- 상수 ----------
$GUID_MINE     = 'f1c0011e-7640-4255-a1c3-0d1ce0c0ffee'   # 이 프로그램이 만드는 전원 계획
$GUID_BALANCED = '381b4222-f694-41f0-9685-ff5bb260df2e'   # 윈도우 기본 '균형 조정'
$SUB_PROCESSOR = '54533251-82be-4824-96c1-47b60b740d00'   # 프로세서 전원 관리
$S_BOOST       = 'be337238-0d82-4146-a960-4f3749d470c7'   # 프로세서 성능 강화 모드(숨김 항목)
$S_MAXSTATE    = 'bc5038f7-23e0-4960-96da-33abaf5935ec'   # 최대 프로세서 상태(%)
$S_MAXFREQ     = '75b0ae3f-bce0-45a7-8c89-c9611c25e100'   # 최대 프로세서 주파수(MHz, 숨김 항목)
$S_MINSTATE    = '893dee8e-2bef-41e0-89c6-b55d0929964c'   # 최소 프로세서 상태(%)
# 코어 종류가 여럿인 CPU(성능·효율 코어)에는 같은 항목이 코어 등급별로 따로 있다(등급 1, 2)
$S_MAXSTATE_MORE = @('bc5038f7-23e0-4960-96da-33abaf5935ed', 'bc5038f7-23e0-4960-96da-33abaf5935ee')
$S_MAXFREQ_MORE  = @('75b0ae3f-bce0-45a7-8c89-c9611c25e101', '75b0ae3f-bce0-45a7-8c89-c9611c25e102')
$S_MINSTATE_MORE = @('893dee8e-2bef-41e0-89c6-b55d0929964d', '893dee8e-2bef-41e0-89c6-b55d0929964e')
# 윈도우 설정의 '전원 모드'(최고의 성능 / 균형 / 최고의 전력 효율). 전원 계획 위에 덧씌워진다.
$POWER_REG       = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
$POWER_DEFAULTS  = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Power\PowerSettings'   # 항목별 기본값
$SUB_NONE        = 'fea3413e-7e05-4911-9a71-700331f1c294'
$S_PERSONALITY   = '245d8541-3943-4422-b025-13a784f679b7'   # 전원 계획의 종류(0 절전, 1 고성능, 2 균형 조정 계열)
# 프로세서 항목에는 '상황별 값'이 따로 있을 수 있다(게임 모드, 앱을 켜는 순간, 뒤에서 도는 작업 등). 그 상황이 되면 윈도우가
# 보통 값 대신 그 값을 쓴다. 노트북형으로 등록된 PC에는 '게임 모드에서는 최대 주파수 제한 없음'이 들어 있는 CPU가 많아서
# (라이젠 7040·200 시리즈 등), 보통 값만 낮추면 정작 게임할 때 제한이 풀릴 수 있다. 그래서 상황별 값도 같이 맞춘다.
$PROFILE_GAME    = 'd4140c81-ebba-4e60-8561-6918290359cd'   # 게임 모드
# 상황별 기본값은 전원 계획의 종류에 따라 윈도우의 기본 계획 셋 가운데 하나에 적혀 있다
$PLAN_OF_KIND    = @{ 0 = 'a1841308-3541-4fab-bc81-f71556f20b4a'; 1 = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; 2 = $GUID_BALANCED }
$BOOST_OFF = 0   # 사용 안 함
$BOOST_ON  = 1   # 사용 - 부스트를 쓰되 윈도우가 정한 상한(최대 주파수)을 지키는 방식
$GuidRx = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
# 되돌릴 때 쓸 '이전 전원 계획'을 기억해 두는 곳(관리자만 쓸 수 있는 레지스트리)
$StateKey = 'HKLM:\SOFTWARE\MiniPCCool'
# 예전 버전(v1.0)이 기억해 두던 파일. 읽기만 하고, 되돌릴 때 치운다
$LegacyStateDir  = Join-Path $env:ProgramData 'MiniPCCool'
$LegacyStateFile = Join-Path $LegacyStateDir 'previous-scheme.txt'

$BoostNames = @{
    0 = '사용 안 함'; 1 = '사용'; 2 = '적극적(윈도우 기본)'; 3 = '효율적으로 활성화됨'
    4 = '적극적으로 효율화됨'; 5 = '보장될 때 적극적'; 6 = '보장될 때 적극적으로 효율화됨'
}
$script:Log = New-Object System.Collections.Generic.List[string]
$script:LastSetError = ''
$script:NewPlan = $false     # 방금 적용할 때 전원 계획을 새로 만들었는지
$script:GameTried = $false   # 상황별 값을 바꾸는 명령을 실제로 불러 봤는지

# ---------- powercfg ----------
function Invoke-PowerCfg {
    param([string[]]$A, [switch]$Change)
    if ($Change) { $script:Log.Add('powercfg ' + ($A -join ' ')) }
    if ($Change -and $DryRun) { return @() }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & $PowerCfgExe @A 2>&1 } finally { $ErrorActionPreference = $old }
    if ($LASTEXITCODE -ne 0) { throw ("powercfg {0} 실패: {1}" -f ($A -join ' '), (($out | ForEach-Object { "$_" }) -join ' ')) }
    return $out
}

function Get-ActiveSchemeGuid {
    $o = (Invoke-PowerCfg @('/getactivescheme')) -join ' '
    if ($o -match "($GuidRx)") { return $Matches[1].ToLower() }
    throw '지금 쓰는 전원 계획을 알아내지 못했어요.'
}

function Get-SchemeList {
    $list = @()
    foreach ($line in (Invoke-PowerCfg @('/list'))) {
        # 계획이 있는지는 GUID만으로 판단한다. 이름(괄호 안)은 화면 표시용이라 못 읽어도 된다.
        if ("$line" -match "($GuidRx)") {
            $g = $Matches[1].ToLower()
            $n = ''
            if ("$line" -match "$GuidRx\s*\((.*)\)") { $n = $Matches[1].Trim() }
            $list += [pscustomobject]@{ Guid = $g; Name = $n }
        }
    }
    return $list
}

function Test-Scheme([string]$g) { return [bool](Get-SchemeList | Where-Object { $_.Guid -eq $g }) }

# /qh 출력의 마지막 두 0x 값이 현재 AC(전원 연결)·DC(배터리) 값이다. 언어와 상관없이 읽힌다.
# 이 PC에 없는 항목이면 $null.
function Get-SettingValue([string]$scheme, [string]$setting, [string]$sub = $SUB_PROCESSOR) {
    try { $o = (Invoke-PowerCfg @('/qh', $scheme, $sub, $setting)) -join "`n" } catch { return $null }
    $hex = @([regex]::Matches($o, '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
    if ($hex.Count -lt 2) { return $null }
    return [pscustomobject]@{ AC = $hex[$hex.Count - 2]; DC = $hex[$hex.Count - 1] }
}

# 전원 계획 하나의 프로세서 설정(전원 연결 때 값)
function Get-PlanState([string]$guid, $schemes) {
    $b = Get-SettingValue $guid $S_BOOST
    $m = Get-SettingValue $guid $S_MAXSTATE
    $f = Get-SettingValue $guid $S_MAXFREQ
    return [pscustomobject]@{
        Guid = $guid; Name = ($schemes | Where-Object { $_.Guid -eq $guid } | Select-Object -First 1).Name
        IsMine = ($guid -eq $GUID_MINE)
        HasMine = [bool]($schemes | Where-Object { $_.Guid -eq $GUID_MINE })   # 이 프로그램의 계획이 (쓰이지 않더라도) 남아 있는지
        Boost = $(if ($b) { [int]$b.AC } else { -1 })
        MaxState = $(if ($m) { [int]$m.AC } else { -1 })
        MaxFreq = $(if ($f -and $f.AC -le 100000) { [int]$f.AC } else { 0 })
    }
}

function Get-CurrentState { return (Get-PlanState (Get-ActiveSchemeGuid) (Get-SchemeList)) }

# 지금 쓰는 전원 계획과 전원 모드를 레지스트리에서 바로 읽는다(powercfg 를 띄우지 않아서 1초마다 봐도 부담이 없다)
function Get-PowerRegValue([string]$name) {
    try { return "$([Microsoft.Win32.Registry]::GetValue($POWER_REG, $name, ''))".ToLower() } catch { return '' }
}
function Get-PlanStamp {
    $plan = Get-PowerRegValue 'ActivePowerScheme'
    $t = $plan + '|' + (Get-PowerRegValue 'ActiveOverlayAcPowerScheme')
    if ($plan -eq $GUID_MINE) {
        # 우리 계획을 쓰는 중이면 그 안의 값도 본다(제어판이나 다른 프로그램이 계획은 두고 값만 바꿀 수도 있어서)
        foreach ($s in $S_MAXFREQ, $S_MAXSTATE, $S_BOOST) {
            try { $t += '|' + [Microsoft.Win32.Registry]::GetValue("$POWER_REG\$GUID_MINE\$SUB_PROCESSOR\$s", 'ACSettingIndex', '') } catch { $t += '|' }
        }
    }
    return $t
}

# 전원 모드 이름. 알 수 없으면 빈 글자.
function Get-PowerModeName {
    switch (Get-PowerRegValue 'ActiveOverlayAcPowerScheme') {
        'ded574b5-45a0-4f42-8737-46345c09c238' { return '최고의 성능' }
        '3af9b8d9-7c97-431d-ad78-34a8bfea439f' { return '더 나은 성능' }
        '961cc777-2547-4f9d-8174-7d86181b8a7a' { return '최고의 전력 효율' }
        '00000000-0000-0000-0000-000000000000' { return '균형' }
    }
    return ''
}

# 레지스트리 키 바로 아래에 있는 키 이름들. 키가 없으면 빈 목록.
function Get-RegSubKeys([string]$path) {
    $hive, $rest = $path -split '\\', 2
    $root = if ($hive -eq 'HKEY_CURRENT_USER') { [Microsoft.Win32.Registry]::CurrentUser } else { [Microsoft.Win32.Registry]::LocalMachine }
    try { $k = $root.OpenSubKey($rest); if ($k) { try { return $k.GetSubKeyNames() } finally { $k.Close() } } } catch { }
    return @()
}

# 레지스트리에 적힌 전원 설정의 기본값. 윈도우가 이 PC용으로 넣은 값(Prov…)이 있으면 그것, 없으면 원래 기본값. 둘 다 없으면 $null.
# $side: 'AC'(전원 연결) 또는 'DC'(배터리)
function Get-DefaultIndex([string]$key, [string]$side = 'AC') {
    foreach ($n in @("Prov${side}SettingIndex", "${side}SettingIndex")) {
        try { $v = [Microsoft.Win32.Registry]::GetValue($key, $n, $null); if ($null -ne $v) { return ([long]$v -band 4294967295) } } catch { }
    }
    return $null
}

# 전원 모드가 이 항목을 얼마로 덮어쓰는지(전원 연결 때 값). 덮어쓰지 않으면 $null. $overlay 를 비우면 지금 쓰는 전원 모드.
# 무엇을 얼마로 덮어쓰는지는 PC마다 다르다(CPU와 기기 종류에 따라 윈도우가 다른 값을 넣는다). 예를 들어 '최고의 전력 효율'이
# 최소 상태를 90%로 올리는 PC도 있고, 최대 주파수를 3500으로 바꾸는 PC도 있다. 그래서 모드 이름으로 짐작하지 않고 값을 읽는다.
function Get-ModeValue([string]$setting, [string]$overlay = '') {
    if (-not $overlay) { $overlay = Get-PowerRegValue 'ActiveOverlayAcPowerScheme' }
    if ($overlay -notmatch "^$GuidRx$" -or $overlay -eq '00000000-0000-0000-0000-000000000000') { return $null }
    # 사용자가 바꾼 값이 있으면 그것이 먼저다
    try { $v = [Microsoft.Win32.Registry]::GetValue("$POWER_REG\$overlay\$SUB_PROCESSOR\$setting", 'ACSettingIndex', $null); if ($null -ne $v) { return ([long]$v -band 4294967295) } } catch { }
    return (Get-DefaultIndex "$POWER_DEFAULTS\$SUB_PROCESSOR\$setting\DefaultPowerSchemeValues\$overlay")
}

# 전원 모드가 우리 전원 계획에 주는 영향.
#   Limit = 우리가 정한 제한이 달라졌으면 그것을 알리는 글(그대로면 빈 글자)
#   Cap   = 그때 전원 모드가 정하는 클럭 상한(MHz). 달라지지 않았거나 상한이 없으면 0
#   Idle  = '최소 프로세서 상태 5%'를 높게 덮어써서 쉴 때도 클럭이 안 내려가는지
function Get-ModeEffect($st) {
    $r = [pscustomobject]@{ Limit = ''; Cap = 0; Idle = $false }
    if (-not $st.IsMine) { return $r }
    $freq = Get-ModeValue $S_MAXFREQ; $max = Get-ModeValue $S_MAXSTATE; $boost = Get-ModeValue $S_BOOST; $min = Get-ModeValue $S_MINSTATE
    $real = [pscustomobject]@{
        Boost = $(if ($null -ne $boost) { $boost } else { $st.Boost })
        MaxState = $(if ($null -ne $max) { $max } else { $st.MaxState })
        MaxFreq = $(if ($null -eq $freq) { $st.MaxFreq } elseif ($freq -gt 100000) { 0 } else { $freq })
    }
    $want = Get-LimitMHz $st; $got = Get-LimitMHz $real
    $idle = ($null -ne $min -and $min -ge 50)
    if ($want -eq $got -and -not $idle) { return $r }
    # 전원 모드는 균형 조정 계열 계획에만 덧씌워진다
    $p = Get-SettingValue $GUID_MINE $S_PERSONALITY $SUB_NONE
    if ($null -ne $p -and $p.AC -ne 2) { return $r }
    $r.Idle = $idle
    if ($want -ne $got) {
        $r.Cap = [int]$got
        $what = if ($got -le 0) { '제한이 풀려 있어요' }
                elseif ($want -gt 0 -and $got -gt $want) { '{0:0.0#}GHz까지 올라가요' -f ($got / 1000) }
                else { '{0:0.0#}GHz까지만 올라가요' -f ($got / 1000) }
        $pm = Get-PowerModeName
        $r.Limit = "전원 모드$(if ($pm) { " '$pm'" }) 때문에 $what. 설정 > 시스템 > 전원에서 '균형' 권장."
    }
    return $r
}

# ---------- 상황별 값(게임 모드 등) ----------
# 제한과 관련된 항목(최대 주파수·최대 상태·부스트) 가운데 이 PC에 상황별 값이 따로 있는 것들. 없는 PC가 많다.
# 레지스트리만 읽으므로 금방 끝난다. $when 을 주면 그 상황 것만.
function Get-ProfileItems([string]$when = '') {
    $list = @()
    foreach ($s in (@($S_MAXFREQ) + $S_MAXFREQ_MORE + @($S_MAXSTATE) + $S_MAXSTATE_MORE + @($S_BOOST))) {
        foreach ($n in @(Get-RegSubKeys "$POWER_DEFAULTS\$SUB_PROCESSOR\$s")) {
            if ($n -match "^$GuidRx$" -and (-not $when -or $n -eq $when)) { $list += [pscustomobject]@{ Setting = $s; When = $n.ToLower() } }
        }
    }
    return $list
}

# 전원 계획에 들어 있는 상황별 값. 없으면 $null. AC·DC 가운데 정해지지 않은 쪽도 $null.
function Get-ProfileValue([string]$scheme, [string]$when, [string]$setting) {
    try { $o = @(Invoke-PowerCfg @('/queryprofile', $scheme, $when, $setting) | ForEach-Object { "$_" } | Where-Object { $_.Trim() }) } catch { return $null }
    if ($o.Count -lt 2) { return $null }
    # 마지막 두 줄이 AC·DC 값이다. 정해지지 않은 쪽은 숫자 대신 글자('알 수 없음')가 나온다.
    $v = @($null, $null)
    foreach ($i in 0, 1) { if ($o[$o.Count - 2 + $i] -match '0x([0-9a-fA-F]{8})\s*$') { $v[$i] = [Convert]::ToInt64($Matches[1], 16) } }
    return [pscustomobject]@{ AC = $v[0]; DC = $v[1] }
}

# 상황별 값을 우리 설정($m)에 맞춘 값. 우리 제한보다 느슨하면 제한과 같게, 이미 더 낮으면(뒤에서 도는 작업용 등) 그대로.
function Get-TightValue([string]$setting, [long]$value, $m) {
    if ($setting -eq $S_BOOST) {
        if ($value -ne $BOOST_OFF -and $m.Boost -ge 0) { return [long]$m.Boost }
    } elseif ((@($S_MAXSTATE) + $S_MAXSTATE_MORE) -contains $setting) {
        if ($m.MaxState -ge 1 -and $value -gt $m.MaxState) { return [long]$m.MaxState }
    } elseif ($m.MaxFreq -gt 0 -and ($value -le 0 -or $value -gt $m.MaxFreq)) { return [long]$m.MaxFreq }   # 0 = 제한 없음
    return $value
}

# 상황별 값을 지금 적용하는 제한에 맞춘다(우리 전원 계획 안에서만). 늘 윈도우의 기본값에서 다시 계산하므로, 제한을 높이거나
# '부스트 끄기'로 바꾸면 전에 낮춰 둔 값도 따라서 돌아온다. 명령이 안 되는 윈도우면 넘어가고, 창에서 '게임 모드'를 끄라고 알린다.
function Set-ProfileValues($m, [string]$probe) {
    $items = @(Get-ProfileItems)
    if ($items.Count -eq 0) { return }
    $kind = Get-SettingValue $probe $S_PERSONALITY $SUB_NONE
    foreach ($x in $items) {
        $now = Get-ProfileValue $probe $x.When $x.Setting
        foreach ($side in 'AC', 'DC') {
            $cur = if ($now) { $now.$side } else { $null }
            $k = if ($kind) { [int]$kind.$side } else { 2 }
            $def = $null
            if ($PLAN_OF_KIND.ContainsKey($k)) { $def = Get-DefaultIndex "$POWER_DEFAULTS\$SUB_PROCESSOR\$($x.Setting)\$($x.When)\$($PLAN_OF_KIND[$k])" $side }
            if ($null -eq $def) { $def = $cur }
            if ($null -eq $def) { continue }   # 정해진 값이 없으면 그 상황에서도 보통 값이 쓰인다
            $want = Get-TightValue $x.Setting $def $m
            if ($null -ne $cur -and $want -eq $cur) { continue }
            if (-not $DryRun) { $script:GameTried = $true }
            try { Invoke-PowerCfg -Change @("/set$($side.ToLower())profileindex", $GUID_MINE, $x.When, $x.Setting, "$want") | Out-Null }
            catch { $script:Log.Add('(게임 모드용 값 맞추기는 건너뜀)') }
        }
    }
}

# 윈도우 설정에서 '게임 모드'를 꺼 두었는지(처음에는 켜져 있다)
function Test-GameModeOff {
    try { return ([Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\GameBar', 'AutoGameModeEnabled', 1) -eq 0) } catch { return $false }
}

# 게임 모드용 값이 따로 적혀 있는 PC인지(값 없이 빈 키만 있는 PC도 있어서 값까지 본다)
function Test-HasGame {
    foreach ($x in @(Get-ProfileItems $PROFILE_GAME)) {
        foreach ($g in $PLAN_OF_KIND.Values) {
            foreach ($side in 'AC', 'DC') { if ($null -ne (Get-DefaultIndex "$POWER_DEFAULTS\$SUB_PROCESSOR\$($x.Setting)\$($x.When)\$g" $side)) { return $true } }
        }
    }
    return $false
}

# 우리 제한이 게임 모드에서는 풀리게 되어 있는지(전원 연결 때 값 기준)
function Test-GameLoose($st) {
    if (-not $st.IsMine) { return $false }
    $k = -1
    foreach ($x in @(Get-ProfileItems $PROFILE_GAME)) {
        $v = Get-ProfileValue $GUID_MINE $x.When $x.Setting
        $ac = if ($v) { $v.AC } else { $null }
        if ($null -eq $ac) {
            # 우리 계획에 적힌 값을 읽지 못하면(이 명령이 없는 윈도우 등) 윈도우의 기본값이 그대로 쓰이는 것으로 본다
            if ($k -lt 0) { $p = Get-SettingValue $GUID_MINE $S_PERSONALITY $SUB_NONE; $k = if ($p) { [int]$p.AC } else { 2 } }
            if ($PLAN_OF_KIND.ContainsKey($k)) { $ac = Get-DefaultIndex "$POWER_DEFAULTS\$SUB_PROCESSOR\$($x.Setting)\$($x.When)\$($PLAN_OF_KIND[$k])" }
        }
        if ($null -ne $ac -and (Get-TightValue $x.Setting $ac $st) -ne $ac) { return $true }
    }
    return $false
}

# '상태 복사'와 명령줄에 적을 한 줄. $loose = Test-GameLoose 의 결과
function Get-GameNote($st, [bool]$loose) {
    $t = '게임 모드용 값: 있음'
    if ($st.IsMine) { $t += $(if ($loose) { ' (제한보다 느슨함)' } else { ' (제한에 맞춤)' }) }
    if (Test-GameModeOff) { $t += ' · 게임 모드 꺼 둠' }
    return $t
}

# ---------- 이전 전원 계획 기억 ----------
# 32비트 프로그램(일부 파일 관리자 등)에서 열면 이 스크립트도 32비트로 돌 수 있고, 그때 윈도우는 HKLM\SOFTWARE 를 다른 자리로
# 돌려놓는다. 다음에 64비트로 열었을 때 쓰던 계획을 잊지 않게, 늘 64비트 쪽을 콕 집어 연다('Registry32' = 그 다른 자리).
function Open-StateRoot([string]$view = 'Registry64') {
    $hive = if ($StateKey -match '^HKCU:') { 'CurrentUser' } else { 'LocalMachine' }
    return [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
}

# 키를 만들고 값을 적는 일을 한 번에 한다. 나눠서 하면(Test-Path → New-Item → New-ItemProperty) 같은 순간에 다른 프로그램이
# 바로 위 키(SOFTWARE)를 고칠 때 드물게 실패해서 쓰던 계획을 잊는다.
function Save-PreviousScheme([string]$guid) {
    $k = (Open-StateRoot).CreateSubKey(($StateKey -replace '^HK..:\\', ''))
    try { $k.SetValue('PreviousScheme', $guid, [Microsoft.Win32.RegistryValueKind]::String) } finally { $k.Close() }
}

# 기억해 둔 계획의 GUID. 없거나 GUID 모양이 아니면 $null.
function Get-PreviousScheme {
    $v = $null
    foreach ($view in 'Registry64', 'Registry32') {
        if ($v) { break }
        try {
            $k = (Open-StateRoot $view).OpenSubKey(($StateKey -replace '^HK..:\\', ''))
            if ($k) { try { $v = $k.GetValue('PreviousScheme') } finally { $k.Close() } }
        } catch { }
    }
    if (-not $v) {
        try { if (Test-Path -LiteralPath $LegacyStateFile) { $v = Get-Content -LiteralPath $LegacyStateFile -Raw -ErrorAction Stop } } catch { }
    }
    if (-not $v) { return $null }
    $v = "$v".Trim().ToLower()
    if ($v -notmatch "^$GuidRx$") { return $null }
    return $v
}

function Clear-PreviousScheme {
    foreach ($view in 'Registry64', 'Registry32') {
        try { (Open-StateRoot $view).DeleteSubKeyTree(($StateKey -replace '^HK..:\\', ''), $false) } catch { }
    }
    # 예전 버전이 남긴 파일·폴더도 치운다. 다른 곳으로 이어진 폴더(링크)면 건드리지 않는다.
    try {
        if (Test-Path -LiteralPath $LegacyStateDir) {
            $d = Get-Item -LiteralPath $LegacyStateDir -Force
            if (-not ($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                if (Test-Path -LiteralPath $LegacyStateFile -PathType Leaf) { Remove-Item -LiteralPath $LegacyStateFile -Force -Confirm:$false }
                if (-not (Get-ChildItem -LiteralPath $LegacyStateDir -Force)) { Remove-Item -LiteralPath $LegacyStateDir -Force -Confirm:$false }
            }
        }
    } catch { }
}

# ---------- CPU ----------
# CPU 사양표: '모델=기본 클럭/부스트 클럭' (GHz, 제조사가 공개한 사양. 인텔은 성능 코어 기준).
# 기본 클럭 칸이 비어 있으면(코어 종류가 섞였거나 기기마다 다른 모델) 윈도우가 알려 주는 값을 쓴다.
$CpuTableAmd = @'
30=2.4/4.1 40=2.8/4.3 110=3/4.3 125=2.8/4.5 130=2.9/4.55 150=3.3/4.55 155=3/4.7 160=2.7/4.75 165=3.3/4.7 170=3.2/4.75
180=3.6/4.9 205=2.8/4.6 210=/4.7 215=3.2/4.7 216=2.9/4.7 217=3/4.8 220=/4.9 224=3.3/4.8 225=/4.8 230=3.5/4.9
240=4.3/5 249=3.1/4.9 250=3.3/5.1 253=3.6/4.9 255=3.8/4.9 260=3.8/5.1 270=4/5.2 330=2/4.5 340=2/4.8 350=2/5
360=2/5 365=2/5 380=3.6/4.9 385=3.6/5 388=3.6/5 390=3.2/5 392=3.2/5 395=3/5.1 430=2/4.5 435=2/4.5
435G=2/4.5 435GE=2/4.5 440=2/4.8 440G=2/4.8 440GE=2/4.8 445=2/4.6 450=2/5.1 450G=2/5.1 450GE=2/5.1 465=2/5
485=3.6/5 490=3.2/5 495=3.1/5.2 1200=3.1/3.45 1300=3.5/3.9 1300X=3.5/3.9 1400=3.2/3.45 1500=3.5/3.9 1500X=3.5/3.9 1600=3.2/3.7
1600X=3.6/4.1 1700=3/3.75 1700X=3.4/3.9 1800X=3.6/4.1 2200G=3.5/3.7 2200GE=3.2/3.6 2200U=2.5/3.4 2300U=2/3.4 2300X=3.5/4 2400G=3.6/3.9
2400GE=3.2/3.8 2500U=2/3.6 2500X=3.6/4 2600=3.4/3.9 2600E=3.1/4 2600H=3.2/3.6 2600X=3.6/4.2 2700=3.2/4.1 2700E=2.8/4 2700U=2.2/3.8
2700X=3.7/4.3 2800H=3.3/3.8 3100=3.6/3.9 3200G=3.6/4 3200GE=3.3/3.8 3200U=2.6/3.5 3250C=2.6/3.5 3250U=2.6/3.5 3300U=2.1/3.5 3300X=3.8/4.3
3350G=3.6/4 3350GE=3.3/3.9 3350U=2.1/3.5 3400G=3.7/4.2 3400GE=3.3/4 3450U=2.1/3.5 3500=3.6/4.1 3500C=2.1/3.7 3500U=2.1/3.7 3500X=3.6/4.1
3550H=2.1/3.7 3580U=2.1/3.7 3600=3.6/4.2 3600X=3.8/4.4 3600XT=3.8/4.5 3700C=2.3/4 3700U=2.3/4 3700X=3.6/4.4 3750H=2.3/4 3780U=2.3/4
3800X=3.9/4.5 3800XT=3.9/4.7 3900=3.1/4.3 3900X=3.8/4.6 3900XT=3.8/4.7 3950X=3.5/4.7 4100=3.8/4 4300G=3.8/4 4300GE=3.5/4 4300U=2.7/3.7
4350G=3.8/4 4350GE=3.5/4 4450U=2.5/3.7 4500=3.6/4.1 4500U=2.3/4 4600G=3.7/4.2 4600GE=3.3/4.2 4600H=3/4 4600HS=3/4 4600U=2.1/4
4650G=3.7/4.2 4650GE=3.3/4.2 4650U=2.1/4 4680U=2.1/4 4700G=3.6/4.4 4700GE=3.1/4.3 4700LE=3.6/4.2 4700U=2/4.1 4750G=3.6/4.4 4750GE=3.1/4.3
4750U=1.7/4.1 4800H=2.9/4.2 4800HS=2.9/4.2 4800U=1.8/4.2 4900H=3.3/4.4 4900HS=3/4.3 4980U=2/4.4 5100=3.8/4.2 5300G=4/4.2 5300GE=3.6/4.2
5300U=2.6/3.8 5305G=4/4.2 5305GE=3.6/4.2 5350G=4/4.2 5350GE=3.6/4.2 5400U=2.6/4 5425U=2.7/4.1 5450U=2.6/4 5475U=2.7/4.1 5500=3.6/4.2
5500F=3/4.4 5500GT=3.6/4.4 5500H=3.3/4.2 5500U=2.1/4 5500X3D=3/4 5560U=2.3/4 5600=3.5/4.4 5600F=3/4 5600G=3.9/4.4 5600GE=3.4/4.4
5600GT=3.6/4.6 5600H=3.3/4.2 5600HS=3/4.2 5600T=3.5/4.5 5600U=2.3/4.2 5600X=3.7/4.6 5600X3D=3.3/4.4 5600XT=3.7/4.7 5605G=3.9/4.4 5605GE=3.4/4.4
5625U=2.3/4.3 5645=3.7/4.6 5650G=3.9/4.4 5650GE=3.4/4.4 5650U=2.3/4.2 5675U=2.3/4.3 5700=3.7/4.6 5700G=3.8/4.6 5700GE=3.2/4.6 5700U=1.8/4.3
5700X=3.4/4.6 5700X3D=3/4.1 5705G=3.8/4.6 5705GE=3.2/4.6 5750G=3.8/4.6 5750GE=3.2/4.6 5800=3.4/4.6 5800H=3.2/4.4 5800HS=2.8/4.4 5800U=1.9/4.4
5800X=3.8/4.7 5800X3D=3.4/4.5 5800XT=3.8/4.8 5825U=2/4.5 5845=3.4/4.6 5850U=1.9/4.4 5875U=2/4.5 5900=3/4.7 5900HS=3/4.6 5900HX=3.3/4.6
5900X=3.7/4.8 5900XT=3.3/4.8 5945=3/4.7 5950X=3.4/4.9 5980HS=3/4.8 5980HX=3.3/4.8 6600H=3.3/4.5 6600HS=3.3/4.5 6600U=2.9/4.5 6650H=3.3/4.5
6650HS=3.3/4.5 6650U=2.9/4.5 6800H=3.2/4.7 6800HS=3.2/4.7 6800U=2.7/4.7 6850H=3.2/4.7 6850HS=3.2/4.7 6850U=2.7/4.7 6900HS=3.3/4.9 6900HX=3.3/4.9
6950H=3.3/4.9 6950HS=3.3/4.9 6980HS=3.3/5 6980HX=3.3/5 7235H=3.2/4.2 7235HS=3.2/4.2 7320U=2.4/4.1 7330U=2.3/4.3 7335U=3/4.3 7400=3.3/4.3
7400F=3.7/4.7 7430U=2.3/4.3 7435H=3.1/4.5 7435HS=3.1/4.5 7440U=/4.7 7445HS=3.2/4.7 7500=3.7/5 7500F=3.7/5 7500X3D=4/4.5 7520U=2.8/4.3
7530U=2/4.5 7535H=3.3/4.55 7535HS=3.3/4.55 7535U=2.9/4.55 7540U=3.2/4.9 7545U=/4.9 7600=3.8/5.1 7600X=4.7/5.3 7600X3D=4.1/4.7 7640H=4.3/5
7640HS=4.3/5 7640U=3.5/4.9 7645=3.8/5.1 7645HX=4/5 7700=3.8/5.3 7700X=4.5/5.4 7700X3D=4/4.5 7730U=2/4.5 7735H=3.2/4.75 7735HS=3.2/4.75
7735U=2.7/4.75 7736U=2.7/4.7 7745=3.8/5.3 7745HX=3.6/5.1 7800X3D=4.2/5 7840H=3.8/5.1 7840HS=3.8/5.1 7840HX=2.9/5.1 7840U=3.3/5.1 7845HX=3/5.2
7900=3.7/5.4 7900X=4.7/5.6 7900X3D=4.4/5.6 7940H=4/5.2 7940HS=4/5.2 7940HX=2.4/5.2 7945=3.7/5.4 7945HX=2.5/5.4 7945HX3D=2.3/5.4 7950X=4.5/5.7
7950X3D=4.2/5.7 8300G=/4.9 8300GE=/4.9 8400F=4.2/4.7 8440U=/4.7 8500G=/5 8500GE=/5 8540U=/4.9 8600G=4.3/5 8600GE=3.9/5
8640HS=3.5/4.9 8640U=3.5/4.9 8645HS=4.3/5 8700F=4.1/5 8700G=4.2/5.1 8700GE=3.6/5.1 8745H=3.8/4.9 8745HS=3.8/4.9 8745HX=3.6/5.1 8840HS=3.3/5.1
8840HX=2.9/5.1 8840U=3.3/5.1 8845HS=3.8/5.1 8940HX=2.4/5.3 8945HS=4/5.2 8945HX=2.5/5.4 9500F=3.8/5 9600=3.8/5.2 9600X=3.9/5.4 9655=3.9/5.4
9700F=3.8/5.5 9700X=3.8/5.5 9745=3.8/5.4 9755=3.8/5.4 9800X3D=4.7/5.2 9850HX=3/5.2 9850X3D=4.7/5.6 9900X=4.4/5.6 9900X3D=4.4/5.5 9945=3.4/5.4
9950X=4.3/5.7 9950X3D=4.3/5.7 9950X3D2=4.3/5.6 9955=3.4/5.4 9955HX=2.5/5.4 9955HX3D=2.3/5.4 9965=4.3/5.5 9965X3D=4.3/5.5 H255=3.8/4.9 H260=3.8/5.1
H270=4/5.2 HX370=2/5.1 HX375=2/5.1 HX470=2/5.2 HX475=2/5.2
'@

$CpuTableIntel = @'
6Y30=0.9/2.2 6Y54=1.1/2.7 6Y57=1.1/2.8 6Y75=1.2/3.1 7Y30=/2.6 7Y32=/3 7Y54=/3.2 7Y57=/3.3 7Y75=/3.6 100U=1.2/4.7
115U=1.5/4.2 120U=1.4/5 125H=1.2/4.5 125U=1.3/4.3 134U=0.7/4.4 135H=1.7/4.6 135U=1.6/4.4 150U=1.8/5.4 155H=1.4/4.8 155U=1.7/4.8
164U=1.1/4.8 165H=1.4/5 165U=1.7/4.9 185H=2.3/5.1 205=3.8/4.9 205T=2.7/4.9 210H=2.2/4.8 220H=2.7/4.9 220U=1.4/5 225=3.3/4.9
225F=3.3/4.9 225H=1.7/4.9 225T=2.5/4.9 225U=1.5/4.8 226V=2.1/4.5 228V=2.1/4.5 235=3.4/5 235H=2.4/5 235HX=2.9/5.1 235T=2.2/5
235U=2/4.9 236V=2.1/4.7 238V=2.1/4.7 240H=2.5/5.2 245=3.5/5.1 245HX=3.1/5.1 245K=4.2/5.2 245KF=4.2/5.2 245T=2.2/5.1 250H=2.5/5.4
250K=4.2/5.3 250KF=4.2/5.3 250U=1.8/5.4 251HX=2.9/5.1 255H=2/5.1 255HX=2.4/5.2 255U=2/5.2 256V=2.2/4.8 258V=2.2/4.8 265=2.4/5.2
265F=2.4/5.2 265H=2.2/5.3 265HX=2.6/5.3 265K=3.9/5.5 265KF=3.9/5.5 265T=1.5/5.2 265U=2.1/5.3 266V=2.2/5 268V=2.2/5 270H=2.7/5.8
270HX=2.4/5.3 270K=3.7/5.5 275HX=2.7/5.4 285=2.5/5.4 285H=2.9/5.4 285HX=2.8/5.5 285K=3.7/5.7 285T=1.4/5.3 288V=3.3/5.1 290HX=2.7/5.5
304=1.5/4.3 305=1.5/4.3 315=1.5/4.4 320=1.5/4.6 322=2.5/4.4 325=2.1/4.5 330=1.5/4.6 332=2.5/4.4 335=2.2/4.6 336H=1.9/4.6
338H=1.9/4.7 350=1.5/4.8 355=2.3/4.7 356H=1.9/4.7 358H=1.9/4.8 360=1.5/4.8 365=2.4/4.8 366H=2/4.8 368H=2/5 378H=2/5
386H=2.1/4.9 388H=2.1/5.1 1000G1=1.1/3.2 1000G4=1.1/3.2 1000NG4=1.1/3.2 1005G1=1.2/3.4 1030G4=0.7/3.5 1030G7=0.8/3.5 1030NG7=1.1/3.5 1035G1=1/3.6
1035G4=1.1/3.7 1035G7=1.2/3.7 1038NG7=2/3.8 1060G7=1/3.8 1060NG7=1.2/3.8 1065G7=1.3/3.9 1068NG7=2.3/4.1 1110G4=/3.9 1115G4=/4.1 1120G4=/3.5
1125G4=/3.7 1130G7=/4 1135G7=/4.2 1140G7=/4.2 1145G7=/4.4 1155G7=/4.5 1160G7=/4.4 1165G7=/4.7 1180G7=/4.6 1185G7=/4.8
1195G7=/5 1210U=1/4.4 1215U=1.2/4.4 1220P=1.5/4.4 1230U=1/4.4 1235U=1.3/4.4 1240P=1.7/4.4 1240U=1.1/4.4 1245U=1.6/4.4 1250P=1.7/4.4
1250U=1.1/4.7 1255U=1.7/4.7 1260P=2.1/4.7 1260U=1.1/4.7 1265U=1.8/4.8 1270P=2.2/4.8 1280P=1.8/4.8 1305U=1.6/4.5 1315U=1.2/4.5 1334U=1.3/4.6
1335U=1.3/4.6 1340P=1.9/4.6 1345U=1.6/4.7 1350P=1.9/4.7 1355U=1.7/5 1360P=2.2/5 1365U=1.8/5.2 1370P=1.9/5.2 6200U=2.3/2.8 6260U=1.8/2.9
6267U=2.9/3.3 6287U=3.1/3.5 6300HQ=2.3/3.2 6300U=2.4/3 6350HQ=2.3/3.2 6360U=2/3.1 6400=2.7/3.3 6400T=2.2/2.8 6402P=2.8/3.4 6440HQ=2.6/3.5
6500=3.2/3.6 6500T=2.5/3.1 6500U=2.5/3.1 6560U=2.2/3.2 6567U=3.3/3.6 6585R=2.8/3.6 6600=3.3/3.9 6600K=3.5/3.9 6600T=2.7/3.5 6600U=2.6/3.4
6650U=2.2/3.4 6660U=2.4/3.4 6685R=3.2/3.8 6700=3.4/4 6700HQ=2.6/3.5 6700K=4/4.2 6700T=2.8/3.6 6770HQ=2.6/3.5 6785R=3.3/3.9 6820HK=2.7/3.6
6820HQ=2.7/3.6 6870HQ=2.7/3.6 6920HQ=2.9/3.8 6970HQ=2.8/3.7 7200U=/3.1 7260U=/3.4 7267U=/3.5 7287U=/3.7 7300HQ=/3.5 7300U=/3.5
7360U=/3.6 7400=/3.5 7400T=/3 7440HQ=/3.8 7500=/3.8 7500T=/3.3 7500U=/3.5 7560U=/3.8 7567U=/4 7600=/4.1
7600K=/4.2 7600T=/3.7 7600U=/3.9 7660U=/4 7700=/4.2 7700HQ=/3.8 7700K=/4.5 7700T=/3.8 7820HK=/3.9 7820HQ=/3.9
7920HQ=/4.1 8086K=4/5 8100Y=1.1/3.4 8109U=3/3.6 8130U=/3.4 8145U=/3.9 8200Y=1.3/3.9 8210Y=1.6/3.6 8250U=/3.4 8257U=1.4/3.9
8259U=2.3/3.8 8260U=1.6/3.9 8265U=/3.9 8269U=2.6/4.2 8279U=2.4/4.1 8300H=2.3/4 8305G=/3.8 8310Y=1.6/3.9 8350U=/3.6 8365U=/4.1
8400=2.8/4 8400B=2.8/4 8400H=2.5/4.2 8400T=1.7/3.3 8500=3/4.1 8500B=3/4.1 8500T=2.1/3.5 8500Y=1.5/4.2 8550U=/4 8557U=1.7/4.5
8559U=2.7/4.5 8565U=/4.6 8569U=2.8/4.7 8600=3.1/4.3 8600K=3.6/4.3 8600T=2.3/3.7 8650U=/4.2 8665U=/4.8 8700=3.2/4.6 8700B=3.2/4.6
8700K=3.7/4.7 8700T=2.4/4 8705G=/4.1 8706G=/4.1 8709G=/4.1 8750H=2.2/4.1 8809G=/4.2 8850H=2.6/4.3 8950HK=2.9/4.8 9100=3.6/4.2
9100F=3.6/4.2 9100T=3.1/3.7 9300=3.7/4.3 9300H=2.4/4.1 9300HF=2.4/4.1 9300T=3.2/3.8 9320=3.7/4.4 9350K=4/4.6 9350KF=4/4.6 9400=2.9/4.1
9400F=2.9/4.1 9400H=2.5/4.3 9400T=1.8/3.4 9500=3/4.4 9500F=3/4.4 9500T=2.2/3.7 9600=3.1/4.6 9600K=3.7/4.6 9600KF=3.7/4.6 9600T=2.3/3.9
9700=3/4.7 9700F=3/4.7 9700K=3.6/4.9 9700KF=3.6/4.9 9700T=2/4.3 9750H=2.6/4.5 9750HF=2.6/4.5 9850H=2.6/4.6 9880H=2.3/4.8 9900=3.1/5
9900K=3.6/5 9900KF=3.6/5 9900KS=4/5 9900T=2.1/4.4 9980HK=2.4/5 10100=3.6/4.3 10100F=3.6/4.3 10100T=3/3.8 10100Y=1.3/3.9 10105=3.7/4.4
10105F=3.7/4.4 10105T=3/3.9 10110U=2.1/4.1 10110Y=1/4 10200H=2.4/4.1 10210U=1.6/4.2 10210Y=1/4 10300=3.7/4.4 10300H=2.5/4.5 10300T=3/3.9
10305=3.8/4.5 10305T=3/4 10310U=1.7/4.4 10310Y=1.1/4.1 10320=3.8/4.6 10325=3.9/4.7 10400=2.9/4.3 10400F=2.9/4.3 10400H=2.6/4.6 10400T=2/3.6
10500=3.1/4.5 10500H=2.5/4.5 10500T=2.3/3.8 10505=3.2/4.6 10510U=1.8/4.9 10510Y=1.2/4.5 10600=3.3/4.8 10600K=4.1/4.8 10600KF=4.1/4.8 10600T=2.4/4
10610U=1.8/4.9 10700=2.9/4.8 10700F=2.9/4.8 10700K=3.8/5.1 10700KF=3.8/5.1 10700T=2/4.5 10710U=1.1/4.7 10750H=2.6/5 10810U=1.1/4.9 10850H=2.7/5.1
10850K=3.6/5.2 10870H=2.2/5 10875H=2.3/5.1 10885H=2.4/5.3 10900=2.8/5.2 10900F=2.8/5.2 10900K=3.7/5.3 10900KF=3.7/5.3 10900T=1.9/4.6 10910=3.6/5
10980HK=2.4/5.3 11260H=/4.4 11300H=/4.4 11320H=/4.5 11370H=/4.8 11375H=/5 11390H=/5 11400=2.6/4.4 11400F=2.6/4.4 11400H=/4.5
11400T=1.3/3.7 11500=2.7/4.6 11500H=/4.6 11500T=1.5/3.9 11600=2.8/4.8 11600H=/4.6 11600K=3.9/4.9 11600KF=3.9/4.9 11600T=1.7/4.1 11700=2.5/4.9
11700F=2.5/4.9 11700K=3.6/5 11700KF=3.6/5 11700T=1.4/4.6 11800H=/4.6 11850H=/4.8 11900=2.5/5.2 11900F=2.5/5.2 11900H=/4.9 11900K=3.5/5.3
11900KF=3.5/5.3 11900T=1.5/4.9 11950H=/5 11980HK=/5 12100=3.3/4.3 12100F=3.3/4.3 12100T=2.2/4.1 12300=3.5/4.4 12300T=2.3/4.2 12400=2.5/4.4
12400F=2.5/4.4 12400T=1.8/4.2 12450H=2/4.4 12450HX=2.4/4.4 12490F=3/4.6 12500=3/4.6 12500H=2.5/4.5 12500T=2/4.4 12600=3.3/4.8 12600H=2.7/4.5
12600HX=2.5/4.6 12600K=3.7/4.9 12600KF=3.7/4.9 12600T=2.1/4.6 12650H=2.3/4.7 12650HX=2/4.7 12700=2.1/4.9 12700F=2.1/4.9 12700H=2.3/4.7 12700K=3.6/5
12700KF=3.6/5 12700T=1.4/4.7 12800H=2.4/4.8 12800HX=2/4.8 12850HX=2.1/4.8 12900=2.4/5.1 12900F=2.4/5.1 12900H=2.5/5 12900HK=2.5/5 12900HX=2.3/5
12900K=3.2/5.2 12900KF=3.2/5.2 12900KS=3.4/5.5 12900T=1.4/4.9 12950HX=2.3/5 13100=3.4/4.5 13100F=3.4/4.5 13100T=2.5/4.2 13400=2.5/4.6 13400F=2.5/4.6
13400T=1.3/4.4 13420H=2.1/4.6 13450HX=2.4/4.6 13490F=2.5/4.8 13500=2.5/4.8 13500H=2.6/4.7 13500HX=2.5/4.7 13500T=1.6/4.6 13505H=2.6/4.7 13600=2.7/5
13600H=2.8/4.8 13600HX=2.6/4.8 13600K=3.5/5.1 13600KF=3.5/5.1 13600T=1.8/4.8 13620H=2.4/4.9 13650HX=2.6/4.9 13700=2.1/5.2 13700E=1.9/5.1 13700F=2.1/5.2
13700H=2.4/5 13700HX=2.1/5 13700K=3.4/5.4 13700KF=3.4/5.4 13700T=1.4/4.9 13700TE=1.1/4.8 13705H=2.4/5 13790F=2.1/5.2 13800H=2.5/5.2 13850HX=2.1/5.3
13900=2/5.6 13900E=1.8/5.2 13900F=2/5.6 13900H=2.6/5.4 13900HK=2.6/5.4 13900HX=2.2/5.4 13900K=3/5.8 13900KF=3/5.8 13900KS=3.2/6 13900T=1.1/5.3
13900TE=1/5 13905H=2.6/5.4 13950HX=2.2/5.5 13980HX=2.2/5.6 14100=3.5/4.7 14100F=3.5/4.7 14100T=2.7/4.4 14400=2.5/4.7 14400F=2.5/4.7 14400T=1.5/4.5
14401E=2.5/4.7 14401TE=2/4.5 14450HX=2.4/4.8 14490F=2.8/4.9 14500=2.6/5 14500HX=2.6/4.9 14500T=1.7/4.8 14501E=3.3/5.2 14501TE=2.2/5.1 14600=2.7/5.2
14600K=3.5/5.3 14600KF=3.5/5.3 14600T=1.8/5.1 14650HX=2.2/5.2 14700=2.1/5.4 14700F=2.1/5.4 14700HX=2.1/5.5 14700K=3.4/5.6 14700KF=3.4/5.6 14700T=1.3/5.2
14701E=2.6/5.4 14701TE=2.1/5.2 14790F=2.1/5.4 14900=2/5.8 14900F=2/5.8 14900HX=2.2/5.8 14900K=3.2/6 14900KF=3.2/6 14900KS=3.2/6.2 14900T=1.1/5.5
14901E=2.8/5.6 14901KE=3.8/5.8 14901TE=2.3/5.5 J3355=2/2.5 J3455=1.5/2.3 J4005=2/2.7 J4025=2/2.9 J4105=1.5/2.5 J4125=2/2.7 J4205=1.5/2.6
J5005=1.5/2.8 J5040=2/3.2 N50=1/3.4 N95=1.7/3.4 N97=2/3.6 N100=0.8/3.4 N150=0.8/3.6 N200=1/3.7 N250=1.2/3.8 N300=0.8/3.8
N305=1.8/3.8 N350=0.8/3.9 N355=1.8/3.9 N3350=1.1/2.4 N3450=1.1/2.2 N4000=1.1/2.6 N4020=1.1/2.8 N4100=1.1/2.4 N4120=1.1/2.6 N4200=1.1/2.5
N4500=1.1/2.8 N4505=2/2.9 N5000=1.1/2.7 N5030=1.1/3.1 N5095=2/2.9 N5095A=2/2.9 N5100=1.1/2.8 N5105=2/2.9 N6000=1.1/3.3 N6005=2/3.3
P6500Y=1.1/3.4 P6805=1.1/3 P7505=/3.5 P8500=1/4.4 P8505=1.2/4.4 U300=1.2/4.4
'@

# 100MHz 단위로 맞춘 '클럭의 몇 %' 값 (딱 중간이면 낮은 쪽)
function Get-ClockPercent([int]$mhz, [int]$percent) {
    $x = [int][math]::Floor(($mhz * $percent + 50) / 100.0)
    return [int]([math]::Floor(($x + 49) / 100.0) * 100)
}

# 사양표에서 모델을 찾는다. 없으면 $null. Base 가 0 이면 표에 기본 클럭이 없는 모델.
function Find-CpuSpec([string]$table, [string]$key) {
    if (-not $key) { return $null }
    $m = [regex]::Match($table, '(?<!\S)' + [regex]::Escape($key) + '=([0-9.]*)/([0-9.]+)(?!\S)')
    if (-not $m.Success) { return $null }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $base = 0
    if ($m.Groups[1].Value) { $base = [int][math]::Round([double]::Parse($m.Groups[1].Value, $inv) * 1000) }
    $boost = [int][math]::Round([double]::Parse($m.Groups[2].Value, $inv) * 1000)
    if ($boost -lt 1000 -or $boost -gt 7000 -or $base -ge $boost) { return $null }
    return [pscustomobject]@{ Base = $base; Boost = $boost }
}

# CPU 이름에서 제조사와 모델 글자(사양표의 이름)를 뽑는다. 사양표에 없는 종류면 Key 는 빈 글자.
function Get-CpuKey([string]$name) {
    $vendor = ''; $key = ''; $label = $name
    if ($name -match 'Ryzen') {
        $vendor = 'amd'
        $s = ($name -replace '\s+(w/|with)\s.*$', '') -replace '\s+\S+-Core Processor.*$', ''
        $label = ($s -replace '^\s*AMD\s+', '').Trim()
        if ($name -notmatch 'Threadripper|Embedded') {
            $m = [regex]::Match(($s -replace '\bPRO\b', ' '), '\b((?:HX|H)\s*\d{3}|\d{4}[A-Z][A-Z0-9]{0,3}|\d{4}|\d{2,3}[A-Z]{0,2})\b', 'IgnoreCase')
            if ($m.Success) { $key = ($m.Value -replace '\s', '').ToUpperInvariant() }
        }
    } elseif ($name -match 'Intel') {
        $vendor = 'intel'
        $s = (($name -replace '\((R|TM)\)', '') -replace '@.*$', '') -replace '\b(CPU|Processor)\b', ' '
        $s = (($s -replace '\s+', ' ').Trim()) -replace '^\d+(st|nd|rd|th) Gen ', ''
        $label = $s
        if ($name -notmatch 'Xeon|Atom') {
            if ($s -match '\b[im][3579]-([A-Z0-9]+)') { $key = $Matches[1] }
            elseif ($s -match '\bCore(?: Ultra)? X?\d ([A-Z0-9]+)') { $key = $Matches[1] }
            elseif ($s -match '\b([NJU]\d{2,4}[A-Z]?)\b') { $key = $Matches[1] }
            elseif ($s -match '\bPentium(?: Gold| Silver)? (\d{4}[A-Z]?)\b') { $key = 'P' + $Matches[1] }
            $key = $key.ToUpperInvariant()
        }
    }
    return [pscustomobject]@{ Vendor = $vendor; Key = $key; Label = $label }
}

# 사양(기본·부스트 클럭)에서 빠른 선택 값과 직접 정할 수 있는 범위를 만든다.
# - 기본 클럭이 3GHz 이상이고 부스트의 74% 이상: 조용 = 기본의 79%, 기본 = 기본 클럭, 게임 = 부스트의 90%(기본+300 이상)
# - 그 밖(기본 클럭이 낮게 잡힌 CPU): 조용 / 균형 / 게임 = 부스트의 62 / 78 / 90%
function Get-CpuPresets([int]$base, [int]$boost) {
    $r = [pscustomobject]@{ Quiet = 0; Mid = 0; MidName = '균형'; Game = 0; Min = 1000; Max = 6000 }
    if ($base -ge 3000 -and ($base * 100) -ge ($boost * 74)) {
        $r.Quiet = Get-ClockPercent $base 79
        $r.Mid = $base; $r.MidName = '기본'
        $g = [math]::Max((Get-ClockPercent $boost 90), $base + 300)
        if ($g -le ($boost - 100)) { $r.Game = [int]$g }
    } else {
        $r.Quiet = Get-ClockPercent $boost 62
        $r.Mid = Get-ClockPercent $boost 78
        $r.Game = Get-ClockPercent $boost 90
    }
    $r.Max = [int]([math]::Ceiling($boost / 100.0) * 100)
    $r.Min = [int][math]::Max(1000, (Get-ClockPercent $boost 40))
    return $r
}

function Get-CpuInfo {
    $name = ''; $mhz = 0
    try {
        $p = Get-CimInstance Win32_Processor -Property Name, MaxClockSpeed -ErrorAction Stop | Select-Object -First 1
        $name = ("$($p.Name)" -replace '\s+', ' ').Trim()
        $mhz = [int]$p.MaxClockSpeed
    } catch { }
    # 윈도우 관리 도구(WMI)가 고장 난 PC에서는 레지스트리에 적힌 이름과 기준 클럭을 쓴다
    if (-not $name) { $name = Get-RegCpuName }
    if ($mhz -le 0) { $mhz = Get-NominalMHz }
    if ($FakeCpu) { $name = $FakeCpu; if ($FakeMHz -ge 0) { $mhz = $FakeMHz } }
    if (-not $name) { $name = '알 수 없는 CPU' }
    # 윈도우가 알려 주는 기본 클럭(모르면 0)
    $winBase = 0
    if ($mhz -ge 400 -and $mhz -le 6000) { $winBase = [int]([math]::Round($mhz / 100.0) * 100) }
    $id = Get-CpuKey $name
    $spec = $null
    if ($id.Key) { $spec = Find-CpuSpec $(if ($id.Vendor -eq 'amd') { $CpuTableAmd } else { $CpuTableIntel }) $id.Key }
    # 윈도우가 알려 주는 기본 클럭이 사양표의 부스트 클럭보다 높으면 다른 CPU를 잘못 찾은 것이므로 쓰지 않는다
    if ($spec -and $winBase -gt ($spec.Boost + 200)) { $spec = $null }
    if ($spec) {
        $base = if ($spec.Base -gt 0) { $spec.Base } else { $winBase }
        $p = Get-CpuPresets $base $spec.Boost
        $f1 = ($id.Vendor -eq 'amd' -and ($id.Key -eq '7640HS' -or $id.Key -eq 'H255'))
        $label = $id.Label
        if ($f1) { $label = if ($id.Key -eq '7640HS') { 'Ryzen 5 7640HS (6코어)' } else { 'Ryzen 7 H 255 (8코어)' } }
        return [pscustomobject]@{ Name = $name; WinBase = $winBase; Model = $id.Key; Label = $label; Vendor = $id.Vendor; Known = $true; F1 = $f1
            Base = $base; Boost = $spec.Boost; Quiet = $p.Quiet; Mid = $p.Mid; MidName = $p.MidName; Game = $p.Game; Min = $p.Min; Max = $p.Max }
    }
    # 사양표에 없는 CPU: 윈도우가 알려 주는 기본 클럭을 그대로 쓴다. 모르면 0(부스트 최대값은 알 수 없음).
    # 빠른 선택 값은 기본 클럭이 충분히 높을 때만 만든다(낮은 CPU에서 엉뚱하게 느려지지 않게)
    $quiet = 0
    if ($winBase -ge 2000) { $quiet = [int]([math]::Round($winBase * 0.8 / 100.0) * 100) }
    return [pscustomobject]@{ Name = $name; WinBase = $winBase; Model = 'other'; Label = $name; Vendor = $id.Vendor; Known = $false; F1 = $false
        Base = $winBase; Boost = 0; Quiet = $quiet; Mid = $(if ($quiet -gt 0) { $winBase } else { 0 }); MidName = '기본'; Game = 0; Min = 1000; Max = 6000 }
}

# 부스트를 끄면 올라갈 수 있는 클럭(MHz, 모르면 0). 같은 CPU라도 제조사가 기본 클럭을 사양표보다 높게 잡아 둔 기기가 있어서
# (예: 사양은 1.6GHz인데 윈도우에는 2.1GHz) 둘 중 높은 쪽으로 본다.
function Get-BoostOffMHz { return [int][math]::Max([int]$script:Cpu.Base, [int]$script:Cpu.WinBase) }

# ---------- 적용할 설정(모드) ----------
function New-BoostOffMode {
    return [pscustomobject]@{ Kind = 'boostoff'; Title = '부스트 끄기 (99%)'; Boost = $BOOST_OFF; MaxState = 99; MaxFreq = 0 }
}

# 최대 클럭 제한. 기본 클럭 이하면 부스트가 필요 없으니 끄고, 그보다 높으면 부스트를 켜되 상한을 지키게 한다.
# 기본 클럭을 모르는 CPU에서는 부스트를 끄지 않는다(끄면 기본 클럭에 묶여 정한 값까지 못 올라갈 수 있으므로).
function New-ClockMode([int]$mhz) {
    $cpu = $script:Cpu
    if ($mhz -lt $cpu.Min -or $mhz -gt $cpu.Max) {
        throw ('최대 클럭은 {0}~{1} MHz 사이로 정해 주세요.' -f $cpu.Min, $cpu.Max)
    }
    # 인텔 CPU는 클럭 제한에서 부스트를 끄지 않는다(끄면 코어 종류별 기본 클럭에 묶여 정한 값까지 못 올라갈 수 있으므로).
    $boost = if ($cpu.Vendor -ne 'intel' -and $cpu.Base -gt 0 -and $mhz -le $cpu.Base) { $BOOST_OFF } else { $BOOST_ON }
    return [pscustomobject]@{ Kind = 'clock'; Title = ('최대 클럭 {0:N0} MHz' -f $mhz); Boost = $boost; MaxState = 100; MaxFreq = $mhz }
}

# 지금 상태가 어느 모드인지: boostoff / clock / custom(우리 계획인데 값이 다름) / none(우리 계획이 아님)
function Get-StateMode($st) {
    if (-not $st.IsMine) { return [pscustomobject]@{ Kind = 'none'; MaxFreq = 0 } }
    if ($st.MaxFreq -gt 0 -and $st.MaxState -eq 100) { return [pscustomobject]@{ Kind = 'clock'; MaxFreq = $st.MaxFreq } }
    if ($st.MaxFreq -eq 0 -and $st.Boost -eq $BOOST_OFF -and $st.MaxState -eq 99) { return [pscustomobject]@{ Kind = 'boostoff'; MaxFreq = 0 } }
    return [pscustomobject]@{ Kind = 'custom'; MaxFreq = $st.MaxFreq }
}

# 모드 이름(화면 표시용)
function Get-ModeTitle($mode) {
    switch ($mode.Kind) {
        'boostoff' { return '부스트 끄기 (99%)' }
        'clock' { return ('최대 클럭 {0:N0}MHz' -f $mode.MaxFreq) }
        'custom' { return '직접 바꾼 값' }
    }
    return ''
}

# 지금 설정으로 CPU가 올라갈 수 있는 클럭 상한(MHz, 대략). 제한이 없거나 알 수 없으면 0.
function Get-LimitMHz($st) {
    $base = Get-BoostOffMHz
    $lim = 0
    if ($base -gt 0 -and ($st.Boost -eq $BOOST_OFF -or ($st.MaxState -ge 1 -and $st.MaxState -le 99))) {
        $lim = $base
        if ($st.MaxState -ge 1 -and $st.MaxState -lt 99) { $lim = [int]($base * $st.MaxState / 100) }
    }
    if ($st.MaxFreq -gt 0 -and ($lim -eq 0 -or $st.MaxFreq -lt $lim)) { $lim = $st.MaxFreq }
    return $lim
}

# ---------- 적용·되돌리기 ----------
# 배터리가 있는 PC인지(노트북 등). 알 수 없으면 있는 것으로 본다.
function Test-HasBattery {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        return ([int][System.Windows.Forms.SystemInformation]::PowerStatus.BatteryChargeStatus -ne 128)   # 128 = 배터리 없음
    } catch { return $true }
}

# 쓰던 전원 계획에 적힌 배터리 쪽 값들(항목 → 값). 배터리가 없는 PC면 빈 목록.
# 노트북 가운데는 배터리로 쓸 때의 클럭 상한이 더 낮게 잡힌 것이 있다. 거기에 전원 연결 때와 같은 값을 적으면 배터리에서는
# 상한이 오히려 올라가므로, 이미 더 낮은 값은 지킨다. $plans = 볼 계획들(앞의 것이 지워졌으면 다음 것을 본다).
function Get-BatteryValues([string[]]$plans) {
    $r = @{}
    if (-not (Test-HasBattery)) { return $r }
    foreach ($g in @($plans | Where-Object { $_ })) {
        foreach ($s in (@($S_MAXSTATE) + $S_MAXSTATE_MORE + @($S_MAXFREQ) + $S_MAXFREQ_MORE + @($S_BOOST))) {
            $v = Get-SettingValue $g $s
            if ($v) { $r[$s] = $(if ($v.DC -gt 100000) { [long]0 } else { [long]$v.DC }) }   # 아주 큰 값은 '제한 없음'
            elseif ($s -eq $S_MAXSTATE) { break }   # 어느 PC에나 있는 항목을 못 읽으면 그 계획이 없는 것
        }
        if ($r.Count) { break }
    }
    return $r
}

# 우리 전원 계획의 한 항목을 AC(전원 연결)·DC(배터리) 둘 다 바꾼다. 이 PC에 없는 항목이면 $false.
function Set-PlanValue([string]$setting, [long]$value, [long]$dcValue) {
    try {
        Invoke-PowerCfg -Change @('/setacvalueindex', $GUID_MINE, $SUB_PROCESSOR, $setting, [string]$value) | Out-Null
        Invoke-PowerCfg -Change @('/setdcvalueindex', $GUID_MINE, $SUB_PROCESSOR, $setting, [string]$dcValue) | Out-Null
        return $true
    } catch {
        $script:LastSetError = $_.Exception.Message
        return $false
    }
}

# 제한 값 하나를 적는다. 배터리 쪽은 쓰던 계획의 값($battery)이 이미 더 낮으면 그 값으로 둔다. $m = 적용할 설정(Boost·MaxState·MaxFreq)
function Set-LimitValue([string]$setting, [long]$value, $m, $battery) {
    $dc = if ($battery -and $battery.ContainsKey($setting)) { Get-TightValue $setting $battery[$setting] $m } else { $value }
    return (Set-PlanValue $setting $value $dc)
}

function Set-Mode($m) {
    $script:Log.Clear()
    $script:NewPlan = $false
    $active = Get-ActiveSchemeGuid
    $existed = Test-Scheme $GUID_MINE
    # 배터리 쪽 원래 값은 지금 쓰는 계획에서, 이미 우리 계획을 쓰는 중이면 그 전에 쓰던 계획에서 읽는다
    $battery = Get-BatteryValues $(if ($active -ne $GUID_MINE) { @($active) } else { @((Get-PreviousScheme), $GUID_BALANCED) })
    if ($active -ne $GUID_MINE) {
        # 되돌릴 때 쓰려고 지금 쓰던 전원 계획을 기억해 둔다(기억하지 못해도 적용은 계속한다)
        if ($DryRun) { $script:Log.Add("(이전 전원 계획 기억: $active)") }
        else { try { Save-PreviousScheme $active } catch { $script:Log.Add('(이전 전원 계획을 기억하지 못함 - 되돌릴 때 균형 조정으로 돌아감)') } }
        if ($existed) {
            # 우리 계획이 남아 있는데 사용자가 다른 계획을 쓰고 있다면, 옛 복사본은 지우고 지금 계획에서 새로 복사한다.
            # (그래야 절전·화면 꺼짐 시간 같은 설정이 지금 쓰는 계획과 같아진다)
            Invoke-PowerCfg -Change @('-delete', $GUID_MINE) | Out-Null
            $existed = $false
        }
    }
    # 이미 우리 계획을 쓰는 중이면, 바꾸다 실패했을 때 되돌려 놓을 처음 값을 적어 둔다
    $before = $null
    if ($existed -and -not $DryRun) { try { $before = Get-CurrentState } catch { } }
    try {
        if (-not $existed) {
            Invoke-PowerCfg -Change @('-duplicatescheme', $active, $GUID_MINE) | Out-Null
            $script:NewPlan = $true
            try { Invoke-PowerCfg -Change @('-changename', $GUID_MINE, $AppName, '미니PC 발열관리 프로그램이 만든 전원 계획') | Out-Null }
            catch { $script:Log.Add('(전원 계획 이름 바꾸기는 건너뜀 - 적용에는 상관없음)') }
        }
        # 숨김 항목을 제어판에서도 보이게(부스트 모드, 최대 주파수). 실패해도 적용에는 상관없다.
        foreach ($s in @($S_BOOST, $S_MAXFREQ)) {
            try { Invoke-PowerCfg -Change @('-attributes', $SUB_PROCESSOR, $s, '-ATTRIB_HIDE') | Out-Null }
            catch { $script:Log.Add('(제어판 표시 설정은 건너뜀 - 적용에는 상관없음)') }
        }
        # 최대 주파수부터 바꾼다. 이 항목이 없는 PC에서는 여기서 멈춰서 다른 값이 바뀌지 않는다.
        $okFreq = Set-LimitValue $S_MAXFREQ $m.MaxFreq $m $battery
        if (-not $okFreq -and $m.MaxFreq -gt 0) { throw "이 PC는 최대 클럭 제한을 지원하지 않아요. '부스트 끄기 (99%)'를 써 주세요." }
        if (-not (Set-LimitValue $S_MAXSTATE $m.MaxState $m $battery)) { throw ('최대 프로세서 상태를 바꾸지 못했어요. ' + $script:LastSetError) }
        if (-not (Set-LimitValue $S_BOOST $m.Boost $m $battery)) { throw ('프로세서 성능 강화 모드를 바꾸지 못했어요. ' + $script:LastSetError) }
        # 코어 등급별 항목이 따로 있는 PC는 같은 값으로 맞춘다(없으면 넘어감)
        foreach ($s in $S_MAXFREQ_MORE) { [void](Set-LimitValue $s $m.MaxFreq $m $battery) }
        foreach ($s in $S_MAXSTATE_MORE) { [void](Set-LimitValue $s $m.MaxState $m $battery) }
        $probe = if ($DryRun -and -not $existed) { $active } else { $GUID_MINE }   # 지금 값을 읽어 볼 계획
        # 게임 모드처럼 특정한 때만 쓰는 값이 따로 있는 PC는 그 값도 같은 제한에 맞춘다
        Set-ProfileValues $m $probe
        # 최소 프로세서 상태가 높게 잡혀 있으면 쉴 때도 클럭이 안 내려가므로 5%로 낮춘다(이미 낮으면 그대로)
        foreach ($s in (@($S_MINSTATE) + $S_MINSTATE_MORE)) {
            $cur = Get-SettingValue $probe $s
            if (-not $cur) { continue }
            try {
                if ($cur.AC -gt 5) { Invoke-PowerCfg -Change @('/setacvalueindex', $GUID_MINE, $SUB_PROCESSOR, $s, '5') | Out-Null }
                if ($cur.DC -gt 5) { Invoke-PowerCfg -Change @('/setdcvalueindex', $GUID_MINE, $SUB_PROCESSOR, $s, '5') | Out-Null }
            } catch { $script:Log.Add('(최소 프로세서 상태 낮추기는 건너뜀)') }
        }
        Invoke-PowerCfg -Change @('/setactive', $GUID_MINE) | Out-Null
    } catch {
        if (-not $DryRun) {
            if (-not $existed) {
                # 새로 만든 계획인데 적용을 끝내지 못했으면, 쓰지 않는 계획과 기억이 남지 않게 지운다
                try {
                    if ((Get-ActiveSchemeGuid) -ne $GUID_MINE -and (Test-Scheme $GUID_MINE)) {
                        Invoke-PowerCfg -Change @('-delete', $GUID_MINE) | Out-Null
                        Clear-PreviousScheme
                    }
                } catch { }
            } elseif ($before -and $before.IsMine -and $before.Boost -ge 0 -and $before.MaxState -ge 0) {
                # 쓰던 우리 계획을 바꾸다 실패했으면, 저장된 값과 실제 동작이 어긋나지 않게 처음 값으로 되돌려 놓는다
                try {
                    [void](Set-LimitValue $S_MAXFREQ $before.MaxFreq $before $battery)
                    [void](Set-LimitValue $S_MAXSTATE $before.MaxState $before $battery)
                    [void](Set-LimitValue $S_BOOST $before.Boost $before $battery)
                    foreach ($s in $S_MAXFREQ_MORE) { [void](Set-LimitValue $s $before.MaxFreq $before $battery) }
                    foreach ($s in $S_MAXSTATE_MORE) { [void](Set-LimitValue $s $before.MaxState $before $battery) }
                    Set-ProfileValues $before $GUID_MINE
                    Invoke-PowerCfg -Change @('/setactive', $GUID_MINE) | Out-Null
                } catch { }
            }
        }
        throw
    }
    if (-not $DryRun) {
        $st = Get-CurrentState
        if (-not $st.IsMine) {
            # 바꾸라는 명령은 받아들여졌는데 쓰는 계획이 그대로다(정책으로 고정된 PC 등). 새로 만든 계획은 남기지 않는다.
            if (-not $existed) {
                try { if (Test-Scheme $GUID_MINE) { Invoke-PowerCfg -Change @('-delete', $GUID_MINE) | Out-Null }; Clear-PreviousScheme } catch { }
            }
            throw '전원 계획이 바뀌지 않았어요. 이 PC는 전원 계획 변경이 막혀 있을 수 있어요(회사·학교 PC의 정책 등).'
        }
        if ($st.Boost -ne $m.Boost -or $st.MaxState -ne $m.MaxState -or $st.MaxFreq -ne $m.MaxFreq) {
            throw ("적용 후 다시 읽어 보니 값이 달라요 (부스트 {0}, 최대 {1}%, 주파수 {2}). 다른 방법을 써 보거나 '원래대로 되돌리기'를 눌러 주세요." -f $st.Boost, $st.MaxState, $st.MaxFreq)
        }
    }
}

# 되돌리면 $true, 이 프로그램이 만든 전원 계획이 없으면 $false
function Restore-Default {
    $script:Log.Clear()
    $script:RestoreSwitched = $false   # 쓰던 계획으로 바꿔 줬는지(이미 다른 계획을 쓰고 있었으면 $false)
    $script:RestoreTo = ''             # 쓰던 계획을 찾지 못해 대신 고른 계획의 이름(찾았으면 빈 글자)
    $schemes = Get-SchemeList
    # 목록을 하나도 못 읽었으면 '없다'고 단정하지 않는다(기억을 지우지 않고 멈춘다)
    if (@($schemes).Count -eq 0) { throw '전원 계획 목록을 읽지 못했어요. 잠시 뒤 다시 해 보세요.' }
    if (-not ($schemes | Where-Object { $_.Guid -eq $GUID_MINE })) {
        if (-not $DryRun) { Clear-PreviousScheme }   # 계획 없이 기억만 남아 있으면 치운다
        return $false
    }
    # 이 프로그램 계획을 쓰는 중일 때만 다른 계획으로 바꾼다(사용자가 이미 다른 계획으로 바꿨으면 그대로 둔다)
    if ((Get-ActiveSchemeGuid) -eq $GUID_MINE) {
        $prev = Get-PreviousScheme
        if (-not $prev -or $prev -eq $GUID_MINE -or -not ($schemes | Where-Object { $_.Guid -eq $prev })) {
            $prev = if ($schemes | Where-Object { $_.Guid -eq $GUID_BALANCED }) { $GUID_BALANCED }
                    else { ($schemes | Where-Object { $_.Guid -ne $GUID_MINE } | Select-Object -First 1).Guid }
            $script:RestoreTo = "$(($schemes | Where-Object { $_.Guid -eq $prev } | Select-Object -First 1).Name)"
            if (-not $script:RestoreTo) { $script:RestoreTo = '다른' }
        }
        if (-not $prev) { throw '돌아갈 다른 전원 계획이 없어요. 제어판의 전원 옵션에서 기본 계획을 먼저 복원해 주세요.' }
        Invoke-PowerCfg -Change @('/setactive', $prev) | Out-Null
        $script:RestoreSwitched = $true
    }
    Invoke-PowerCfg -Change @('-delete', $GUID_MINE) | Out-Null
    if (-not $DryRun) { Clear-PreviousScheme }
    return $true
}

# 되돌린 결과를 알리는 말(화면과 명령줄이 같이 쓴다)
function Get-RestoreText {
    if ($script:RestoreTo) { return "쓰던 전원 계획을 찾지 못해 '$($script:RestoreTo)' 계획으로 바꿨어요. 이 프로그램이 만든 전원 계획은 지웠어요." }
    if ($script:RestoreSwitched) { return '원래 전원 계획으로 되돌리고, 이 프로그램이 만든 전원 계획을 지웠어요.' }
    return '이 프로그램이 만든 전원 계획을 지웠어요. 지금 쓰는 전원 계획은 그대로예요.'
}

# ---------- 실시간 값 ----------
# 창이 멈추지 않게 백그라운드에서 읽는다. 클럭과 디스크 온도는 따로 읽는다(디스크가 늦게 답해도 클럭은 바로 보이게).

# 레지스트리에 적힌 CPU 이름. 못 읽으면 빈 글자.
function Get-RegCpuName {
    try { return ("$([Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0', 'ProcessorNameString', ''))" -replace '\s+', ' ').Trim() } catch { return '' }
}

# 윈도우가 아는 이 CPU의 기준 클럭(MHz). '% Processor Performance'가 이 값의 몇 %인지로 나온다.
function Get-NominalMHz {
    try { return [int][Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0', '~MHz', 0) } catch { return 0 }
}

# CPU 클럭·사용률. 앞서 읽은 표본($Prev)과 지금 표본의 차이로 그 사이의 평균을 구한다. 첫 번째는 표본만 만든다.
# 'Actual Frequency'가 실제 클럭이고, 이 항목이 없는 윈도우에서는 기준 클럭 × 성능(%)으로 구한다.
# 'Processor Frequency'는 윈도우가 요청한 클럭이라 쓰지 않는다(제한을 걸면 이 값도 내려가서 제한이 두 번 곱해진다).
# Util = 작업 관리자와 같은 사용률, Busy = 쉬지 않고 일한 시간의 비율(클럭이 낮아도 줄지 않아서 부하가 걸렸는지 볼 때 쓴다)
function Read-CpuCounters {
    param($Prev)
    $r = @{ Sample = $null; MHz = -1; Fast = -1; Util = -1; Busy = -1 }
    try {
        $now = (New-Object System.Diagnostics.PerformanceCounterCategory('Processor Information')).ReadCategory()
        $perf = $now['% processor performance']; $act = $now['actual frequency']
        if (-not $perf) { return $r }
        $r.Sample = $now
        if (-not $Prev) { return $r }
        $calc = {
            param([string]$item, [string]$n)
            $a = $Prev[$item]; $b = $now[$item]
            if (-not $a -or -not $b -or -not $a[$n] -or -not $b[$n]) { return -1 }
            return [System.Diagnostics.CounterSample]::Calculate($a[$n].Sample, $b[$n].Sample)
        }
        $nominal = Get-NominalMHz
        foreach ($n in @($perf.Keys)) {
            $mhz = if ($act) { [int](& $calc 'actual frequency' $n) } else { 0 }
            if ($mhz -le 0) { $mhz = [int]($nominal * (& $calc '% processor performance' $n) / 100) }
            if ($mhz -le 0 -or $mhz -gt 9000) { continue }
            if ($n -eq '_total') { $r.MHz = $mhz }
            elseif ($n -notmatch 'total' -and $mhz -gt $r.Fast) { $r.Fast = $mhz }   # 가장 빠른 코어
        }
        $u = & $calc '% processor utility' '_total'; $b = & $calc '% processor time' '_total'
        if ($u -ge 0) { $r.Util = [int][math]::Min(100, $u) }
        if ($b -ge 0) { $r.Busy = [int][math]::Min(100, $b) }
    } catch { }
    return $r
}

# 위 방법이 안 되는 PC에서 쓰는 예비 방법(한 번에 0.3초쯤 걸리고, 처음에는 10초 가까이 걸린다)
function Read-CpuWmi {
    $r = @{ MHz = -1; Fast = -1; Util = -1; Busy = -1 }
    try {
        $c = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'" -ErrorAction Stop |
            Select-Object -First 1
        if ($c) {
            $mhz = if ($c.ActualFrequency -gt 0) { [int]$c.ActualFrequency } else { [int]((Get-NominalMHz) * $c.PercentProcessorPerformance / 100) }
            if ($mhz -gt 0) {
                $r.MHz = $mhz
                $r.Util = [int][math]::Min(100, $c.PercentProcessorUtility)
                $r.Busy = [int][math]::Min(100, $c.PercentProcessorTime)
            }
        }
    } catch { }
    return $r
}

# 온도를 물어볼 SSD 목록. 하드디스크·USB 외장 디스크는 뺀다(잠든 디스크를 깨우지 않게).
function Get-SsdList {
    $list = @()
    try {
        foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
            if ("$($d.MediaType)" -eq 'HDD' -or "$($d.BusType)" -eq 'USB') { continue }
            $no = 0
            if (-not [int]::TryParse("$($d.DeviceId)", [ref]$no)) { $no = 99 }
            $list += [pscustomobject]@{ No = $no; Name = "$($d.FriendlyName)"; Disk = $d }
        }
    } catch { }
    return @($list | Sort-Object No)
}

function Read-SsdTemps {
    param($List)
    $out = @()
    foreach ($x in @($List)) {
        if (-not $x) { continue }
        try {
            $rc = $x.Disk | Get-StorageReliabilityCounter -ErrorAction Stop
            if ($rc.Temperature -gt 0) { $out += [pscustomobject]@{ No = $x.No; Name = $x.Name; Temp = [int]$rc.Temperature } }
        } catch { }
    }
    return $out
}

# 메인보드 온도 센서(ACPI)
function Read-ZoneTemps {
    $zones = @()
    try {
        foreach ($z in @(Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop)) {
            $k = if ($z.HighPrecisionTemperature) { $z.HighPrecisionTemperature / 10 } else { $z.Temperature }
            $t = [int][math]::Round($k - 273.15)
            if ($t -gt 0 -and $t -lt 120) { $zones += $t }
        }
    } catch { }
    return $zones
}

# 명령줄에서 한 번만 읽을 때: 0.5초 사이의 평균
function Read-CpuOnce {
    $a = Read-CpuCounters $null
    Start-Sleep -Milliseconds 500
    $v = Read-CpuCounters $a.Sample
    if ($v.MHz -le 0) { $v = Read-CpuWmi }
    return $v
}

$CpuLoop = {
    $prev = $null; $bad = 0; $n = 0
    while (-not $Live.Stop) {
        $v = $null
        if ($bad -lt 3) {
            $first = ($null -eq $prev)
            $v = Read-CpuCounters $prev
            $prev = $v.Sample
            if ($v.MHz -gt 0) { $bad = 0 }
            else { if (-not ($first -and $prev)) { $bad++ }; $v = $null }   # 세 번 잇달아 못 읽으면 예비 방법으로 바꾼다
        } else { $v = Read-CpuWmi }
        if ($v) {
            $Live.MHz = $v.MHz; $Live.Fast = $v.Fast; $Live.Util = $v.Util; $Live.Busy = $v.Busy
            $Live.Tick = [Environment]::TickCount
            $n++
            $Live.Seq = $n   # 새로 읽을 때마다 번호가 하나씩 올라간다
        }
        # 보통 2초마다. 첫 값은 빨리, '클럭 확인' 중에는 1초마다
        $steps = if (-not $v) { 5 } elseif ($Live.Quick) { 10 } else { 20 }
        for ($i = 0; $i -lt $steps -and -not $Live.Stop; $i++) { Start-Sleep -Milliseconds 100 }
    }
}

$DiskLoop = {
    $n = 0; $list = @()
    while (-not $Live.Stop) {
        if ($n % 6 -eq 0) { $list = Get-SsdList }   # 디스크 목록은 1분마다, 온도는 10초마다
        $Live.Zones = @(Read-ZoneTemps)
        $Live.Disks = @(Read-SsdTemps $list)
        $n++
        for ($i = 0; $i -lt 100 -and -not $Live.Stop; $i++) { Start-Sleep -Milliseconds 100 }
    }
}

function Start-LiveReader {
    $script:Live = [hashtable]::Synchronized(@{ Stop = $false; Quick = $false; Seq = 0; Tick = $null; MHz = $null; Fast = $null; Util = $null; Busy = $null; Disks = $null; Zones = $null })
    $script:LivePs = @()
    foreach ($loop in @($CpuLoop, $DiskLoop)) {
        # 읽기 함수를 백그라운드 쪽에 같은 이름의 함수로 등록해 두고 부른다
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        foreach ($f in 'Get-NominalMHz', 'Read-CpuCounters', 'Read-CpuWmi', 'Get-SsdList', 'Read-SsdTemps', 'Read-ZoneTemps') {
            $iss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($f, (Get-Command $f -CommandType Function).Definition)))
        }
        $rs = [runspacefactory]::CreateRunspace($iss)
        $rs.Open()
        $rs.SessionStateProxy.SetVariable('Live', $script:Live)
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript($loop)
        [void]$ps.BeginInvoke()
        $script:LivePs += $ps
    }
}

function Stop-LiveReader {
    if (-not $script:LivePs) { return }
    $script:Live.Stop = $true
    # 읽는 도중이면 멈출 때까지 기다리지 않는다(창을 닫을 때 몇 초씩 걸리지 않게). 프로그램이 끝나면 같이 끝난다.
    foreach ($ps in $script:LivePs) { try { [void]$ps.BeginStop($null, $null) } catch { } }
    $script:LivePs = $null
}

# ---------- 클럭 확인(12초) ----------
# CPU에 잠깐 부하를 걸고 실제 클럭이 어디까지 올라가는지 잰다. 제한이 정말 듣는지 게임·벤치마크 없이 바로 알 수 있다.
# 코어 하나만 쓸 때(부스트가 가장 높이 올라가는 때)와 모두 쓸 때를 6초씩 따로 잰다. 모두 쓸 때만 재면 전력 한도 때문에
# 원래 클럭이 낮아서, 제한이 듣지 않아도 듣는 것처럼 보일 수 있다.
# 창이 버벅이지 않게 스레드 하나는 남겨 두고 낮은 우선순위로 돌린다. 창이 멈추더라도 30초 뒤에는 스스로 끝난다.
# 하나만 돌릴 때는 보통 우선순위로 둔다(성능 코어와 효율 코어가 섞인 CPU에서 효율 코어로 밀려나지 않게).
function Start-CpuLoad([int]$threads = 0) {
    $priority = if ($threads -eq 1) { 'Normal' } else { 'BelowNormal' }
    if ($threads -le 0) { $threads = [math]::Max(1, [Environment]::ProcessorCount - 1) }
    $flag = [hashtable]::Synchronized(@{ Stop = $false })
    try {
        # 계산만 하므로 명령이 하나도 없는 빈 환경에서 돌린다(만드는 데 걸리는 시간이 짧아서 창이 멈추지 않는다)
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::Create()
        $iss.LanguageMode = [System.Management.Automation.PSLanguageMode]::FullLanguage
        $pool = [runspacefactory]::CreateRunspacePool($iss)
        [void]$pool.SetMaxRunspaces($threads)
        $pool.Open()
        $jobs = @()
        for ($t = 0; $t -lt $threads; $t++) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript({
                param($Flag, [int]$MaxMs, [string]$Priority)
                $me = [System.Threading.Thread]::CurrentThread
                $me.Priority = $Priority
                try {
                    $sw = [System.Diagnostics.Stopwatch]::StartNew(); $x = 0
                    while (-not $Flag.Stop -and $sw.ElapsedMilliseconds -lt $MaxMs) {
                        for ($i = 0; $i -lt 50000; $i++) { $x = ($x * 31 + $i) % 1000003 }
                    }
                } finally { $me.Priority = 'Normal' }
            }).AddArgument($flag).AddArgument(30000).AddArgument($priority)
            $jobs += [pscustomobject]@{ Ps = $ps; Handle = $ps.BeginInvoke() }
        }
    } catch { $flag.Stop = $true; throw }   # 시작하다 실패하면 이미 시작한 것도 멈춘다
    return [pscustomobject]@{ Flag = $flag; Pool = $pool; Jobs = $jobs }
}

function Stop-CpuLoad($load) {
    if (-not $load) { return }
    $load.Flag.Stop = $true   # 이 표시를 보고 스스로 끝난다
    # PC가 아주 바쁘면 조금 늦게 끝날 수 있다. 창이 멈추지 않게 0.3초까지만 기다리고, 나머지는 알아서 끝나게 둔다.
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 300 -and @($load.Jobs | Where-Object { -not $_.Handle.IsCompleted }).Count) { Start-Sleep -Milliseconds 20 }
    foreach ($j in $load.Jobs) { try { if ($j.Handle.IsCompleted) { $j.Ps.Dispose() } } catch { } }
    try { [void]$load.Pool.BeginClose($null, $null) } catch { }
}

# 실제 클럭이 제한을 넘었는지. 잴 때의 오차(2%)와 클럭이 조금씩 오르내리는 폭(40MHz)은 봐준다.
function Test-OverLimit([int]$mhz, [int]$limit) { return ($limit -gt 0 -and $mhz -gt ($limit * 1.02 + 40)) }

# 부하를 걸고 실제 클럭을 잰다(끝날 때까지 12초쯤 기다린다. 창에서는 멈추지 않게 Step-LimitCheck 가 나눠서 한다).
# One = 코어 하나만 쓸 때 가장 빠른 코어, All = 모든 코어를 쓸 때 평균. 둘 다 MHz 목록이고, 못 잰 값은 0 이하.
function Measure-CpuClock {
    $got = @{ One = @(); All = @() }
    foreach ($phase in 'One', 'All') {
        $load = if ($phase -eq 'One') { Start-CpuLoad 1 } else { Start-CpuLoad }
        try {
            Start-Sleep -Milliseconds 2000
            $a = Read-CpuCounters $null
            for ($i = 0; $i -lt 4; $i++) {
                Start-Sleep -Milliseconds 1000
                $v = Read-CpuCounters $a.Sample; $a = $v
                if ($phase -eq 'One') { $got.One += [int]$v.Fast }
                else { if ($v.MHz -le 0) { $v = Read-CpuWmi }; $got.All += [int]$v.MHz }
            }
        } finally { Stop-CpuLoad $load }
    }
    return $got
}

# 잰 값들 가운데 대표값. 가장 높은 값 하나는 튄 값일 수 있어서, 셋 이상이면 두 번째로 높은 값을 쓴다.
function Get-TopClock([int[]]$values) {
    $v = @($values | Sort-Object -Descending)
    if ($v.Count -ge 3) { return $v[1] }
    if ($v.Count) { return $v[0] }
    return 0
}

# 잰 값으로 결과를 정한다. Kind: ok(제한을 넘지 않음) / over(제한이 듣지 않음) / info(제한이 없어서 비교만) / fail(못 잼)
# $one·$all = 코어 하나만 쓸 때·모두 쓸 때 잰 값들, $limit = 제한(없으면 0), $title = 적용 중인 방법 이름(없으면 빈 글자)
# $free = 제한이 없을 때 잰 결과(없으면 $null), $modeTip = 전원 모드가 제한을 바꾸고 있을 때 그것을 알리는 글(없으면 빈 글자),
# $modeCap = 그때 전원 모드가 정한 상한(없으면 0)
function Get-CheckResult([int[]]$one, [int[]]$all, [int]$limit, [string]$title, $free, [string]$modeTip = '', [int]$modeCap = 0) {
    $o = @($one | Where-Object { $_ -gt 0 }); $a = @($all | Where-Object { $_ -gt 0 })
    $r = [pscustomobject]@{ Kind = 'fail'; One = 0; All = 0; Text = '클럭을 재지 못했어요. 잠시 뒤 다시 눌러 보세요.' }
    if ($a.Count -lt 2) { return $r }
    $r.All = Get-TopClock $a
    if ($o.Count -ge 2) { $r.One = Get-TopClock $o }   # 코어별 클럭을 못 읽는 PC에서는 0
    $top = [math]::Max($r.One, $r.All)
    if (Test-OverLimit $top $modeCap) { $modeTip = '' }   # 전원 모드가 정한 상한마저 넘으면 전원 모드 탓이 아니다
    $got = if ($r.One) { '코어 하나만 쓸 때 {0:N0}MHz, 모두 쓸 때 {1:N0}MHz' -f $r.One, $r.All } else { '부하를 걸면 {0:N0}MHz' -f $r.All }
    $was = ''
    if ($free -and [math]::Max($free.One, $free.All) -gt $top) {
        $was = if ($free.One) { "`n적용 전에는 {0:N0}MHz, {1:N0}MHz였어요." -f $free.One, $free.All } else { "`n적용 전에는 {0:N0}MHz였어요." -f $free.All }
    }
    if (Test-OverLimit $top $limit) {
        $r.Kind = 'over'
        $r.Text = if ($modeTip) { "{1}까지 올라가요. 제한은 {0:N0}MHz예요.`n{2}" -f $limit, $got, $modeTip }
                  else { "제한({0:N0}MHz)이 듣지 않는 것 같아요. 다른 방법을 써 보세요.`n{1}까지 올라가요." -f $limit, $got }
    } elseif ($limit -gt 0) {
        $r.Kind = 'ok'
        $r.Text = '제한({0:N0}MHz)을 넘지 않아요. {1}까지 올라가요.' -f $limit, $got
        if ($top -lt ($limit * 0.85)) { $r.Text += "`n" + $(if ($modeTip) { $modeTip } else { '제한보다 많이 낮아요. 온도나 전력 한도에 먼저 걸렸을 수 있어요.' }) } else { $r.Text += $was }
    } elseif ($title) {
        $r.Kind = 'info'
        $r.Text = '이 설정에서는 {0}까지 올라가요.' -f $got
        $r.Text += $was
    } else {
        $r.Kind = 'info'
        $r.Text = "지금은 제한이 없어요. {0}까지 올라가요.`n버튼으로 적용한 뒤 다시 눌러 비교해 보세요." -f $got
    }
    return $r
}

# ---------- 안내 글 ----------
$BiosGuide = @'
[바이오스에서 전력 제한 거는 법 - Firebat F1 (7640HS / H255 공통)]

※ Firebat F1 기준입니다. 같은 CPU를 쓰더라도 다른 기기는 메뉴 이름과 고를 수 있는 값이 다릅니다.
   F1이 아니면 그대로 따라 하지 말고, 쓰는 기기의 설명서나 제조사 안내를 먼저 확인하세요.
※ 이 단계는 선택입니다. 프로그램의 버튼만으로 충분하면 하지 않아도 됩니다.
※ 바이오스는 잘못 바꾸면 화면이 안 나오거나 부팅이 안 될 수 있어요.
   아래에 적힌 항목만, 한 번에 하나씩 바꾸고 본인 책임으로 진행하세요.

윈도우 전원 설정에는 W(와트) 제한 항목이 없어서, W 제한은 바이오스에서 겁니다.
게임·인코딩처럼 여러 코어를 오래 쓰는 작업의 온도를 낮추는 데 효과가 큽니다.
한 번 해 두면 계속 유지돼요.

1) 이 프로그램의 '바이오스로 재부팅'을 누르거나, 켤 때 Del 키를 연타합니다.
2) 오른쪽 화살표로 Advanced 탭으로 갑니다.
3) AMD CBS 메뉴가 안 보이면 Ctrl + F1 을 누릅니다(숨은 메뉴가 나옵니다).
4) AMD CBS → SMU Common Options → System Configuration → 35W
   (35W는 이 CPU들의 AMD 사양 최저값입니다.)
5) F10(Save & Exit)으로 저장하고 재부팅합니다.

[선택] 부스트를 바이오스에서 끄기
   AMD CBS → CPU Common Options → Core Performance Boost → Disabled
   - 이 프로그램의 '부스트 끄기 (99%)'와 같은 효과라서, 그 버튼을 쓴다면 하지 않아도 됩니다.
   - 이 항목을 끄면 부스트가 아예 꺼집니다. 이 프로그램에서 기본 클럭보다 높은
     '최대 클럭 제한'(게임 값 등)을 쓰려면 끄지 마세요.

[주의]
- 위 항목 말고 다른 메뉴는 건드리지 마세요. 특히 메모리 속도·전압 같은 항목을 바꾸면
  화면이 안 나올 수 있습니다.
- 바꾼 뒤 쉬는 중인데도 온도가 전보다 높거나 오르내리면, 바이오스를 기본값으로 되돌리고
  (Save & Exit 탭의 Restore Defaults 또는 Load Optimized Defaults) 이 프로그램의 버튼만 쓰세요.
- 온도 제한은 기본값 그대로 두세요.
- 바이오스 업데이트는 제조사가 직접 준 파일이 아니면 하지 마세요.
  다른 모델용 파일을 올리면 고장 날 수 있습니다.

[바꾼 뒤 화면이 안 나오면 - 바이오스 초기화]
※ 윈도우의 '장치 암호화(BitLocker)'가 켜져 있으면, 바이오스를 바꾸거나 초기화한 뒤
   복구 키를 묻는 화면이 나올 수 있습니다. 설정 > 개인 정보 및 보안 > 장치 암호화에서
   켜져 있는지 보고, 켜져 있으면 복구 키를 먼저 확인해 두세요(마이크로소프트 계정의
   '장치' 항목에서 볼 수 있습니다).
1) 전원 어댑터를 뽑습니다.
2) 본체를 열어 메인보드의 동전 배터리 선(커넥터)을 뽑습니다.
3) 10분 넘게 기다렸다가 다시 꽂고 켭니다. 화면이 나올 때까지 평소보다 오래 걸릴 수 있습니다.
'@

$Checklist = @'
[갑자기 안 켜지는 고장을 줄이려면]
작은 미니PC는 열이 쉽게 쌓여서, 오래 뜨겁게 쓰면 부품 수명에 좋지 않습니다.
F1은 상판이 막힌 구조라 상판 쪽(SSD)이 특히 뜨거워지기 쉽습니다.

[소프트웨어로 할 수 있는 것 - 이 프로그램]
- '부스트 끄기 (99%)': 가장 간단합니다. 쉬는 중 전력과 온도가 크게 줄어듭니다.
- '최대 클럭 제한': 성능을 덜 잃으면서 온도를 낮추고 싶을 때 씁니다.
  값을 낮출수록 시원하고, 높일수록 빠릅니다.
- 여러 코어를 오래 쓰는 작업(게임·인코딩)의 온도는 클럭보다 전력(W)의 영향을 더 받습니다.
  이런 작업에서는 클럭을 기본 클럭 근처로만 제한해서는 온도가 별로 안 내려갈 수 있어요.
  값을 더 낮추거나, 바이오스에서 전력 제한(Firebat F1은 35W)을 같이 걸면 효과가 큽니다.
  ('바이오스 설정 방법' 참고. 바이오스는 선택이고, 주의 사항을 먼저 읽으세요.)

[하드웨어로 할 수 있는 것]
- 상단에 팬을 다는 교체 케이스나 서멀구리스를 다시 바르는 것으로 온도를 더 낮출 수 있습니다.
- 바닥 흡기구가 막히지 않게 받침을 대고, 위쪽에 바람이 잘 통하게 두세요.
  바닥 쪽에 받침형 팬을 두면 온도를 더 낮출 수 있습니다.
- 어댑터는 동봉품을 쓰고, 바꾼다면 전압·단자·용량이 같은 믿을 만한 제품으로 바꾸세요.
- 모니터 선을 더 꽂거나 바꿀 때는 전원을 끈 상태에서 하세요.
  켜진 채로 꽂으면 전원이 꺼지는 경우가 있습니다.

[이렇게 확인하세요]
- 이 프로그램의 'SSD 온도'가 60도를 넘으면 주의, 70도를 넘으면 높은 편입니다.
  무거운 작업을 마친 뒤 괄호 안의 '최고' 온도를 확인해 보세요(창을 연 뒤 가장 높았던 값).
  SSD가 느려지기 시작하는 온도는 제품마다 다르고, 보통 70~80도대입니다.
- 상판이 손으로 만져서 뜨거우면 통풍이나 쿨링을 보강하세요.
- CPU 온도를 정확히 보려면 HWiNFO(무료) 같은 모니터링 프로그램을 쓰세요.
  윈도우 기능만으로는 CPU 온도를 정확히 읽기 어렵습니다.
- 무거운 작업 중 온도가 계속 높게 붙어 있으면 클럭 값을 더 낮추거나 전력 제한을 함께 쓰세요.

[화면이 안 나오거나 안 켜질 때]
- 전원 불은 들어오는데 화면이 안 나오면, 선을 모두 뽑았다가 HDMI와 DP를 바꿔 가며
  다시 연결해 보세요.
- 바이오스를 바꾼 뒤부터 그렇다면 바이오스를 초기화합니다('바이오스 설정 방법' 맨 아래 참고).
- 전원 어댑터를 뽑은 뒤 SSD를 빼고, 다시 켰을 때 바이오스 화면이 나오는지도 확인해 보세요.
- 그래도 안 되면 더 만지지 말고 판매처에 교환·환불을 문의하세요.
  반품 기한이 지나기 전에 하는 것이 좋습니다.
'@

# ---------- 화면 ----------
# 배율이 100%가 아닌 화면(4K 등)에서 창이 흐리게 늘어나지 않게 한다. 이 구성 요소를 불러오면 윈도우가 이 프로그램을
# '배율을 스스로 맞추는 프로그램'으로 다룬다. 첫 창을 만들기 전에 불러야 하고, 안 되면 전처럼 흐릿하게 보일 뿐이다.
function Enable-SharpWindow {
    try { Add-Type -AssemblyName PresentationCore; [void][System.Windows.Media.PixelFormats]::Default } catch { }
}

# 화면 배율(1 = 100%, 1.5 = 150%)
function Get-UiScale {
    if ($script:FakeDpi) { return ($script:FakeDpi / 96.0) }   # 시험용
    try {
        $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
        try { $d = [double]$g.DpiX } finally { $g.Dispose() }
        if ($d -ge 96 -and $d -le 480) { return ($d / 96.0) }
    } catch { }
    return 1.0
}

# 글자 크기를 칸 크기와 같은 비율로 키운다(픽셀로 정해서 배율이 달라도 줄바꿈이 같게)
function New-UiFont([double]$pt, [bool]$bold = $false) {
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    return (New-Object System.Drawing.Font('Malgun Gothic', [single]($pt * 96 / 72 * $script:UiScale), $style, [System.Drawing.GraphicsUnit]::Pixel))
}

# 창이 놓인 화면에서 작업 표시줄을 뺀 자리
function Get-WorkArea($control) {
    if ($script:FakeWorkArea) { return $script:FakeWorkArea }   # 시험용
    return [System.Windows.Forms.Screen]::FromControl($control).WorkingArea
}

# 안내 글 창의 크기: 화면 배율만큼 키우되 화면 안에 들어가게
function Get-TextWindowSize($area) {
    return New-Object System.Drawing.Size([int][math]::Min(700 * $script:UiScale, $area.Width * 0.9), [int][math]::Min(600 * $script:UiScale, $area.Height * 0.85))
}

function Show-TextWindow([string]$title, [string]$text) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title
    $f.AutoScaleMode = 'None'
    $f.ClientSize = Get-TextWindowSize (Get-WorkArea $script:form)
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.KeyPreview = $true
    $f.Add_KeyDown({ if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $this.Close() } })   # Esc 로 닫기
    $f.StartPosition = 'CenterParent'
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = 'Vertical'; $tb.Dock = 'Fill'
    $tb.Font = $script:fN; $tb.BackColor = [System.Drawing.SystemColors]::Window
    $tb.Text = ($text -replace "`r?`n", "`r`n")
    $f.Controls.Add($tb)
    $f.Add_Shown({ $tb.SelectionStart = 0; $tb.SelectionLength = 0 })
    [void]$f.ShowDialog($script:form)
    $f.Dispose()
}

function New-Label([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $font = $null) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.UseMnemonic = $false
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $l.Font = $(if ($font) { $font } else { $script:fN })
    return $l
}

function New-Button([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $font = $null) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.UseMnemonic = $false
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.Font = $(if ($font) { $font } else { $script:fN })
    return $b
}

# 화면이 작아서 스크롤이 생긴 창이면, 결과가 나오는 맨 아래 줄이 보이게 내린다
function Show-StatusLine { try { if ($script:form.AutoScroll) { $script:form.ScrollControlIntoView($script:lblStatus) } } catch { } }

function Set-Status([string]$text, $color = $null) {
    $script:lblStatus.Text = $text
    $script:lblStatus.ForeColor = $(if ($color) { $color } else { [System.Drawing.SystemColors]::ControlText })
}

# 적용 중인 버튼은 초록 바탕에 ● 표시
function Set-ButtonOn($b, [bool]$on, [string]$text) {
    $b.Text = $(if ($on) { '● ' + $text } else { $text })
    if ($on) { $b.UseVisualStyleBackColor = $false; $b.BackColor = $script:cOn; $b.ForeColor = $script:cOnText }
    else { $b.BackColor = [System.Drawing.SystemColors]::Control; $b.ForeColor = [System.Drawing.SystemColors]::ControlText; $b.UseVisualStyleBackColor = $true }
}

# 숫자 칸의 글자를 MHz 값으로 바꾼다. 숫자가 아니거나 범위 밖이면 $null (고쳐 쓰지 않는다)
function ConvertTo-ClockValue([string]$text) {
    $clean = ("$text" -replace '[,\s]', '')
    if ($clean -notmatch '^[0-9]{1,6}$') { return $null }   # 0-9 만 받는다(전각 숫자 등은 숫자로 바꾸지 못하므로)
    $n = [int]$clean
    if ($n -lt $script:Cpu.Min -or $n -gt $script:Cpu.Max) { return $null }
    return $n
}

# 슬라이더와 숫자 칸을 같은 값으로 맞춘다(범위를 벗어나면 가장 가까운 값으로)
function Set-ClockControls([int]$mhz) {
    $v = [math]::Max([int]$script:Cpu.Min, [math]::Min([int]$script:Cpu.Max, $mhz))
    $script:Syncing = $true
    try {
        $script:txtClock.Text = "$v"
        $t = [int][math]::Round($v / 100.0)
        $script:tbClock.Value = [math]::Max($script:tbClock.Minimum, [math]::Min($script:tbClock.Maximum, $t))
    } finally { $script:Syncing = $false }
    Update-ApplyButton
}

# '적용' 버튼의 초록 표시: 숫자 칸의 값이 지금 적용된 직접 값과 같을 때만 켠다
function Update-ApplyButton {
    $n = ConvertTo-ClockValue $script:txtClock.Text
    Set-ButtonOn $script:btnApply ($script:AppliedCustom -gt 0 -and $null -ne $n -and $n -eq $script:AppliedCustom) '적용'
}

# 속도 막대: 0 ~ 눈금 끝까지가 CPU 클럭. 파란 부분이 지금 실제 클럭, 빗금 부분이 제한으로 막힌 구간.
function Write-SpeedBar($g, [int]$w, [int]$h) {
    $max = [double]$script:ScaleMax
    if ($max -le 0) { return }
    $barH = [int]($h * 16 / 34)
    $k = $h / 34.0
    $bw = $w - 1
    $g.FillRectangle($script:brTrack, 0, 0, $bw, $barH)
    $lim = [double]$script:BarLimit
    $lx = -1
    if ($lim -gt 0 -and $lim -lt $max) {
        $lx = [int]($lim / $max * $bw)
        $g.FillRectangle($script:brLocked, $lx, 0, $bw - $lx, $barH)
    }
    $mhz = [double]$script:BarActual
    $fw = if ($mhz -gt 0) { [int]([math]::Min(1.0, $mhz / $max) * $bw) } else { 0 }
    if ($fw -gt 0) { $g.FillRectangle($script:brFill, 0, 0, $fw, $barH) }
    $g.DrawRectangle($script:penBorder, 0, 0, $bw, $barH)
    if ($lx -ge 0) {
        $g.DrawLine($script:penLimit, $lx, 0, $lx, $barH)
        $txt = '제한 {0:0.0#}GHz' -f ($lim / 1000)
        $sz = $g.MeasureString($txt, $script:fT)
        $tx = if (($bw - $lx) -gt ($sz.Width + 8 * $k)) { $lx + 4 * $k } else { $lx - $sz.Width - 4 * $k }
        # 파란 막대가 글자까지 와 있으면 글자 뒤에 밝은 바탕을 깐다(안 그러면 글자가 묻힌다)
        if ($fw -gt $tx) { $g.FillRectangle($script:brTrack, [int]$tx, 2, [int]$sz.Width, ($barH - 3)) }
        $g.DrawString($txt, $script:fT, $script:brLimitText, [single]$tx, [single](($barH - $sz.Height) / 2 + 1))
    }
    # 눈금: 1GHz마다
    for ($t = 0; $t -le $max; $t += 1000) {
        $x = [int]($t / $max * $bw)
        $g.DrawLine($script:penBorder, $x, $barH, $x, [int]($barH + 3 * $k))
        $lab = if ($t -eq 0) { '0' } elseif (($t + 1000) -gt $max) { '{0}GHz' -f [int]($t / 1000) } else { '{0}' -f [int]($t / 1000) }
        $sz = $g.MeasureString($lab, $script:fT)
        $px = [math]::Max(0, [math]::Min($bw - $sz.Width, $x - $sz.Width / 2))
        $g.DrawString($lab, $script:fT, $script:brTick, [single]$px, [single]($barH + 3 * $k))
    }
}

function Update-StateUI([bool]$SyncControls = $false) {
    $script:LastStateTick = [Environment]::TickCount
    $script:PlanStamp = Get-PlanStamp   # 이 뒤에 전원 계획이 바뀌면 다시 읽으려고 적어 둔다
    try {
        $st = Get-CurrentState
        $mode = Get-StateMode $st
        $freqTxt = if ($st.MaxFreq -gt 0) { '{0:N0}MHz' -f $st.MaxFreq } else { '제한 없음' }
        $boostTxt = if ($BoostNames.ContainsKey($st.Boost)) { $BoostNames[$st.Boost] } else { '알 수 없음' }
        $stateTxt = if ($st.MaxState -ge 0) { "$($st.MaxState)%" } else { '알 수 없음' }
        $planName = if ($st.IsMine) { $AppName } else { $st.Name }   # 우리 계획 이름은 직접 쓴다(다른 언어 윈도우에서 깨져 읽힐 수 있어서)
        $script:lblDetail.Text = "전원 계획: $planName  ·  부스트 $boostTxt  ·  최대 $stateTxt  ·  주파수 $freqTxt"
        switch ($mode.Kind) {
            'boostoff' {
                $script:lblMode.Text = if ((Get-BoostOffMHz) -gt 0) { '● 적용 중: 부스트 끄기 (99%) → 기본 클럭 약 {0:0.0}GHz까지' -f ((Get-BoostOffMHz) / 1000) }
                                       else { '● 적용 중: 부스트 끄기 (99%)' }
                $script:lblMode.ForeColor = $script:cGreen
            }
            'clock' {
                $script:lblMode.Text = ('● 적용 중: 최대 클럭 {0:N0}MHz 제한' -f $mode.MaxFreq)
                $script:lblMode.ForeColor = $script:cGreen
            }
            'custom' {
                $script:lblMode.Text = '적용 중: 이 프로그램 전원 계획 (값을 직접 바꾼 상태)'
                $script:lblMode.ForeColor = [System.Drawing.SystemColors]::ControlText
            }
            default {
                $script:lblMode.Text = '적용 안 함 · 윈도우 설정 그대로'
                $script:lblMode.ForeColor = [System.Drawing.SystemColors]::ControlText
                if ($st.HasMine) {
                    # 적용해 둔 설정이 있는데 윈도우 업데이트나 다른 프로그램이 전원 계획을 바꿔서 풀린 경우
                    $ps = Get-PlanState $GUID_MINE @(); $was = Get-ModeTitle (Get-StateMode $ps)
                    $script:lblMode.Text = "적용 안 함 · 다른 전원 계획을 쓰는 중이에요 (전에 적용: $was)"
                    $script:lblMode.ForeColor = $script:cWarn
                }
            }
        }
        $script:ModeTitle = Get-ModeTitle $mode
        $script:Paused = ($mode.Kind -eq 'none' -and $st.HasMine)
        $effect = Get-ModeEffect $st
        $script:ModeTip = $effect.Limit
        if ($effect.Cap -ne $script:ModeCap) { $script:OverCap = 0 }
        $script:ModeCap = $effect.Cap
        $script:IdleTip = $effect.Idle
        # 게임 모드용 값이 아직 안 맞춰져 있으면(예전 버전으로 적용한 설정 등) 다시 누르게 하고, 눌러도 안 되는 PC면 게임 모드를 끄게 한다
        $script:GameTip = ''; $script:GameNote = ''
        $script:GameMatters = ($script:HasGame -and $mode.Kind -eq 'clock')   # '부스트 끄기'는 게임 모드에서도 그대로다
        $loose = ($script:HasGame -and (Test-GameLoose $st))
        if ($script:HasGame) { $script:GameNote = Get-GameNote $st $loose }
        if ($loose -and -not (Test-GameModeOff)) {
            $script:GameTip = if ($script:GameTried) { "게임할 때는 제한이 풀릴 수 있어요. 윈도우 설정 > 게임에서 '게임 모드'를 꺼 주세요." }
                              else { '게임할 때는 제한이 풀릴 수 있어요. 쓰던 버튼을 한 번 더 누르면 게임 중에도 걸려요.' }
        }
        $newLimit = Get-LimitMHz $st
        $watch = ($mode.Kind -eq 'boostoff' -or $mode.Kind -eq 'clock')
        if ($newLimit -ne $script:BarLimit -or $watch -ne $script:WatchLimit) { $script:OverCount = 0 }   # 설정이 바뀌면 다시 센다
        $script:BarLimit = $newLimit
        $script:WatchLimit = $watch
        # 제한이 눈금 끝이거나 그보다 높으면 빨간 선이 보이게 눈금을 늘린다(제한이 낮아지면 다시 줄어든다)
        $need = if ($newLimit -ge $script:ScaleBase) { [int]([math]::Floor($newLimit / 500.0) * 500 + 500) } else { $script:ScaleBase }
        $script:ScaleMax = [int][math]::Max($need, $script:ScaleLive)
        Set-ButtonOn $script:btnBoostOff ($mode.Kind -eq 'boostoff') ([string]$script:btnBoostOff.Tag)
        $onChip = $false
        foreach ($b in $script:ChipButtons) {
            $isOn = ($mode.Kind -eq 'clock' -and $mode.MaxFreq -eq [int]$b.Tag.MHz)
            if ($isOn) { $onChip = $true }
            Set-ButtonOn $b $isOn ([string]$b.Tag.Title)
        }
        $script:AppliedCustom = if ($mode.Kind -eq 'clock' -and -not $onChip) { [int]$mode.MaxFreq } else { 0 }
        if ($SyncControls -and $mode.Kind -eq 'clock') { Set-ClockControls $mode.MaxFreq } else { Update-ApplyButton }
    } catch {
        $script:lblMode.Text = "상태를 읽지 못했어요: $(Get-Why $_)"
        $script:lblMode.ForeColor = $script:cBad
    }
    $script:bar.Invalidate()
}

# 백그라운드가 읽어 둔 값을 화면에 옮긴다(1초마다, 금방 끝남)
function Update-Live {
    $L = $script:Live
    if (-not $L) { return }
    # 15초 넘게 새 값이 없으면(절전에서 깨어난 직후 등) 옛 값을 보여 주지 않는다
    $stale = ($null -ne $L.Tick -and [math]::Abs([Environment]::TickCount - $L.Tick) -gt 15000)
    if ($null -eq $L.MHz -or $stale) { $script:lblClock.Text = '실제 CPU 클럭: 읽는 중…'; $script:BarActual = 0 }
    elseif ($L.MHz -le 0) { $script:lblClock.Text = '실제 CPU 클럭: 읽을 수 없음'; $script:BarActual = 0 }
    else {
        # 평균만 보면 코어 하나만 빠르게 도는 순간이 안 보여서, 가장 빠른 코어도 같이 적는다
        $more = @()
        if ($L.Fast -gt 0) { $more += ('가장 빠른 코어 {0:N0}' -f $L.Fast) }
        if ($L.Util -ge 0) { $more += "사용률 $($L.Util)%" }
        $script:lblClock.Text = ('실제 CPU 클럭: {0:N0} MHz' -f $L.MHz) + $(if ($more.Count) { '  (' + ($more -join ' · ') + ')' } else { '' })
        $script:BarActual = [int]$L.MHz
        # 눈금 끝보다 높게 나오면 눈금을 늘린다
        if ($script:BarActual -gt $script:ScaleMax) {
            $script:ScaleLive = [int]([math]::Ceiling($script:BarActual / 500.0) * 500)
            $script:ScaleMax = $script:ScaleLive
        }
        # 제한을 걸었는데 실제 클럭이 계속 그보다 높으면(새로 읽은 값 4번 연속) 이 PC에서는 제한이 듣지 않는 것
        $seq = $L.Seq
        if ($null -ne $seq -and $seq -ne $script:LastSeq) {
            $script:LastSeq = $seq
            $lim = $script:BarLimit
            if ($script:WatchLimit -and (Test-OverLimit $L.MHz $lim)) { $script:OverCount++ } else { $script:OverCount = 0 }
            if (Test-OverLimit $L.MHz $script:ModeCap) { $script:OverCap++ } else { $script:OverCap = 0 }
        }
    }
    $overLimit = ($script:OverCount -ge 4)
    $script:lblClock.ForeColor = $(if ($overLimit) { $script:cWarn } else { [System.Drawing.SystemColors]::ControlText })
    $script:bar.Invalidate()

    $d = $L.Disks
    if ($null -eq $d) { $script:lblSsd.Text = 'SSD 온도: 읽는 중…' }
    elseif (@($d).Count -eq 0) {
        $script:lblSsd.Text = 'SSD 온도: 읽을 수 없음'
        $script:lblSsd.ForeColor = [System.Drawing.SystemColors]::ControlText
    } else {
        # 창을 연 뒤 가장 높았던 온도를 디스크마다 기억한다(무거운 작업 뒤 한 번만 봐도 되게)
        foreach ($x in @($d)) {
            $k = "$($x.No)|$($x.Name)"
            if (-not $script:DiskMax.ContainsKey($k) -or $x.Temp -gt $script:DiskMax[$k]) { $script:DiskMax[$k] = $x.Temp }
        }
        # 디스크가 하나면 번호를 빼고, 셋 이상이면 한 줄에 들어가게 짧게 쓴다. 번호는 작업 관리자의 디스크 번호와 같다.
        $many = (@($d).Count -ge 3)
        $fmt = if ($many) { '디스크{0} {1}℃(최고 {2})' } elseif (@($d).Count -eq 1) { '{1}℃ (최고 {2}℃)' } else { '디스크{0} {1}℃ (최고 {2}℃)' }
        $parts = @($d) | ForEach-Object { $fmt -f $_.No, $_.Temp, $script:DiskMax["$($_.No)|$($_.Name)"] }
        $txt = 'SSD 온도: ' + ($parts -join $(if ($many) { ' / ' } else { '  /  ' }))
        if (@($d).Count -eq 1) { $txt += '   · 60℃ 주의 · 70℃ 높음' }
        $script:lblSsd.Text = $txt
        $names = (@($d) | ForEach-Object { '디스크{0}: {1}' -f $_.No, $_.Name }) -join "`r`n"
        if ($script:tip.GetToolTip($script:lblSsd) -ne $names) { $script:tip.SetToolTip($script:lblSsd, $names) }
        $max = (@($d) | Measure-Object -Property Temp -Maximum).Maximum
        $script:lblSsd.ForeColor = $(if ($max -ge 70) { $script:cBad } elseif ($max -ge 60) { $script:cWarn } else { [System.Drawing.SystemColors]::ControlText })
    }

    # 전원 모드가 정한 상한마저 계속 넘으면 전원 모드 탓이 아니므로 그 안내는 하지 않는다
    $modeTip = if ($script:OverCap -ge 4) { '' } else { $script:ModeTip }
    if ($modeTip -or $script:GameTip) {
        # 원인을 아는 경우는 그것부터 알린다('듣지 않는 것 같다'고 하면 멀쩡한 방법을 버리게 된다)
        $script:lblZone.Text = if ($modeTip) { $modeTip } else { $script:GameTip }
        $script:lblZone.ForeColor = $script:cWarn
    } elseif ($overLimit) {
        $script:lblZone.Text = if ($script:GameMatters -and -not (Test-GameModeOff)) { "제한보다 계속 높아요. 게임 중이면 윈도우 '게임 모드'를 끄고, 아니면 다른 방법을 써 보세요." }
                               else { '실제 클럭이 제한보다 계속 높아요. 이 PC에서는 듣지 않는 것 같으니 다른 방법을 써 보세요.' }
        $script:lblZone.ForeColor = $script:cWarn
    } elseif ($script:IdleTip) {
        $pm = Get-PowerModeName
        $script:lblZone.Text = "전원 모드$(if ($pm) { " '$pm'" }) 때문에 쉴 때도 클럭이 높아요. 설정 > 시스템 > 전원에서 '균형' 권장."
        $script:lblZone.ForeColor = $script:cWarn
    } else {
        $script:lblZone.ForeColor = $script:cGray
        $z = $L.Zones
        if ($null -eq $z) { $script:lblZone.Text = '' }
        elseif (@($z).Count -gt 0) { $script:lblZone.Text = '메인보드 온도(ACPI, 참고용): ' + ((@($z) | ForEach-Object { "$_℃" }) -join ' / ') }
        else { $script:lblZone.Text = 'CPU 온도는 윈도우로는 읽을 수 없어요. 정확한 값은 HWiNFO 같은 프로그램으로 확인하세요.' }
    }
}

# $action: 모드 객체(Set-Mode에 넘길 것) 또는 문자열 'restore'
function Invoke-ModeClick($action) {
    if ($script:Chk) { Stop-LimitCheck }   # 재는 중에 설정을 바꾸면 결과가 섞이므로 멈춘다
    $script:LastCheck = ''
    $script:form.UseWaitCursor = $true
    Set-Status $(if ($action -is [string]) { '되돌리는 중이에요…' } else { '적용하는 중이에요…' })
    $script:lblStatus.Refresh()
    try {
        if ($action -is [string] -and $action -eq 'restore') {
            $ok = Restore-Default
            if (-not $ok) { Set-Status '이 프로그램으로 바꾼 설정이 없어서 되돌릴 게 없어요.' }
            else { Set-Status (Get-RestoreText) $(if ($script:RestoreTo) { $script:cWarn } else { $script:cBlue }) }
        } else {
            Set-Mode $action
            # 처음 적용했는데 바로가기가 없으면 한 번 권한다(다음에 이 폴더를 못 찾는 일이 없게)
            $note = ''
            if ($script:NewPlan -and -not $DryRun) {
                try { if (-not [System.IO.File]::Exists((Join-Path (Get-DesktopFolder) "$AppName.lnk"))) { $note = "`n'바탕화면 바로가기'를 눌러 두면 다음에 찾기 쉬워요." } } catch { }
            }
            Set-Status (('적용했어요: {0}. 실제 클럭은 몇 초 안에 바뀝니다.' -f $action.Title) + $note) $script:cGreen
        }
        if ($DryRun -and $script:Log.Count -gt 0) {
            [void][System.Windows.Forms.MessageBox]::Show(("[시험 모드] 실제로는 바꾸지 않았어요. 실행할 명령:`n`n" + ($script:Log -join "`n")), $AppName)
        }
    } catch {
        Set-Status ('실패: ' + (Get-Why $_)) $script:cBad
    } finally {
        $script:form.UseWaitCursor = $false
    }
    Update-StateUI $true
    Show-StatusLine
}

# '클럭 확인' 버튼: 재기 시작하거나, 재는 중이면 멈춘다
function Start-LimitCheck {
    if ($script:Chk) { Stop-LimitCheck; Set-Status '클럭 확인을 멈췄어요.'; return }
    if (-not $script:Live) { return }
    Update-StateUI $false
    $script:LastCheck = ''
    $script:Live.Quick = $true
    # Phase 1 = 코어 하나, 2 = 모든 코어. Start 는 그 단계를 시작한 때.
    $script:Chk = @{ Phase = 1; Load = (Start-CpuLoad 1); Start = [Environment]::TickCount; Seq = $script:Live.Seq; One = @(); All = @() }
    $script:btnCheck.Text = '멈추기'
    Set-Status 'CPU에 잠깐 부하를 걸고 실제 클럭을 재는 중이에요…' $script:cBlue
    Show-StatusLine
}

function Stop-LimitCheck {
    $c = $script:Chk
    $script:Chk = $null
    if (-not $c) { return }
    if ($script:Live) { $script:Live.Quick = $false }
    try { Stop-CpuLoad $c.Load } catch { }
    try { $script:btnCheck.Text = [string]$script:btnCheck.Tag } catch { }
}

# 1초마다 불린다. 새로 읽은 값을 모으고, 단계마다 6초가 지나면 다음으로 넘어간다.
function Step-LimitCheck {
    $c = $script:Chk
    if (-not $c) { return }
    $sec = [math]::Abs([Environment]::TickCount - $c.Start) / 1000.0
    $L = $script:Live
    if ($L.Seq -ne $c.Seq) {
        $c.Seq = $L.Seq
        # 단계마다 처음 2초는 클럭이 자리 잡기 전이라 버린다
        if ($sec -ge 2.2) {
            if ($c.Phase -eq 1) { if ($L.Fast -gt 0) { $c.One += [int]$L.Fast } }
            elseif ($L.MHz -gt 0 -and ($L.Busy -lt 0 -or $L.Busy -ge 40)) { $c.All += [int]$L.MHz }   # 부하가 제대로 걸린 값만
        }
    }
    # 보통 6초. 읽기가 늦게 시작되는 PC에서는 값이 모일 때까지 조금 더 기다린다.
    $count = if ($c.Phase -eq 1) { $c.One.Count } else { $c.All.Count }
    $max = if ($c.Phase -eq 1) { 10 } else { 14 }
    if (($sec -lt 6 -or $count -lt 2) -and $sec -lt $max) {
        $left = if ($c.Phase -eq 1) { 12 - $sec } else { 6 - $sec }
        $what = if ($c.Phase -eq 1) { '코어 하나만 쓸 때' } else { '모든 코어를 쓸 때' }
        Set-Status ('CPU에 잠깐 부하를 걸고 실제 클럭을 재는 중이에요({0})… {1}초 남음' -f $what, [int][math]::Max(1, [math]::Ceiling($left))) $script:cBlue
        return
    }
    if ($c.Phase -eq 1) {
        Stop-CpuLoad $c.Load
        $c.Load = Start-CpuLoad
        $c.Phase = 2; $c.Start = [Environment]::TickCount; $c.Seq = $L.Seq
        return
    }
    Stop-LimitCheck
    $r = Get-CheckResult $c.One $c.All $script:BarLimit $script:ModeTitle $script:FreeRun $script:ModeTip $script:ModeCap
    if ($r.Kind -eq 'info' -and -not $script:ModeTitle) { $script:FreeRun = $r }   # 다음에 적용한 뒤 비교할 값
    $color = switch ($r.Kind) { 'ok' { $script:cGreen } 'over' { $script:cWarn } 'fail' { $script:cBad } default { $script:cBlue } }
    Set-Status $r.Text $color
    Show-StatusLine
    if ($r.Kind -ne 'fail') { $script:LastCheck = $r.Text -replace '\s*\n\s*', ' ' }
}

# 다른 곳(제어판, 윈도우 업데이트, 다른 프로그램)에서 전원 계획·전원 모드나 우리 계획의 값을 바꿨으면 화면을 다시 읽는다.
# 아래 줄에 남아 있던 '적용했어요'나 예전 확인 결과는 이제 맞지 않으므로 함께 바꾼다.
function Watch-PlanChange {
    $now = Get-PlanStamp
    if ($now -eq $script:PlanStamp) { return }
    $a = @("$($script:PlanStamp)" -split '\|'); $b = @($now -split '\|')
    $what = if ($b[0] -ne $a[0]) { '전원 계획이' } elseif ($b[1] -ne $a[1]) { '윈도우 전원 모드가' } else { '전원 계획의 값이' }
    $lost = ($b[0] -ne $a[0] -and $a[0] -eq $GUID_MINE)   # 우리 계획을 쓰다가 다른 계획으로 바뀌었는지
    $stopped = ''
    if ($script:Chk) { Stop-LimitCheck; $stopped = ' 클럭 확인은 멈췄어요.' }
    $script:LastCheck = ''
    Update-StateUI $false
    if ($lost -and $script:Paused) { Set-Status "다른 곳에서 전원 계획이 바뀌어서 제한이 풀렸어요. 다시 쓰려면 쓰던 버튼을 눌러 주세요.$stopped" $script:cWarn }
    else { Set-Status "다른 곳에서 $what 바뀌어서 지금 상태를 다시 읽었어요.$stopped" }
}

# 숫자 칸에 적힌 값으로 적용한다. 쓸 수 없는 값이면 고쳐 쓰지 않고 안내만 한다.
function Invoke-CustomApply {
    $n = ConvertTo-ClockValue $script:txtClock.Text
    if ($null -eq $n) {
        Set-Status ('적용하지 않았어요. {0}~{1} 사이의 MHz 숫자로 적어 주세요. (예: 4.5GHz → 4500)' -f $script:Cpu.Min, $script:Cpu.Max) $script:cBad
        try { [void]$script:txtClock.Focus(); $script:txtClock.SelectAll() } catch { }
        return
    }
    try { $m = New-ClockMode $n }
    catch { Set-Status ('실패: ' + (Get-Why $_)) $script:cBad; return }
    Invoke-ModeClick $m
}

# 오류에서 사람이 읽을 부분만. .NET 기능이 실패하면 PowerShell 이 앞에 '"2"개의 인수가 있는 …' 같은 말을 붙이는데, 그건 뺀다.
function Get-Why($e) { try { return $e.Exception.GetBaseException().Message } catch { return "$e" } }

# '상태 복사'로 내보낼 글(문의할 때 붙여 넣는 용도). 사용자·컴퓨터 이름은 넣지 않는다.
function Get-StateText {
    $cpu = $script:Cpu
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("[$AppName $AppVersion]")
    $spec = ''
    if ($cpu.Base -gt 0 -and $cpu.Boost -gt 0) { $spec = (' (기본 {0:0.0#}GHz / 부스트 {1:0.0#}GHz)' -f ($cpu.Base / 1000), ($cpu.Boost / 1000)) }
    elseif ($cpu.Base -gt 0) { $spec = (' (기본 {0:0.0#}GHz)' -f ($cpu.Base / 1000)) }
    $lines.Add("CPU: $($cpu.Name)$spec")
    $lines.Add('상태: ' + $script:lblMode.Text)
    $lines.Add($script:lblDetail.Text)
    $lines.Add($script:lblClock.Text)
    $lines.Add($script:lblSsd.Text)
    if ($script:lblZone.Text -and $script:lblZone.Text -notmatch '^CPU 온도는') { $lines.Add($script:lblZone.Text) }
    if ($script:LastCheck) { $lines.Add('클럭 확인: ' + $script:LastCheck) }
    $pm = Get-PowerModeName
    if ($pm) { $lines.Add("윈도우 전원 모드: $pm") }
    if ($script:GameNote) { $lines.Add($script:GameNote) }
    $os = ''
    try { $os = [string][Environment]::OSVersion.Version } catch { }
    if ($os) { $lines.Add("윈도우: $os") }
    return ($lines -join "`r`n")
}

function Copy-StateText {
    $t = Get-StateText
    if (-not $Snapshot) {
        try { [System.Windows.Forms.Clipboard]::SetText($t) }
        catch { Set-Status '복사하지 못했어요(다른 프로그램이 클립보드를 쓰는 중). 잠시 뒤 다시 눌러 주세요.' $script:cBad; return }
    }
    Set-Status '지금 상태를 복사했어요. 문의할 때 메모장 등에 붙여 넣으세요(Ctrl+V).' $script:cGreen
}

# 내려받기 페이지를 연다. 프로그램이 인터넷에 접속하지는 않고, 기본 브라우저에 주소만 넘긴다.
function Open-ReleasePage {
    if ($Snapshot) { Set-Status "[시험] $ReleaseUrl 을 열 차례예요."; return }
    # 관리자 권한 창에서 브라우저를 직접 띄우지 않도록 탐색기에 맡긴다
    try { Start-Process -FilePath $ExplorerExe -ArgumentList $ReleaseUrl -ErrorAction Stop }
    catch { Set-Status ('브라우저를 열지 못했어요. 주소: {0}' -f $ReleaseUrl) $script:cBad; return }
    Set-Status ('브라우저에서 내려받기 페이지를 열었어요. 지금 쓰는 버전은 {0}이에요.' -f $AppVersion) $script:cBlue
}

function New-Link([string]$text, [int]$x, [int]$y, [int]$w, [int]$h) {
    $l = New-Object System.Windows.Forms.LinkLabel
    $l.Text = $text
    $l.UseMnemonic = $false
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $l.Font = $script:fS
    $l.TextAlign = 'MiddleRight'
    $l.LinkBehavior = 'HoverUnderline'
    $l.LinkColor = $script:cLink; $l.ActiveLinkColor = $script:cLink; $l.VisitedLinkColor = $script:cLink
    return $l
}

# 바로가기를 둘 바탕화면. 관리자 권한으로 다시 띄운 창에서는 '처음 실행한 사용자'의 바탕화면이다.
function Get-DesktopFolder {
    $desk = ''
    if ($UserDesktop -and (Test-Path -LiteralPath $UserDesktop -PathType Container)) { $desk = $UserDesktop }
    if (-not $desk) { $desk = [Environment]::GetFolderPath('Desktop') }
    if ($desk -match '^[A-Za-z]:$') { $desk += '\' }   # 바탕화면이 드라이브 맨 위(D:\)인 경우
    return $desk
}

function New-DesktopShortcut {
    # 한글을 쓰지 않는 언어로 설정된 윈도우에서도 경로가 깨지지 않게 셸(탐색기) 쪽 기능으로 만든다
    $desk = Get-DesktopFolder
    $name = "$AppName.lnk"
    $file = Join-Path $desk $name
    $linkArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""
    $sh = New-Object -ComObject Shell.Application   # 이것부터 안 되는 PC에서는 파일을 건드리기 전에 멈춘다
    $had = [System.IO.File]::Exists($file); $old = $null
    try {
        if ($had) { $old = [System.IO.File]::ReadAllBytes($file) }   # 실패하면 되살리려고
        [System.IO.File]::WriteAllBytes($file, (New-Object byte[] 0))
        $lnk = $sh.NameSpace($desk).ParseName($name).GetLink
        $lnk.Path = $PsExe
        $lnk.Arguments = $linkArgs
        $lnk.WorkingDirectory = $AppDir
        $lnk.ShowCommand = 7
        $lnk.Description = '미니PC 발열 관리'
        $icon = Join-Path $SysDir 'powercpl.dll'
        if (Test-Path -LiteralPath $icon) { $lnk.SetIconLocation($icon, 0) }
        $lnk.Save()
        # 제대로 저장됐는지 다시 읽어 본다
        if ($sh.NameSpace($desk).ParseName($name).GetLink.Arguments -ne $linkArgs) { throw '저장한 내용이 달라요.' }
    } catch {
        # 눌러도 안 열리는 바로가기를 남기지 않는다. 전부터 있던 바로가기는 그대로 되살린다.
        $err = $_
        try { if ($old) { [System.IO.File]::WriteAllBytes($file, $old) } elseif (-not $had) { [System.IO.File]::Delete($file) } } catch { }
        throw $err
    } finally { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($sh) } catch { } }
}

# 윈도우 드라이브가 장치 암호화(BitLocker)로 보호되고 있는지. 알 수 없으면 $false.
function Test-DriveEncrypted {
    try {
        $v = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction Stop | Select-Object -First 1
        return ($v -and $v.ProtectionStatus -eq 1)
    } catch { return $false }
}

# 바이오스 화면으로 재부팅. 되면 $true. 첫 번째 시도가 이유 없이 거절되는 PC가 있어서 세 번까지 해 본다.
function Invoke-FirmwareRestart {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        for ($i = 0; $i -lt 3; $i++) {
            if ($i) { Start-Sleep -Milliseconds 700 }
            try { & $ShutdownExe /r /fw /t 0 2>&1 | Out-Null; if ($LASTEXITCODE -eq 0) { return $true } } catch { }
        }
    } finally { $ErrorActionPreference = $old }
    return $false
}

# 이미 켜져 있으면 그 창을 앞으로 부르고 $false 를 준다(창이 두 개 떠서 서로 다른 상태를 보여 주지 않게).
# 먼저 켠 창이 마침 닫히는 중이면 앞으로 나올 창이 없으므로, 다 닫히기를 기다렸다가 새로 연다.
function Enter-SingleWindow([int]$waitMs = 10000) {
    try {
        $isNew = $false
        # 부르는 신호를 먼저 만든다. 거의 동시에 두 번 실행해도 나중 것이 신호를 못 찾아 창을 또 띄우는 일이 없게.
        $script:ShowSignal = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, $ShowSignalName)
        $script:OneMutex = New-Object System.Threading.Mutex($true, 'Local\MiniPCCool_Window', [ref]$isNew)
        if ($isNew) { return $true }
        [void]$script:ShowSignal.Set()
        for ($i = 0; $i * 100 -lt $waitMs; $i++) {
            $free = $false
            try { $free = $script:OneMutex.WaitOne(100) }
            catch { $free = ($_.Exception.GetBaseException() -is [System.Threading.AbandonedMutexException]) }   # 먼저 켠 쪽이 갑자기 끝났어도 자리는 넘어온다
            if ($free) { return $true }
            if (-not $script:ShowSignal.WaitOne(0)) { break }   # 먼저 켠 창이 신호를 받았다(곧 앞으로 나온다)
            [void]$script:ShowSignal.Set()                      # 아직 받지 않았으면 신호를 도로 놓고 더 기다린다
        }
        Exit-SingleWindow
        return $false
    } catch { return $true }   # 확인하지 못하면 그냥 연다
}

# 창을 닫자마자 표시를 거둔다. 프로그램이 완전히 끝나기까지 1~2초 걸릴 수 있는데, 그사이 다시 실행하면
# '이미 켜져 있다'고 보고 아무 창도 뜨지 않기 때문이다.
function Exit-SingleWindow {
    if (-not $script:OneMutex) { return }
    try { $script:OneMutex.ReleaseMutex() } catch { }
    foreach ($o in @($script:ShowSignal, $script:OneMutex)) { try { if ($o) { $o.Dispose() } } catch { } }
    $script:OneMutex = $null; $script:ShowSignal = $null
}

function Show-WindowOnTop {
    $f = $script:form
    if ($f.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $f.WindowState = [System.Windows.Forms.FormWindowState]::Normal }
    $f.TopMost = $true; $f.Activate(); $f.TopMost = $false
}

function Save-WindowImage([string]$path) {
    $f = $script:form
    $f.Refresh()
    $bmp = New-Object System.Drawing.Bitmap($f.Width, $f.Height)
    $f.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Show-MainWindow {
    Enable-SharpWindow
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    # 예상하지 못한 오류가 나도 영어 오류 창을 띄우지 않고 아래 상태 줄에 알린다
    if (-not $script:ErrorHookAdded) {
        try {
            [System.Windows.Forms.Application]::add_ThreadException({
                try { Set-Status ('문제가 생겼어요: ' + (Get-Why $_)) $script:cBad } catch { }
            })
            $script:ErrorHookAdded = $true
        } catch { }
    }
    # 클럭 읽기는 처음에 2~3초 걸리므로, 창을 만드는 동안 미리 시작해 둔다
    if (-not $Snapshot) { Start-LiveReader }
    # 아래 좌표와 크기는 모두 배율 100% 기준으로 적고, 마지막에 화면 배율만큼 한꺼번에 키운다
    $script:UiScale = Get-UiScale
    $script:fN = New-UiFont 10
    $script:fB = New-UiFont 10 $true
    $script:fH = New-UiFont 16 $true
    $script:fS = New-UiFont 9
    $script:fT = New-UiFont 7.5
    $rgb = { param($r, $g, $b) [System.Drawing.Color]::FromArgb($r, $g, $b) }
    if ([System.Windows.Forms.SystemInformation]::HighContrast -or $script:FakeHighContrast) {
        # 윈도우의 고대비 화면(대비 테마)에서는 사용자가 고른 색만 쓴다. 직접 정한 색은 검은 바탕 등에 묻혀 안 보일 수 있다.
        $ink = [System.Drawing.SystemColors]::ControlText
        $cBack = [System.Drawing.SystemColors]::Control
        $script:cGreen = $ink; $script:cBlue = $ink; $script:cGray = $ink; $script:cWarn = $ink; $script:cBad = $ink
        $script:cLink = [System.Drawing.SystemColors]::HotTrack
        $script:cOn = [System.Drawing.SystemColors]::Highlight; $script:cOnText = [System.Drawing.SystemColors]::HighlightText
        $cTrack = $cBack; $cFill = [System.Drawing.SystemColors]::Highlight; $cHatch = [System.Drawing.SystemColors]::GrayText; $cHatchBack = $cBack
        $cLimitText = $ink; $cBorder = $ink; $cLimit = $ink
    } else {
        $cBack = & $rgb 250 250 250
        $script:cGreen = & $rgb 0 120 60; $script:cBlue = & $rgb 0 90 160; $script:cGray = & $rgb 110 110 110
        $script:cWarn = & $rgb 180 75 0; $script:cBad = & $rgb 200 0 0   # 주의·오류. 작은 글씨로도 읽히게 진하게
        $script:cLink = $script:cBlue
        $script:cOn = & $rgb 205 240 212; $script:cOnText = [System.Drawing.SystemColors]::ControlText
        $cTrack = & $rgb 232 234 237; $cFill = & $rgb 66 133 244; $cHatch = & $rgb 170 170 170; $cHatchBack = & $rgb 214 214 214
        $cLimitText = & $rgb 150 30 30; $cBorder = & $rgb 160 160 160; $cLimit = & $rgb 200 40 40
    }
    $script:brTrack = New-Object System.Drawing.SolidBrush($cTrack)
    $script:brFill = New-Object System.Drawing.SolidBrush($cFill)
    $script:brLocked = New-Object System.Drawing.Drawing2D.HatchBrush([System.Drawing.Drawing2D.HatchStyle]::BackwardDiagonal, $cHatch, $cHatchBack)
    $script:brTick = New-Object System.Drawing.SolidBrush($script:cGray)
    $script:brLimitText = New-Object System.Drawing.SolidBrush($cLimitText)
    $script:penBorder = New-Object System.Drawing.Pen($cBorder)
    $script:penLimit = New-Object System.Drawing.Pen($cLimit, [single](2 * $script:UiScale))
    $script:Syncing = $false
    $script:BarActual = 0
    $script:BarLimit = 0
    $script:WatchLimit = $false
    $script:OverCount = 0      # 제한보다 높은 표본이 몇 번 이어졌는지
    $script:OverCap = 0        # 전원 모드가 정한 상한보다 높은 표본이 몇 번 이어졌는지
    $script:ModeCap = 0        # 전원 모드가 제한을 바꾸고 있을 때 그 상한(MHz)
    $script:LastSeq = -1
    $script:AppliedCustom = 0
    $script:LastStateTick = 0
    $script:PlanStamp = ''
    $script:ModeTitle = ''
    $script:Paused = $false    # 적용해 둔 계획이 있는데 지금은 다른 계획을 쓰는 중인지
    $script:ModeTip = ''       # 전원 모드가 제한을 바꾸고 있을 때 알릴 글
    $script:GameTip = ''       # 게임 모드에서 제한이 풀릴 수 있을 때 알릴 글
    $script:IdleTip = $false
    $script:HasGame = Test-HasGame   # 게임 모드용 값이 따로 있는 PC인지
    $script:GameMatters = $false
    $script:GameNote = ''      # '상태 복사'에 적을 게임 모드 한 줄
    $script:Chk = $null        # 클럭 확인 중일 때의 상태
    $script:LastCheck = ''     # 마지막 확인 결과('상태 복사'에 넣는다)
    $script:FreeRun = $null    # 제한이 없을 때 잰 결과(적용 뒤 결과와 비교하려고)
    $script:DiskMax = @{}
    $cpu = $script:Cpu
    # 막대의 눈금 끝(MHz): 처음 값(ScaleBase), 실제 클럭이 넘어서 늘어난 값(ScaleLive), 지금 쓰는 값(ScaleMax)
    $script:ScaleBase = if ($cpu.Boost -gt 0) { [int]([math]::Ceiling($cpu.Boost / 500.0) * 500) }
                        else { [int]([math]::Max(4000, [math]::Ceiling($cpu.Base * 1.35 / 500.0) * 500)) }
    $script:ScaleLive = $script:ScaleBase
    $script:ScaleMax = $script:ScaleBase

    $form = New-Object System.Windows.Forms.Form
    $script:form = $form
    $form.Text = "$AppName $AppVersion" + $(if ($DryRun) { '  [시험 모드 - 실제로 바꾸지 않음]' } else { '' })
    $form.AutoScaleMode = 'None'
    $form.ClientSize = New-Object System.Drawing.Size(640, 622)
    $form.FormBorderStyle = 'FixedSingle'
    $form.MaximizeBox = $false
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = $cBack

    # ----- 머리말 -----
    $form.Controls.Add((New-Label $AppName 12 8 420 32 $script:fH))
    $script:lnkCopy = New-Link '상태 복사' 444 14 84 20
    $script:lnkCopy.Add_LinkClicked({ try { Copy-StateText } catch { try { Set-Status ('복사하지 못했어요: ' + (Get-Why $_)) $script:cBad } catch { } } })
    $script:lnkUpdate = New-Link '새 버전 확인' 532 14 96 20
    $script:lnkUpdate.Add_LinkClicked({ try { Open-ReleasePage } catch { try { Set-Status ('페이지를 열지 못했어요: ' + (Get-Why $_)) $script:cBad } catch { } } })
    $form.Controls.AddRange(@($script:lnkCopy, $script:lnkUpdate))
    $cpuTxt = "감지된 CPU: $($cpu.Label)"
    if ($cpu.Boost -gt 0 -and $cpu.Base -gt 0) { $cpuTxt += ('   ·   기본 {0:0.0#}GHz / 부스트 {1:0.0#}GHz' -f ($cpu.Base / 1000), ($cpu.Boost / 1000)) }
    elseif ($cpu.Boost -gt 0) { $cpuTxt += ('   ·   부스트 {0:0.0#}GHz' -f ($cpu.Boost / 1000)) }
    $lc = New-Label $cpuTxt 14 42 614 22 $script:fB
    $lc.AutoEllipsis = $true
    $form.Controls.Add($lc)
    if ($cpu.F1) {
        # CPU 이름으로만 아는 것이라, 같은 CPU를 쓴 다른 기기일 수도 있다
        $w = New-Label "Firebat F1에 들어가는 CPU예요. 누르면 바로 적용되고, 언제든 '원래대로'로 되돌릴 수 있어요." 14 64 614 20 $script:fS
        $w.ForeColor = $script:cGreen
    } elseif ($cpu.Known) {
        $w = New-Label "이 CPU 사양에 맞춘 참고값이에요(실제 기기로는 확인 전). 언제든 '원래대로'로 되돌릴 수 있어요." 14 64 614 20 $script:fS
        $w.ForeColor = $script:cBlue
    } else {
        $w = New-Label '사양표에 없는 CPU예요. 버튼은 동작하지만 이 CPU에 맞는 값인지는 확인되지 않았어요.' 14 64 614 20 $script:fS
        $w.ForeColor = $script:cWarn
    }
    $form.Controls.Add($w)

    # ----- 지금 상태 -----
    $gb = New-Object System.Windows.Forms.GroupBox
    $gb.Text = '지금 상태'; $gb.Font = $script:fB
    $gb.Location = New-Object System.Drawing.Point(10, 88); $gb.Size = New-Object System.Drawing.Size(620, 166)
    $script:lblMode = New-Label '' 12 22 596 21 $script:fB
    $script:lblMode.AutoEllipsis = $true
    $script:lblDetail = New-Label '' 12 44 596 18 $script:fS
    $script:lblDetail.ForeColor = $script:cGray
    $script:lblDetail.AutoEllipsis = $true
    $script:bar = New-Object System.Windows.Forms.PictureBox
    $script:bar.Location = New-Object System.Drawing.Point(12, 66)
    $script:bar.Size = New-Object System.Drawing.Size(596, 34)
    $script:bar.Add_Paint({ try { Write-SpeedBar $_.Graphics $this.Width $this.Height } catch { } })
    $script:lblClock = New-Label '실제 CPU 클럭: 읽는 중…' 12 102 476 20
    $script:lblClock.AutoEllipsis = $true
    $script:btnCheck = New-Button '클럭 확인 (12초)' 492 101 116 22 $script:fS
    $script:btnCheck.Tag = '클럭 확인 (12초)'
    $script:btnCheck.Add_Click({
        try { Start-LimitCheck }
        catch { $m = Get-Why $_; try { Stop-LimitCheck; Set-Status ('클럭을 재지 못했어요: ' + $m) $script:cBad } catch { } }
    })
    $script:lblSsd = New-Label 'SSD 온도: 읽는 중…' 12 124 596 20
    $script:lblSsd.AutoEllipsis = $true
    $script:lblZone = New-Label '' 12 144 596 18 $script:fS
    $script:lblZone.ForeColor = $script:cGray
    $script:lblZone.AutoEllipsis = $true
    $script:tip = New-Object System.Windows.Forms.ToolTip
    $script:tip.SetToolTip($script:bar, '파란 부분: 지금 실제 클럭 / 빗금 부분: 제한으로 막힌 구간')
    $script:tip.SetToolTip($script:btnCheck, 'CPU에 잠깐 부하를 걸고 실제 클럭이 어디까지 올라가는지 잽니다(코어 하나만 6초, 모든 코어 6초). 설정은 바꾸지 않아요.')
    $gb.Controls.AddRange(@($script:lblMode, $script:lblDetail, $script:bar, $script:lblClock, $script:btnCheck, $script:lblSsd, $script:lblZone))
    $form.Controls.Add($gb)

    # ----- CPU 최대 속도 정하기 -----
    $gp = New-Object System.Windows.Forms.GroupBox
    $gp.Text = 'CPU 최대 속도 정하기 (누르면 바로 적용)'; $gp.Font = $script:fB
    $gp.Location = New-Object System.Drawing.Point(10, 258); $gp.Size = New-Object System.Drawing.Size(620, 262)

    # 방법 1: 부스트 끄기 (99%)
    $script:btnBoostOff = New-Button '부스트 끄기 (99%)' 12 24 190 50 $script:fB
    $script:btnBoostOff.Tag = '부스트 끄기 (99%)'
    $script:btnBoostOff.Add_Click({ Invoke-ModeClick (New-BoostOffMode) })
    $off = Get-BoostOffMHz
    $line1 = if ($off -gt 0) { '부스트를 끄고 기본 클럭(약 {0:0.0}GHz)까지만 써요.' -f ($off / 1000) }
             else { '부스트를 끄고 기본 클럭까지만 써요.' }
    # 기본 클럭이 낮은 CPU(저전력 노트북용, 인텔 대부분)는 부스트를 끄면 많이 느려진다
    $slowCpu = ($off -gt 0 -and ($off -lt 2500 -or ($cpu.Boost -gt 0 -and ($off * 100) -lt ($cpu.Boost * 55))))
    $line2 = if ($slowCpu -and $cpu.Known) { "기본 클럭이 낮아 많이 느려져요. '$($cpu.MidName)'부터 눌러 보세요." }
             elseif ($slowCpu) { '이 CPU는 기본 클럭이 낮아서 많이 느려질 수 있어요.' }
             else { '가장 간단해요. 처음이면 이것부터.' }
    $d1 = New-Label "$line1`r`n$line2" 212 26 396 46
    if ($slowCpu) { $d1.ForeColor = $script:cWarn }
    $gp.Controls.AddRange(@($script:btnBoostOff, $d1))

    foreach ($sy in @(79, 207)) {
        $sep = New-Object System.Windows.Forms.Label
        $sep.AutoSize = $false
        $sep.BorderStyle = 'Fixed3D'
        $sep.Location = New-Object System.Drawing.Point(12, $sy)
        $sep.Size = New-Object System.Drawing.Size(596, 2)
        $gp.Controls.Add($sep)
    }

    # 방법 2: 최대 클럭 제한
    $t2 = New-Label '최대 클럭 제한' 12 84 112 22 $script:fB
    $h2 = New-Label '클럭 상한만 낮춰요. 기본 클럭보다 높게 잡으면 부스트를 그만큼만 씁니다.' 126 86 482 18 $script:fS
    $h2.ForeColor = $script:cGray
    # 예전 세대 노트북용 라이젠(2000~4000번대)은 기기에 따라 윈도우의 클럭 제한을 따르지 않는다
    if ($cpu.Vendor -eq 'amd' -and "$($cpu.Model)" -match '^[234]\d{3}(U|H|HS)$') {
        $h2.Text = "기기에 따라 클럭 제한이 안 들을 수 있는 CPU예요. 그럴 땐 '부스트 끄기'로."
        $h2.ForeColor = $script:cWarn
    }
    $gp.Controls.AddRange(@($t2, $h2))
    $chips = @()
    if ($cpu.Quiet -gt 0) { $chips += [pscustomobject]@{ MHz = $cpu.Quiet; Name = '조용' } }
    if ($cpu.Mid -gt 0) { $chips += [pscustomobject]@{ MHz = $cpu.Mid; Name = [string]$cpu.MidName } }
    if ($cpu.Game -gt 0) { $chips += [pscustomobject]@{ MHz = $cpu.Game; Name = '게임' } }
    $script:ChipButtons = @()
    $x = 12
    foreach ($c in $chips) {
        $title = ('{0} {1:0.0}GHz' -f $c.Name, ($c.MHz / 1000))
        $b = New-Button $title $x 108 140 36 $script:fB
        $b.Tag = [pscustomobject]@{ MHz = [int]$c.MHz; Title = $title }
        $b.Add_Click({
            try { $m = New-ClockMode ([int]$this.Tag.MHz) }
            catch { Set-Status ('실패: ' + (Get-Why $_)) $script:cBad; return }
            Invoke-ModeClick $m
        })
        $script:ChipButtons += $b
        $gp.Controls.Add($b)
        $x += 148
    }
    if ($chips.Count -eq 0) {
        $gp.Controls.Add((New-Label "이 CPU는 빠른 선택 값이 없어요. 아래 '직접 정하기'로 값을 정해 주세요." 12 116 596 22))
    } else {
        $hintTxt = if ($cpu.MidName -eq '균형') { '조용: 문서·영상  ·  균형: 발열과 성능 사이' } else { '조용: 문서·영상  ·  기본: 기본 클럭까지' }
        if ($cpu.Game -gt 0) { $hintTxt += ('  ·  게임: 부스트 조금만 (원래 {0:0.0#}GHz)' -f ($cpu.Boost / 1000)) }
        $h3 = New-Label $hintTxt 12 148 596 18 $script:fS
        $h3.ForeColor = $script:cGray
        $gp.Controls.Add($h3)
    }

    $l4 = New-Label '직접 정하기' 12 178 84 22
    $script:tbClock = New-Object System.Windows.Forms.TrackBar
    $script:tbClock.AutoSize = $false
    $script:tbClock.Location = New-Object System.Drawing.Point(96, 172)
    $script:tbClock.Size = New-Object System.Drawing.Size(300, 30)
    $script:tbClock.TickStyle = 'None'
    $script:tbClock.Minimum = [int][math]::Ceiling($cpu.Min / 100.0)
    $script:tbClock.Maximum = [int][math]::Floor($cpu.Max / 100.0)
    $script:tbClock.SmallChange = 1
    $script:tbClock.LargeChange = 2
    $script:tbClock.BackColor = $cBack
    $script:tbClock.AccessibleName = '최대 클럭 슬라이더(100MHz 단위)'
    $script:txtClock = New-Object System.Windows.Forms.TextBox
    $script:txtClock.Location = New-Object System.Drawing.Point(402, 175)
    $script:txtClock.Size = New-Object System.Drawing.Size(64, 25)
    $script:txtClock.Font = $script:fN
    $script:txtClock.TextAlign = 'Right'
    $script:txtClock.MaxLength = 7
    $script:txtClock.AccessibleName = '최대 클럭(MHz)'
    $l5 = New-Label 'MHz' 470 178 38 22
    $script:btnApply = New-Button '적용' 512 172 96 30 $script:fB
    # 슬라이더를 움직이면 숫자 칸이 따라가고, 숫자를 적으면(쓸 수 있는 값일 때) 슬라이더가 따라간다
    $script:tbClock.Add_ValueChanged({
        if ($script:Syncing) { return }
        $script:Syncing = $true
        try { $script:txtClock.Text = "$($script:tbClock.Value * 100)" } catch { } finally { $script:Syncing = $false }
        try { Update-ApplyButton } catch { }
    })
    $script:txtClock.Add_TextChanged({
        if ($script:Syncing) { return }
        $script:Syncing = $true
        try {
            $n = ConvertTo-ClockValue $script:txtClock.Text
            if ($null -ne $n) {
                $t = [int][math]::Round($n / 100.0)
                $script:tbClock.Value = [math]::Max($script:tbClock.Minimum, [math]::Min($script:tbClock.Maximum, $t))
            }
        } catch { } finally { $script:Syncing = $false }
        try { Update-ApplyButton } catch { }
    })
    $script:txtClock.Add_KeyDown({
        if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $_.SuppressKeyPress = $true
            try { Invoke-CustomApply } catch { try { Set-Status ('실패: ' + (Get-Why $_)) $script:cBad } catch { } }
        }
    })
    $script:btnApply.Add_Click({
        try { Invoke-CustomApply } catch { try { Set-Status ('실패: ' + (Get-Why $_)) $script:cBad } catch { } }
    })
    $gp.Controls.AddRange(@($l4, $script:tbClock, $script:txtClock, $l5, $script:btnApply))
    $defClock = if ($cpu.Game -gt 0) { $cpu.Game } elseif ($cpu.Mid -gt 0) { $cpu.Mid } elseif ($cpu.Base -ge 2000) { $cpu.Base } else { 3000 }
    Set-ClockControls $defClock

    # 원래대로
    $br0 = New-Button '원래대로 되돌리기' 12 214 190 38 $script:fB
    $br0.Add_Click({ Invoke-ModeClick 'restore' })
    $d0 = New-Label "이 프로그램이 만든 전원 계획을 지우고, 쓰던 계획으로 돌아가요." 212 224 396 20 $script:fS
    $gp.Controls.AddRange(@($br0, $d0))
    $form.Controls.Add($gp)

    # ----- 아래: 바이오스·안내 -----
    $lbTxt = if ($cpu.F1) { '(선택) F1은 바이오스에서 W 전력 제한(35W)도 걸 수 있어요. 바꾸기 전에 주의 사항을 꼭 읽어 주세요.' }
             else { '바이오스 안내는 Firebat F1 기준이에요. 다른 기기는 메뉴와 값이 다르니 그대로 따라 하지 마세요.' }
    $lb = New-Label $lbTxt 14 526 614 20 $script:fS
    $form.Controls.Add($lb)
    $bg = New-Button '바이오스 설정 방법' 10 548 134 30 $script:fS
    $bg.Add_Click({
        try {
            Show-TextWindow '바이오스 전력 제한 방법' $BiosGuide
        }
        catch { Set-Status ('안내 창을 열지 못했어요: ' + (Get-Why $_)) $script:cBad }
    })
    $br = New-Button '바이오스로 재부팅' 149 548 128 30 $script:fS
    $br.Add_Click({
        try {
            $enc = ''
            if (Test-DriveEncrypted) { $enc = "`n`n※ 이 PC는 장치 암호화(BitLocker)가 켜져 있어요.`n바이오스를 바꾸면 복구 키를 물을 수 있으니, 복구 키를 먼저 확인해 두세요.`n(마이크로소프트 계정의 '장치' 항목에서 볼 수 있어요.)" }
            $only = if ($script:Cpu.F1) { "바이오스에서는 '바이오스 설정 방법'에 적힌 항목만 바꾸세요." } else { "바이오스에서는 잘 아는 항목만 바꾸세요.`n('바이오스 설정 방법'은 Firebat F1 기준이에요.)" }
            $ans = [System.Windows.Forms.MessageBox]::Show("지금 바로 재부팅해서 바이오스로 들어갑니다.`n저장 안 한 작업이 있으면 먼저 저장하세요.`n$only$enc`n`n계속할까요?", $AppName, 'YesNo', 'Warning', 'Button2')
            if ($ans -ne 'Yes') { return }
            if ($DryRun) { [void][System.Windows.Forms.MessageBox]::Show('[시험 모드] shutdown /r /fw /t 0 을 실행할 차례예요.', $AppName); return }
            if (-not (Invoke-FirmwareRestart)) {
                [void][System.Windows.Forms.MessageBox]::Show('바이오스로 바로 재부팅하지 못했어요. 컴퓨터를 다시 켤 때 Del 키를 연타하세요.', $AppName)
            }
        } catch { Set-Status ('재부팅하지 못했어요: ' + (Get-Why $_)) $script:cBad }
    })
    $bc = New-Button '고장 예방 체크리스트' 282 548 146 30 $script:fS
    $bc.Add_Click({
        try { Show-TextWindow '고장 예방 체크리스트' $Checklist }
        catch { Set-Status ('안내 창을 열지 못했어요: ' + (Get-Why $_)) $script:cBad }
    })
    $bs = New-Button '바탕화면 바로가기' 433 548 126 30 $script:fS
    $bs.Add_Click({
        if ($DryRun) { Set-Status '[시험 모드] 바로가기는 만들지 않았어요.'; return }
        try { New-DesktopShortcut; Set-Status "바탕화면에 '$AppName' 바로가기를 만들었어요." $script:cGreen }
        catch { Set-Status ('바로가기를 만들지 못했어요: ' + (Get-Why $_)) $script:cBad }
    })
    $script:btnHelp = New-Button '사용법' 564 548 66 30 $script:fS
    $script:btnHelp.Add_Click({
        try {
            $readme = Join-Path $AppDir '사용법.txt'
            if (Test-Path -LiteralPath $readme) { Start-Process -FilePath $NotepadExe -ArgumentList "`"$readme`"" } else { Set-Status '사용법.txt 파일이 같은 폴더에 없어요.' }
        } catch { Set-Status ('사용법을 열지 못했어요: ' + (Get-Why $_)) $script:cBad }
    })
    $form.Controls.AddRange(@($bg, $br, $bc, $bs, $script:btnHelp))
    $script:lblStatus = New-Label '' 12 582 618 36 $script:fS
    $script:lblStatus.AutoEllipsis = $true
    $form.Controls.Add($script:lblStatus)
    Set-Status "$AppVersion · $Disclaimer" $script:cGray
    # 화면 배율만큼 한꺼번에 키운다
    if ($script:UiScale -ne 1) {
        $form.Scale((New-Object System.Drawing.SizeF([single]$script:UiScale, [single]$script:UiScale)))
        $form.ClientSize = New-Object System.Drawing.Size([int](640 * $script:UiScale), [int](622 * $script:UiScale))
    }
    # 창이 뜨자마자 Enter·Space 가 눌려도 설정이 바뀌지 않게, 처음 포커스는 '사용법' 버튼에 둔다
    $form.ActiveControl = $script:btnHelp

    # 화면이 작거나 배율이 커서 창이 화면을 넘치면, 넘치는 쪽을 화면에 맞추고 스크롤로 본다(세로로 세운 모니터에서는 폭이 넘칠 수 있다)
    $form.Add_Load({
        try {
            $f = $script:form
            $wa = Get-WorkArea $f
            $w = $f.Width; $h = $f.Height
            $tall = $h -gt $wa.Height; $wide = $w -gt $wa.Width
            if ($tall -or $wide) {
                # 스크롤 막대의 두께만큼 다른 쪽 자리가 더 필요하다. 그 때문에 다른 쪽까지 넘치면 그쪽도 스크롤로 본다
                $barW = [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth; $barH = [System.Windows.Forms.SystemInformation]::HorizontalScrollBarHeight
                if ($tall) { $w += $barW; $wide = $w -gt $wa.Width }
                if ($wide) { $h += $barH; if (-not $tall -and $h -gt $wa.Height) { $w += $barW } }
                $f.AutoScroll = $true
                $f.Size = New-Object System.Drawing.Size([math]::Min($w, $wa.Width), [math]::Min($h, $wa.Height))
                $f.Location = New-Object System.Drawing.Point(($wa.Left + [int](($wa.Width - $f.Width) / 2)), ($wa.Top + [int](($wa.Height - $f.Height) / 2)))
            }
        } catch { }
    })

    Update-StateUI $true

    $script:timer = New-Object System.Windows.Forms.Timer
    $script:timer.Interval = 1000
    $script:timer.Add_Tick({
        try { Update-Live } catch { }
        try { Step-LimitCheck } catch { $m = Get-Why $_; try { Stop-LimitCheck; Set-Status ('클럭을 재지 못했어요: ' + $m) $script:cBad } catch { } }
        try { Watch-PlanChange } catch { }
        try { if ($script:ShowSignal -and $script:ShowSignal.WaitOne(0)) { Show-WindowOnTop } } catch { }   # 다시 실행했을 때
    })

    # 스크롤이 생기는 작은 화면에서도 창이 맨 위부터 보이게 한다(처음 포커스가 아래쪽 버튼에 있어서 내려가 있을 수 있다)
    $form.Add_Shown({ try { if ($script:form.AutoScroll) { $script:form.AutoScrollPosition = New-Object System.Drawing.Point(0, 0) } } catch { } })

    if ($Snapshot) {
        $form.StartPosition = 'Manual'
        $form.Location = New-Object System.Drawing.Point(-3000, -3000)
        $form.ShowInTaskbar = $false
        $form.Add_Shown({
            if ($script:TestHook) { & $script:TestHook }   # 시험용: 버튼을 눌러 보는 자동 시험
            if ($script:Live) { Update-Live }               # 시험용: 미리 넣어 둔 값으로 화면을 그린다
            Save-WindowImage $Snapshot
            $script:form.Close()
        })
    } else {
        $form.Add_Shown({ $script:timer.Start() })
        # 다른 창에 갔다 돌아오면 상태를 다시 읽는다(제어판에서 전원 계획을 바꿨을 수 있으므로)
        $form.Add_Activated({
            try { Watch-PlanChange; if ([math]::Abs([Environment]::TickCount - $script:LastStateTick) -gt 2000) { Update-StateUI $false } } catch { }
        })
    }
    $form.Add_FormClosing({ try { $script:timer.Stop(); Stop-LimitCheck; if ($script:Live) { $script:Live.Stop = $true } } catch { } })
    try {
        [void]$form.ShowDialog()
    } finally {
        $script:timer.Dispose()
        Exit-SingleWindow
        try { Stop-LimitCheck } catch { }
        Stop-LiveReader
        $form.Dispose()
        foreach ($o in @($script:brTrack, $script:brFill, $script:brLocked, $script:brTick, $script:brLimitText, $script:penBorder, $script:penLimit)) {
            try { $o.Dispose() } catch { }
        }
    }
}

# ---------- 시작 ----------
try {
    $script:Cpu = Get-CpuInfo
    if ($RunAction) {
        "CPU: $($script:Cpu.Name)  ->  $($script:Cpu.Model)"
        switch ($RunAction) {
            'status' {
                $c = $script:Cpu
                ('사양: 기본 {0} / 부스트 {1} MHz  ·  빠른 선택: 조용 {2} / {3} {4} / 게임 {5}  ·  범위 {6}~{7}' -f $c.Base, $c.Boost, $c.Quiet, $c.MidName, $c.Mid, $c.Game, $c.Min, $c.Max)
                $st = Get-CurrentState
                $st | Format-List | Out-String
                "모드: $((Get-StateMode $st).Kind)"
                $pm = Get-PowerModeName
                if ($pm) { "윈도우 전원 모드: $pm" }
                $tip = (Get-ModeEffect $st).Limit
                if ($tip) { $tip }
                if (Test-HasGame) {
                    $loose = Test-GameLoose $st
                    Get-GameNote $st $loose
                    if ($loose -and -not (Test-GameModeOff)) { '게임할 때는 제한이 풀릴 수 있어요. 같은 설정을 다시 적용해 보고, 그래도 이 줄이 나오면 윈도우 설정 > 게임에서 게임 모드를 꺼 주세요.' }
                }
                $v = Read-CpuOnce
                "실제 CPU 클럭: $($v.MHz) MHz" + $(if ($v.Fast -gt 0) { ", 가장 빠른 코어 $($v.Fast) MHz" }) + ", 사용률 $($v.Util)%"
                $disks = @(Read-SsdTemps (Get-SsdList))
                if ($disks.Count) { $disks | Format-Table -AutoSize | Out-String } else { 'SSD 온도: 읽을 수 없음(관리자 권한 필요)' }
            }
            'check' {
                $st = Get-CurrentState
                $title = Get-ModeTitle (Get-StateMode $st)
                '지금 설정: ' + $(if ($title) { $title } else { '적용 안 함' })
                '12초 동안 CPU에 부하를 걸고 실제 클럭을 잽니다(코어 하나만 6초, 모든 코어 6초)…'
                $got = Measure-CpuClock
                "코어 하나만 쓸 때(MHz): $($got.One -join ' ')"
                "모든 코어를 쓸 때(MHz): $($got.All -join ' ')"
                $fx = Get-ModeEffect $st
                (Get-CheckResult $got.One $got.All (Get-LimitMHz $st) $title $null $fx.Limit $fx.Cap).Text
            }
            'restore' {
                if (-not (Restore-Default)) { '되돌릴 설정이 없어요(이 프로그램 전원 계획 없음).' }
                elseif ($DryRun) { '되돌릴 설정이 있어요. (시험 모드라 실제로는 되돌리지 않았어요)' }
                else { Get-RestoreText }
            }
            default {
                $cpu = $script:Cpu
                $mode = $null
                if ($RunAction -eq 'boostoff' -or $RunAction -eq 'recommend') { $mode = New-BoostOffMode }
                elseif ($RunAction -eq 'clock') {
                    if ($Clock -le 0) { throw '-RunAction clock 에는 -Clock <MHz> 를 같이 적어 주세요. 예: -RunAction clock -Clock 4200' }
                    $mode = New-ClockMode $Clock
                }
                else {
                    # quiet / base / game: 이 CPU에 빠른 선택 값이 있을 때만
                    $mhz = 0
                    if ($RunAction -eq 'quiet') { $mhz = $cpu.Quiet }
                    elseif ($RunAction -eq 'base' -or $RunAction -eq 'balance') { $mhz = $cpu.Mid }
                    elseif ($RunAction -eq 'game') { $mhz = $cpu.Game }
                    if ($mhz -le 0) { throw "이 CPU에는 '$RunAction' 값이 정해져 있지 않아요. -RunAction clock -Clock <MHz> 로 직접 정해 주세요." }
                    $mode = New-ClockMode $mhz
                }
                Set-Mode $mode
                if ($DryRun) { "적용할 설정: $($mode.Title) (시험 모드라 실제로는 바꾸지 않았어요)" } else { "적용: $($mode.Title)" }
            }
        }
        if ($DryRun -and $RunAction -ne 'status' -and $RunAction -ne 'check' -and $script:Log.Count -gt 0) { '[DryRun] 실제로 바꾸지 않고, 실행할 명령만 보여줍니다:' }
        $script:Log
        return
    }
    if (-not $DryRun -and -not $Snapshot -and -not (Enter-SingleWindow)) { return }
    Show-MainWindow
} catch {
    if ($RunAction) { throw }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show("오류가 났어요:`n$(Get-Why $_)", $AppName, 'OK', 'Error')
}
