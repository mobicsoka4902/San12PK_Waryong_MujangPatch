# Makes the distribution folder + zip from this kit (developer PC only). Reads the kit, never touches the game.
$ErrorActionPreference = 'Stop'
$Kit = Split-Path -Parent $MyInvocation.MyCommand.Path
$stamp = Get-Date -Format 'yyyyMMdd_HHmm'
$Root = Join-Path (Split-Path -Parent $Kit) 'MujangPatch_release'
$Name = "San12PK_Waryong_MujangPatch_413_$stamp"
$Out = Join-Path $Root $Name
function Fail($m) { Write-Host "ERROR: $m"; exit 1 }
function Sha($p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
if (Test-Path -LiteralPath $Out) { Fail "already exists: $Out" }
$files = @('MujangPatch_On.bat','MujangPatch_Off.bat','MujangPatch_Repair.bat','MujangPatch_RepairUndo.bat','mujang.ps1','manifest.csv','msg.csv','exe.csv','face_parts.csv',
  'face\face_patch.bin','face\face_tail.bin','face\face_info.csv','face\KAODATA.orig','face\KAODATA.new','tokgi\dc_patch.bin')
$man = @(Import-Csv -LiteralPath (Join-Path $Kit 'manifest.csv') | Where-Object { $_.Optional -ne '1' })   # Scenario90/91 = developer test scenarios, not shipped
$files = @($files | Where-Object { $_ -ne 'manifest.csv' })
foreach ($r in $man) { $files += "scenario\orig\$($r.File)"; $files += "scenario\new\$($r.File)" }
foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'msg.csv'))) { $leaf = Split-Path -Leaf $r.File; $files += "msg\orig\$leaf"; $files += "msg\new\$leaf" }
# check the kit is complete and consistent before copying
foreach ($f in $files) { if (-not (Test-Path -LiteralPath (Join-Path $Kit $f))) { Fail "kit file missing: $f" } }
foreach ($r in $man) {
  if ((Sha (Join-Path $Kit "scenario\orig\$($r.File)")) -ne $r.OrigSHA256) { Fail "scenario\orig\$($r.File) hash differs from manifest" }
  if ((Sha (Join-Path $Kit "scenario\new\$($r.File)")) -ne $r.NewSHA256) { Fail "scenario\new\$($r.File) hash differs from manifest" } }
foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'msg.csv'))) { $leaf = Split-Path -Leaf $r.File
  if ((Sha (Join-Path $Kit "msg\orig\$leaf")) -ne $r.OrigSHA256) { Fail "msg\orig\$leaf hash differs" }
  if ((Sha (Join-Path $Kit "msg\new\$leaf")) -ne $r.NewSHA256) { Fail "msg\new\$leaf hash differs" } }
$fi = @{}; foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'face\face_info.csv'))) { $fi[$r.Item] = $r }
if ((Sha (Join-Path $Kit 'face\KAODATA.orig')) -ne $fi['KAODATA.S12'].OrigSHA256) { Fail 'face\KAODATA.orig hash differs' }
if ((Sha (Join-Path $Kit 'face\KAODATA.new')) -ne $fi['KAODATA.S12'].NewSHA256) { Fail 'face\KAODATA.new hash differs' }
$readme = Get-ChildItem -LiteralPath $Kit -Filter 'dist_readme*.txt' | Select-Object -First 1
if (-not $readme) { Fail 'dist_readme.txt missing' }
Write-Host "Copying $($files.Count + 2) files to $Out ..."
foreach ($f in $files) {
  $d = Join-Path $Out $f; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $d) | Out-Null
  Copy-Item -LiteralPath (Join-Path $Kit $f) -Destination $d
  if ((Sha $d) -ne (Sha (Join-Path $Kit $f))) { Fail "copy check failed: $f" }
}
$man | Export-Csv -LiteralPath (Join-Path $Out 'manifest.csv') -NoTypeInformation -Encoding ASCII
$rd = Join-Path $Out ([string][char]0xC77D + [char]0xC5B4 + [char]0xC8FC + [char]0xC138 + [char]0xC694 + '.txt')   # readme file name in Korean
Copy-Item -LiteralPath $readme.FullName -Destination $rd
Write-Host 'Making zip (1-3 min)...'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = Join-Path $Root "$Name.zip"
[IO.Compression.ZipFile]::CreateFromDirectory($Out, $zip, [IO.Compression.CompressionLevel]::Optimal, $true)
$z = [IO.Compression.ZipFile]::OpenRead($zip); $n = $z.Entries.Count; $z.Dispose()
if ($n -ne $files.Count + 2) { Fail "zip has $n entries, expected $($files.Count + 2)" }
Write-Host "OK: $Out"
Write-Host "OK: $zip ($([math]::Round((Get-Item -LiteralPath $zip).Length/1MB)) MB, $n files, sha256 $(Sha $zip))"
exit 0
