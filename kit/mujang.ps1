param([Parameter(Mandatory=$true)][ValidateSet('On','Off','Build','Repair','Undo')][string]$Mode,
      [string]$GameDir = '',
      [string]$OrigRes = '',
      [string]$OrigKao = '',
      [switch]$Yes, [switch]$SkipScenarios)
# This file is UTF-8 with BOM: PowerShell 5.1 needs the BOM to read the Korean messages.
# Mujang (officer) patch (2027-01-01 g: face pictures of v1.0.3 and older are recognised (AltSHA256 in face_parts.csv) and replaced by the new ones; 2026-12-25 f: checks every place first and explains clashes with other mods in Korean, scenarios of other mods can be left out; 2026-12-24 e: resfiles_01.bin is recognised by the places this patch uses, not by one hash of the whole file, so copies with other face pictures work too; 2026-12-20 d: finds the game folder by itself; c: + wateuk skills in rules\Scenario0.dc; b: costs by stat-sum +-10 median; older patched scenarios accepted via AltSHA256): 413 historical officers from ROTK14 + faces + biographies (+ 2 small exe changes so slots 832+ can show one). One On/Off for everything.
$ErrorActionPreference = 'Stop'
$Kit = Split-Path -Parent $MyInvocation.MyCommand.Path
# find the game folder: -GameDir, else a folder above the kit (kit put inside the game folder), else Steam paths, else ask.
function Test-Game([string]$d) { if (-not $d) { return $false }; try { return ((Test-Path -LiteralPath ([IO.Path]::Combine($d,'PK','Scenario'))) -and (Test-Path -LiteralPath ([IO.Path]::Combine($d,'resfiles_01.bin')))) } catch { return $false } }
if (-not $GameDir) {
  $cand = New-Object System.Collections.Generic.List[string]
  $p = Split-Path -Parent $Kit
  while ($p) { $cand.Add($p); $q = Split-Path -Parent $p; if (-not $q -or $q -eq $p) { break }; $p = $q }
  $sp = $null; try { $sp = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch {}
  if ($sp) {
    $cand.Add([IO.Path]::Combine($sp,'steamapps','common','San12WPK'))
    $vdf = [IO.Path]::Combine($sp,'steamapps','libraryfolders.vdf')
    if (Test-Path -LiteralPath $vdf) { foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) { $cand.Add([IO.Path]::Combine($m.Groups[1].Value.Replace('\\','\'),'steamapps','common','San12WPK')) } }
  }
  foreach ($dr in 'C','D','E','F','G') { $cand.Add("${dr}:\Program Files (x86)\Steam\steamapps\common\San12WPK"); $cand.Add("${dr}:\SteamLibrary\steamapps\common\San12WPK") }
  foreach ($d in $cand) { if (Test-Game $d) { $GameDir = $d; break } }
  if (-not $GameDir) {
    Write-Host '게임 폴더를 자동으로 찾지 못했습니다.'
    $GameDir = ([string](Read-Host '게임 폴더 주소를 붙여넣고 엔터를 눌러 주세요 (resfiles_01.bin 파일과 PK 폴더가 있는 곳)')).Trim().Trim('"')
    if (-not (Test-Game $GameDir)) { Write-Host "오류: 게임 폴더가 아닙니다: $GameDir  게임 파일은 바꾸지 않았습니다."; exit 1 }
  }
} elseif (-not (Test-Game $GameDir)) { Write-Host "오류: 게임 폴더가 아닙니다: $GameDir  게임 파일은 바꾸지 않았습니다."; exit 1 }
Write-Host "게임 폴더: $GameDir"
$ScDir = Join-Path $GameDir 'PK\Scenario'
$ResPath = Join-Path $GameDir 'resfiles_01.bin'
$KaoPath = Join-Path $GameDir 'Data\KAODATA.S12'
$FaceDir = Join-Path $Kit 'face'
$PatchBin = Join-Path $FaceDir 'face_patch.bin'
$TailBin = Join-Path $FaceDir 'face_tail.bin'
$InfoCsv = Join-Path $FaceDir 'face_info.csv'

Add-Type -TypeDefinition @'
using System; using System.IO; using System.Collections.Generic; using System.Security.Cryptography;
public static class MJ {
  const int BUF = 16 << 20;
  static FileStream OpenR(string p) { return new FileStream(p, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16); }
  class Ch { public long Off; public byte[] O; public byte[] N; }
  static List<Ch> Read(string patch, out long ol, out long nl) {
    var r = new List<Ch>();
    using (var br = new BinaryReader(OpenR(patch))) {
      if (new string(br.ReadChars(8)) != "MJFP0001") throw new Exception("bad patch file");
      ol = br.ReadInt64(); nl = br.ReadInt64(); int n = br.ReadInt32();
      for (int i = 0; i < n; i++) { var c = new Ch(); c.Off = br.ReadInt64(); int len = br.ReadInt32(); c.O = br.ReadBytes(len); c.N = br.ReadBytes(len); r.Add(c); }
    }
    return r;
  }
  public static string Make(string orig, string cur, string patch, string tail) {
    long ol = new FileInfo(orig).Length, nl = new FileInfo(cur).Length;
    if (nl < ol) throw new Exception("current file is smaller than original");
    var ranges = new List<long[]>(); long total = 0;
    using (var a = OpenR(orig)) using (var b = OpenR(cur)) {
      var ba = new byte[BUF]; var bb = new byte[BUF]; long pos = 0;
      while (pos < ol) {
        int want = (int)Math.Min(BUF, ol - pos);
        Fill(a, ba, want); Fill(b, bb, want);
        for (int i = 0; i < want; i++) if (ba[i] != bb[i]) {
          long p = pos + i;
          if (ranges.Count > 0 && p - ranges[ranges.Count - 1][1] <= 64) ranges[ranges.Count - 1][1] = p + 1;
          else ranges.Add(new long[] { p, p + 1 });
        }
        pos += want;
      }
    }
    foreach (var r in ranges) total += r[1] - r[0];
    if (total > (64L << 20)) throw new Exception("too many differences: " + total);
    using (var a = OpenR(orig)) using (var b = OpenR(cur)) using (var w = new BinaryWriter(File.Create(patch))) {
      w.Write("MJFP0001".ToCharArray()); w.Write(ol); w.Write(nl); w.Write(ranges.Count);
      foreach (var r in ranges) {
        int len = (int)(r[1] - r[0]); var x = new byte[len]; var y = new byte[len];
        a.Position = r[0]; Fill(a, x, len); b.Position = r[0]; Fill(b, y, len);
        w.Write(r[0]); w.Write(len); w.Write(x); w.Write(y);
      }
    }
    using (var b = OpenR(cur)) using (var t = File.Create(tail)) { b.Position = ol; b.CopyTo(t, BUF); }
    return ranges.Count + " chunks, " + total + " bytes changed, tail " + (nl - ol);
  }
  static void Fill(Stream s, byte[] buf, int n) { int got = 0; while (got < n) { int k = s.Read(buf, got, n - got); if (k <= 0) throw new Exception("short read"); got += k; } }
  // hash of the file that applying (on=true) or removing (on=false) would produce, without writing anything
  public static string Virtual(string src, string patch, string tail, bool on) {
    long ol, nl; var cs = Read(patch, out ol, out nl);
    long outLen = on ? ol : ol; // body length before tail
    using (var sha = SHA256.Create()) using (var s = OpenR(src)) {
      var buf = new byte[BUF]; long pos = 0; int ci = 0;
      while (pos < outLen) {
        int want = (int)Math.Min(BUF, outLen - pos); Fill(s, buf, want);
        while (ci < cs.Count && cs[ci].Off < pos + want) {
          var c = cs[ci]; var data = on ? c.N : c.O;
          for (int i = 0; i < data.Length; i++) { long p = c.Off + i; if (p >= pos && p < pos + want) buf[p - pos] = data[i]; }
          if (c.Off + data.Length <= pos + want) ci++; else break;
        }
        sha.TransformBlock(buf, 0, want, null, 0); pos += want;
      }
      if (on) using (var t = OpenR(tail)) { int k; while ((k = t.Read(buf, 0, BUF)) > 0) sha.TransformBlock(buf, 0, k, null, 0); }
      sha.TransformFinalBlock(new byte[0], 0, 0);
      return BitConverter.ToString(sha.Hash).Replace("-", "");
    }
  }
  static bool Same(Stream f, long off, byte[] want) { var b = new byte[want.Length]; f.Position = off; Fill(f, b, b.Length); for (int i = 0; i < b.Length; i++) if (b[i] != want[i]) return false; return true; }
  // off = original length and every place we write still holds the original bytes; on = our length, our bytes, our tail; old = the same with the tail of an older version of this patch (oldTailShas, ';' separated).
  // Face pictures elsewhere in the file may differ (face editor, other builds); they are never touched. Else: length:<n> / used:<offset> / tail
  public static string State(string target, string patch, string tailSha, string oldTailShas) {
    long ol, nl; var cs = Read(patch, out ol, out nl);
    using (var f = OpenR(target)) {
      if (f.Length != ol && f.Length != nl) return "length:" + f.Length;
      bool on = f.Length == nl;
      foreach (var c in cs) if (!Same(f, c.Off, on ? c.N : c.O)) return "used:" + c.Off;
      if (!on) return "off";
      using (var sha = SHA256.Create()) { f.Position = ol; string h = BitConverter.ToString(sha.ComputeHash(f)).Replace("-", ""); return h == tailSha ? "on" : Array.IndexOf((oldTailShas ?? "").Split(';'), h) >= 0 ? "old" : "tail"; }
    }
  }
  // rebuild resfiles_01.bin with the game's own face files (Data\KAO_*.S12). Everything that is not a face picture is kept. src is only read.
  static readonly long[] PO = { 64, 11522980, 14537720, 743466060, 789181600, 836120464 };
  static readonly long[] PL = { 11522912, 3014736, 728928336, 45715536, 46938860, 4532560 };
  static readonly string[] PF = { "KAO_F_M.S12", "KAO_F_S.S12", "KAO_W_L.S12", "KAO_W_S.S12" };
  public static string CanRebuild(string src, string dataDir, string patch) {
    long ol, nl; Read(patch, out ol, out nl);
    using (var s = OpenR(src)) {
      if (s.Length < ol) return "the file is shorter than the game's own file (" + s.Length + " bytes)";
      var h = new byte[64]; Fill(s, h, 64);
      if (h[0] != 'L' || h[1] != 'I' || h[2] != 'N' || h[3] != 'K' || BitConverter.ToInt32(h, 4) != 6) return "not a known resfiles_01.bin layout";
      for (int i = 0; i < 6; i++) if (BitConverter.ToUInt32(h, 16 + 8 * i) != PO[i] || BitConverter.ToUInt32(h, 20 + 8 * i) != PL[i]) return "not a known resfiles_01.bin layout (part " + i + ")";
    }
    for (int i = 0; i < 4; i++) { var f = new FileInfo(Path.Combine(dataDir, PF[i])); if (!f.Exists || f.Length != PL[i]) return "Data\\" + PF[i] + " is missing or has another size"; }
    return "";
  }
  public static void Rebuild(string src, string dataDir, string dst, string patch) {
    long ol, nl; Read(patch, out ol, out nl);
    using (var s = OpenR(src)) using (var d = new FileStream(dst, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
      long pos = 0;
      for (int i = 0; i < 4; i++) {
        s.Position = pos; CopyN(s, d, PO[i] - pos);
        using (var k = OpenR(Path.Combine(dataDir, PF[i]))) CopyN(k, d, PL[i]);
        pos = PO[i] + PL[i];
      }
      s.Position = pos; CopyN(s, d, ol - pos); d.Flush(true);
    }
  }
  static void CopyN(Stream a, Stream b, long n) { var buf = new byte[1 << 20]; while (n > 0) { int w = (int)Math.Min(buf.Length, n); Fill(a, buf, w); b.Write(buf, 0, w); n -= w; } }
  // KAODATA.S12 = 12 B header + one bit per face. Only the bits of our faces (orig xor new) are checked and changed.
  public static string KaoState(byte[] cur, byte[] orig, byte[] neu) {
    if (cur.Length != orig.Length || neu.Length != orig.Length) return "size";
    bool on = true, off = true;
    for (int i = 0; i < cur.Length; i++) {
      int m = orig[i] ^ neu[i];
      if (i < 12 && cur[i] != orig[i]) return "header";
      if ((cur[i] & m) != (neu[i] & m)) on = false;
      if ((cur[i] & m) != (orig[i] & m)) off = false;
    }
    return on ? "on" : off ? "off" : "used";
  }
  public static byte[] KaoMake(byte[] cur, byte[] orig, byte[] neu, bool on) {
    var r = (byte[])cur.Clone();
    for (int i = 0; i < r.Length; i++) { int m = orig[i] ^ neu[i]; r[i] = (byte)((cur[i] & ~m) | ((on ? neu[i] : orig[i]) & m)); }
    return r;
  }
  // write the target into the original (on=false) or patched (on=true) form. Works from any half-written state too:
  // the body beyond the original length is never needed, the tail comes from the kit.
  public static void Apply(string target, string patch, string tail, bool on) {
    long ol, nl; var cs = Read(patch, out ol, out nl);
    if (on && new FileInfo(tail).Length != nl - ol) throw new Exception("face_tail.bin has wrong size");
    using (var f = new FileStream(target, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) {
      if (f.Length < ol) throw new Exception("target is shorter than original length");
      f.SetLength(ol);
      foreach (var c in cs) { var d = on ? c.N : c.O; f.Position = c.Off; f.Write(d, 0, d.Length); }
      if (on) { f.Position = ol; using (var t = OpenR(tail)) t.CopyTo(f, BUF); }
      f.Flush(true);
    }
  }
}
'@

function Get-Sha($p) {
  $s = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite'); try { $h = [Security.Cryptography.SHA256]::Create(); ([BitConverter]::ToString($h.ComputeHash($s))).Replace('-','') } finally { $s.Close() } }
New-Item -ItemType Directory -Force -Path $FaceDir | Out-Null
$Log = Join-Path $FaceDir 'last_log.txt'
"$(Get-Date -Format s) Mode=$Mode PS=$($PSVersionTable.PSVersion) Game=$GameDir" | Set-Content -LiteralPath $Log -Encoding UTF8
function Say($m) { Write-Host $m; Add-Content -LiteralPath $Log -Value $m -Encoding UTF8 }
$NC = '게임 파일은 하나도 바꾸지 않았습니다.'
function Fail($m) { Say "오류: $m"; exit 1 }
trap { Say ("예상하지 못한 오류입니다. 이 글을 만든 사람에게 보내 주세요: " + $_.Exception.ToString() + " @ " + $_.InvocationInfo.PositionMessage); exit 1 }

function HexOf([byte[]]$b) { [BitConverter]::ToString($b).Replace('-','') }
function BytesOf([string]$h) { $b = New-Object byte[] ($h.Length/2); for ($i=0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($h.Substring($i*2,2),16) }; ,$b }
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Collections.Generic;
public static class TK {
  class Ch { public long Off; public byte[] O; public byte[] N; }
  static List<Ch> Read(string p, out long size) {
    var r = new List<Ch>();
    using (var br = new BinaryReader(File.OpenRead(p))) {
      if (new string(br.ReadChars(8)) != "MJDC0001") throw new Exception("bad patch file");
      size = br.ReadInt64(); int n = br.ReadInt32();
      for (int i = 0; i < n; i++) { var c = new Ch(); c.Off = br.ReadInt64(); int len = br.ReadInt32(); c.O = br.ReadBytes(len); c.N = br.ReadBytes(len); if (c.O.Length != len || c.N.Length != len) throw new Exception("patch file is cut"); r.Add(c); }
    }
    return r;
  }
  static bool Eq(byte[] a, byte[] b) { if (a.Length != b.Length) return false; for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false; return true; }
  // on / off / mixed / size / foreign:<offset>
  public static string State(string dc, string patch) {
    long size; var cs = Read(patch, out size);
    if (new FileInfo(dc).Length != size) return "size";
    int on = 0, off = 0;
    using (var f = new FileStream(dc, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
      foreach (var c in cs) {
        var b = new byte[c.O.Length]; f.Position = c.Off; if (f.Read(b, 0, b.Length) != b.Length) return "size";
        bool isN = Eq(b, c.N), isO = Eq(b, c.O);
        if (isN) on++; if (isO) off++;
        if (!isN && !isO) return "foreign:" + c.Off;
      }
    }
    if (on == cs.Count) return "on"; if (off == cs.Count) return "off"; return "mixed";
  }
  public static void Apply(string dc, string patch, bool turnOn) {
    long size; var cs = Read(patch, out size);
    using (var f = new FileStream(dc, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) {
      foreach (var c in cs) { var w = turnOn ? c.N : c.O; f.Position = c.Off; f.Write(w, 0, w.Length); }
      f.Flush(true);
    }
  }
}
'@

if ($Mode -eq 'Build') {
  # one-time: make face\ files from the original backup and the current (patched) game files. Reads only, game is not changed.
  if ($OrigRes -eq '') {   # default: sibling backup folder *_20261219 made before the first faces were added
    $bk = Get-ChildItem -LiteralPath (Split-Path -Parent $Kit) -Directory | Where-Object { $_.Name -like '*_20261219' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'resfiles_01.bin')) } | Select-Object -First 1
    if ($bk) { $OrigRes = Join-Path $bk.FullName 'resfiles_01.bin'; $OrigKao = Join-Path $bk.FullName 'KAODATA.S12' }
  }
  if (-not (Test-Path -LiteralPath $OrigRes)) { Fail "original resfiles_01.bin not found: $OrigRes" }
  if (-not (Test-Path -LiteralPath $OrigKao)) { Fail "original KAODATA.S12 not found: $OrigKao" }
  New-Item -ItemType Directory -Force -Path $FaceDir | Out-Null
  Say 'Hashing files (1-2 min)...'
  $oh = Get-Sha $OrigRes; $nh = Get-Sha $ResPath
  Say 'Comparing...'
  $msg = [MJ]::Make($OrigRes, $ResPath, $PatchBin, $TailBin); Say $msg
  Say 'Checking patch both ways...'
  $v1 = [MJ]::Virtual($OrigRes, $PatchBin, $TailBin, $true)
  $v2 = [MJ]::Virtual($ResPath, $PatchBin, $TailBin, $false)
  if ($v1 -ne $nh) { Fail "patch check failed (on)" }
  if ($v2 -ne $oh) { Fail "patch check failed (off)" }
  Copy-Item -LiteralPath $OrigKao -Destination (Join-Path $FaceDir 'KAODATA.orig') -Force
  Copy-Item -LiteralPath $KaoPath -Destination (Join-Path $FaceDir 'KAODATA.new') -Force
  $ko = Get-Sha (Join-Path $FaceDir 'KAODATA.orig'); $kn = Get-Sha (Join-Path $FaceDir 'KAODATA.new')
  "Item,OrigSHA256,NewSHA256`r`nresfiles_01.bin,$oh,$nh`r`nKAODATA.S12,$ko,$kn" | Set-Content -LiteralPath $InfoCsv -Encoding ASCII
  "File,Size,SHA256`r`nface_patch.bin,$((Get-Item -LiteralPath $PatchBin).Length),$(Get-Sha $PatchBin)`r`nface_tail.bin,$((Get-Item -LiteralPath $TailBin).Length),$(Get-Sha $TailBin)" | Set-Content -LiteralPath (Join-Path $Kit 'face_parts.csv') -Encoding ASCII
  Say "OK: face patch built. resfiles_01 orig $oh new $nh"
  exit 0
}

if (-not (Test-Path -LiteralPath $ScDir)) { Fail "시나리오 폴더가 없습니다: $ScDir" }
foreach ($p in @($InfoCsv,$PatchBin,$TailBin,(Join-Path $FaceDir 'KAODATA.orig'),(Join-Path $FaceDir 'KAODATA.new'))) { if (-not (Test-Path -LiteralPath $p)) { Fail "패치 폴더에 파일이 없습니다: $p  압축을 다시 풀어 주세요." } }
$info = @{}; foreach ($r in (Import-Csv -LiteralPath $InfoCsv)) { $info[$r.Item] = $r }
$PartsCsv = Join-Path $Kit 'face_parts.csv'
if (-not (Test-Path -LiteralPath $PartsCsv)) { Fail "패치 폴더에 파일이 없습니다: $PartsCsv  압축을 다시 풀어 주세요." }
$want = if ($Mode -eq 'On') { 'NewSHA256' } else { 'OrigSHA256' }
$from = if ($Mode -eq 'On') { 'OrigSHA256' } else { 'NewSHA256' }

# Repair: put files that this patch does not know back to the base it needs. Every replaced file is kept in <game>\mujang_repair_backup\<time>\.
$RepRoot = Join-Path $GameDir 'mujang_repair_backup'
function Test-Free([string]$p) { try { $t = [IO.File]::Open($p, 'Open', 'ReadWrite', 'None'); $t.Close(); return $true } catch { return $false } }
if ($Mode -eq 'Repair') {
  Say '파일을 살펴봅니다. 아직 아무것도 바꾸지 않습니다. (1~3분)'
  $fix = @(); $block = @(); $info1 = Import-Csv -LiteralPath $PartsCsv; $tr = $info1 | Where-Object { $_.File -eq 'face_tail.bin' }; $tailSha = $tr.SHA256; $tailOld = [string]$tr.AltSHA256
  foreach ($x in $info1) { if ((Get-Sha (Join-Path $FaceDir $x.File)) -ne $x.SHA256) { Fail "패치 파일이 깨졌습니다: face\$($x.File)  압축을 다시 풀어 주세요. $NC" } }
  $rows = @()
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'manifest.csv'))) { if ($r.Optional -ne '1') { $rows += ,@("PK\Scenario\$($r.File)", (Join-Path $Kit "scenario\orig\$($r.File)"), $r) } }
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'msg.csv'))) { $rows += ,@($r.File, (Join-Path $Kit "msg\orig\$(Split-Path -Leaf $r.File)"), $r) }
  foreach ($x in $rows) {
    $g = Join-Path $GameDir $x[0]; $r = $x[2]
    $h = if (Test-Path -LiteralPath $g) { Get-Sha $g } else { '' }
    $known = @($r.OrigSHA256, $r.NewSHA256) + @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
    if ($known -contains $h) { continue }
    if ((Get-Sha $x[1]) -ne $r.OrigSHA256) { Fail "패치 파일이 깨졌습니다: $($x[1])  압축을 다시 풀어 주세요. $NC" }
    $fix += [pscustomobject]@{ File = $x[0]; Src = $x[1]; Before = $h; After = $r.OrigSHA256; Why = $(if ($h) { '다른 모드가 바꾼 파일입니다. 원본으로 되돌립니다.' } else { '파일이 없습니다. 원본을 넣습니다.' }) }
  }
  $kaoO = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.orig')); $kaoN = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.new'))
  $resBad = $false; $kaoBad = $true; $kh = ''
  if (Test-Path -LiteralPath $KaoPath) { $kh = Get-Sha $KaoPath; $kaoBad = @('on','off') -notcontains [MJ]::KaoState([IO.File]::ReadAllBytes($KaoPath), $kaoO, $kaoN) }
  $rs = [MJ]::State($ResPath, $PatchBin, $tailSha, $tailOld)
  if (@('on','off','old') -notcontains $rs) {
    $why = [MJ]::CanRebuild($ResPath, (Join-Path $GameDir 'Data'), $PatchBin)
    if ($why) { $block += "resfiles_01.bin : 얼굴 파일을 다시 만들 수 없습니다. 게임의 Data 폴더에 있는 얼굴 파일이 원본과 다르거나, 얼굴 파일이 처음 보는 모양입니다. ($why)" } else { $resBad = $true }
  }
  $kaoOrigSha = Get-Sha (Join-Path $FaceDir 'KAODATA.orig')
  if ($kaoBad -or ($resBad -and $kh -ne $kaoOrigSha)) { $fix += [pscustomobject]@{ File = 'Data\KAODATA.S12'; Src = (Join-Path $FaceDir 'KAODATA.orig'); Before = $kh; After = $kaoOrigSha; Why = '쓰는 얼굴 번호 목록입니다. 원본으로 되돌립니다.' } }
  # exe and skill file belong to other patches too, so they are only reported
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'exe.csv'))) {
    $g = Join-Path $GameDir $r.File; if (-not (Test-Path -LiteralPath $g)) { $block += "$($r.File) : 파일이 없습니다. 와룡모드 7.91이 깔려 있는지 확인해 주세요."; continue }
    $buf = New-Object byte[] ($r.OrigHex.Length / 2); $fs = [IO.File]::Open($g, 'Open', 'Read', 'ReadWrite'); try { $fs.Position = [long]$r.Offset; [void]$fs.Read($buf, 0, $buf.Length) } finally { $fs.Close() }
    if (@($r.OrigHex, $r.NewHex) -notcontains (HexOf $buf)) { $block += "$($r.File) : 이 패치가 고칠 자리($($r.Offset))를 다른 패치가 이미 바꿨거나 다른 판의 실행 파일입니다." }
  }
  $dc = Join-Path $GameDir 'rules\Scenario0.dc'
  if (-not (Test-Path -LiteralPath $dc)) { $block += 'rules\Scenario0.dc : 파일이 없습니다. 와룡모드 7.91이 깔려 있는지 확인해 주세요.' }
  else { $d = [TK]::State($dc, (Join-Path $Kit 'tokgi\dc_patch.bin')); if (@('on','off','mixed') -notcontains $d) { $block += "rules\Scenario0.dc : 와룡 7.91의 특기 파일이 아니거나, 다른 패치가 같은 무장 칸을 쓰고 있습니다. ($d)" } }
  Say ''
  if ($resBad) { Say " - resfiles_01.bin : 이 패치가 쓸 얼굴 자리가 원본과 다릅니다. 모든 얼굴 그림을 게임 원본으로 되돌립니다. ($rs)" }
  foreach ($x in $fix) { Say " - $($x.File) : $($x.Why)" }
  foreach ($x in $block) { Say " ! $x" }
  if ($block.Count) { Fail "! 가 붙은 줄은 교정으로 고칠 수 없습니다. $NC 화면의 글이나 face\last_log.txt 파일을 만든 사람에게 보내 주세요." }
  if (-not $resBad -and $fix.Count -eq 0) { Say '교정할 것이 없습니다. MujangPatch_On.bat 을 실행하면 됩니다.'; exit 0 }
  foreach ($f in @($fix | Where-Object { $_.Before } | ForEach-Object { Join-Path $GameDir $_.File }) + $ResPath) { if (-not (Test-Free $f)) { Fail "$f 파일을 다른 프로그램이 쓰고 있거나 읽기 전용입니다. 게임과 얼굴에디터를 끄고 다시 실행해 주세요. $NC" } }
  $free = $null; try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($GameDir))).AvailableFreeSpace } catch {}
  if ($resBad -and $free -ne $null -and $free -lt 1400000000) { Fail "게임이 있는 드라이브에 빈 공간이 모자랍니다. 1.4GB가 필요합니다. $NC" }
  Say ''
  Say '[주의] 위 파일을 원본으로 바꿉니다. 다른 모드로 바꾼 것은 게임에서 사라집니다.'
  if ($resBad) { Say '  - 얼굴 모드로 바꾸거나 더한 얼굴 그림이 모두 게임 원본 얼굴로 돌아갑니다.' }
  if (@($fix | Where-Object { $_.File -like 'PK\Scenario\*' }).Count) { Say '  - 목록에 나온 시나리오는 와룡모드 7.91 원본으로 돌아갑니다.' }
  if (@($fix | Where-Object { $_.File -like 'PK\Msg\*' }).Count) { Say '  - 무장 열전 글이 와룡모드 7.91 원본으로 돌아갑니다.' }
  Say '  지금 파일은 게임 폴더의 mujang_repair_backup 에 남겨 두므로 나중에 되돌릴 수 있습니다.'
  Say '  쓰던 모드를 그대로 두고 싶으면 여기서 그만두세요.'
  if (-not $Yes) { if (([string](Read-Host '원본으로 바꾸려면 Y, 그만두려면 그냥 엔터')).Trim() -notmatch '^[Yy]$') { Say "그만두었습니다. $NC"; exit 1 } }
  $bk = Join-Path $RepRoot (Get-Date -Format 'yyyyMMdd_HHmmss'); New-Item -ItemType Directory -Path $bk | Out-Null
  $list = @(); $done = @(); $new = "$ResPath.mujang_new"
  try {
    if ($resBad) {
      Say '얼굴 파일을 새로 만드는 중입니다...'
      if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new }
      [MJ]::Rebuild($ResPath, (Join-Path $GameDir 'Data'), $new, $PatchBin)
      if ([MJ]::State($new, $PatchBin, $tailSha, $tailOld) -ne 'off') { throw '다시 만든 얼굴 파일도 맞지 않습니다. Data 폴더의 얼굴 파일도 바뀌어 있습니다.' }
      $list += [pscustomobject]@{ File = 'resfiles_01.bin'; Before = (Get-Sha $ResPath); After = (Get-Sha $new) }
    }
    foreach ($x in $fix) {   # copy every present file first
      if ($x.Before) { $b = Join-Path $bk $x.File; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $b) | Out-Null; Copy-Item -LiteralPath (Join-Path $GameDir $x.File) -Destination $b; if ((Get-Sha $b) -ne $x.Before) { throw "백업 확인 실패: $($x.File)" } }
      $list += [pscustomobject]@{ File = $x.File; Before = $x.Before; After = $x.After }
    }
    $list | Export-Csv -LiteralPath (Join-Path $bk 'list.csv') -NoTypeInformation -Encoding ASCII
    foreach ($x in $fix) { $done += $x; $g = Join-Path $GameDir $x.File; Copy-Item -LiteralPath $x.Src -Destination $g -Force; if ((Get-Sha $g) -ne $x.After) { throw "복사 확인 실패: $($x.File)" } }
    if ($resBad) { Move-Item -LiteralPath $ResPath -Destination (Join-Path $bk 'resfiles_01.bin'); Move-Item -LiteralPath $new -Destination $ResPath }
  } catch {
    Say "오류: $($_.Exception.Message) 파일을 되돌려 놓습니다..."
    if (-not (Test-Path -LiteralPath $ResPath) -and (Test-Path -LiteralPath (Join-Path $bk 'resfiles_01.bin'))) { Move-Item -LiteralPath (Join-Path $bk 'resfiles_01.bin') -Destination $ResPath }
    foreach ($x in $done) { $g = Join-Path $GameDir $x.File; if ($x.Before) { Copy-Item -LiteralPath (Join-Path $bk $x.File) -Destination $g -Force } elseif (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g } }
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new }
    if (Test-Path -LiteralPath (Join-Path $bk 'list.csv')) { Rename-Item -LiteralPath (Join-Path $bk 'list.csv') -NewName 'list_failed.csv' }
    Fail '교정을 멈추고 파일을 원래대로 돌려놓았습니다.'
  }
  Say "교정이 끝났습니다. 파일 $($list.Count)개를 원본으로 바꿨습니다. 바꾸기 전 파일: $bk"
  Say '이제 MujangPatch_On.bat 을 실행하세요. 전에 쓰던 파일로 돌아가려면 MujangPatch_Off.bat 다음에 MujangPatch_RepairUndo.bat 을 실행하세요.'
  exit 0
}
if ($Mode -eq 'Undo') {
  $bk = $null
  if (Test-Path -LiteralPath $RepRoot) { $bk = Get-ChildItem -LiteralPath $RepRoot -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'list.csv') } | Sort-Object Name -Descending | Select-Object -First 1 }
  if (-not $bk) { Say "되돌릴 교정 기록이 없습니다. $NC"; exit 0 }
  $bk = $bk.FullName; $list = @(Import-Csv -LiteralPath (Join-Path $bk 'list.csv'))
  Say "파일을 살펴봅니다. (1~2분) 백업: $bk"
  $todo = @()
  foreach ($x in $list) {
    $g = Join-Path $GameDir $x.File; $b = Join-Path $bk $x.File
    $h = if (Test-Path -LiteralPath $g) { Get-Sha $g } else { '' }
    if ($h -eq $x.Before) { continue }
    if ($h -and $h -ne $x.After) { Fail "$($x.File) 이 교정한 뒤에 또 바뀌었습니다. MujangPatch_Off.bat 을 먼저 실행한 뒤 다시 해 주세요. $NC" }
    if ($h -and -not (Test-Free $g)) { Fail "$($x.File) 파일을 다른 프로그램이 쓰고 있거나 읽기 전용입니다. 게임을 끄고 다시 실행해 주세요. $NC" }
    if ($x.Before) { if (-not (Test-Path -LiteralPath $b) -or (Get-Sha $b) -ne $x.Before) { Fail "백업 파일이 없거나 깨졌습니다: $b  $NC" } }
    $todo += $x
  }
  foreach ($x in $todo) {
    $g = Join-Path $GameDir $x.File; $b = Join-Path $bk $x.File
    if (-not $x.Before) { Remove-Item -LiteralPath $g }
    elseif ($x.File -eq 'resfiles_01.bin') { if (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g }; Move-Item -LiteralPath $b -Destination $g }   # same drive: a rename, no copy
    else { Copy-Item -LiteralPath $b -Destination $g -Force; if ((Get-Sha $g) -ne $x.Before) { Fail "복사 확인 실패: $($x.File)" } }
  }
  Rename-Item -LiteralPath (Join-Path $bk 'list.csv') -NewName 'list_undone.csv'
  Say "파일 $($todo.Count)개를 교정하기 전으로 되돌렸습니다."
  exit 0
}

# 1) check everything first; change nothing unless every place this patch writes is in a known state.
# Every clash is collected and shown together. Kind: sc = a scenario (can be left out), fix = MujangPatch_Repair can solve it, stop = it cannot.
$bad = @(); $note = @(); $busy = @(); $skip = @()
function Clash($kind, $file, $why) { $script:bad += [pscustomobject]@{ Kind = $kind; File = $file; Why = $why } }
$SkipTxt = Join-Path $GameDir 'mujang_skipped.txt'   # scenarios that were left out when installing (they never got our officers)
$skipOld = @(); if (Test-Path -LiteralPath $SkipTxt) { $skipOld = @(Get-Content -LiteralPath $SkipTxt | Where-Object { $_ }) }
$isOn = ($Mode -eq 'On')
Say '파일을 먼저 살펴봅니다. 아직 아무것도 바꾸지 않습니다...'
# kit files must be intact: the result checks below are computed from them
foreach ($k in @('resfiles_01.bin','KAODATA.S12')) { if (-not $info.ContainsKey($k)) { Fail "패치 파일이 깨졌습니다: face\face_info.csv  압축을 다시 풀어 주세요. $NC" } }
$parts = @{}; foreach ($r in (Import-Csv -LiteralPath $PartsCsv)) { $parts[$r.File] = $r }
foreach ($k in @('face_patch.bin','face_tail.bin')) {
  if (-not $parts.ContainsKey($k)) { Fail "패치 파일이 깨졌습니다: face_parts.csv  압축을 다시 풀어 주세요. $NC" }
  if ((Get-Sha (Join-Path $FaceDir $k)) -ne $parts[$k].SHA256) { Fail "패치 파일이 깨졌습니다: face\$k  압축을 다시 풀어 주세요. $NC" }
}
foreach ($k in @(@('KAODATA.orig','OrigSHA256'),@('KAODATA.new','NewSHA256'))) {
  if ((Get-Sha (Join-Path $FaceDir $k[0])) -ne $info['KAODATA.S12'].($k[1])) { Fail "패치 파일이 깨졌습니다: face\$($k[0])  압축을 다시 풀어 주세요. $NC" }
}
# scenarios
$scTodo = @()
foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'manifest.csv'))) {
  $g = Join-Path $ScDir $r.File; $f = "PK\Scenario\$($r.File)"
  if (-not (Test-Path -LiteralPath $g)) {
    if ($r.Optional -ne '1' -and ($isOn -or $skipOld -notcontains $r.File)) { Clash 'sc' $f '파일이 없습니다.' }
    continue
  }
  $h = Get-Sha $g
  if ($h -eq $r.$want) { continue }
  $scAlt = @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
  if ($h -ne $r.$from -and -not ($scAlt -contains $h)) {
    if ($isOn) { Clash 'sc' $f '다른 모드가 바꾼 시나리오입니다. 이 패치는 시나리오 파일을 통째로 바꾸므로, 그대로 설치하면 그 모드 내용이 지워집니다.' }
    elseif ($skipOld -contains $r.File) { $note += "$f : 설치할 때 빼 둔 시나리오라 그대로 둡니다." }
    else { Clash 'sc' $f '설치한 뒤에 다른 모드나 편집기로 바뀐 시나리오입니다.' }
    continue
  }
  if (-not (Test-Free $g)) { $busy += $f }
  $scTodo += $r
}
# faces
$resTodo = $false; $kaoTodo = $false; $resBefore = ''
$rs = [MJ]::State($ResPath, $PatchBin, $parts['face_tail.bin'].SHA256, [string]$parts['face_tail.bin'].AltSHA256)   # old = installed by an older version of this patch
if ($rs -like 'length:*') { Clash 'fix' 'resfiles_01.bin' "얼굴 파일의 크기가 다릅니다($($rs.Substring(7))바이트). 얼굴을 더하는 모드나 얼굴에디터로 바뀐 파일로 보입니다." }
elseif ($rs -like 'used:*') { Clash 'fix' 'resfiles_01.bin' "이 패치가 쓸 얼굴 번호를 다른 얼굴이 이미 쓰고 있습니다. (자리 $($rs.Substring(5)))" }
elseif ($rs -eq 'tail') { Clash 'fix' 'resfiles_01.bin' '이 패치가 넣은 무장 얼굴이 설치한 뒤에 다른 그림으로 바뀌었습니다.' }
elseif ($rs -ne $Mode.ToLower()) {
  $resTodo = $true
  if (-not (Test-Free $ResPath)) { $busy += 'resfiles_01.bin' }
  $resBefore = Get-Sha $ResPath
  # 70DDEC55... = the game's own pictures; the kit was made on a copy with five other pictures
  if ($isOn -and $rs -eq 'old') { Say '이 패치의 예전 판이 깔려 있습니다. 무장 얼굴을 잘린 그림을 고친 새 얼굴로 바꿉니다.' }
  elseif ($isOn -and @($info['resfiles_01.bin'].OrigSHA256, '70DDEC5583DA0B450D2FF77C92F4808AC5B75AB4CA1DFC65FD39745D1448DEAA') -notcontains $resBefore) { $note += 'resfiles_01.bin : 얼굴 그림이 원본과 다릅니다. 이 패치가 쓰는 자리가 아니라서 그 그림은 그대로 남습니다.' }
}
if (-not (Test-Path -LiteralPath $KaoPath)) { Clash 'fix' 'Data\KAODATA.S12' '파일이 없습니다.' }
else {
  $kaoO = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.orig')); $kaoN = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.new')); $kaoC = [IO.File]::ReadAllBytes($KaoPath)
  $ks = [MJ]::KaoState($kaoC, $kaoO, $kaoN)
  if ($ks -eq 'used') { Clash 'fix' 'Data\KAODATA.S12' '이 패치가 쓸 얼굴 번호 가운데 일부를 다른 얼굴이 이미 쓰고 있습니다.' }
  elseif ($ks -ne 'on' -and $ks -ne 'off') { Clash 'fix' 'Data\KAODATA.S12' "얼굴 번호 목록이 처음 보는 모양입니다. ($ks)" }
  else {
    if ($ks -ne $Mode.ToLower()) { $kaoTodo = $true; if (-not (Test-Free $KaoPath)) { $busy += 'Data\KAODATA.S12' } }
    if ($isOn -and (HexOf ([MJ]::KaoMake($kaoC, $kaoO, $kaoN, $false))) -ne (HexOf $kaoO)) { $note += 'Data\KAODATA.S12 : 다른 얼굴이 더 등록되어 있습니다. 번호가 겹치지 않아 그대로 남습니다.' }
  }
}
# message files (biographies). msg.csv: File (relative to game folder), OrigSHA256, NewSHA256, AltSHA256 (other known states, ';' separated)
$msgTodo = @()
$MsgCsv = Join-Path $Kit 'msg.csv'
if (Test-Path -LiteralPath $MsgCsv) {
  foreach ($r in (Import-Csv -LiteralPath $MsgCsv)) {
    $leaf = Split-Path -Leaf $r.File
    $src = Join-Path (Join-Path $Kit "msg\$(if ($isOn) {'new'} else {'orig'})") $leaf
    if (-not (Test-Path -LiteralPath $src) -or (Get-Sha $src) -ne $r.$want) { Fail "패치 파일이 없거나 깨졌습니다: $src  압축을 다시 풀어 주세요. $NC" }
    $g = Join-Path $GameDir $r.File
    if (-not (Test-Path -LiteralPath $g)) { Clash 'fix' $r.File '파일이 없습니다.'; continue }
    $h = Get-Sha $g
    if ($h -eq $r.$want) { continue }
    $alt = @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
    if ($h -ne $r.$from -and -not ($alt -contains $h)) { Clash 'fix' $r.File '다른 모드가 무장 열전 글을 바꿨습니다. 이 패치도 같은 파일을 통째로 바꿉니다.'; continue }
    if (-not (Test-Free $g)) { $busy += $r.File }
    $msgTodo += $r
  }
}
# small byte patches in the game exe (biography lookup for officer slots 832+). exe.csv: File, Offset (decimal), OrigHex, NewHex.
# Only these bytes are checked and written, so other exe patches (battlefield patch etc.) are not affected. Missing exe = skipped.
$exeTodo = @()
$ExeCsv = Join-Path $Kit 'exe.csv'
$exeBase = @{ 'San12PK CostModZ.exe' = 'B1DCC19C2223E7152B931C81155FA4B7D08C103C12F067EFFF74882A50211CA4' }   # Waryong 7.91 (CostModZ 160921), only used for the notice
if (Test-Path -LiteralPath $ExeCsv) {
  foreach ($grp in (Import-Csv -LiteralPath $ExeCsv | Group-Object File)) {
    $g = Join-Path $GameDir $grp.Name
    if (-not (Test-Path -LiteralPath $g)) { $note += "$($grp.Name) : 파일이 없어 건너뜁니다. 새 무장 일부의 열전이 비어 보일 수 있습니다."; continue }
    $x = [IO.File]::ReadAllBytes($g); $exeBad = $false; $n0 = $exeTodo.Count
    foreach ($r in $grp.Group) {
      $o = [int]$r.Offset; $len = $r.OrigHex.Length / 2; $h = ''
      if ($x.Length -ge $o + $len) { $h = [BitConverter]::ToString($x, $o, $len).Replace('-','') }
      $w = if ($isOn) { $r.NewHex } else { $r.OrigHex }; $f = if ($isOn) { $r.OrigHex } else { $r.NewHex }
      if ($h -ne $w -and $h -ne $f) { $exeBad = $true; Clash 'stop' $grp.Name "이 패치가 고칠 자리($($r.Offset))를 다른 패치가 이미 바꿨거나, 다른 판의 실행 파일입니다."; continue }
      if ($h -ne $w) { $exeTodo += [pscustomobject]@{ Path = $g; Offset = [long]$r.Offset; Hex = $w } }
      [Array]::Copy((BytesOf $r.OrigHex), 0, $x, $o, $len)
    }
    if ($exeTodo.Count -gt $n0 -and -not (Test-Free $g)) { $busy += $grp.Name }
    if ($isOn -and -not $exeBad -and $exeBase.ContainsKey($grp.Name)) {
      $sha = [Security.Cryptography.SHA256]::Create()
      if ((HexOf $sha.ComputeHash($x)) -ne $exeBase[$grp.Name]) { $note += "$($grp.Name) : 다른 패치가 바꾼 곳이 있습니다. 이 패치가 고칠 자리는 아니라서 그대로 남습니다." }
    }
    $x = $null
  }
}
if ($isOn -and (Test-Path -LiteralPath (Join-Path $GameDir 'resfiles_newmap.bin'))) { $note += 'resfiles_newmap.bin : 새 전장을 넣는 패치(덕왕패치, 옛 이름 전장패치)가 깔려 있는 것으로 보입니다. 이 패치는 전장 파일을 건드리지 않습니다.' }
# wateuk skills (special abilities) of the 413 officers in rules\Scenario0.dc. tokgi\dc_patch.bin holds only their slots
# (officer records, 3 skill names, 3 skill texts). Baltak cost, female baltak switch and other officers are not touched.
$dcTodo = $false
$DcPath = Join-Path $GameDir 'rules\Scenario0.dc'; $DcPatch = Join-Path $Kit 'tokgi\dc_patch.bin'
if (Test-Path -LiteralPath $DcPatch) {
  if (-not (Test-Path -LiteralPath $DcPath)) { Clash 'stop' 'rules\Scenario0.dc' '파일이 없습니다. 와룡모드 7.91이 깔려 있는지 확인해 주세요.' }
  else {
    $dst = [TK]::State($DcPath, $DcPatch)
    if ($dst -eq 'size') { Clash 'stop' 'rules\Scenario0.dc' '특기 파일의 크기가 다릅니다. 와룡 7.91이 아닌 특기 파일로 보입니다.' }
    elseif ($dst -like 'foreign:*') { Clash 'stop' 'rules\Scenario0.dc' "이 패치가 쓸 무장 칸의 특기를 다른 패치가 이미 바꿨습니다. (자리 $($dst.Substring(8)))" }
    elseif ($dst -ne $Mode.ToLower()) { $dcTodo = $true; if (-not (Test-Free $DcPath)) { $busy += 'rules\Scenario0.dc' } }
  }
}
# 1b) tell what was found
if ($bad.Count) {
  Say ''
  Say $(if ($isOn) { '[경고] 다른 모드와 겹치는 곳이 있습니다. 아직 아무것도 바꾸지 않았습니다.' } else { '[경고] 안전하게 뺄 수 없는 파일이 있습니다. 아직 아무것도 바꾸지 않았습니다.' })
  foreach ($x in $bad) { Say " - $($x.File)"; Say "     $($x.Why)" }
}
if ($note.Count) {
  Say ''
  Say $(if ($isOn) { '[알림] 다른 모드가 바꾼 곳이 있지만 이 패치와 겹치지 않습니다.' } else { '[알림]' })
  foreach ($x in $note) { Say " - $x" }
}
if ($bad.Count) {
  Say ''
  $stop = @($bad | Where-Object { $_.Kind -eq 'stop' }); $fixes = @($bad | Where-Object { $_.Kind -eq 'fix' }); $go = $false
  if (-not $isOn) {
    Say '이 패치를 설치한 뒤에 다른 모드를 깔았거나 파일을 편집했다면, 그것을 먼저 되돌린 뒤 다시 실행해 주세요.'
  } elseif ($stop.Count) {
    Say '실행 파일이나 특기 파일이 겹치면 이 패치로는 맞출 수 없어 설치하지 않습니다.'
    Say '화면의 글이나 face\last_log.txt 파일을 만든 사람에게 보내 주세요.'
  } elseif ($fixes.Count) {
    Say '설치하려면 MujangPatch_Repair.bat 으로 위 파일을 원본으로 바꾼 뒤 MujangPatch_On.bat 을 다시 실행하세요.'
    Say '[주의] 원본으로 바꾸면 다른 모드로 바꾼 얼굴, 시나리오, 열전이 게임에서 사라집니다. 바꾸기 전에 목록을 다시 보여 드리고, 파일은 따로 남겨 둡니다.'
  } else {
    Say "시나리오만 겹칩니다. 위 시나리오 $($bad.Count)개를 빼고 나머지만 설치할 수 있습니다."
    Say '  - 뺀 시나리오는 지금 그대로 남고, 새 무장이 나오지 않습니다.'
    Say '  - 뺀 시나리오가 이 패치와 같은 무장 칸을 쓰고 있으면, 그 무장의 얼굴이나 열전, 특기가 다르게 보일 수 있습니다.'
    if ($SkipScenarios) { $go = $true }
    elseif (-not $Yes) { $go = ([string](Read-Host '빼고 설치하려면 Y, 그만두려면 그냥 엔터')).Trim() -match '^[Yy]$' }
    if ($go) { $skip = @($bad | ForEach-Object { Split-Path -Leaf $_.File }) }
    else { Say '이 시나리오에도 새 무장을 넣으려면 MujangPatch_Repair.bat 으로 원본으로 바꾼 뒤 다시 설치하세요. 그러면 그 시나리오의 다른 모드 내용은 사라집니다.' }
  }
  if (-not $go) {
    if ($isOn) {
      Say '모드가 많다면 게임 폴더를 통째로 복사한 뒤, 이 패치 폴더를 복사한 게임 폴더 안에 넣고 실행하세요. 그러면 복사본에만 설치합니다. (복사한 게임이 잘 켜지는지는 아직 시험하지 못했습니다)'
    }
    Say $(if ($isOn) { "설치하지 않았습니다. $NC" } else { "빼지 않았습니다. $NC" })
    exit 1
  }
}
if ($busy.Count) { Fail "다른 프로그램이 쓰고 있거나 읽기 전용인 파일이 있습니다: $($busy -join ', ')  게임과 얼굴에디터를 끄고 다시 실행해 주세요. $NC" }
if ($isOn) { if ($skip.Count) { $skip | Set-Content -LiteralPath $SkipTxt -Encoding ASCII } elseif (Test-Path -LiteralPath $SkipTxt) { Remove-Item -LiteralPath $SkipTxt } }
if (-not $resTodo -and -not $kaoTodo -and $scTodo.Count -eq 0 -and $msgTodo.Count -eq 0 -and $exeTodo.Count -eq 0 -and -not $dcTodo) {
  if (-not $isOn -and (Test-Path -LiteralPath $SkipTxt)) { Remove-Item -LiteralPath $SkipTxt }
  Say $(if ($isOn) { '이미 설치되어 있습니다. 더 할 것이 없습니다.' } else { '이미 빠져 있습니다. 더 할 것이 없습니다.' }); exit 0
}
if ($isOn -and $note.Count) { Say '이어서 설치합니다.' }

# 2) faces (big file first; undo on any failure)
$on = ($Mode -eq 'On')
if ($resTodo) {
  Say '얼굴 파일을 바꾸는 중입니다. 창을 닫지 마세요. (1~3분)'
  $resWant = [MJ]::Virtual($ResPath, $PatchBin, $TailBin, $on)
  $err = ''
  try { [MJ]::Apply($ResPath, $PatchBin, $TailBin, $on); if ((Get-Sha $ResPath) -ne $resWant) { $err = '쓴 뒤 확인이 맞지 않습니다.' } } catch { $err = $_.Exception.Message }
  if ($err) {
    Say "얼굴 파일을 쓰다가 오류가 났습니다: $err 되돌리는 중..."
    try { [MJ]::Apply($ResPath, $PatchBin, $TailBin, -not $on) } catch {}
    if ((Get-Sha $ResPath) -eq $resBefore) { Fail "원래대로 되돌렸습니다. $NC" }
    $rs2 = ''; try { $rs2 = [MJ]::State($ResPath, $PatchBin, $parts['face_tail.bin'].SHA256, [string]$parts['face_tail.bin'].AltSHA256) } catch {}
    if ($rs -eq 'old' -and @('on','off') -contains $rs2) { Fail '얼굴 파일은 깨지지 않았지만 무장패치의 얼굴만 처음 상태와 다릅니다. 게임과 얼굴에디터를 끄고 같은 파일을 다시 실행하면 이어서 합니다.' } else { Fail '되돌리지 못했습니다. resfiles_01.bin 이 깨졌을 수 있습니다. 스팀의 파일 무결성 검사는 다른 모드까지 지울 수 있으니 먼저 만든 사람에게 알려 주세요.' }
  }
}
if ($kaoTodo) {
  $kaoW = [MJ]::KaoMake($kaoC, $kaoO, $kaoN, $on)
  [IO.File]::WriteAllBytes($KaoPath, $kaoW)
  if ([MJ]::KaoState([IO.File]::ReadAllBytes($KaoPath), $kaoO, $kaoN) -ne $Mode.ToLower()) { Fail 'Data\KAODATA.S12 를 쓴 뒤 확인이 맞지 않습니다. 다시 실행하면 이어서 합니다.' }
}
# 3) scenarios
$sub = if ($on) { 'new' } else { 'orig' }
foreach ($r in $scTodo) {
  $g = Join-Path $ScDir $r.File
  Copy-Item -LiteralPath (Join-Path (Join-Path $Kit "scenario\$sub") $r.File) -Destination $g -Force
  if ((Get-Sha $g) -ne $r.$want) { Fail "$($r.File) 을 복사한 뒤 확인이 맞지 않습니다. 다시 실행하면 이어서 합니다." }
}
# 4) messages (biographies)
foreach ($r in $msgTodo) {
  $g = Join-Path $GameDir $r.File
  Copy-Item -LiteralPath (Join-Path (Join-Path $Kit "msg\$sub") (Split-Path -Leaf $r.File)) -Destination $g -Force
  if ((Get-Sha $g) -ne $r.$want) { Fail "$($r.File) 을 복사한 뒤 확인이 맞지 않습니다. 다시 실행하면 이어서 합니다." }
}
# 5) exe bytes
foreach ($grp in ($exeTodo | Group-Object Path)) {
  $fs = [IO.File]::Open($grp.Name, 'Open', 'ReadWrite', 'None')
  try { foreach ($t in $grp.Group) { $b = BytesOf $t.Hex; $fs.Position = $t.Offset; $fs.Write($b, 0, $b.Length) }; $fs.Flush() } finally { $fs.Close() }
  $fs = [IO.File]::Open($grp.Name, 'Open', 'Read', 'ReadWrite')
  try { foreach ($t in $grp.Group) { $b = New-Object byte[] ($t.Hex.Length/2); $fs.Position = $t.Offset; [void]$fs.Read($b, 0, $b.Length); if ((HexOf $b) -ne $t.Hex) { Fail "실행 파일을 쓴 뒤 확인이 맞지 않습니다. ($($t.Offset)) 다시 실행하면 이어서 합니다." } } } finally { $fs.Close() }
}
# 6) wateuk skills (dc)
if ($dcTodo) {
  if ($on) {
    $bk = Join-Path $Kit 'backup'; if (-not (Test-Path -LiteralPath $bk)) { New-Item -ItemType Directory -Path $bk | Out-Null }
    Copy-Item -LiteralPath $DcPath -Destination (Join-Path $bk ('Scenario0.dc.' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.bak'))
  }
  try { [TK]::Apply($DcPath, $DcPatch, $on) } catch { Fail "rules\Scenario0.dc 를 쓰다가 오류가 났습니다: $($_.Exception.Message) 다시 실행하면 이어서 합니다. 바꾸기 전 파일은 패치 폴더의 backup 에 있습니다." }
  if ([TK]::State($DcPath, $DcPatch) -ne $Mode.ToLower()) { Fail 'rules\Scenario0.dc 를 쓴 뒤 확인이 맞지 않습니다. 다시 실행하면 이어서 합니다.' }
}
if ($on) {
  Say "설치가 끝났습니다. (얼굴 $(if($rs -eq 'old'){'새 그림으로 바꿈'}elseif($resTodo){'넣음'}else{'이미 있음'}), 시나리오 $($scTodo.Count)개, 열전 $($msgTodo.Count)개, 실행 파일 $($exeTodo.Count)곳, 특기 $(if($dcTodo){'넣음'}else{'이미 있음'}))"
  if ($skip.Count) { Say "빼고 설치한 시나리오: $($skip -join ', ')" }
  Say '새 무장은 새로 시작한 게임에 나옵니다. 빼려면 MujangPatch_Off.bat 을 실행하세요.'
} else {
  if (Test-Path -LiteralPath $SkipTxt) { Remove-Item -LiteralPath $SkipTxt }
  Say "무장패치를 뺐습니다. (얼굴 $(if($resTodo){'뺌'}else{'이미 없음'}), 시나리오 $($scTodo.Count)개, 열전 $($msgTodo.Count)개, 실행 파일 $($exeTodo.Count)곳, 특기 $(if($dcTodo){'뺌'}else{'이미 없음'}))"
}
exit 0
