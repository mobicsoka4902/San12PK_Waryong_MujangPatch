# PS 5.1 test of the officer patch v1.0.4 on COPIES only. Real game folder and kit are only read. Works inside -Work.
param([Parameter(Mandatory=$true)][string]$Real,[Parameter(Mandatory=$true)][string]$PcKit,[Parameter(Mandatory=$true)][string]$OrigRes,[Parameter(Mandatory=$true)][string]$Work,[string]$DwMj='',[string]$OldKit='')
$ErrorActionPreference='Stop'; $me=Split-Path -Parent $MyInvocation.MyCommand.Path
if (Test-Path -LiteralPath $Work) { throw "work folder exists already: $Work" }
$G=Join-Path $Work 'game'; $K=Join-Path $Work 'kit'; New-Item -ItemType Directory -Path $G | Out-Null
$log=Join-Path $me 'pctest_result.txt'; "PS $($PSVersionTable.PSVersion) $(Get-Date)" | Set-Content -LiteralPath $log -Encoding UTF8
$script:bad=0; function T($n,$ok){ $m=$(if($ok){'PASS '}else{$script:bad++;'FAIL '})+$n; Write-Host $m; Add-Content -LiteralPath $log -Value $m -Encoding UTF8 }
function Sha($p){ $s=[IO.File]::OpenRead($p); try{ $h=[Security.Cryptography.SHA256]::Create(); ([BitConverter]::ToString($h.ComputeHash($s))).Replace('-','') }finally{$s.Close()} }
function Run($mode,[switch]$Skip){ $a=@('-Mode',$mode,'-GameDir',$G,'-Yes'); if($Skip){$a+='-SkipScenarios'}; $o=& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $K 'mujang.ps1') @a 2>&1 | Out-String; $o=[IO.File]::ReadAllText((Join-Path $K 'face\last_log.txt')); Add-Content -LiteralPath $log -Value "--- $mode exit $LASTEXITCODE`r`n$o" -Encoding UTF8; $script:out=$o; $LASTEXITCODE }
function Dw($mode){ $o=& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Work 'dw\mujang.ps1') -Mode $mode -GameDir $G -Yes 2>&1 | Out-String; $x=$LASTEXITCODE; Add-Content -LiteralPath $log -Value "--- Deokwang v1.0.0 $mode exit $x`r`n$o" -Encoding UTF8; $script:out=$o; $x }
function Snap{ $r=@{}; Get-ChildItem -LiteralPath $G -Recurse -File | Where-Object { $_.FullName -notlike '*mujang_repair_backup*' } | ForEach-Object { $r[$_.FullName]=Sha $_.FullName }; $r }
function Same($a,$b){ if($a.Count -ne $b.Count){return $false}; foreach($k in $a.Keys){ if($a[$k] -ne $b[$k]){ return $false } }; $true }
Copy-Item -LiteralPath $PcKit -Destination $K -Recurse; Copy-Item -Path (Join-Path (Split-Path -Parent $me) 'kit\*') -Destination $K -Force
foreach($d in 'Data','PK\Scenario','PK\Msg','rules'){ New-Item -ItemType Directory -Force -Path (Join-Path $G $d) | Out-Null }
foreach($f in 'KAO_F_M.S12','KAO_F_S.S12','KAO_W_L.S12','KAO_W_S.S12'){ Copy-Item -LiteralPath (Join-Path $Real "Data\$f") -Destination (Join-Path $G 'Data') }
Copy-Item -LiteralPath (Join-Path $K 'face\KAODATA.orig') -Destination (Join-Path $G 'Data\KAODATA.S12')
Get-ChildItem -LiteralPath (Join-Path $K 'scenario\orig') -File | Copy-Item -Destination (Join-Path $G 'PK\Scenario')
Copy-Item -LiteralPath (Join-Path $K 'msg\orig\S12MSG03.s12') -Destination (Join-Path $G 'PK\Msg')
Copy-Item -LiteralPath (Join-Path $Real 'San12PK CostModZ.exe') -Destination $G; Copy-Item -LiteralPath (Join-Path $Real 'rules\Scenario0.dc') -Destination (Join-Path $G 'rules')
$R=Join-Path $G 'resfiles_01.bin'; Copy-Item -LiteralPath $OrigRes -Destination $R
Get-ChildItem -LiteralPath $Work -Recurse -File | ForEach-Object { $_.IsReadOnly=$false }
T 'Off on a clean copy (puts exe/dc places back)' ((Run 'Off') -eq 0); $s0=Snap
T 'Repair: nothing to repair' (((Run 'Repair') -eq 0) -and $out -match '교정할 것이 없습니다' -and (Same $s0 (Snap)))
T 'On' ((Run 'On') -eq 0); $s104=Snap; $newRes=Sha $R; $m="INFO resfiles_01.bin after On = $newRes"; Write-Host $m; Add-Content -LiteralPath $log -Value $m -Encoding UTF8; T 'On result = face_info.csv' ($newRes -eq (Import-Csv -LiteralPath (Join-Path $K 'face\face_info.csv') | Where-Object { $_.Item -eq 'resfiles_01.bin' }).NewSHA256)
T 'no parser or script error in the log' ($out -notmatch '예상하지 못한'); T 'On again' (((Run 'On') -eq 0) -and $out -match '이미 설치되어 있습니다'); T 'Off' ((Run 'Off') -eq 0); T 'Off result = before' (Same $s0 (Snap))
if ($OldKit) {   # a game that has v1.0.3 must become the same as a fresh v1.0.4, and must come off cleanly
  Copy-Item -LiteralPath $OldKit -Destination (Join-Path $Work 'old') -Recurse
  function Old($mode){ [void](& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Work 'old\mujang.ps1') -Mode $mode -GameDir $G -Yes 2>&1 | Out-String); $LASTEXITCODE }
  T 'v1.0.3: installed' ((Old 'On') -eq 0); T 'v1.0.3: face file as released' ((Sha $R) -eq 'BBBCA8E8F684E46EDFE85A6912EE513042CF7EFCF5E0954C384F8B2E460519ED'); $so=Snap
  T 'over v1.0.3: Repair has nothing to do' (((Run 'Repair') -eq 0) -and $out -match '교정할 것이 없습니다' -and (Same $so (Snap)))
  T 'over v1.0.3: On' (((Run 'On') -eq 0) -and $out -match '새 그림으로 바꿈' -and $out -notmatch '(?m)^\s*[-!] *(resfiles_01\.bin|S12MSG03)'); T 'over v1.0.3: same as a fresh v1.0.4' (Same $s104 (Snap))
  T 'over v1.0.3: On again' (((Run 'On') -eq 0) -and $out -match '이미 설치되어 있습니다'); T 'over v1.0.3: Off gives everything back' (((Run 'Off') -eq 0) -and (Same $s0 (Snap)))
  T 'v1.0.3 on, v1.0.4 Off: everything back' (((Old 'On') -eq 0) -and ((Run 'Off') -eq 0) -and (Same $s0 (Snap)))
}
if ($DwMj) {   # the officer part of the Deokwang patch v1.0.0 must recognise a game that has v1.0.4
  Copy-Item -LiteralPath $DwMj -Destination (Join-Path $Work 'dw') -Recurse
  [void](Dw 'Status'); T 'Deokwang: off before' ($out -match 'STATE off')
  [void](Run 'On'); $sd=Snap; [void](Dw 'Status'); T 'Deokwang: sees v1.0.4 as on' ($out -match 'STATE on'); T 'Deokwang: On again changes nothing' (((Dw 'On') -eq 0) -and (Same $sd (Snap)))
  T 'Deokwang: Off gives everything back' (((Dw 'Off') -eq 0) -and (Same $s0 (Snap)))
}
# only one scenario differs: refused by default, can be left out
$p=Join-Path $G 'PK\Scenario\Scenario1.dat'; $b=[IO.File]::ReadAllBytes($p); $b[5000]=$b[5000] -bxor 1; [IO.File]::WriteAllBytes($p,$b); $h1=Sha $p; $s5=Snap
T 'scenario clash: refused, nothing changed' (((Run 'On') -ne 0) -and $out -match '시나리오만 겹칩니다' -and (Same $s5 (Snap)))
T 'left out: installed' (((Run 'On' -Skip) -eq 0) -and $out -match '빼고 설치한 시나리오: Scenario1.dat'); T 'left out: that scenario is untouched' ((Sha $p) -eq $h1)
T 'left out: Off gives everything back' (((Run 'Off') -eq 0) -and (Same $s5 (Snap))); $b[5000]=$b[5000] -bxor 1; [IO.File]::WriteAllBytes($p,$b)
# other mods that do not overlap: told, then installed
$f=[IO.File]::OpenWrite($R); $f.Position=60000000; $f.Write((New-Object byte[] 5000),0,5000); $f.Close(); $s6=Snap
T 'no overlap: notice and installed' (((Run 'On') -eq 0) -and $out -match '\[알림\]' -and $out -match '이어서 설치합니다' -and $out -match 'resfiles_01.bin : 얼굴 그림이'); T 'no overlap: Off gives everything back' (((Run 'Off') -eq 0) -and (Same $s6 (Snap)))
# file in use
$f=[IO.File]::Open((Join-Path $G 'PK\Msg\S12MSG03.s12'),'Open','Read','Read'); $r1=Run 'On'; $o1=$out; $f.Close(); T 'file in use: refused, nothing changed' (($r1 -ne 0) -and $o1 -match '게임과 얼굴에디터를 끄고' -and (Same $s6 (Snap)))
# another person's game: added faces, a used slot, other face list, one changed scenario, one missing scenario
$f=[IO.File]::OpenWrite($R); $f.Position=60000000; $f.Write((New-Object byte[] 5000),0,5000); $f.Position=10352; $f.WriteByte(7); $f.SetLength($f.Length+2269536); $f.Close()
$p=Join-Path $G 'Data\KAODATA.S12'; $b=[IO.File]::ReadAllBytes($p); $b[172]=$b[172] -bor 1; [IO.File]::WriteAllBytes($p,$b)
$p=Join-Path $G 'PK\Scenario\Scenario1.dat'; $b=[IO.File]::ReadAllBytes($p); $b[5000]=$b[5000] -bxor 1; [IO.File]::WriteAllBytes($p,$b)
Remove-Item -LiteralPath (Join-Path $G 'PK\Scenario\Scenario3.dat'); $s1=Snap
T 'On is refused' ((Run 'On') -ne 0); T 'message points to Repair' ($out -match 'MujangPatch_Repair'); T 'all clashes are listed together' ($out -match 'resfiles_01.bin' -and $out -match 'KAODATA' -and $out -match 'Scenario1.dat' -and $out -match 'Scenario3.dat'); T 'nothing changed' (Same $s1 (Snap))
T 'Repair' ((Run 'Repair') -eq 0); T 'Repair warns first' ($out -match '\[주의\]' -and $out -match '게임 원본 얼굴로 돌아갑니다'); T 'repaired face file = game original' ((Sha $R) -eq '70DDEC5583DA0B450D2FF77C92F4808AC5B75AB4CA1DFC65FD39745D1448DEAA')
$s2=Snap; T 'On after repair' ((Run 'On') -eq 0); $s3=Snap; T 'Undo refused while On' (((Run 'Undo') -ne 0) -and (Same $s3 (Snap)))
T 'Off after repair' (((Run 'Off') -eq 0) -and (Same $s2 (Snap))); T 'Undo' ((Run 'Undo') -eq 0); T 'Undo result = that person''s files' (Same $s1 (Snap)); T 'Undo again: nothing' (((Run 'Undo') -eq 0) -and $out -match '되돌릴 교정 기록이 없습니다')
# things the tool must not touch
$p=Join-Path $G 'San12PK CostModZ.exe'; $f=[IO.File]::OpenWrite($p); $f.Position=3454616; $f.WriteByte(1); $f.Close(); $s4=Snap
T 'exe used by another patch: refused' (((Run 'Repair') -ne 0) -and $out -match '3454616'); T 'nothing changed (exe)' (Same $s4 (Snap))
$m="DONE, failed: $bad"; Write-Host $m; Add-Content -LiteralPath $log -Value $m -Encoding UTF8
