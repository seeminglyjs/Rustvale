<#
Rustvale 실행기: 최신 버전으로 맞추고, 저장 파일을 백업한 뒤 게임을 띄운다.

  powershell -ExecutionPolicy Bypass -File tools\launch.ps1            게임 실행
  powershell -ExecutionPolicy Bypass -File tools\launch.ps1 -Install   바탕화면에 바로가기 만들기

- 업데이트: main 브랜치이고 고친 파일이 없을 때만 원격의 새 커밋을 받는다 (작업 중인 내용은 건드리지 않는다).
  인터넷이 안 되거나 받을 수 없으면 지금 있는 판으로 실행한다.
- 받은 것이 있거나 처음이면 에셋을 다시 가져오고, 사람 그림 스크립트가 바뀌었으면 사람 그림을 다시 만든다.
- 프로젝트가 요구하는 Godot 보다 설치된 것이 낮으면 winget 으로 새 Godot 를 설치한다.
- 저장 파일: 실행할 때마다(업데이트 전에) %APPDATA%\Godot\app_userdata\Rustvale\backups 에 남긴다 (최근 30개).
- 게임이 이미 떠 있으면 하나 더 띄우지 않는다 (두 창이 같은 저장 파일을 덮어쓰지 않게).
- 기록: %LOCALAPPDATA%\Rustvale\launcher.log
#>
param(
	[switch]$Install,
	[switch]$NoUpdate,
	[string[]]$GameArgs = @(),
	[string]$Root = (Split-Path -Parent $PSScriptRoot)   # 게임 폴더 (시험할 때만 바꾼다)
)

$ErrorActionPreference = 'Continue'
$Root = (Resolve-Path $Root).Path
$DataDir = Join-Path $env:APPDATA 'Godot\app_userdata\Rustvale'
$HomeDir = Join-Path $env:LOCALAPPDATA 'Rustvale'
$LogFile = Join-Path $HomeDir 'launcher.log'
$KeepBackups = 30
New-Item -ItemType Directory -Force $HomeDir | Out-Null


function Write-Log([string]$text) {
	$line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $text
	Add-Content -Path $LogFile -Value $line -Encoding UTF8
	Write-Host $line
}


# 기록이 너무 길어지지 않게 뒤쪽 500줄만 남긴다
if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 200KB) {
	$tail = Get-Content $LogFile -Tail 500 -Encoding UTF8
	Set-Content $LogFile $tail -Encoding UTF8
}


## git 을 돌리고 표준 출력을 돌려준다. 실패하면 $null.
function Invoke-Git([string[]]$GitArgs) {
	$out = & git -C $Root @GitArgs 2>$null
	if ($LASTEXITCODE -ne 0) { return $null }
	return $out
}


## 설치된 Godot 들 (실행 파일, 판) 가운데 가장 높은 판. 콘솔 판이 아닌 것.
function Find-Godot {
	if ($env:RUSTVALE_GODOT -and (Test-Path $env:RUSTVALE_GODOT)) {
		return [pscustomobject]@{ Path = $env:RUSTVALE_GODOT; Version = [version]'99.0' }
	}
	$found = @()
	$pkgs = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
	foreach ($dir in Get-ChildItem $pkgs -Directory -Filter 'GodotEngine.GodotEngine_*' -ErrorAction SilentlyContinue) {
		foreach ($exe in Get-ChildItem $dir.FullName -Filter 'Godot_v*_win64.exe' -ErrorAction SilentlyContinue) {
			if ($exe.Name -match '^Godot_v([\d.]+)-stable_win64\.exe$') {
				$v = $Matches[1]
				if ($v -notmatch '\.') { $v += '.0' }
				$found += [pscustomobject]@{ Path = $exe.FullName; Version = [version]$v }
			}
		}
	}
	if ($found.Count -gt 0) {
		return $found | Sort-Object Version -Descending | Select-Object -First 1
	}
	$cmd = Get-Command 'godot.exe' -ErrorAction SilentlyContinue
	if ($cmd) { return [pscustomobject]@{ Path = $cmd.Source; Version = [version]'0.0' } }
	return $null
}


## project.godot 의 config/features 에 적힌 Godot 판 (예: 4.7)
function Get-RequiredGodot {
	$line = Select-String -Path (Join-Path $Root 'project.godot') -Pattern 'config/features=PackedStringArray\("([\d.]+)"' | Select-Object -First 1
	if ($line) { return [version]$line.Matches[0].Groups[1].Value }
	return [version]'0.0'
}


## 명령줄에서 쓰는 godot.cmd (~\.local\bin) 가 있으면 새 Godot 를 가리키게 고친다
function Update-GodotShim([string]$exe) {
	$console = $exe -replace '\.exe$', '_console.exe'
	if (-not (Test-Path $console)) { return }
	foreach ($name in 'godot.cmd', 'godot_console.cmd') {
		$shim = Join-Path $env:USERPROFILE ".local\bin\$name"
		if (Test-Path $shim) {
			Set-Content -Path $shim -Value "@`"$console`" %*" -Encoding Ascii
		}
	}
}


## Godot 를 headless 로 돌리고 끝날 때까지 기다린다
function Invoke-GodotHeadless([string]$exe, [string[]]$GodotArgs) {
	$all = @('--headless', '--path', "`"$Root`"") + $GodotArgs
	$p = Start-Process -FilePath $exe -ArgumentList $all -WindowStyle Hidden -PassThru -Wait
	return $p.ExitCode
}


# --- 바로가기 만들기 -----------------------------------------------------------

if ($Install) {
	$godot = Find-Godot
	$icon = Join-Path $HomeDir 'rustvale.ico'
	if ($godot) {
		# icon.svg 를 Godot 로 256px 그림으로 그리고, 그 PNG 를 그대로 담은 ICO 를 만든다
		$png = Join-Path $HomeDir 'rustvale_icon.png'
		$gd = Join-Path $HomeDir 'make_icon.gd'
		$svg = (Join-Path $Root 'icon.svg') -replace '\\', '/'
		$pngPath = $png -replace '\\', '/'
		$script = @"
extends SceneTree
func _initialize() -> void:
	var img := Image.new()
	img.load_svg_from_string(FileAccess.get_file_as_string("$svg"), 2.0)
	img.save_png("$pngPath")
	quit()
"@
		[IO.File]::WriteAllText($gd, $script, (New-Object Text.UTF8Encoding($false)))   # Godot 스크립트에는 BOM 을 붙이지 않는다
		$all = @('--headless', '--script', "`"$gd`"")
		Start-Process -FilePath $godot.Path -ArgumentList $all -WindowStyle Hidden -Wait
		if (Test-Path $png) {
			$bytes = [IO.File]::ReadAllBytes($png)
			$ms = New-Object IO.MemoryStream
			$w = New-Object IO.BinaryWriter($ms)
			$w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]1)       # ICO 머리: 그림 1장
			$w.Write([byte]0); $w.Write([byte]0); $w.Write([byte]0); $w.Write([byte]0)   # 256x256, 색 수, 예약
			$w.Write([UInt16]1); $w.Write([UInt16]32)                              # 면, 색 깊이
			$w.Write([UInt32]$bytes.Length); $w.Write([UInt32]22)                  # 크기, 시작 위치
			$w.Write($bytes)
			[IO.File]::WriteAllBytes($icon, $ms.ToArray())
			Remove-Item $png, $gd -ErrorAction SilentlyContinue
		}
	}
	$desktop = [Environment]::GetFolderPath('Desktop')
	$lnk = Join-Path $desktop 'Rustvale.lnk'
	$shell = New-Object -ComObject WScript.Shell
	$sc = $shell.CreateShortcut($lnk)
	$sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
	$sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
	$sc.WorkingDirectory = $Root
	$sc.WindowStyle = 7   # 최소화: 실행기 창이 번쩍이지 않게
	$sc.Description = 'Rustvale: 최신 버전으로 맞추고 실행'
	if (Test-Path $icon) { $sc.IconLocation = "$icon,0" }
	$sc.Save()
	Write-Log "바로가기를 만들었습니다: $lnk"
	exit 0
}


# --- 실행 ---------------------------------------------------------------------

# 실행기가 두 번 눌려도 하나만 돈다
$mutex = New-Object Threading.Mutex($false, 'Local\RustvaleLauncher')
if (-not $mutex.WaitOne(0)) { exit 0 }

try {
	Write-Log '--- 실행'

	# 게임이 이미 떠 있으면 하나 더 띄우지 않는다
	$running = Get-CimInstance Win32_Process -Filter "Name LIKE 'Godot%'" -ErrorAction SilentlyContinue | Where-Object {
		$_.CommandLine -and $_.CommandLine -like "*$Root*" -and $_.CommandLine -notmatch '--headless|(^|\s)(-e|--editor)(\s|$)'
	}
	if ($running) {
		Write-Log '게임이 이미 실행 중입니다.'
		exit 0
	}

	# 1. 저장 파일 백업 (업데이트 전에)
	$save = Join-Path $DataDir 'save.json'
	if (Test-Path $save) {
		$backups = Join-Path $DataDir 'backups'
		New-Item -ItemType Directory -Force $backups | Out-Null
		$copy = Join-Path $backups ('save_{0:yyyyMMdd_HHmmss}.json' -f (Get-Date))
		Copy-Item $save $copy
		Get-ChildItem $backups -Filter 'save_*.json' | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups | Remove-Item
		Write-Log "저장 파일 백업: $copy"
	}

	# 2. 게임 업데이트
	$changed = @()
	if ($NoUpdate) {
		Write-Log '업데이트 건너뜀 (-NoUpdate)'
	} else {
		$branch = Invoke-Git @('rev-parse', '--abbrev-ref', 'HEAD')
		$dirty = Invoke-Git @('status', '--porcelain')
		if ($branch -ne 'main') {
			Write-Log "업데이트 건너뜀: main 이 아닌 브랜치($branch)에서 작업 중"
		} elseif ($dirty) {
			Write-Log '업데이트 건너뜀: 고친 파일이 있음'
		} else {
			$fetch = Start-Process -FilePath 'git' -ArgumentList @('-C', "`"$Root`"", 'fetch', '--quiet', 'origin', 'main') -WindowStyle Hidden -PassThru
			if (-not $fetch.WaitForExit(30000)) {
				$fetch.Kill()
				Write-Log '업데이트 건너뜀: 원격 확인이 30초 안에 끝나지 않음'
			} elseif ($fetch.ExitCode -ne 0) {
				Write-Log '업데이트 건너뜀: 원격에 닿지 못함 (인터넷 연결 확인)'
			} else {
				$behind = [int](Invoke-Git @('rev-list', '--count', 'HEAD..origin/main'))
				if ($behind -gt 0) {
					$old = Invoke-Git @('rev-parse', 'HEAD')
					& git -C $Root merge --ff-only --quiet origin/main 2>$null | Out-Null
					if ($LASTEXITCODE -eq 0) {
						$changed = @(Invoke-Git @('diff', '--name-only', $old, 'HEAD'))
						$now = Invoke-Git @('log', '-1', '--format=%h %s')
						Write-Log "업데이트: 새 커밋 $behind 개 받음 → $now"
					} else {
						Write-Log '업데이트 건너뜀: 로컬 main 이 원격과 갈라져 있음'
					}
				} else {
					Write-Log '이미 최신 버전'
				}
			}
		}
	}

	# 3. Godot 판 확인
	$godot = Find-Godot
	$need = Get-RequiredGodot
	if ($null -eq $godot -or [version]("{0}.{1}" -f $godot.Version.Major, $godot.Version.Minor) -lt $need) {
		Write-Log "Godot $need 이상이 필요해 winget 으로 설치합니다."
		Start-Process -FilePath 'winget' -ArgumentList @('install', '--id', 'GodotEngine.GodotEngine', '-e', '--silent',
			'--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') -WindowStyle Hidden -Wait
		$godot = Find-Godot
		if ($godot) { Update-GodotShim $godot.Path }
	}
	if ($null -eq $godot) {
		Write-Log 'Godot 를 찾지 못했습니다.'
		exit 1
	}

	# 4. 사람 그림을 만드는 스크립트가 바뀌었으면 다시 만든다 (원본 에셋이 있을 때만)
	$people = Join-Path $Root 'assets\source\cuddle-bug-apocalypse\Idle.png'
	$needPeople = (Test-Path $people) -and (($changed -contains 'tools/build_sprites.py') -or -not (Test-Path (Join-Path $Root 'assets\sprites\person_worker_m_0.png')))
	if ($needPeople) {
		Write-Log '그림 다시 만드는 중 (build_sprites.py)'
		Start-Process -FilePath 'python' -ArgumentList @('-I', "`"$(Join-Path $Root 'tools\build_sprites.py')`"") -WorkingDirectory $Root -WindowStyle Hidden -Wait
	}

	# 5. 에셋 가져오기: 처음이거나, 받은 것 중에 에셋·설정이 있거나, 그림을 다시 만들었으면
	$imported = Test-Path (Join-Path $Root '.godot\imported')
	$assetChange = $changed | Where-Object { $_ -match '^(assets/|project\.godot|icon\.svg)' }
	if (-not $imported -or $assetChange -or $needPeople) {
		Write-Log '에셋 가져오는 중 (godot --import)'
		Invoke-GodotHeadless $godot.Path @('--import') | Out-Null
	}

	# 6. 실행
	$run = @('--path', "`"$Root`"")
	if ($GameArgs.Count -gt 0) { $run += @('--') + $GameArgs }
	Start-Process -FilePath $godot.Path -ArgumentList $run -WorkingDirectory $Root
	Write-Log "게임 실행: Godot $($godot.Version)"
} finally {
	$mutex.ReleaseMutex()
}
