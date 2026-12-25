param([Parameter(Mandatory=$true)][ValidateSet('On','Off','Build','Repair','Undo')][string]$Mode,
      [string]$GameDir = '',
      [string]$OrigRes = '',
      [string]$OrigKao = '',
      [switch]$Yes)
# Mujang (officer) patch (2026-12-24 e: resfiles_01.bin is recognised by the places this patch uses, not by one hash of the whole file, so copies with other face pictures work too; 2026-12-20 d: finds the game folder by itself; c: + wateuk skills in rules\Scenario0.dc; b: costs by stat-sum +-10 median; older patched scenarios accepted via AltSHA256): 413 historical officers from ROTK14 + faces + biographies (+ 2 small exe changes so slots 832+ can show one). One On/Off for everything.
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
    Write-Host 'Game folder not found automatically.'
    $GameDir = ([string](Read-Host 'Paste the game folder path (the folder that has resfiles_01.bin and PK)')).Trim().Trim('"')
    if (-not (Test-Game $GameDir)) { Write-Host "ERROR: not a game folder: $GameDir . Nothing changed."; exit 1 }
  }
} elseif (-not (Test-Game $GameDir)) { Write-Host "ERROR: not a game folder: $GameDir . Nothing changed."; exit 1 }
Write-Host "Game folder: $GameDir"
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
  // off = original length and every place we write still holds the original bytes; on = our length, our bytes, our tail.
  // Face pictures elsewhere in the file may differ (face editor, other builds); they are never touched. Else: length:<n> / used:<offset> / tail
  public static string State(string target, string patch, string tailSha) {
    long ol, nl; var cs = Read(patch, out ol, out nl);
    using (var f = OpenR(target)) {
      if (f.Length != ol && f.Length != nl) return "length:" + f.Length;
      bool on = f.Length == nl;
      foreach (var c in cs) if (!Same(f, c.Off, on ? c.N : c.O)) return "used:" + c.Off;
      if (!on) return "off";
      using (var sha = SHA256.Create()) { f.Position = ol; return BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "") == tailSha ? "on" : "tail"; }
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
function Fail($m) {
  Say "ERROR: $m"
  if ($Mode -eq 'On' -and $m -match 'neither original nor patched|^missing |^resfiles_01.bin|^Data\\KAODATA') { Say 'To check and repair these files: run MujangPatch_Repair.bat, then MujangPatch_On.bat again.' }
  exit 1
}
trap { Say ("ERROR (unexpected): " + $_.Exception.ToString() + " @ " + $_.InvocationInfo.PositionMessage); exit 1 }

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

if (-not (Test-Path -LiteralPath $ScDir)) { Fail "scenario folder not found: $ScDir" }
foreach ($p in @($InfoCsv,$PatchBin,$TailBin,(Join-Path $FaceDir 'KAODATA.orig'),(Join-Path $FaceDir 'KAODATA.new'))) { if (-not (Test-Path -LiteralPath $p)) { Fail "kit file missing: $p" } }
$info = @{}; foreach ($r in (Import-Csv -LiteralPath $InfoCsv)) { $info[$r.Item] = $r }
$PartsCsv = Join-Path $Kit 'face_parts.csv'
if (-not (Test-Path -LiteralPath $PartsCsv)) { Fail "kit file missing: $PartsCsv" }
$want = if ($Mode -eq 'On') { 'NewSHA256' } else { 'OrigSHA256' }
$from = if ($Mode -eq 'On') { 'OrigSHA256' } else { 'NewSHA256' }

# Repair: put files that this patch does not know back to the base it needs. Every replaced file is kept in <game>\mujang_repair_backup\<time>\.
$RepRoot = Join-Path $GameDir 'mujang_repair_backup'
function Test-Free([string]$p) { try { $t = [IO.File]::Open($p, 'Open', 'ReadWrite', 'None'); $t.Close(); return $true } catch { return $false } }
if ($Mode -eq 'Repair') {
  Say 'Checking files, nothing is changed yet (1-3 min)...'
  $fix = @(); $block = @(); $info1 = Import-Csv -LiteralPath $PartsCsv; $tailSha = ($info1 | Where-Object { $_.File -eq 'face_tail.bin' }).SHA256
  foreach ($x in $info1) { if ((Get-Sha (Join-Path $FaceDir $x.File)) -ne $x.SHA256) { Fail "kit file damaged: face\$($x.File). Unzip the kit again. Nothing changed." } }
  $rows = @()
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'manifest.csv'))) { if ($r.Optional -ne '1') { $rows += ,@("PK\Scenario\$($r.File)", (Join-Path $Kit "scenario\orig\$($r.File)"), $r) } }
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'msg.csv'))) { $rows += ,@($r.File, (Join-Path $Kit "msg\orig\$(Split-Path -Leaf $r.File)"), $r) }
  foreach ($x in $rows) {
    $g = Join-Path $GameDir $x[0]; $r = $x[2]
    $h = if (Test-Path -LiteralPath $g) { Get-Sha $g } else { '' }
    $known = @($r.OrigSHA256, $r.NewSHA256) + @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
    if ($known -contains $h) { continue }
    if ((Get-Sha $x[1]) -ne $r.OrigSHA256) { Fail "kit file damaged: $($x[1]). Unzip the kit again. Nothing changed." }
    $fix += [pscustomobject]@{ File = $x[0]; Src = $x[1]; Before = $h; After = $r.OrigSHA256; Why = $(if ($h) { 'changed by another mod' } else { 'missing' }) }
  }
  $kaoO = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.orig')); $kaoN = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.new'))
  $resBad = $false; $kaoBad = $true; $kh = ''
  if (Test-Path -LiteralPath $KaoPath) { $kh = Get-Sha $KaoPath; $kaoBad = @('on','off') -notcontains [MJ]::KaoState([IO.File]::ReadAllBytes($KaoPath), $kaoO, $kaoN) }
  $rs = [MJ]::State($ResPath, $PatchBin, $tailSha)
  if (@('on','off') -notcontains $rs) {
    $why = [MJ]::CanRebuild($ResPath, (Join-Path $GameDir 'Data'), $PatchBin)
    if ($why) { $block += "resfiles_01.bin cannot be repaired: $why" } else { $resBad = $true }
  }
  $kaoOrigSha = Get-Sha (Join-Path $FaceDir 'KAODATA.orig')
  if ($kaoBad -or ($resBad -and $kh -ne $kaoOrigSha)) { $fix += [pscustomobject]@{ File = 'Data\KAODATA.S12'; Src = (Join-Path $FaceDir 'KAODATA.orig'); Before = $kh; After = $kaoOrigSha; Why = 'list of faces in use' } }
  # exe and skill file belong to other patches too, so they are only reported
  foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'exe.csv'))) {
    $g = Join-Path $GameDir $r.File; if (-not (Test-Path -LiteralPath $g)) { $block += "$($r.File) not found (Waryong mod 7.91 not installed?)"; continue }
    $buf = New-Object byte[] ($r.OrigHex.Length / 2); $fs = [IO.File]::Open($g, 'Open', 'Read', 'ReadWrite'); try { $fs.Position = [long]$r.Offset; [void]$fs.Read($buf, 0, $buf.Length) } finally { $fs.Close() }
    if (@($r.OrigHex, $r.NewHex) -notcontains (HexOf $buf)) { $block += "$($r.File) at offset $($r.Offset) is used by another patch or is another version" }
  }
  $dc = Join-Path $GameDir 'rules\Scenario0.dc'
  if (-not (Test-Path -LiteralPath $dc)) { $block += 'rules\Scenario0.dc not found (Waryong mod 7.91 not installed?)' }
  else { $d = [TK]::State($dc, (Join-Path $Kit 'tokgi\dc_patch.bin')); if (@('on','off','mixed') -notcontains $d) { $block += "rules\Scenario0.dc is not the Waryong 7.91 file, or another patch uses the same officer slots ($d)" } }
  Say ''
  if ($resBad) { Say " - resfiles_01.bin : face pictures differ ($rs). All faces go back to the game's own pictures." }
  foreach ($x in $fix) { Say " - $($x.File) : $($x.Why)" }
  foreach ($x in $block) { Say " ! $x" }
  if ($block.Count) { Fail 'the lines with ! cannot be repaired by this tool. Nothing changed. Please send this text (face\last_log.txt) to the author.' }
  if (-not $resBad -and $fix.Count -eq 0) { Say 'OK: nothing to repair. Run MujangPatch_On.bat.'; exit 0 }
  foreach ($f in @($fix | Where-Object { $_.Before } | ForEach-Object { Join-Path $GameDir $_.File }) + $ResPath) { if (-not (Test-Free $f)) { Fail "$f is in use or read-only. Close the game and try again. Nothing changed." } }
  $free = $null; try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($GameDir))).AvailableFreeSpace } catch {}
  if ($resBad -and $free -ne $null -and $free -lt 1400000000) { Fail "not enough free space on the game drive (1.4 GB needed). Nothing changed." }
  Say ''
  Say 'These files will be replaced. Your present files are kept in mujang_repair_backup in the game folder.'
  if (-not $Yes) { if (([string](Read-Host 'Type Y and press Enter to repair')).Trim() -notmatch '^[Yy]$') { Say 'Cancelled. Nothing changed.'; exit 1 } }
  $bk = Join-Path $RepRoot (Get-Date -Format 'yyyyMMdd_HHmmss'); New-Item -ItemType Directory -Path $bk | Out-Null
  $list = @(); $done = @(); $new = "$ResPath.mujang_new"
  try {
    if ($resBad) {
      Say 'Making the new face file...'
      if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new }
      [MJ]::Rebuild($ResPath, (Join-Path $GameDir 'Data'), $new, $PatchBin)
      if ([MJ]::State($new, $PatchBin, $tailSha) -ne 'off') { throw 'the rebuilt face file is not usable (face files in Data were changed too)' }
      $list += [pscustomobject]@{ File = 'resfiles_01.bin'; Before = (Get-Sha $ResPath); After = (Get-Sha $new) }
    }
    foreach ($x in $fix) {   # copy every present file first
      if ($x.Before) { $b = Join-Path $bk $x.File; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $b) | Out-Null; Copy-Item -LiteralPath (Join-Path $GameDir $x.File) -Destination $b; if ((Get-Sha $b) -ne $x.Before) { throw "backup check failed: $($x.File)" } }
      $list += [pscustomobject]@{ File = $x.File; Before = $x.Before; After = $x.After }
    }
    $list | Export-Csv -LiteralPath (Join-Path $bk 'list.csv') -NoTypeInformation -Encoding ASCII
    foreach ($x in $fix) { $done += $x; $g = Join-Path $GameDir $x.File; Copy-Item -LiteralPath $x.Src -Destination $g -Force; if ((Get-Sha $g) -ne $x.After) { throw "copy check failed: $($x.File)" } }
    if ($resBad) { Move-Item -LiteralPath $ResPath -Destination (Join-Path $bk 'resfiles_01.bin'); Move-Item -LiteralPath $new -Destination $ResPath }
  } catch {
    Say "ERROR: $($_.Exception.Message). Putting the files back..."
    if (-not (Test-Path -LiteralPath $ResPath) -and (Test-Path -LiteralPath (Join-Path $bk 'resfiles_01.bin'))) { Move-Item -LiteralPath (Join-Path $bk 'resfiles_01.bin') -Destination $ResPath }
    foreach ($x in $done) { $g = Join-Path $GameDir $x.File; if ($x.Before) { Copy-Item -LiteralPath (Join-Path $bk $x.File) -Destination $g -Force } elseif (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g } }
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new }
    if (Test-Path -LiteralPath (Join-Path $bk 'list.csv')) { Rename-Item -LiteralPath (Join-Path $bk 'list.csv') -NewName 'list_failed.csv' }
    Fail 'repair stopped, files were put back.'
  }
  Say "OK: repaired $($list.Count) file(s). Backup: $bk"
  Say 'Now run MujangPatch_On.bat. To get your old files back: MujangPatch_Off.bat, then MujangPatch_RepairUndo.bat.'
  exit 0
}
if ($Mode -eq 'Undo') {
  $bk = $null
  if (Test-Path -LiteralPath $RepRoot) { $bk = Get-ChildItem -LiteralPath $RepRoot -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'list.csv') } | Sort-Object Name -Descending | Select-Object -First 1 }
  if (-not $bk) { Say 'No repair to undo. Nothing changed.'; exit 0 }
  $bk = $bk.FullName; $list = @(Import-Csv -LiteralPath (Join-Path $bk 'list.csv'))
  Say "Checking files (1-2 min)... backup $bk"
  $todo = @()
  foreach ($x in $list) {
    $g = Join-Path $GameDir $x.File; $b = Join-Path $bk $x.File
    $h = if (Test-Path -LiteralPath $g) { Get-Sha $g } else { '' }
    if ($h -eq $x.Before) { continue }
    if ($h -and $h -ne $x.After) { Fail "$($x.File) was changed after the repair. Run MujangPatch_Off.bat first, then this again. Nothing changed." }
    if ($h -and -not (Test-Free $g)) { Fail "$($x.File) is in use or read-only. Close the game and try again. Nothing changed." }
    if ($x.Before) { if (-not (Test-Path -LiteralPath $b) -or (Get-Sha $b) -ne $x.Before) { Fail "backup is missing or damaged: $b. Nothing changed." } }
    $todo += $x
  }
  foreach ($x in $todo) {
    $g = Join-Path $GameDir $x.File; $b = Join-Path $bk $x.File
    if (-not $x.Before) { Remove-Item -LiteralPath $g }
    elseif ($x.File -eq 'resfiles_01.bin') { if (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g }; Move-Item -LiteralPath $b -Destination $g }   # same drive: a rename, no copy
    else { Copy-Item -LiteralPath $b -Destination $g -Force; if ((Get-Sha $g) -ne $x.Before) { Fail "copy check failed: $($x.File)" } }
  }
  Rename-Item -LiteralPath (Join-Path $bk 'list.csv') -NewName 'list_undone.csv'
  Say "OK: $($todo.Count) file(s) are back as before the repair."
  exit 0
}

# 1) check everything first; change nothing unless every file is in a known state
Say 'Checking files...'
$scTodo = @()
foreach ($r in (Import-Csv -LiteralPath (Join-Path $Kit 'manifest.csv'))) {
  $g = Join-Path $ScDir $r.File
  if (-not (Test-Path -LiteralPath $g)) { if ($r.Optional -eq '1') { continue } else { Fail "missing $($r.File). Nothing changed." } }
  $h = Get-Sha $g
  if ($h -eq $r.$want) { continue }
  $scAlt = @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
  if ($h -ne $r.$from -and -not ($scAlt -contains $h)) { Fail "$($r.File) is neither original nor patched (hash $h). Nothing changed." }
  $scTodo += $r
}
foreach ($k in @('resfiles_01.bin','KAODATA.S12')) { if (-not $info.ContainsKey($k)) { Fail "face_info.csv incomplete" } }
if (-not (Test-Path -LiteralPath $ResPath)) { Fail "resfiles_01.bin not found. Nothing changed." }
if (-not (Test-Path -LiteralPath $KaoPath)) { Fail "Data\KAODATA.S12 not found. Nothing changed." }
# kit face files must be intact: the result check below is computed from them
$parts = @{}; foreach ($r in (Import-Csv -LiteralPath $PartsCsv)) { $parts[$r.File] = $r }
foreach ($k in @('face_patch.bin','face_tail.bin')) {
  if (-not $parts.ContainsKey($k)) { Fail 'face_parts.csv incomplete' }
  if ((Get-Sha (Join-Path $FaceDir $k)) -ne $parts[$k].SHA256) { Fail "kit file damaged: face\$k. Unzip the kit again. Nothing changed." }
}
foreach ($k in @(@('KAODATA.orig','OrigSHA256'),@('KAODATA.new','NewSHA256'))) {
  if ((Get-Sha (Join-Path $FaceDir $k[0])) -ne $info['KAODATA.S12'].($k[1])) { Fail "kit file damaged: face\$($k[0]). Unzip the kit again. Nothing changed." }
}
$resTodo = $false; $kaoTodo = $false
$rs = [MJ]::State($ResPath, $PatchBin, $parts['face_tail.bin'].SHA256)
if ($rs -ne $Mode.ToLower()) {
  if ($rs -like 'length:*') { Fail "resfiles_01.bin has an unexpected length ($($rs.Substring(7)) bytes). Faces were added to it or it comes from another version. Nothing changed." }
  if ($rs -like 'used:*') { Fail "resfiles_01.bin: a place this patch uses (offset $($rs.Substring(5))) is already used by other faces. Nothing changed." }
  if ($rs -eq 'tail') { Fail 'resfiles_01.bin: the officer faces of this patch were changed after installing. Nothing changed.' }
  $resTodo = $true
}
$kaoO = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.orig')); $kaoN = [IO.File]::ReadAllBytes((Join-Path $FaceDir 'KAODATA.new')); $kaoC = [IO.File]::ReadAllBytes($KaoPath)
$ks = [MJ]::KaoState($kaoC, $kaoO, $kaoN)
if ($ks -ne $Mode.ToLower()) {
  if ($ks -ne 'on' -and $ks -ne 'off') { Fail "Data\KAODATA.S12 is not usable ($ks): face numbers this patch needs are partly in use, or another file format. Nothing changed." }
  $kaoTodo = $true
}
# message files (biographies). msg.csv: File (relative to game folder), OrigSHA256, NewSHA256, AltSHA256 (other known states, ';' separated)
$msgTodo = @()
$MsgCsv = Join-Path $Kit 'msg.csv'
if (Test-Path -LiteralPath $MsgCsv) {
  foreach ($r in (Import-Csv -LiteralPath $MsgCsv)) {
    $leaf = Split-Path -Leaf $r.File
    $src = Join-Path (Join-Path $Kit "msg\$(if ($Mode -eq 'On') {'new'} else {'orig'})") $leaf
    if (-not (Test-Path -LiteralPath $src)) { Fail "kit file missing: $src" }
    if ((Get-Sha $src) -ne $r.$want) { Fail "kit file damaged: $src. Nothing changed." }
    $g = Join-Path $GameDir $r.File
    if (-not (Test-Path -LiteralPath $g)) { Fail "missing $($r.File). Nothing changed." }
    $h = Get-Sha $g
    if ($h -eq $r.$want) { continue }
    $alt = @(([string]$r.AltSHA256) -split ';' | Where-Object { $_ -ne '' })
    if ($h -ne $r.$from -and -not ($alt -contains $h)) { Fail "$($r.File) is neither original nor patched (hash $h). Nothing changed." }
    $msgTodo += $r
  }
}
# small byte patches in the game exe (biography lookup for officer slots 832+). exe.csv: File, Offset (decimal), OrigHex, NewHex.
# Only these bytes are checked and written, so other exe patches (battlefield patch etc.) are not affected. Missing exe = skipped.
$exeTodo = @()
$ExeCsv = Join-Path $Kit 'exe.csv'
if (Test-Path -LiteralPath $ExeCsv) {
  foreach ($grp in (Import-Csv -LiteralPath $ExeCsv | Group-Object File)) {
    $g = Join-Path $GameDir $grp.Name
    if (-not (Test-Path -LiteralPath $g)) { Say "note: $($grp.Name) not found, skipped (biographies of slots 832+ will stay empty)."; continue }
    try { $fs = [IO.File]::Open($g, 'Open', 'ReadWrite', 'None') } catch { Fail "$($grp.Name) is in use or read-only. Close the game and try again. Nothing changed." }
    try {
      foreach ($r in $grp.Group) {
        $len = $r.OrigHex.Length / 2; $buf = New-Object byte[] $len
        $fs.Position = [long]$r.Offset; if ($fs.Read($buf, 0, $len) -ne $len) { Fail "$($grp.Name) is too short. Nothing changed." }
        $h = HexOf $buf
        $w = if ($Mode -eq 'On') { $r.NewHex } else { $r.OrigHex }; $f = if ($Mode -eq 'On') { $r.OrigHex } else { $r.NewHex }
        if ($h -eq $w) { continue }
        if ($h -ne $f) { Fail "$($grp.Name) at offset $($r.Offset) is neither original nor patched (another patch uses this place?). Nothing changed." }
        $exeTodo += [pscustomobject]@{ Path = $g; Offset = [long]$r.Offset; Hex = $w }
      }
    } finally { $fs.Close() }
  }
}
# wateuk skills (special abilities) of the 413 officers in rules\Scenario0.dc. tokgi\dc_patch.bin holds only their slots
# (officer records, 3 skill names, 3 skill texts). Baltak cost, female baltak switch and other officers are not touched.
$dcTodo = $false
$DcPath = Join-Path $GameDir 'rules\Scenario0.dc'; $DcPatch = Join-Path $Kit 'tokgi\dc_patch.bin'
if (Test-Path -LiteralPath $DcPatch) {
  if (-not (Test-Path -LiteralPath $DcPath)) { Fail "rules\Scenario0.dc not found. Nothing changed." }
  try { $dst = [TK]::State($DcPath, $DcPatch) } catch { Fail "cannot read rules\Scenario0.dc: $($_.Exception.Message). Nothing changed." }
  if ($dst -eq 'size') { Fail "rules\Scenario0.dc has an unexpected size (not the Waryong 7.91 file?). Nothing changed." }
  if ($dst -like 'foreign:*') { Fail "rules\Scenario0.dc at offset $($dst.Substring(8)) is neither original nor patched (another patch changed these officer slots?). Nothing changed." }
  if ($dst -ne $Mode.ToLower()) {
    try { $t = [IO.File]::Open($DcPath, 'Open', 'ReadWrite', 'None'); $t.Close() } catch { Fail "rules\Scenario0.dc is in use or read-only. Close the game and try again. Nothing changed." }
    $dcTodo = $true
  }
}
if (-not $resTodo -and -not $kaoTodo -and $scTodo.Count -eq 0 -and $msgTodo.Count -eq 0 -and $exeTodo.Count -eq 0 -and -not $dcTodo) { Say "Already $Mode. Nothing to do."; exit 0 }

# 2) faces (big file first; undo on any failure)
$on = ($Mode -eq 'On')
if ($resTodo) {
  Say 'Updating faces (resfiles_01.bin)... (1-3 min)'
  $resBefore = Get-Sha $ResPath; $resWant = [MJ]::Virtual($ResPath, $PatchBin, $TailBin, $on)
  $err = ''
  try { [MJ]::Apply($ResPath, $PatchBin, $TailBin, $on); if ((Get-Sha $ResPath) -ne $resWant) { $err = 'check after writing failed' } } catch { $err = $_.Exception.Message }
  if ($err) {
    Say "ERROR while writing faces: $err. Undoing..."
    try { [MJ]::Apply($ResPath, $PatchBin, $TailBin, -not $on) } catch {}
    if ((Get-Sha $ResPath) -eq $resBefore) { Fail 'undone. Nothing changed.' } else { Fail 'undo failed. resfiles_01.bin may be broken.' }
  }
}
if ($kaoTodo) {
  $kaoW = [MJ]::KaoMake($kaoC, $kaoO, $kaoN, $on)
  [IO.File]::WriteAllBytes($KaoPath, $kaoW)
  if ([MJ]::KaoState([IO.File]::ReadAllBytes($KaoPath), $kaoO, $kaoN) -ne $Mode.ToLower()) { Fail 'KAODATA.S12 check after writing failed.' }
}
# 3) scenarios
$sub = if ($on) { 'new' } else { 'orig' }
foreach ($r in $scTodo) {
  $g = Join-Path $ScDir $r.File
  Copy-Item -LiteralPath (Join-Path (Join-Path $Kit "scenario\$sub") $r.File) -Destination $g -Force
  if ((Get-Sha $g) -ne $r.$want) { Fail "copy check failed for $($r.File)" }
}
# 4) messages (biographies)
foreach ($r in $msgTodo) {
  $g = Join-Path $GameDir $r.File
  Copy-Item -LiteralPath (Join-Path (Join-Path $Kit "msg\$sub") (Split-Path -Leaf $r.File)) -Destination $g -Force
  if ((Get-Sha $g) -ne $r.$want) { Fail "copy check failed for $($r.File)" }
}
# 5) exe bytes
foreach ($grp in ($exeTodo | Group-Object Path)) {
  $fs = [IO.File]::Open($grp.Name, 'Open', 'ReadWrite', 'None')
  try { foreach ($t in $grp.Group) { $b = BytesOf $t.Hex; $fs.Position = $t.Offset; $fs.Write($b, 0, $b.Length) }; $fs.Flush() } finally { $fs.Close() }
  $fs = [IO.File]::Open($grp.Name, 'Open', 'Read', 'ReadWrite')
  try { foreach ($t in $grp.Group) { $b = New-Object byte[] ($t.Hex.Length/2); $fs.Position = $t.Offset; [void]$fs.Read($b, 0, $b.Length); if ((HexOf $b) -ne $t.Hex) { Fail "exe check after writing failed at $($t.Offset)" } } } finally { $fs.Close() }
}
# 6) wateuk skills (dc)
if ($dcTodo) {
  if ($on) {
    $bk = Join-Path $Kit 'backup'; if (-not (Test-Path -LiteralPath $bk)) { New-Item -ItemType Directory -Path $bk | Out-Null }
    Copy-Item -LiteralPath $DcPath -Destination (Join-Path $bk ('Scenario0.dc.' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.bak'))
  }
  try { [TK]::Apply($DcPath, $DcPatch, $on) } catch { Fail "error while writing rules\Scenario0.dc: $($_.Exception.Message). Run this again (it repairs a half-written state); backup is in the kit backup folder." }
  if ([TK]::State($DcPath, $DcPatch) -ne $Mode.ToLower()) { Fail 'rules\Scenario0.dc check after writing failed.' }
}
Say "OK: $Mode done. faces $(if($resTodo){'changed'}else{'already ok'}), scenarios changed $($scTodo.Count), messages changed $($msgTodo.Count), exe places changed $($exeTodo.Count), skills $(if($dcTodo){'changed'}else{'already ok'})."
exit 0
