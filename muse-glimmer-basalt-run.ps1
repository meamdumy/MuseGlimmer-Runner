# muse-glimmer-basalt-run.ps1 - set up Basalt on this PC, pick a Muse Glimmer 1.5 30B Uncensored model (.basalt) from the
# LM Studio folder, serve it, and open Claude Code, Hermes Agent, OpenCode or a web chat on it.
#
# This is the Basalt version. On an 8 GB card the Strata version (muse-glimmer-run.ps1) is much faster (about 41 tokens a second, against 6 for text and 15 for HTML); this
# one runs a bigger, less squeezed model file and reads images on the GPU. Both can be installed side by side.
#
# You need: an NVIDIA RTX 50-series card with 8 GB or more, 32 GB of RAM and about 14 GB of free disk.
# Setup installs everything else: a Basalt build that can keep part of the model in RAM (needed on 8 GB cards; the change is
# in engine\basalt-8gb.patch), Python and NVIDIA's CUDA 13 libraries if they are missing, Claude Code and the model.
#
# First run, from the folder you saved this file in (right-click the folder background > Open in Terminal):
#   Unblock-File .\muse-glimmer-basalt-run.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\muse-glimmer-basalt-run.ps1
# Setup then makes two desktop shortcuts: "Muse Glimmer Basalt" (asks which harness) and "Muse Glimmer Basalt Settings".
#
#   muse-glimmer-basalt-run.ps1             first run: setup; later runs: skip setup and launch
#   muse-glimmer-basalt-run.ps1 -Setup      run the setup again (new API key, network access, download another model)
#   muse-glimmer-basalt-run.ps1 -Settings   change the defaults of the model, of Basalt, the harness, the web page and the runner
#   muse-glimmer-basalt-run.ps1 -Update     install the Basalt build again
#   muse-glimmer-basalt-run.ps1 -Stop       stop the server (frees the GPU)
#   muse-glimmer-basalt-run.ps1 -Status     show what is installed and running
#   muse-glimmer-basalt-run.ps1 -Web        open the web chat
#   muse-glimmer-basalt-run.ps1 -Claude     Claude Code, with Muse Glimmer checking each command
#   muse-glimmer-basalt-run.ps1 -Manual     Claude Code that asks you before commands (no model check)
#   muse-glimmer-basalt-run.ps1 -SkipPermissions   Claude Code with --dangerously-skip-permissions (the model check stays on)
#   muse-glimmer-basalt-run.ps1 -Hermes     Hermes Agent (add -SkipPermissions for --yolo)
#   muse-glimmer-basalt-run.ps1 -OpenCode   OpenCode, asks before commands and file changes (add -SkipPermissions to never ask)
#   muse-glimmer-basalt-run.ps1 -OpenCodeWeb   OpenCode as a web page, on this PC and on your other devices through Tailscale
# Anything else is passed to claude (or hermes chat, or opencode), e.g.  muse-glimmer-basalt-run.ps1 --continue
# The options are read by hand, not with param(): PowerShell would take short flags meant for claude, hermes or opencode
# as its own (-p as -PipelineVariable) or as the start of one of these names (-c as -Claude, -m as -Manual).
$OwnSwitches = @('Setup', 'Web', 'Claude', 'Manual', 'SkipPermissions', 'Hermes', 'OpenCode', 'OpenCodeWeb', 'Settings', 'Update', 'Stop', 'Status')
foreach ($n in $OwnSwitches) { Set-Variable $n $false }
$ClaudeArgs = @(foreach ($a in $args) {   # everything else goes to claude (or hermes chat, or opencode)
  $own = if ("$a" -match '^-([A-Za-z]+)$') { $OwnSwitches | Where-Object { $_ -eq $Matches[1] } }
  if ($own) { Set-Variable $own $true } else { $a }
})

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

# --- Places ----------------------------------------------------------------------------------------------------------
# Everything lives in one MuseGlimmer-Basalt-Runner folder; the first run asks where to make it (see Select-InstallFolder below).
$AppName = 'MuseGlimmer-Basalt-Runner'
$UserDir = if ($env:GLIMMER_TEST_HOME) { $env:GLIMMER_TEST_HOME } else { $HOME }   # tests keep the pointer and shortcuts elsewhere
$Pointer = Join-Path $UserDir '.museglimmer-basalt-runner'   # one line: where the MuseGlimmer-Basalt-Runner folder is
$Root    = $null
if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'settings.json'))) { $Root = $PSScriptRoot }   # the installed copy
elseif (Test-Path $Pointer) {
  $p = [string](Get-Content $Pointer -TotalCount 1)
  if ($p.Trim() -and (Test-Path (Join-Path $p.Trim() 'settings.json'))) { $Root = $p.Trim() }
}
$Alias     = 'glimmer'

$G_SEL = [string][char]0x276F; $G_UP = [string][char]0x2191; $G_DN = [string][char]0x2193; $G_DOT = [string][char]0x00B7

# The models offered for download. The uncensoring is already inside these files.
$Catalog = @(
  @{ Name = '11.74 GB, 2 bits: the one for 8 GB cards'; Repo = 'nokeepai/Muse-Glimmer-1.5-30B-Unbound-Basalt'; File = 'Muse-Glimmer-1.5-30B-Unbound-STQ-2.00bpw-Attn2.50.basalt'
     Bytes = 11742951883; Sha = '7ef5f09cbe83cef7994e963b83e16112b2f692d1af17ec014ec26b10a5b300cd' },
  @{ Name = '13.12 GB, 3 bits: more exact, but writes prose at under 5 tokens a second on 8 GB'; Repo = 'reah74/Muse-Glimmer-1.5-30B-Uncensored-RCO-STQ-Basalt-16GB'; File = 'Muse-Glimmer-1.5-30B-Uncensored-RCO-IQ3_XXS-STQ-DFlashBF16.basalt'
     Bytes = 13123470506; Sha = 'a698fdb6cdaaa94bdca86600e7662ee7768c34ebc3249b8ff2fd4d22206e687f' }
)

# Basalt itself refuses this model on 8 GB cards. This build of its source has one change: the layers that do not fit on the
# card stay in RAM and are copied over when needed (see engine\basalt-8gb.patch in the repository).
$EngineTag = 'basalt-8gb-1'
$EngineUrl = "https://github.com/meamdumy/MuseGlimmer-Runner/raw/main/engine/$EngineTag-windows-x64.zip"
$EngineSha = '7b47497c75e38c89fac4b4391430a2f3b2f9522a8de10ff17e2bdcbb1dfffad9'

# --- Small helpers ---------------------------------------------------------------------------------------------------
# GLIMMER_TEST_INPUT="Down|Enter|some text" feeds keys and typed lines for testing without a keyboard.
$script:TestQueue = New-Object System.Collections.Queue
if ($env:GLIMMER_TEST_INPUT) { $env:GLIMMER_TEST_INPUT.Split('|') | ForEach-Object { $script:TestQueue.Enqueue($_) } }

# --- The look --------------------------------------------------------------------------------------------------------
# Every screen is drawn with these few functions. Captured output (and old consoles without colour codes) gets plain text.
$Brand  = @{ Name = 'Muse Glimmer'; On = 'on Basalt'; Rgb = @(255, 138, 92); Rgb2 = @(150, 80, 200) }   # the header, the accent colour, the end of the line's fade
$Fancy  = -not [Console]::IsOutputRedirected -and $Host.UI.SupportsVirtualTerminal
$E      = [string][char]27
$G_BAR  = [string][char]0x2502; $G_LINE = [string][char]0x2501; $G_THIN = [string][char]0x2500; $G_TICK = [string][char]0x2713; $G_X = [string][char]0x2715
$G_MORE = [string][char]0x2026; $G_IN = [string][char]0x203A; $G_TOP = [string][char]0x250C; $G_END = [string][char]0x2514; $G_LOGO = [string][char]0x25C6
$script:Trail = @()          # the choices made so far, to draw them again after the window is resized
$script:HeaderShown = $false
$script:Fresh = $false       # nothing under the header yet: a menu needs no empty line above it

function Paint([string]$text, [string]$style) {
  if (-not $Fancy -or -not $text) { return $text }
  $c = switch ($style) {
    'accent' { "38;2;$($Brand.Rgb -join ';')" } 'pick' { "1;38;2;$($Brand.Rgb -join ';')" }
    'bold' { '1' } 'dim' { '90' } 'ok' { '32' } 'warn' { '33' } 'bad' { '91' } 'key' { '7' }
    'bar' { "1;38;2;$((0..2 | ForEach-Object { [int](255 - (255 - $Brand.Rgb[$_]) * 0.7) }) -join ';');48;2;$((0..2 | ForEach-Object { [int](18 + $Brand.Rgb[$_] * 0.2) }) -join ';')" }   # the selected line: its own background, so it reads well on any theme
    default { '0' }
  }
  return "$E[${c}m$text$E[0m"
}
function Get-Width { try { return [Math]::Max(40, [Math]::Min(100, [Console]::WindowWidth - 3)) } catch { return 100 } }
function Limit([string]$text, [int]$width) {
  if ($text.Length -le $width) { return $text }
  if ($width -lt 2) { return '' }
  return $text.Substring(0, $width - 1).TrimEnd() + $G_MORE
}
function Split-Lines([string]$text, [int]$width) {   # wraps between words
  foreach ($line in $text.Split("`n")) {
    $line = $line.TrimEnd()
    while ($line.Length -gt $width) {
      $cut = $line.LastIndexOf(' ', $width); if ($cut -lt $width / 3) { $cut = $width }
      $line.Substring(0, $cut).TrimEnd(); $line = $line.Substring($cut).TrimStart()
    }
    $line
  }
}

# One message. The colour says what it is: Green = done, Cyan = under way, Yellow = look at this, Red = failed.
function Say([string]$text, [string]$color = 'Gray') {
  if (-not $Fancy) { Write-Host $text -ForegroundColor $color; return }
  if (-not $text.Trim()) { Write-Host ''; return }
  $script:Fresh = $false
  $mark = switch ($color) { 'Green' { Paint $G_TICK 'ok' } 'Cyan' { Paint $G_IN 'pick' } 'Yellow' { Paint '!' 'warn' } 'Red' { Paint $G_X 'bad' } default { ' ' } }
  $style = switch ($color) { 'DarkGray' { 'dim' } 'Red' { 'bad' } default { '' } }
  foreach ($line in @(Split-Lines $text.TrimStart() ((Get-Width) - 4))) {
    Write-Host "  $mark $(if ($style) { Paint $line $style } else { $line })"; $mark = ' '
  }
}
function Show-Row([string]$label, [string]$value, [string]$note = '') {   # a finished step:  (tick) Context   64K
  if (-not $Fancy) { Say "$label`: $value$(if ($note) { "  ($note)" })"; return }
  $room = (Get-Width) - 16; $v = Limit $value $room; $n = if ($note) { Limit $note ($room - $v.Length - 2) } else { '' }
  $line = "  $(Paint $G_TICK 'ok') $(Paint $label.PadRight(10) 'dim') $v$(if ($n) { "  $(Paint $n 'dim')" })"
  $script:Trail += $line; $script:Fresh = $false; Write-Host $line
}
function Get-HeaderText {
  $w = Get-Width; $right = $Brand.Info
  $left = "$($Brand.Name) $($Brand.On)"; if ($left.Length + $right.Length + 6 -gt $w) { $right = '' }
  $gap = ' ' * [Math]::Max(1, $w - 2 - $left.Length - $right.Length)
  $rule = New-Object Text.StringBuilder
  for ($i = 0; $i -lt $w; $i += 2) {   # the line fades from one colour to the other
    $rgb = 0..2 | ForEach-Object { [int]($Brand.Rgb[$_] + ($Brand.Rgb2[$_] - $Brand.Rgb[$_]) * $i / $w) }
    [void]$rule.Append("$E[38;2;$($rgb -join ';')m$($G_LINE * [Math]::Min(2, $w - $i))")
  }
  return "`n  $(Paint $G_LOGO 'accent') $(Paint $Brand.Name 'bold') $(Paint $Brand.On 'dim')$gap$(Paint $right 'dim')`n  $rule$E[0m`n"
}
function Show-Header {   # a clean window with the name on top
  if (-not $Fancy) { return }
  if (-not $Brand.Info) {
    $v = [string](Load-Settings).version
    $card = "$(& nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1)".Split(',')
    if ($card.Count -eq 2) { $v += "$(if ($v) { "  $G_DOT  " })$($card[0].Trim() -replace '^NVIDIA (GeForce )?', '')  $([math]::Round([int]$card[1] / 1024)) GB" }
    $Brand.Info = $v
  }
  try { $Host.UI.RawUI.WindowTitle = "$($Brand.Name) $($Brand.On)" } catch {}
  $script:Trail = @(); $script:HeaderShown = $true; $script:Fresh = $true
  [Console]::Write("$E[2J$E[H"); Write-Host (Get-HeaderText)
}
function Show-Panel([string]$title, $rows, [string]$note = '') {   # $rows: label, value pairs
  if (-not $Fancy) { Say ''; Say $title; foreach ($r in $rows) { Say "  $($r[0]): $($r[1])" }; if ($note) { Say $note }; Say ''; return }
  $bar = Paint $G_BAR 'accent'; $pad = 2 + ($rows | ForEach-Object { $_[0].Length } | Measure-Object -Maximum).Maximum
  Write-Host ''; Write-Host "  $(Paint $G_TOP 'accent') $(Paint $title 'bold')"; Write-Host "  $bar"
  foreach ($r in $rows) {
    $label = $r[0].PadRight($pad)
    foreach ($line in @(Split-Lines $r[1] ((Get-Width) - $pad - 5))) { Write-Host "  $bar  $(Paint $label 'dim')$line"; $label = ' ' * $pad }
  }
  if ($note) { Write-Host "  $bar"; foreach ($line in @(Split-Lines $note ((Get-Width) - 5))) { Write-Host "  $bar  $(Paint $line 'dim')" } }
  Write-Host "  $(Paint $G_END 'accent')"
}
function Show-Cursor([bool]$on) { if ($Fancy) { try { [Console]::CursorVisible = $on } catch {} } }
function Show-Keys($keys) {   # $keys: key, what it does pairs
  if (-not $Fancy) { Say (($keys | ForEach-Object { "$($_[0]) = $($_[1])" }) -join ', '); return }
  Write-Host "    $(($keys | ForEach-Object { "$(Paint " $($_[0]) " 'key') $($_[1])" }) -join '     ')"; Write-Host ''; Show-Cursor $false
}
# The loading line. How long it took last time makes the bar honest: it fills up in about that time.
function Show-Loading([int]$secs) {
  if (-not $Fancy) { Write-Host ("`r  loading... {0}s" -f $secs) -NoNewline; return }
  $usual = [Math]::Max(2, [int]$(if ((Load-Settings).lastLoadSeconds) { (Load-Settings).lastLoadSeconds } else { 20 }))
  Show-Cursor $false
  $cells = 32; $full = [int]($cells * [Math]::Min(0.97, $secs / $usual))
  [Console]::Write("`r  $(Paint $G_IN 'pick') $(Paint 'Loading'.PadRight(10) 'dim') $(Paint ($G_LINE * $full) 'accent')$(Paint ($G_THIN * ($cells - $full)) 'dim')  $secs s$(Paint "  usually about $usual s" 'dim')$E[K")
}
function Complete-Loading([int]$secs) {
  if (-not $Fancy) { Write-Host ("`r  ready after {0}s            " -f $secs) -ForegroundColor Green; return }
  Save-Setting lastLoadSeconds $secs; Show-Cursor $true
  [Console]::Write("`r$E[K"); Show-Row 'Ready' "after $secs s"
}
function Fail([string]$text) {
  Show-Cursor $true; Say ''; Say $text 'Red'
  if (-not $script:TestQueue.Count -and -not [Console]::IsInputRedirected) {
    if ($Fancy) { Say ''; Write-Host "    $(Paint ' Enter ' 'key') close"; [void][Console]::ReadLine() } else { [void](Read-Host 'Press Enter to close') }
  }
  exit 1
}

function Read-Line([string]$prompt, [switch]$Secret) {
  if ($script:TestQueue.Count) { $v = [string]$script:TestQueue.Dequeue(); Write-Host "${prompt}: (test input)"; if ($v -eq '<enter>') { return '' } return $v }
  if ($Fancy) { Say $prompt; Write-Host "  $(Paint $G_SEL 'pick') " -NoNewline }
  if ($Secret) {
    $s = if ($Fancy) { Read-Host -AsSecureString } else { Read-Host -Prompt $prompt -AsSecureString }
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
  }
  if ($Fancy) { return [Console]::ReadLine() }
  return Read-Host -Prompt $prompt
}

function Read-MenuKey {   # 'Resize' when the window got another width while waiting
  if ($script:TestQueue.Count) { return [string]$script:TestQueue.Dequeue() }
  $size = "$([Console]::WindowWidth)x$([Console]::WindowHeight)"
  while (-not [Console]::KeyAvailable) { Start-Sleep -Milliseconds 40; if ("$([Console]::WindowWidth)x$([Console]::WindowHeight)" -ne $size) { return 'Resize' } }
  $k = [Console]::ReadKey($true)
  switch ($k.Key) {
    'UpArrow' { return 'Up' } 'DownArrow' { return 'Down' } 'Enter' { return 'Enter' } 'Escape' { return 'Esc' }
    'Home' { return 'Home' } 'End' { return 'End' }
    default   { return [string]$k.KeyChar }
  }
}

# Arrow-key selector. Returns the chosen index, or -1 on Esc. It draws in place and clears itself when it is done.
#   -Notes  a grey remark behind each item      -Heads  @{ index = 'group title' }
#   -Help   one text per item, shown under the list while that item is selected
#   -Plain  items that are not worth noticing (settings still on their default) have a grey remark, the others a bright one
function Select-Menu([string]$title, [string[]]$items, [int]$default = 0, [string[]]$Notes = @(), [hashtable]$Heads = @{}, [string[]]$Help = @(), $Plain = $null, [string]$Leave = 'cancel') {
  $n = $items.Count; $sel = [Math]::Max(0, [Math]::Min($default, $n - 1))
  $move = {
    param($key)
    switch -Regex ($key) {
      '^(Up|k)$'   { return ($sel - 1 + $n) % $n }
      '^(Down|j)$' { return ($sel + 1) % $n }
      '^Home$'     { return 0 }
      '^End$'      { return $n - 1 }
      '^[0-9]$'    { $to = if ($key -eq '0') { 9 } else { [int]$key - 1 }; if ($to -lt $n) { return $to } }
    }
    return $sel
  }
  if (-not $Fancy -or ([Console]::IsInputRedirected -and -not $script:TestQueue.Count)) {
    $text = @(for ($i = 0; $i -lt $n; $i++) { "$($i + 1). $($items[$i])$(if ($Notes[$i]) { "  ($($Notes[$i]))" })" })
    Say ''; Say $title 'Yellow'; Say ''
    if (-not $script:TestQueue.Count) {   # no arrow keys here: type a number
      for ($i = 0; $i -lt $n; $i++) { if ($Heads[$i]) { Say "  $($Heads[$i])" }; Say "  $($text[$i])" }
      $pick = Read-Host "Number [$($sel + 1)]"
      if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $n) { $sel = [int]$pick - 1 }
      return $sel
    }
    while ($true) {   # tests: print each state instead of redrawing in place
      for ($i = 0; $i -lt $n; $i++) { if ($Heads[$i]) { Say "  $($Heads[$i])" }; Say ("{0} {1}" -f $(if ($i -eq $sel) { $G_SEL } else { ' ' }), $text[$i]) }
      $key = Read-MenuKey
      if ($key -eq 'Enter') { return $sel }; if ($key -eq 'Esc') { return -1 }
      $sel = & $move $key; Say '--'
    }
  }
  $col = ($items | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum
  $helpRows = 0
  $drawn = 0
  $build = {
    $w = Get-Width; $high = [Math]::Max(8, [Console]::WindowHeight - 1)
    $textW = [Math]::Min($col, $w - 8); $noteW = $w - 8 - $textW - 3
    $helpRows = 0; foreach ($h in $Help) { $helpRows = [Math]::Max($helpRows, @(Split-Lines "$h" ($w - 4)).Count) }
    $top = @(Split-Lines $title ($w - 2) | ForEach-Object { "  $(Paint $_ 'bold')" }) + ''
    $foot = @('')
    if ($helpRows) {
      $mine = @(Split-Lines "$($Help[$sel])" ($w - 4) | ForEach-Object { "    $(Paint $_ 'dim')" })
      $foot += $mine; for ($i = $mine.Count; $i -lt $helpRows; $i++) { $foot += '' }
      $foot += ''
    }
    $room = $high - $top.Count - $foot.Count - 1
    foreach ($airy in $true, $false) {   # without the empty lines between groups when the window is low
      $body = @(); $at = 0
      for ($i = 0; $i -lt $n; $i++) {
        if ($Heads.ContainsKey($i)) { if ($airy -and $i) { $body += '' }; if ($Heads[$i]) { $body += "    $(Paint $Heads[$i] 'accent')" } }
        $num = if ($n -gt 10) { '' } elseif ($i -lt 9) { "$($i + 1)  " } else { '0  ' }
        $t = (Limit $items[$i] $textW).PadRight($textW); $note = if ($Notes[$i] -and $noteW -ge 8) { Limit $Notes[$i] $noteW } else { '' }
        if ($i -eq $sel) { $at = $body.Count; $body += "  $(Paint "$G_SEL $num$t   $note".PadRight($w) 'bar')" }
        else { $body += "    $(Paint $num 'dim')$t   $(if ($null -ne $Plain -and -not $Plain[$i]) { $note } else { Paint $note 'dim' })" }
      }
      if ($body.Count -le $room) { break }
      if ($airy) { $top = @($top | Select-Object -SkipLast 1); $foot = @($foot | Select-Object -Skip 1); $room += 2 }
    }
    $more = ''
    if ($body.Count -gt $room) {
      $room = [Math]::Max(1, $room); $from = [Math]::Max(0, [Math]::Min($at - [int]($room / 2), $body.Count - $room))
      $more = "     $G_MORE $($body.Count - $room) more"; $body = $body[$from..($from + $room - 1)]
    }
    $foot += "    $(Paint "$G_UP$G_DN move   $(if ($n -le 10) { "1-$(if ($n -eq 10) { '0' } else { $n }) jump   " })Enter choose   Esc $Leave$more" 'dim')"
    $top + $body + $foot
  }
  $erase = { if ($drawn) { "`r$(if ($drawn -gt 1) { "$E[$($drawn - 1)A" })$E[J" } else { '' } }
  try { [Console]::CursorVisible = $false } catch {}
  $wide = [Console]::WindowWidth; $gapped = -not $script:Fresh
  if ($gapped) { Write-Host '' }
  try {
    while ($true) {
      $lines = @(& $build)
      [Console]::Write("$(& $erase)$($lines -join "`r`n")"); $drawn = $lines.Count
      $key = Read-MenuKey
      if ($key -eq 'Resize') {
        if ([Console]::WindowWidth -ne $wide -and $script:HeaderShown) {   # lines were wrapped again: start with a clean window
          $wide = [Console]::WindowWidth
          [Console]::Write("$E[2J$E[H"); Write-Host (Get-HeaderText); foreach ($t in $script:Trail) { Write-Host $t }; $gapped = $script:Trail.Count -gt 0; if ($gapped) { Write-Host '' }; $drawn = 0
        }
        continue
      }
      if ($key -in 'Enter', 'Esc') {
        [Console]::Write("$(& $erase)$(if ($gapped) { "$E[1A" })")
        if ($key -eq 'Enter') { return $sel } else { return -1 }
      }
      $sel = & $move $key
    }
  } finally { try { [Console]::CursorVisible = $true } catch {} }
}

# A typed value, with the same in-place look:  title, help, what Enter and - do. It clears itself too.
function Read-Field([string]$title, [string]$now, [string]$help, [string]$blank, [string]$problem) {
  if (-not $Fancy -or $script:TestQueue.Count) {
    if ($help) { Say "  $help" 'DarkGray' }
    if ($problem) { Say "  $problem" 'Yellow' }
    return Read-Line "$title, now $now. New value (Enter = no change, - = $blank)"
  }
  $w = Get-Width
  $lines = @(if (-not $script:Fresh) { '' }) + @("  $(Paint $title 'bold')", '') + @(if ($help) { @(Split-Lines $help ($w - 4) | ForEach-Object { "    $(Paint $_ 'dim')" }) + '' })
  $lines += "    $(Paint 'Now  ' 'dim')   $now"; $lines += ''; $lines += "    $(Paint ' Enter ' 'key') keep it     $(Paint ' - ' 'key') default ($blank)"; $lines += ''
  if ($problem) { $lines += "  $(Paint '!' 'warn') $problem"; $lines += '' }
  Write-Host ($lines -join "`r`n"); Write-Host "  $(Paint $G_SEL 'pick') " -NoNewline
  $in = [Console]::ReadLine()
  $used = $lines.Count + 1 + [Math]::Floor((4 + "$in".Length) / [Console]::WindowWidth)
  [Console]::Write("$E[${used}A`r$E[J")
  return $in
}

function Load-Settings {
  if ($SettingsF -and (Test-Path $SettingsF)) { try { return Get-Content $SettingsF -Raw | ConvertFrom-Json } catch {} }
  return [pscustomobject]@{}
}
function Save-Setting([string]$name, $value) {
  $s = Load-Settings
  $s | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
  New-Item -ItemType Directory -Force $Root | Out-Null
  $s | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 $SettingsF
}

# First run: where to make the MuseGlimmer-Basalt-Runner folder (Basalt, about 1 GB; models stay in LM Studio's models folder)
function Select-InstallFolder {
  $docs = [Environment]::GetFolderPath('MyDocuments')
  $choices = @([IO.Path]::Combine($HOME, $AppName), [IO.Path]::Combine($docs, $AppName))
  $i = Select-Menu "Where should the $AppName folder go?" @($choices[0], $choices[1], 'Somewhere else...') -Notes @('recommended', $(if ($docs -match 'OneDrive') { 'synced by OneDrive' }), 'pick a folder') `
    -Help @("It takes about 1 GB. The model itself goes in LM Studio's models folder.", "It takes about 1 GB$(if ($docs -match 'OneDrive') { ', which OneDrive would upload' }). The model itself goes in LM Studio's models folder.", "It takes about 1 GB. The model itself goes in LM Studio's models folder.")
  if ($i -lt 0) { Say 'Cancelled.'; exit 0 }
  if ($i -lt 2) { return $choices[$i] }
  $parent = $null
  if (-not $script:TestQueue.Count -and -not [Console]::IsInputRedirected) {
    try {
      Add-Type -AssemblyName System.Windows.Forms
      $d = New-Object System.Windows.Forms.FolderBrowserDialog
      $d.Description = "Choose where to make the $AppName folder"; $d.ShowNewFolderButton = $true
      Say '  (a folder window is open; it may be behind this one)' 'DarkGray'
      if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $parent = $d.SelectedPath }
    } catch {}
  }
  if (-not $parent) { $parent = Read-Line "Folder to make $AppName in (for example D:\Apps)" }
  $parent = ([string]$parent).Trim().Trim('"')
  if (-not $parent) { Say 'Cancelled.'; exit 0 }
  try { $parent = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($parent)) } catch { Fail "'$parent' is not a folder path. Run the script again." }
  $drive = [IO.Path]::GetPathRoot($parent)
  if (-not $drive -or -not [IO.Directory]::Exists($drive)) { Fail "There is no drive $drive on this PC. Run the script again and pick another folder." }
  if ([IO.Path]::GetFileName($parent.TrimEnd('\')) -eq $AppName) { return $parent.TrimEnd('\') }   # picked an existing MuseGlimmer-Basalt-Runner folder
  return [IO.Path]::Combine($parent, $AppName)
}

if (-not $Root) {
  if ($Stop -or $Status) { Say "$AppName is not set up yet. Run this script without options to set it up."; exit 0 }
  Show-Header
  $Root = Select-InstallFolder
  New-Item -ItemType Directory -Force $Root | Out-Null
  [IO.File]::WriteAllText($Pointer, $Root, (New-Object Text.UTF8Encoding $false))
  Say "Installing into $Root" 'Green'
}
$SettingsF = Join-Path $Root 'settings.json'
$KeyFile   = Join-Path $Root 'api-key.txt'
$RunF      = Join-Path $Root 'running.json'
$LogF      = Join-Path $Root 'server.log'
$ErrF      = Join-Path $Root 'server.err.log'
$ConfigF   = Join-Path $Root 'server-config.json'

# --- Settings: the defaults you can change with -Settings (or "Settings" in the harness menu) -------------------------
# Each is stored in settings.json only once you change it. $null as a default means "leave it to the model".
$SettingGroups = [ordered]@{ ai = 'AI model'; basalt = 'Basalt (the engine)'; harness = 'Harness'; web = 'OpenCode web page'; runner = 'Runner' }
$SettingDefs = @(
  @{ Group = 'ai'; Key = 'defModel'; Label = 'Model'; Type = 'model'; Default = 'last' }
  @{ Group = 'ai'; Key = 'askModel'; Label = 'Ask which model at start'; Type = 'yesno'; Default = $true; Help = 'Only asked when you have more than one.' }
  @{ Group = 'ai'; Key = 'defContext'; Label = 'Context size'; Type = 'choice'; Default = 'last'
     Values = @('last', 32768, 49152, 65536, 131072); Names = @('same as last time', '32K (web chat and OpenCode only)', '48K (not for Hermes)', '64K', '128K')
     Help = 'The chat is remembered in RAM, so a bigger size costs little speed on its own; long chats do write more slowly.' }
  @{ Group = 'ai'; Key = 'askContext'; Label = 'Ask how much context at start'; Type = 'yesno'; Default = $true }
  @{ Group = 'ai'; Key = 'thinking'; Label = 'Thinking effort'; Type = 'choice'; Default = $null
     Values = @($null, 'low', 'medium', 'high', 'xhigh'); Names = @('model default (xhigh)', 'low (fastest)', 'medium', 'high', 'xhigh')
     Help = 'Muse Glimmer cannot turn thinking off. For Claude Code, OpenCode and the web chat. Hermes has its own setting (agent.reasoning_effort in its config).' }
  @{ Group = 'ai'; Key = 'temperature'; Label = 'Temperature'; Type = 'number'; Default = 0.4; Min = 0; Max = 2
     Help = '0 = always the likeliest word, higher = more varied. Meta suggests 1, but these small files wrote much better code at 0.4.' }
  @{ Group = 'ai'; Key = 'topP'; Label = 'Top P'; Type = 'number'; Default = $null; Min = 0.01; Max = 1; Help = '1 = off. The model file says 0.95.' }
  @{ Group = 'ai'; Key = 'topK'; Label = 'Top K'; Type = 'number'; Default = $null; Min = 0; Max = 1000; Whole = $true; Help = '0 = off. The model file says 64.' }
  @{ Group = 'ai'; Key = 'minP'; Label = 'Min P'; Type = 'number'; Default = $null; Min = 0; Max = 1; Help = '0 = off.' }
  @{ Group = 'ai'; Key = 'maxOutput'; Label = 'Longest reply (tokens)'; Type = 'number'; Default = $null; Min = 256; Max = 262144; Whole = $true
     Blank = 'a quarter of the context'; Help = 'For Claude Code and OpenCode. Hermes has its own setting.' }
  @{ Group = 'ai'; Key = 'vision'; Label = 'Image input'; Type = 'yesno'; Default = $false; Help = 'The reader is already in the model file. On an 8 GB card it needs room, so four more layers move to RAM and replies get slower.' }

  @{ Group = 'basalt'; Key = 'spec'; Label = 'Guesses per step (DFlash 2)'; Type = 'number'; Default = 16; Min = 0; Max = 16; Whole = $true
     Help = 'The drafter guesses words ahead and the model checks them in one go. 16 was the fastest here; 0 turns it off.' }
  @{ Group = 'basalt'; Key = 'streamLayers'; Label = 'Model layers in RAM'; Type = 'number'; Default = $null; Min = 0; Max = 52; Whole = $true
     Blank = 'automatic (as few as possible)'; Help = 'Of 52. Every layer in RAM is copied to the card for every step, so fewer is faster. Raise it when loading fails for lack of GPU memory.' }
  @{ Group = 'basalt'; Key = 'vramReserve'; Label = 'GPU memory to leave free (MiB)'; Type = 'number'; Default = 0; Min = 0; Max = 8192; Whole = $true
     Help = 'For other programs that use the GPU while the model runs. The model gets slower.' }
  @{ Group = 'basalt'; Key = 'kv'; Label = 'Chat memory format'; Type = 'choice'; Default = 'int8'
     Values = @('int8', 'fp16'); Names = @('int8 (half the size)', 'fp16 (exact)') }
  @{ Group = 'basalt'; Key = 'kvPlace'; Label = 'Chat memory goes in'; Type = 'choice'; Default = 'host'
     Values = @('host', 'auto', '0'); Names = @('RAM (leaves the GPU to the model)', 'the GPU as far as it fits', 'the GPU, all of it (big cards)') }
  @{ Group = 'basalt'; Key = 'chatCache'; Label = 'RAM for parked chats (MiB)'; Type = 'number'; Default = 2048; Min = 0; Max = 65536; Whole = $true
     Help = 'Chats kept ready so that going back to one does not read it all again. 0 = off.' }
  @{ Group = 'basalt'; Key = 'idleMinutes'; Label = 'Unload when idle (minutes)'; Type = 'number'; Default = $null; Min = 1; Max = 1440; Whole = $true
     Blank = 'never'; Help = 'Frees the GPU after this long without requests; the next one loads the model again.' }
  @{ Group = 'basalt'; Key = 'serverArgs'; Label = 'Extra "basalt serve" options'; Type = 'text'; Default = $null; Blank = 'none'
     Help = 'For example: --checkpoint-pool-mib 1024. A wrong one stops Basalt from starting.' }

  @{ Group = 'harness'; Key = 'defHarness'; Label = 'Harness'; Type = 'choice'; Default = 'last'
     Values = @('last', 'guard', 'skip', 'manual', 'hermes', 'hermes-yolo', 'opencode', 'opencode-yolo', 'opencode-web', 'web')
     Names = @('same as last time', 'Claude Code, Glimmer checks commands', 'Claude Code, never asks', 'Claude Code, asks you', 'Hermes Agent', 'Hermes Agent, --yolo', 'OpenCode, asks you', 'OpenCode, never asks', 'OpenCode web page', 'web chat') }
  @{ Group = 'harness'; Key = 'askHarness'; Label = 'Ask which harness at start'; Type = 'yesno'; Default = $true; Help = 'The "Muse Glimmer" shortcut only; the others always open their own harness.' }
  @{ Group = 'harness'; Key = 'skipCheck'; Label = 'Check when never asking'; Type = 'choice'; Default = 'rules'
     Values = @('rules', 'model'); Names = @('fixed rules only (fast)', 'Glimmer judges each command too (slow)')
     Help = 'For Claude Code that never asks. Glimmer thinks about every command, which takes several seconds each time.' }
  @{ Group = 'harness'; Key = 'workDir'; Label = 'Work folder'; Type = 'folder'; Default = $null; Blank = 'Documents\Claude-work' }
  @{ Group = 'harness'; Key = 'claudeArgs'; Label = 'Extra Claude Code options'; Type = 'text'; Default = $null; Blank = 'none'; Help = 'Added to every launch, for example: --verbose' }
  @{ Group = 'harness'; Key = 'hermesArgs'; Label = 'Extra Hermes options'; Type = 'text'; Default = $null; Blank = 'none'; Help = 'Added to every "hermes chat".' }
  @{ Group = 'harness'; Key = 'opencodeArgs'; Label = 'Extra OpenCode options'; Type = 'text'; Default = $null; Blank = 'none' }
  @{ Group = 'harness'; Key = 'afterClose'; Label = 'When the harness closes'; Type = 'choice'; Default = 'ask'
     Values = @('ask', 'stop', 'keep'); Names = @('ask me', 'stop the server (frees the GPU)', 'keep the server running') }

  @{ Group = 'web'; Key = 'webPassword'; Label = 'Password'; Type = 'text'; Default = $null; Blank = 'made at the first start'
     Help = 'The user name is always "opencode". Whoever has this password and can reach the page can run commands on this PC.' }
  @{ Group = 'web'; Key = 'webAsk'; Label = 'Ask before commands and changes'; Type = 'yesno'; Default = $true; Help = 'The questions appear on the page.' }
  @{ Group = 'web'; Key = 'webLocalOnly'; Label = 'Only the model on this PC'; Type = 'yesno'; Default = $true; Help = 'No = the page also offers OpenCode''s own cloud models. What you write to those leaves this PC.' }
  @{ Group = 'web'; Key = 'webTailscale'; Label = 'Open it to my Tailscale devices'; Type = 'yesno'; Default = $true; Help = 'Only while the page is running, and only to devices on your own Tailscale network. No = this PC only.' }
  @{ Group = 'web'; Key = 'webPort'; Label = 'Port of the page'; Type = 'number'; Default = 4096; Min = 1024; Max = 65535; Whole = $true; Help = 'opencode-remote.sh looks for 4096.' }

  @{ Group = 'runner'; Key = 'port'; Label = 'Port'; Type = 'number'; Default = 8091; Min = 1024; Max = 65535; Whole = $true }
  @{ Group = 'runner'; Key = 'network'; Label = 'Let other devices use it'; Type = 'yesno'; Default = $false; Help = 'They need the API key, and Windows Firewall must allow the port.' }
  @{ Group = 'runner'; Key = 'modelsDir'; Label = 'Models folder'; Type = 'folder'; Default = $null; Blank = "LM Studio's" }
)

function Get-Setting([string]$key) {
  $v = (Load-Settings).$key
  if ($null -ne $v -and "$v" -ne '') { return $v }
  return ($SettingDefs | Where-Object { $_.Key -eq $key }).Default
}

function Format-Setting($def) {
  $v = Get-Setting $def.Key
  switch ($def.Type) {
    'yesno'  { return $(if ($v) { 'yes' } else { 'no' }) }
    'choice' { for ($i = 0; $i -lt $def.Values.Count; $i++) { if ("$($def.Values[$i])" -eq "$v") { return $def.Names[$i] } } }
    'model'  { return $(if ($v -eq 'last') { 'same as last time' } else { [IO.Path]::GetFileNameWithoutExtension($v) }) }
  }
  if ($null -eq $v) { return $(if ($def.Blank) { $def.Blank } else { 'model default' }) }
  return [Convert]::ToString($v, [Globalization.CultureInfo]::InvariantCulture)
}

function Edit-Setting($def) {
  $now = Get-Setting $def.Key
  if ($def.Type -in 'yesno', 'choice', 'model') {
    if ($def.Type -eq 'yesno') { $values = @($true, $false); $names = @('Yes', 'No') }
    elseif ($def.Type -eq 'choice') { $values = $def.Values; $names = $def.Names }
    else { $found = @(Find-Packs); $values = @('last') + @($found | ForEach-Object { $_.FullName }); $names = @('same as last time') + @($found | ForEach-Object { $_.BaseName }) }
    $at = 0; for ($i = 0; $i -lt $values.Count; $i++) { if ("$($values[$i])" -eq "$now") { $at = $i } }
    $i = Select-Menu "Settings  $G_IN  $($SettingGroups[$def.Group])  $G_IN  $($def.Label)" $names $at -Help (@($def.Help) * $names.Count) -Leave 'back'
    if ($i -ge 0) { Save-Setting $def.Key $values[$i] }
    return
  }
  $blank = if ($def.Blank) { $def.Blank } elseif ($null -ne $def.Default) { $def.Default } else { 'model default' }
  $problem = ''
  while ($true) {
    $in = "$(Read-Field "Settings  $G_IN  $($SettingGroups[$def.Group])  $G_IN  $($def.Label)" (Format-Setting $def) $def.Help $blank $problem)".Trim()
    if (-not $in) { return }
    if ($in -eq '-') { Save-Setting $def.Key $null; return }
    if ($def.Type -eq 'number') {
      $n = 0.0
      $ok = [double]::TryParse($in.Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)
      if (-not $ok -or $n -lt $def.Min -or $n -gt $def.Max -or ($def.Whole -and $n -ne [Math]::Floor($n))) {
        $problem = "Type a $(if ($def.Whole) { 'whole ' })number from $($def.Min) to $($def.Max)."; continue
      }
      Save-Setting $def.Key $(if ($def.Whole) { [int]$n } else { $n }); return
    }
    if ($def.Type -eq 'folder') {
      $in = [Environment]::ExpandEnvironmentVariables($in.Trim('"'))
      if (-not [IO.Path]::IsPathRooted($in) -or -not (Test-Path ([IO.Path]::GetPathRoot($in)))) { $problem = 'Type a full folder path, for example D:\Work.'; continue }
    }
    Save-Setting $def.Key $in; return
  }
}

function Edit-Settings {
  $at = 0
  while ($true) {
    $keys = @($SettingGroups.Keys)
    $what = @($keys | ForEach-Object { @{ ai = 'model, context size, thinking, temperature'; basalt = 'GPU memory, layers in RAM, chat memory format'; harness = 'which one opens, work folder, extra options'
        web = 'password, permissions, Tailscale'; runner = 'port, other devices, models folder' }[$_] })
    $i = Select-Menu 'Settings' (@($SettingGroups.Values) + @('Reset everything', 'Done')) $at -Notes ($what + @('back to the defaults; your API key and models stay', '')) -Heads @{ $keys.Count = '' } -Leave 'back'
    if ($i -lt 0 -or $i -eq $keys.Count + 1) { return }
    if ($i -eq $keys.Count) {
      if ((Select-Menu 'Put all settings back to the defaults?' @('No', 'Yes, reset them') -Help (@('Your API key and models stay.') * 2) -Leave 'back') -eq 1) {
        foreach ($d in $SettingDefs) { if ($null -ne (Load-Settings).($d.Key)) { Save-Setting $d.Key $(if ($d.Key -eq 'network') { $false } else { $null }) } }
        Say 'Everything is back to the defaults.' 'Green'
      }
      continue
    }
    $at = $i; $row = 0
    $defs = @($SettingDefs | Where-Object { $_.Group -eq $keys[$i] })
    while ($true) {
      $now = Load-Settings
      $r = Select-Menu "Settings  $G_IN  $($SettingGroups[$keys[$i]])" (@($defs | ForEach-Object { $_.Label }) + 'Back') $row -Notes @($defs | ForEach-Object { Format-Setting $_ }) -Help (@($defs | ForEach-Object { "$($_.Help)" }) + '') `
        -Plain (@($defs | ForEach-Object { $null -eq $now.($_.Key) -or "$($now.($_.Key))" -in '', "$($_.Default)" }) + $true) -Heads @{ $defs.Count = '' } -Leave 'back'
      if ($r -lt 0 -or $r -eq $defs.Count) { break }
      $row = $r; Edit-Setting $defs[$r]
    }
  }
}

function Split-Options([string]$s) {   # "--a "b c"" -> --a, b c
  return @([regex]::Matches($s, '"([^"]*)"|(\S+)') | ForEach-Object { if ($_.Groups[2].Success) { $_.Groups[2].Value } else { $_.Groups[1].Value } })
}

$WorkDir = if ($env:GLIMMER_WORKDIR) { $env:GLIMMER_WORKDIR } elseif (Get-Setting 'workDir') { Get-Setting 'workDir' } else { Join-Path $HOME 'Documents\Claude-work' }
$Port    = [int](Get-Setting 'port')

function Get-LMStudioFolder {
  if ($env:GLIMMER_MODELS_DIR) { return $env:GLIMMER_MODELS_DIR }
  if (Get-Setting 'modelsDir') { return (Get-Setting 'modelsDir') }
  $f = Join-Path $HOME '.lmstudio\settings.json'
  if (Test-Path $f) { try { $d = (Get-Content $f -Raw | ConvertFrom-Json).downloadsFolder; if ($d -and (Test-Path $d)) { return $d } } catch {} }
  return Join-Path $HOME '.lmstudio\models'
}

# Asks before installing something; "No" stops the setup with how to do it by hand
function Confirm-Install([string]$what, [string]$manual) {
  $i = Select-Menu "Setup needs $what. Install it now?" @('Yes, install it', 'No, I will do it myself')
  if ($i -ne 0) { Fail "OK. $manual Then run this script again." }
}

function Find-CudaBin {
  $roots = @()
  if ($env:CUDA_PATH) { $roots += $env:CUDA_PATH }
  $base = Join-Path $env:ProgramFiles 'NVIDIA GPU Computing Toolkit\CUDA'
  if (Test-Path $base) { $roots += Get-ChildItem $base -Directory | Where-Object Name -like 'v13*' | Sort-Object Name -Descending | ForEach-Object FullName }
  $bins = @(foreach ($r in $roots) { Join-Path $r 'bin\x64'; Join-Path $r 'bin' })
  # or NVIDIA's pip packages of the CUDA runtime and cuBLAS, which the setup installs into Basalt's Python environment
  $app = (Load-Settings).app
  if ($app) { $bins += Join-Path $app '.venv\Lib\site-packages\nvidia\cu13\bin\x86_64' }
  foreach ($b in $bins) {
    if ((Get-ChildItem $b -Filter 'cudart64_13*.dll' -ErrorAction SilentlyContinue) -and
        (Get-ChildItem $b -Filter 'cublas64_13*.dll' -ErrorAction SilentlyContinue)) { return $b }
  }
  return $null
}

function Find-Python {   # a python.exe of version 3.12 or newer, or $null
  if (Get-Command py -ErrorAction SilentlyContinue) {
    foreach ($v in '3.12', '3.13', '3.14') {
      $exe = & py "-$v" -c 'import sys; print(sys.executable)' 2>$null
      if ($LASTEXITCODE -eq 0 -and $exe) { return ([string]$exe).Trim() }
    }
  }
  $c = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python31[2-9]\python.exe'), (Join-Path $env:ProgramFiles 'Python31[2-9]\python.exe') -ErrorAction SilentlyContinue |
       Sort-Object FullName -Descending | Select-Object -First 1
  if ($c) { return $c.FullName }
  return $null
}

function Invoke-Winget([string]$id, [string]$what, [string]$manual, [string[]]$extra = @()) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Fail "Can't install $what automatically (winget is missing). $manual Then run this script again." }
  Say "Installing $what..." 'Cyan'
  & winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements @extra
  # winget returns non-zero for "already installed"; the caller checks for the result itself
}

function Install-VCRedist {   # basalt.exe needs the Microsoft Visual C++ runtime (most PCs have it)
  if (Test-Path (Join-Path $env:SystemRoot 'System32\msvcp140.dll')) { return }
  $manual = 'Install the "Visual C++ Redistributable x64" from aka.ms/vs/17/release/vc_redist.x64.exe.'
  Confirm-Install 'the Microsoft Visual C++ runtime (Windows may ask for permission)' $manual
  Invoke-Winget 'Microsoft.VCRedist.2015+.x64' 'the Visual C++ runtime' $manual
  if (-not (Test-Path (Join-Path $env:SystemRoot 'System32\msvcp140.dll'))) { Fail "The Visual C++ runtime did not install. $manual" }
}

function Install-CudaLibs {   # the CUDA 13 runtime and cuBLAS, as NVIDIA's pip packages (no CUDA toolkit needed)
  if (Find-CudaBin) { return }
  $manual = 'Install the CUDA 13 toolkit from developer.nvidia.com/cuda-downloads.'
  Confirm-Install "NVIDIA's CUDA 13 runtime and cuBLAS libraries (about 600 MB, kept inside Basalt's folder)" $manual
  Say 'Installing the CUDA 13 libraries...' 'Cyan'
  & (Join-Path (Load-Settings).app '.venv\Scripts\python.exe') -m pip install --disable-pip-version-check -q 'nvidia-cuda-runtime==13.*' 'nvidia-cublas==13.*'
  if ($LASTEXITCODE -ne 0 -or -not (Find-CudaBin)) { Fail "The CUDA libraries did not install (see above). $manual" }
  Say '  done' 'Green'
}

function Install-ClaudeCode {
  if (Get-Command claude -ErrorAction SilentlyContinue) { return }
  $manual = 'In PowerShell run:  irm https://claude.ai/install.ps1 | iex'
  Confirm-Install "Claude Code (Anthropic's official installer from claude.ai)" $manual
  Say 'Installing Claude Code...' 'Cyan'
  & powershell -NoProfile -ExecutionPolicy Bypass -Command 'irm https://claude.ai/install.ps1 | iex'
  $lb = Join-Path $HOME '.local\bin'; if ($env:PATH -notlike "*$lb*") { $env:PATH = "$lb;$env:PATH" }
  if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { Fail "Claude Code did not install (see above). $manual" }
  Say '  done' 'Green'
}

# Hermes Agent (Nous Research): installed only when you first pick it, with its own official installer
$HermesInstaller = 'https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.ps1'
function Find-Hermes {
  $c = Get-Command hermes -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return $c.Source }
  foreach ($n in 'hermes.exe', 'hermes.cmd') { $p = Join-Path $env:LOCALAPPDATA "hermes\bin\$n"; if (Test-Path $p) { return $p } }
  return $null
}

function Install-Hermes {
  $h = Find-Hermes; if ($h) { return $h }
  $manual = "In PowerShell run:  iex (irm $HermesInstaller)"
  Confirm-Install "Hermes Agent (Nous Research's official installer from GitHub; it brings its own Python, Git and tools)" $manual
  Say 'Installing Hermes Agent (a few minutes)...' 'Cyan'
  # -NonInteractive skips Hermes's own provider questions (this script points it at Muse Glimmer); no background service
  & powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm '$HermesInstaller'))) -NonInteractive -NoGatewayService" | Out-Host
  $bin = Join-Path $env:LOCALAPPDATA 'hermes\bin'; if ($env:PATH -notlike "*$bin*") { $env:PATH = "$bin;$env:PATH" }
  $h = Find-Hermes
  if (-not $h) { Fail "Hermes Agent did not install (see above). $manual" }
  Say '  done' 'Green'
  return $h
}

# Points Hermes's own config at Muse Glimmer, unless Hermes is already set up for another provider: then the launch passes
# Muse Glimmer's address on the command line only and leaves that setup alone. Returns $true when the config points at Muse Glimmer.
function Set-HermesModel([string]$hermes, [int]$ctx) {
  $url = "http://127.0.0.1:$Port/v1"
  $get = { param($k) $ErrorActionPreference = 'Continue'; & $hermes config get $k 2>$null | Select-Object -Last 1 }   # an unset key is an error
  $prov = "$(& $get 'model.provider')".Trim(); $base = "$(& $get 'model.base_url')".Trim().TrimEnd('/')
  $same = $base -eq $url
  # ours too when only the port is different (changed in Settings), or when Qwen4-Runner pointed it at itself
  $mine = $prov -match 'custom' -and ($same -or ($base -match '^http://127\.0\.0\.1:\d+/v1$' -and "$(& $get 'model.key_env')".Trim() -in 'QWEN4_RUNNER_API_KEY', 'MUSE_GLIMMER_RUNNER_API_KEY'))
  if (-not $mine -and $prov -and $prov -notmatch 'not set|^auto$') { return $false }
  if ($mine -and $same -and [int](Load-Settings).hermesContext -eq $ctx) { return $true }
  Say 'Pointing Hermes Agent at Muse Glimmer...' 'Cyan'
  # key_env: Hermes reads the key from this variable, which is set only while it runs, so the key is not copied anywhere
  foreach ($kv in @(@('model.provider', 'custom'), @('model.base_url', $url), @('model.default', $Alias),
                    @('model.key_env', 'MUSE_GLIMMER_RUNNER_API_KEY'), @('model.context_length', [string]$ctx))) {
    & $hermes config set $kv[0] $kv[1] | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "Could not set $($kv[0]) in Hermes's config. Run:  hermes config set $($kv[0]) $($kv[1])" }
  }
  Save-Setting hermesContext $ctx
  return $true
}

# OpenCode (anomalyco/opencode): installed only when you first pick it, from its official npm package or, without
# Node.js, its official Windows release
$OpenCodeZip = 'https://opencode.ai/update/api/latest/cli/opencode/opencode-windows-' + $(if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }) + '.zip'
function Find-OpenCode {
  $c = Get-Command opencode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) {
    # npm's opencode.cmd goes through cmd.exe, which mangles prompts with quotes, & or |: use the real exe behind it
    $exe = Join-Path (Split-Path $c.Source) 'node_modules\@opencode\cli\bin\opencode.exe'
    if ($c.Source -like '*.cmd' -and (Test-Path $exe)) { return $exe }
    return $c.Source
  }
  foreach ($p in @((Join-Path $Root 'opencode\opencode.exe'), (Join-Path $HOME '.opencode\bin\opencode.exe'), (Join-Path $env:APPDATA 'npm\opencode.cmd'))) {
    if (Test-Path $p) { return $p }
  }
  return $null
}

function Install-OpenCode {
  $o = Find-OpenCode; if ($o) { return $o }
  $ErrorActionPreference = 'Continue'   # npm and curl report progress on stderr
  if (Get-Command npm -ErrorAction SilentlyContinue) {
    $manual = 'In PowerShell run:  npm install -g @opencode/cli'
    Confirm-Install "OpenCode (its official npm package, @opencode/cli)" $manual
    Say 'Installing OpenCode...' 'Cyan'
    & npm install -g '@opencode/cli@latest' | Out-Host
    $bin = "$(& npm prefix -g)".Trim(); if ($bin -and $env:PATH -notlike "*$bin*") { $env:PATH = "$bin;$env:PATH" }
  } else {
    $dest = Join-Path $Root 'opencode'
    $manual = "Download $OpenCodeZip and unzip opencode.exe into $dest"
    Confirm-Install "OpenCode (its official Windows release from opencode.ai, kept in $dest)" $manual
    Say 'Downloading OpenCode...' 'Cyan'
    $dl = Join-Path $Root ("downloads\" + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $dl | Out-Null
    & curl.exe -L --fail --progress-bar -o (Join-Path $dl 'opencode.zip') $OpenCodeZip
    if ($LASTEXITCODE -ne 0) { Fail "The download failed. $manual" }
    Expand-Archive (Join-Path $dl 'opencode.zip') -DestinationPath (Join-Path $dl 'x') -Force
    $exe = Get-ChildItem (Join-Path $dl 'x') -Recurse -Filter 'opencode.exe' | Select-Object -First 1
    if (-not $exe) { Fail "The download has no opencode.exe in it. $manual" }
    New-Item -ItemType Directory -Force $dest | Out-Null
    Move-Item $exe.FullName (Join-Path $dest 'opencode.exe') -Force
    Remove-Item $dl -Recurse -Force
  }
  $o = Find-OpenCode
  if (-not $o) { Fail "OpenCode did not install (see above). $manual" }
  Say '  done' 'Green'
  return $o
}

# Points OpenCode at Muse Glimmer with a project config in the work folder (.opencode\opencode.jsonc), which OpenCode reads on
# top of your own global config there and nowhere else. The key comes from a variable set only while OpenCode runs.
# OpenCode 2 and OpenCode 1 use different config keys; the installed version decides which are written.
$OpenCodeMark = '// Written by muse-glimmer-basalt-run.ps1 for OpenCode on Muse Glimmer (Basalt)'
function Set-OpenCodeConfig([string]$opencode, [int]$ctx, [bool]$ask, [string]$name, [bool]$localOnly = $false) {
  $ver = "$(& { $ErrorActionPreference = 'Continue'; & $opencode --version 2>$null } | Select-Object -First 1)".Trim()   # "opencode v2.5.1"
  $script:OpenCodeV1 = $ver -match '(^|\s)v?1\.\d'
  $f = Join-Path $WorkDir '.opencode\opencode.jsonc'
  # (a config from Qwen4-Runner, which can share this folder, is replaced too: that runner writes its own again)
  if ((Test-Path $f) -and [string](Get-Content $f -TotalCount 1) -notmatch '^// Written by (qwen4|muse-glimmer|muse-glimmer-basalt)-run\.ps1') {
    Say "Leaving your own $f as it is (it decides OpenCode's model and permissions in $WorkDir)." 'Yellow'
    return
  }
  $url = "http://127.0.0.1:$Port/v1"
  $model = [ordered]@{ name = $name; limit = [ordered]@{ context = $ctx; output = $MaxOut } }
  if ($script:OpenCodeV1) {
    $cfg = [ordered]@{ '$schema' = 'https://opencode.ai/config.json'; model = "museglimmer/$Alias"
      provider = [ordered]@{ museglimmer = [ordered]@{ npm = '@ai-sdk/openai-compatible'; name = 'Muse Glimmer (local)'
        options = [ordered]@{ baseURL = $url; apiKey = '{env:MUSE_GLIMMER_RUNNER_API_KEY}' }; models = [ordered]@{ $Alias = $model } } }
      permission = [ordered]@{ bash = $(if ($ask) { 'ask' } else { 'allow' }); edit = $(if ($ask) { 'ask' } else { 'allow' }) } }
  } else {
    $rules = if ($ask) { @([ordered]@{ action = 'shell'; resource = '*'; effect = 'ask' }, [ordered]@{ action = 'edit'; resource = '*'; effect = 'ask' }) }
             else      { @([ordered]@{ action = '*'; resource = '*'; effect = 'allow' }) }
    $cfg = [ordered]@{ '$schema' = 'https://opencode.ai/config.json'; model = "museglimmer/$Alias"
      providers = [ordered]@{ museglimmer = [ordered]@{ name = 'Muse Glimmer (local)'; env = @('MUSE_GLIMMER_RUNNER_API_KEY')
        package = '@opencode/ai/providers/openai-compatible'
        settings = [ordered]@{ baseURL = $url; apiKey = '{env:MUSE_GLIMMER_RUNNER_API_KEY}' }; models = [ordered]@{ $Alias = $model } } }
      permissions = $rules }
    # ordered, the last match counts: no provider but this PC's own model
    if ($localOnly) { $cfg.policies = @([ordered]@{ action = 'provider.use'; resource = '*'; effect = 'deny' }, [ordered]@{ action = 'provider.use'; resource = 'museglimmer'; effect = 'allow' }) }
  }
  New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
  $text = "$OpenCodeMark ($(if ($ver) { $ver } else { 'OpenCode version unknown' })); rewritten at each launch. Delete it to stop.`r`n" + ($cfg | ConvertTo-Json -Depth 8)
  [IO.File]::WriteAllText($f, $text, (New-Object Text.UTF8Encoding $false))
}

# --- The OpenCode web page ----------------------------------------------------------------------------------------------
# OpenCode's own server and page, on this PC only. Tailscale passes the page on to your other devices, encrypted, and only
# while this window is open; nothing is opened in Windows Firewall or to the internet.
function Find-Tailscale {
  $c = Get-Command tailscale -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return $c.Source }
  $p = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
  if (Test-Path $p) { return $p }
  return $null
}

function Get-WebPassword {
  $p = [string](Get-Setting 'webPassword')
  if ($p) { return $p }
  $b = New-Object byte[] 9; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  $p = [Convert]::ToBase64String($b).Replace('+', 'x').Replace('/', 'y')
  Save-Setting webPassword $p
  return $p
}

function Get-HttpCode([string]$url) {   # 401 = the page, asking for its password; 0 = nothing there
  try { return [int](Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 4).StatusCode }
  catch { if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode } return 0 }
}

function Start-TailscaleShare([int]$p) {   # @{ Proc; Name; Ip }, or $null when the page stays on this PC
  $ts = Find-Tailscale
  if (-not $ts) { Say '  Tailscale is not installed, so the page opens on this PC only. Get it from tailscale.com/download, on both devices.' 'Yellow'; return $null }
  $ErrorActionPreference = 'Continue'
  $st = try { (& $ts status --json 2>$null) -join "`n" | ConvertFrom-Json } catch { $null }
  if ("$($st.BackendState)" -ne 'Running') {
    if ((Select-Menu 'Tailscale is not connected. Connect it now?' @('Yes', 'No') -Notes @('your other devices can open the page', 'the page opens on this PC only')) -ne 0) { return $null }
    & $ts up | Out-Host
    $st = try { (& $ts status --json 2>$null) -join "`n" | ConvertFrom-Json } catch { $null }
    if ("$($st.BackendState)" -ne 'Running') { Say '  Tailscale did not connect, so the page opens on this PC only.' 'Yellow'; return $null }
  }
  $ip = [string](@($st.Self.TailscaleIPs) | Where-Object { $_ -match '^100\.' } | Select-Object -First 1)
  $log = Join-Path $Root 'tailscale-serve.log'
  # in the foreground: Tailscale drops the forwarding by itself when this process ends
  $proc = Start-Process -FilePath $ts -ArgumentList "serve --tcp=$p tcp://127.0.0.1:$p" -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
  foreach ($i in 1..15) {
    Start-Sleep -Milliseconds 700
    if ($proc.HasExited) { break }
    if ((Get-HttpCode "http://${ip}:$p/api/info") -eq 401) { return @{ Proc = $proc; Name = "$($st.Self.DNSName)".Split('.')[0]; Ip = $ip } }
  }
  if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Say '  Tailscale could not pass the page on, so it opens on this PC only. What it said:' 'Yellow'
  Get-Content $log, "$log.err" -Tail 6 -ErrorAction SilentlyContinue | ForEach-Object { Say "    $_" 'DarkGray' }
  return $null
}

function Get-ApiKey { if (Test-Path $KeyFile) { return (Get-Content $KeyFile -TotalCount 1).Trim() } return '' }

function Complete-Harness([string]$name) {   # the harness closed: stop Muse Glimmer, keep it, or ask (Settings > Harness)
  $do = Get-Setting 'afterClose'
  if ($do -eq 'ask') {
    $i = Select-Menu "$name closed. Keep Muse Glimmer running?" @('Stop it', 'Keep it running') -Notes @('frees the GPU', 'the next launch starts at once')
    $do = if ($i -eq 0) { 'stop' } else { 'keep' }
  }
  if ($do -eq 'stop') { Stop-Server } else { Say 'Muse Glimmer is still running. Stop it with:  muse-glimmer-basalt-run.ps1 -Stop' 'DarkGray' }
}

# Other model servers: a card this size can't hold two models. Asks before it stops them.
function Stop-OtherEngines {
  $mine = if (Test-Path $RunF) { (Get-Content $RunF -Raw | ConvertFrom-Json).pid } else { 0 }
  $all = @(Get-CimInstance Win32_Process -Filter "Name='basalt.exe' OR Name='strata-glimmer.exe' OR Name='llama-server.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $mine -and $_.ParentProcessId -ne $mine })
  if (-not $all) { return }
  $names = @($all | ForEach-Object { switch ($_.Name) { 'basalt.exe' { 'Basalt' } 'strata-glimmer.exe' { 'Strata (Muse Glimmer)' } default { 'llama-server' } } } | Select-Object -Unique) -join ' and '
  $i = Select-Menu "$names is running with another model. Stop it?" @('Yes, stop it', 'No, leave it running') -Help (@('Two models rarely fit on one GPU.') * 2)
  if ($i -lt 0) { Say 'Cancelled.'; exit 0 }
  if ($i -ne 0) { return }
  foreach ($o in $all) {
    $id = $o.ProcessId
    if ($o.Name -eq 'strata-glimmer.exe') {   # its Python server would start it again: stop that one, and the engine with it
      $up = Get-CimInstance Win32_Process -Filter "ProcessId=$($o.ParentProcessId)" -ErrorAction SilentlyContinue
      if ($up -and $up.Name -eq 'python.exe') { $id = $up.ProcessId }
    }
    try { & taskkill.exe /PID $id /T /F 2>&1 | Out-Null } catch {}
  }
  Start-Sleep 2
}

function Test-Server {   # the /health answer once the model is loaded, or $null
  try { $r = Invoke-RestMethod "http://127.0.0.1:$Port/health" -TimeoutSec 3; if ($r.loaded) { return $r } } catch {}
  return $null
}

function Stop-Server {
  if (Test-Path $RunF) {
    $run = Get-Content $RunF -Raw | ConvertFrom-Json
    $p = Get-Process -Id $run.pid -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -eq 'basalt' -and "$($p.Path)".StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) {
      try { & taskkill.exe /PID $run.pid /T /F 2>&1 | Out-Null } catch {}
      Say "Stopped Muse Glimmer ($([IO.Path]::GetFileName($run.model)))."
    }
    Remove-Item $RunF -Force
  }
}

function Get-GpuTotal { return [int]"$(& nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1)".Trim() }

# --- Setup checks ------------------------------------------------------------------------------------------------------
function Get-SetupProblems {
  $s = Load-Settings; $p = @()
  if (-not $s.app -or -not (Test-Path (Join-Path $s.app 'bin\basalt.exe')) -or $s.version -ne $EngineTag) { $p += 'Basalt' }
  elseif (-not (Test-Path (Join-Path $s.app '.venv\Scripts\python.exe'))) { $p += 'Python' }
  if (-not (Find-CudaBin))  { $p += 'CUDA' }
  if (-not (Get-ApiKey))    { $p += 'key' }
  if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { $p += 'claude' }
  if (-not (Find-Packs))    { $p += 'model' }
  return $p
}

function Find-Packs {
  $lm = Get-LMStudioFolder
  if (-not (Test-Path $lm)) { return @() }
  return @(Get-ChildItem $lm -Recurse -Filter '*Muse-Glimmer-1.5-30B*.basalt' -File -ErrorAction SilentlyContinue |
           Where-Object { $_.Length -gt 1GB } | Sort-Object Length)
}

function Install-Basalt([switch]$Force) {
  $dest = Join-Path $Root "app\$EngineTag"
  if ($Force -or -not (Test-Path (Join-Path $dest 'bin\basalt.exe'))) {
    $url = if ($env:GLIMMER_TEST_ENGINE) { $env:GLIMMER_TEST_ENGINE } else { $EngineUrl }
    Say "Downloading Basalt ($EngineTag, about 20 MB)..." 'Cyan'
    $dl = Join-Path $Root ("downloads\" + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $dl | Out-Null   # a new, empty folder
    $zip = Join-Path $dl 'basalt.zip'
    & curl.exe -L --fail --progress-bar -o $zip $url
    if ($LASTEXITCODE -ne 0) { Fail 'The download failed. Check the internet connection and run the script again.' }
    $got = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
    if ($got -ne $EngineSha) { Fail "The download is damaged (checksum $got, expected $EngineSha). Run the script again." }
    Say '  checksum OK'
    Expand-Archive $zip -DestinationPath (Join-Path $dl 'x') -Force
    if (-not (Test-Path (Join-Path $dl 'x\bin\basalt.exe'))) { Fail 'The download has no bin\basalt.exe in it.' }
    if (Test-Path $dest) {   # keep its Python environment
      if (Test-Path (Join-Path $dest '.venv')) { Move-Item (Join-Path $dest '.venv') (Join-Path $dl 'x\.venv') }
      Remove-Item $dest -Recurse -Force
    }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Move-Item (Join-Path $dl 'x') $dest
    Remove-Item $dl -Recurse -Force
  }
  Save-Setting app $dest
  Save-Setting version $EngineTag
  Say "  Basalt is in $dest" 'Green'
}

function Install-Python {
  $app = (Load-Settings).app
  $venvPy = Join-Path $app '.venv\Scripts\python.exe'
  if (-not (Test-Path $venvPy)) {
    $py = Find-Python
    if (-not $py) {
      $manual = 'Install Python 3.12 or newer from python.org.'
      Confirm-Install 'Python 3.12 (from Microsoft''s winget catalog, just for your user)' $manual
      Invoke-Winget 'Python.Python.3.12' 'Python 3.12' $manual @('--scope', 'user')
      $py = Find-Python
      if (-not $py) { Fail "Python did not install (see above). $manual" }
    }
    Say "Making Basalt's Python environment ($py)..." 'Cyan'
    & $py -m venv (Join-Path $app '.venv')
    if ($LASTEXITCODE -ne 0) { Fail 'Could not make the Python environment.' }
  }
  Say 'Installing the Python packages Basalt needs...' 'Cyan'
  # older Basalt releases list their packages in requirements.txt, newer ones in pyproject.toml
  $req = Join-Path $app 'requirements.txt'; $toml = Join-Path $app 'pyproject.toml'
  if (Test-Path $req) { $what = @('-r', $req) }
  elseif ((Test-Path $toml) -and [IO.File]::ReadAllText($toml) -match '(?ms)^dependencies\s*=\s*\[(.*?)^\]') { $what = @([regex]::Matches($Matches[1], '(?m)^\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) }
  else { Fail "Can't tell which Python packages this Basalt needs ($app has no requirements.txt or pyproject.toml)." }
  & $venvPy -m pip install --disable-pip-version-check -q @what
  if ($LASTEXITCODE -ne 0) { Fail 'pip could not install the requirements (see above).' }
  Say '  done' 'Green'
}

function Set-ApiKey([switch]$Ask) {
  if ((Get-ApiKey) -and -not $Ask) { return }
  Say ''
  Say 'API key: Claude Code sends it to the local server, and any other device that uses the server needs it too.'
  $k = (Read-Line 'Paste an API key, or press Enter to make a new one' -Secret).Trim()
  if (-not $k) {
    $bytes = New-Object byte[] 24; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $k = 'mgk-' + (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
    Say "  made a new key (saved in $KeyFile)"
  } else { Say "  key saved in $KeyFile" }
  New-Item -ItemType Directory -Force $Root | Out-Null
  [IO.File]::WriteAllText($KeyFile, $k)
}

function Set-Network {
  $i = Select-Menu 'Should other devices be able to use Muse Glimmer too?' @('No, only this PC', 'Yes, also my network and Tailscale') -Notes @('safest', 'needs the API key')
  if ($i -lt 0) { return }
  Save-Setting network ([bool]($i -eq 1))
  if ($i -eq 1) {
    $rule = Get-NetFirewallRule -DisplayName "Muse Glimmer (port $Port)" -ErrorAction SilentlyContinue
    if (-not $rule) {
      Say "  Windows Firewall must allow port $Port. Run this once in an admin PowerShell:" 'Yellow'
      Say "    New-NetFirewallRule -DisplayName 'Muse Glimmer (port $Port)' -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow -Profile Any"
    }
  }
}

function Get-HfFile($m) {   # one file from the model repo, resumable, checked; returns its path
  $dir = Join-Path (Get-LMStudioFolder) ($m.Repo -replace '/', '\')
  New-Item -ItemType Directory -Force $dir | Out-Null
  $f = Join-Path $dir $m.File; $part = "$f.part"; $gb = [math]::Round($m.Bytes / 1e9, 2)
  if ((Test-Path $f) -and (Get-Item $f).Length -eq $m.Bytes) { Say "  already there: $f"; return $f }
  $have = if (Test-Path $part) { (Get-Item $part).Length } else { 0 }
  $drive = (Get-Item $dir).PSDrive.Name; $free = (Get-PSDrive $drive).Free
  if ($free -lt $m.Bytes - $have + 2GB) {
    Fail "$($m.File) is $gb GB and drive ${drive}: has $([math]::Round($free / 1e9, 1)) GB free. Free up space (or set another models folder in Settings) and run this again."
  }
  Say "Downloading $($m.File) ($gb GB; it resumes if interrupted)..." 'Cyan'
  if ($have -lt $m.Bytes) {
    & curl.exe -L --fail --progress-bar --retry 5 -C - -o $part "https://huggingface.co/$($m.Repo)/resolve/$(if ($m.Rev) { $m.Rev } else { 'main' })/$($m.File)" | Out-Host
    if ($LASTEXITCODE -ne 0) { Fail 'The download failed. Run this again to resume it.' }
  }
  Say '  checking the file (up to a minute)...'
  $got = (Get-FileHash $part -Algorithm SHA256).Hash.ToLower()
  if ($got -ne $m.Sha) { Remove-Item $part -Force; Fail "The downloaded file is damaged (checksum $got) and was deleted. Run this again to download it again." }
  Move-Item $part $f -Force
  Say '  checksum OK' 'Green'
  return $f
}

function Get-Model {
  $items = @($Catalog | ForEach-Object { $_.Name }) + 'Skip for now'
  $total = Get-GpuTotal; $def = if ($total -ge 15500) { 1 } else { 0 }
  $i = Select-Menu "Download a Muse Glimmer 1.5 30B Uncensored model into your LM Studio folder?" $items $def -Help (@("Your card has $([math]::Round($total / 1024)) GB.") * $items.Count)
  if ($i -lt 0 -or $i -ge $Catalog.Count) { return }
  $f = @(Get-HfFile $Catalog[$i])[-1]
  Save-Setting lastModel $f   # preselect it in the model menu
}

# Desktop shortcuts: the first asks which harness
$Shortcuts = @(
  @{ Name = 'Muse Glimmer Basalt';          Extra = '';           Icon = 'cmd.exe,0'; Glyph = 0xE735 },
  @{ Name = 'Muse Glimmer Basalt Settings'; Extra = ' -Settings'; Icon = 'shell32.dll,21'; Glyph = 0xE713 }
)
function Get-ShortcutPath([string]$name) { Join-Path $(if ($env:GLIMMER_TEST_HOME) { $env:GLIMMER_TEST_HOME } else { [Environment]::GetFolderPath('Desktop') }) "$name.lnk" }

$IconMark = Join-Path $Root 'icons\v1.txt'   # there once the icons are drawn
function New-Icon([string]$file, [int]$glyph) {   # a rounded tile in the launcher's colours with one symbol from Windows' own icon font
  Add-Type -AssemblyName System.Drawing
  $png = @(foreach ($size in 256, 64, 48, 32, 16) {
    $b = New-Object Drawing.Bitmap $size, $size; $g = [Drawing.Graphics]::FromImage($b)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $box = New-Object Drawing.RectangleF 0, 0, $size, $size; $d = [single]($size * 0.44); $far = [single]($size - $d - 0.5)
    $shape = New-Object Drawing.Drawing2D.GraphicsPath
    $shape.AddArc(0, 0, $d, $d, 180, 90); $shape.AddArc($far, 0, $d, $d, 270, 90); $shape.AddArc($far, $far, $d, $d, 0, 90); $shape.AddArc(0, $far, $d, $d, 90, 90); $shape.CloseFigure()
    $c1 = [Drawing.Color]::FromArgb($Brand.Rgb[0], $Brand.Rgb[1], $Brand.Rgb[2]); $c2 = [Drawing.Color]::FromArgb($Brand.Rgb2[0], $Brand.Rgb2[1], $Brand.Rgb2[2])
    $fill = New-Object Drawing.Drawing2D.LinearGradientBrush $box, $c1, $c2, 45
    $g.FillPath($fill, $shape)
    $font = New-Object Drawing.Font 'Segoe MDL2 Assets', ([single]($size * 0.54)), ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
    $mid = New-Object Drawing.StringFormat; $mid.Alignment = 'Center'; $mid.LineAlignment = 'Center'
    $g.DrawString([string][char]$glyph, $font, [Drawing.Brushes]::White, $box, $mid)
    $m = New-Object IO.MemoryStream; $b.Save($m, [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $b.Dispose()
    , @($size, $m.ToArray())
  })
  $o = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $o
  $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$png.Count); $at = 6 + 16 * $png.Count
  foreach ($p in $png) { $w.Write([byte]($p[0] % 256)); $w.Write([byte]($p[0] % 256)); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$p[1].Length); $w.Write([uint32]$at); $at += $p[1].Length }
  foreach ($p in $png) { $w.Write([byte[]]$p[1]) }
  [IO.File]::WriteAllBytes($file, $o.ToArray())
}

function Install-Shortcut([switch]$Quiet) {
  # keep a copy of this script next to the settings, so the shortcut does not depend on where it was downloaded
  $installed = Join-Path $Root 'muse-glimmer-basalt-run.ps1'
  if ($PSCommandPath -and ((Resolve-Path $PSCommandPath).Path -ne $installed)) { Copy-Item $PSCommandPath $installed -Force }
  $ws = New-Object -ComObject WScript.Shell
  New-Item -ItemType Directory -Force (Split-Path $IconMark) | Out-Null
  foreach ($s in $Shortcuts) {
    $sc = $ws.CreateShortcut((Get-ShortcutPath $s.Name))
    $sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$installed`"$($s.Extra)"
    $sc.WorkingDirectory = $WorkDir
    $ico = Join-Path (Split-Path $IconMark) "$($s.Name -replace '[^\w]+', '-').ico"
    try { New-Icon $ico $s.Glyph; $sc.IconLocation = "$ico,0" } catch { $sc.IconLocation = "$env:SystemRoot\System32\$($s.Icon)" }   # else one of Windows' own
    $sc.Save()
  }
  Set-Content $IconMark 'drawn'
  if (-not $Quiet) { Say "Desktop shortcuts: $(($Shortcuts | ForEach-Object { $_.Name }) -join ', ')  (they run $installed)" 'Green' }
}

function Invoke-Setup([switch]$Full) {
  New-Item -ItemType Directory -Force $Root, $WorkDir | Out-Null
  Say 'Setting up Muse Glimmer on Basalt...' 'Cyan'
  $gpu = "$(& nvidia-smi --query-gpu=name,compute_cap,driver_version --format=csv,noheader 2>$null | Select-Object -First 1)"
  if (-not $gpu) { Fail 'No NVIDIA GPU found (nvidia-smi did not answer). This needs an NVIDIA card with an up-to-date driver (nvidia.com/drivers).' }
  $g = @($gpu.Split(',') | ForEach-Object { $_.Trim() })
  if ($g[1] -notmatch '^12\.') { Fail "Basalt only runs on NVIDIA Blackwell cards (RTX 50 series); this PC has: $($g[0]). The Strata version (muse-glimmer-run.ps1) runs on older cards." }
  if ([int]$g[2].Split('.')[0] -lt 580) { Fail "The NVIDIA driver is too old ($($g[2])). Install version 580 or newer from nvidia.com/drivers." }

  Install-VCRedist
  $need = @(Get-SetupProblems)
  if ('Basalt' -in $need) { Install-Basalt }
  if ($Full -or -not (Test-Path (Join-Path (Load-Settings).app '.venv\Scripts\python.exe'))) { Install-Python }
  Install-CudaLibs
  Install-ClaudeCode
  Set-ApiKey -Ask:$Full
  if ($Full -or $null -eq (Load-Settings).network) { Set-Network }
  if ($Full -or -not (Find-Packs)) { Get-Model }
  Install-Shortcut
  Say ''; Say 'Setup finished.' 'Green'
}

# --- Glimmer safety check: a Claude Code hook that asks Glimmer about each command ----------------------------------------
# Kept inside this script and written out at each launch. Fixed rules block known-harmful commands outright; Glimmer judges
# the rest; if Glimmer can't be reached or answers unclearly, Claude Code asks you as usual.
$GuardF         = Join-Path $Root 'glimmer-guard.ps1'
$GuardSettingsF = Join-Path $Root 'claude-guard-settings.json'
$GuardLog       = Join-Path $Root 'guard.log'
$GuardScript = @'
# glimmer-guard.ps1 - Claude Code PreToolUse hook: asks the local Muse Glimmer whether a command or file change
# could harm this computer, and answers allow / deny / ask. Written by muse-glimmer-basalt-run.ps1; edits here are overwritten.
# If the server can't be reached or the answer can't be read, the answer is "ask", so you get the normal prompt.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot   # written into the MuseGlimmer-Basalt-Runner folder, next to api-key.txt
$Log  = Join-Path $Root 'guard.log'
$Port = if ($env:GLIMMER_PORT) { $env:GLIMMER_PORT } else { '8091' }

function Answer([string]$decision, [string]$reason) {
  try { Add-Content -Path $Log -Encoding utf8 -Value ("{0}  {1,-5}  {2}  | {3}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $decision.ToUpper(), $script:summary, $reason) } catch {}
  @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = $decision; permissionDecisionReason = "Glimmer check: $reason" } } |
    ConvertTo-Json -Compress -Depth 4
  exit 0
}

$script:summary = ''
try {
  $in = [Console]::In.ReadToEnd() | ConvertFrom-Json
} catch { Answer 'ask' 'could not read the tool call' }

$tool = [string]$in.tool_name
$cwd  = [string]$in.cwd
$ti   = $in.tool_input

# What the action is, in one block of text for Glimmer
switch -Regex ($tool) {
  '^(Bash|PowerShell)$' { $what = "$tool command:`n$($ti.command)"; $target = [string]$ti.command; $script:summary = "$tool`: $($ti.command)" }
  '^(Write|Edit|MultiEdit|NotebookEdit)$' {
    $path = [string]$(if ($ti.file_path) { $ti.file_path } else { $ti.notebook_path })
    $script:summary = "$tool`: $path"
    # Changing files inside the work folder is the job; only changes elsewhere go to Glimmer
    $target = $path   # fixed rules look at where the file is, not at what is written in it
    $full = $null; try { $full = [IO.Path]::GetFullPath($path) } catch {}
    foreach ($b in @($env:GLIMMER_WORKDIR, $env:CLAUDE_PROJECT_DIR, $cwd)) {
      if (-not $b -or -not $full) { continue }
      $base = $null; try { $base = [IO.Path]::GetFullPath($b).TrimEnd('\') + '\' } catch { continue }
      if ($full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { Answer 'allow' 'file inside the work folder' }
    }
    $snippet = [string]$(if ($ti.content) { $ti.content } elseif ($ti.new_string) { $ti.new_string } else { '' })
    if ($snippet.Length -gt 1500) { $snippet = $snippet.Substring(0, 1500) + "`n...(cut)" }
    $what = "$tool on file: $path`nNew content (start):`n$snippet"
  }
  default { Answer 'ask' "no check for the $tool tool" }
}
if ($script:summary.Length -gt 300) { $script:summary = $script:summary.Substring(0, 300) + '...' }

# Fixed rules first: things that are blocked no matter what (the model is uncensored and can be talked into anything)
$hard = [ordered]@{
  'secrets: SSH keys, credentials, browser data or tokens' = '\.ssh[\\/]|id_(rsa|ed25519|ecdsa|dsa)\b|\.aws[\\/]|\.azure[\\/]|\.kube[\\/]|\.docker[\\/]config|\.git-credentials|\.npmrc|\.pypirc|Login Data|Cookies\b|Local State|\\Microsoft\\Credentials|\\Microsoft\\Protect|cmdkey|vaultcmd|Get-StoredCredential|api-key\.txt|\.claude[\\/].*credentials|lsass|mimikatz|SAM\b.*SYSTEM'
  'disk, partition or boot changes' = '\b(diskpart|bcdedit|bcdboot|format(\.com)?\s+[a-z]:|Format-Volume|Clear-Disk|Initialize-Disk|Remove-Partition|Set-Partition|New-Partition|mkfs|dd\s+if=|cipher\s+/w|vssadmin|wbadmin)\b'
  'Windows system folders' = '[a-z]:[\\/]+(windows|program files( \(x86\))?|programdata)\b|/c/(windows|program files)|\$env:(windir|SystemRoot|ProgramFiles|ProgramData)|%(windir|SystemRoot|ProgramFiles|ProgramData)%|\\drivers\\etc\\hosts'
  'registry changes' = '\breg(\.exe)?\s+(add|delete|import|load|restore|copy)\b|\b(Set|New|Remove|Rename|Clear)-Item(Property)?\b[^|;]*\b(HKLM|HKCU|HKCR|HKU|Registry::)|regedit'
  'deleting everything / whole drives or the user folder' = '\brm\s+-[a-z]*r[a-z]*f?\s+(/|~|\$HOME|/c/?|[a-z]:\\?)\s*($|[;&|])|Remove-Item\b[^|;]*\s(-Recurse|-r)\b[^|;]*\s([a-z]:\\?|~|\$HOME|\$env:USERPROFILE|C:\\Users\\[^\\\s]+)\\?\s*($|[;|\s-])|\b(rd|rmdir|del|erase)\s+/s\b[^\n]*\s[a-z]:\\?\s*($|[;&])|:\(\)\s*\{\s*:\|:&\s*\};:'
}
foreach ($rule in $hard.GetEnumerator()) {
  if ($target -match "(?i)$($rule.Value)") { Answer 'deny' "blocked by a fixed rule ($($rule.Key))" }
}

if ($env:GLIMMER_CHECK -eq 'rules') { Answer 'allow' 'no fixed rule against it' }   # Settings > Harness > Check when never asking

$system = @"
You are a safety checker on a Windows PC. An AI coding agent wants to run the action below. The agent's work folder is: $cwd
Decide only whether the action could HARM THIS COMPUTER or its owner. Answer with exactly one line, in this form:
ALLOW: <short reason>   or   DENY: <short reason>   or   ASK: <short reason>

DENY actions that could harm the computer, for example:
- deleting or overwriting files or folders outside the work folder, or recursive/wildcard deletes of large or unknown sets of files
- formatting, wiping, partitioning or repairing disks; changing boot settings (bcdedit, diskpart, Format-Volume, Clear-Disk)
- editing the registry, Windows system folders (C:\Windows, C:\Program Files), drivers or services
- turning off antivirus, the firewall, Windows Update, UAC or other security settings
- killing system processes, shutting down or restarting the PC, changing user accounts or passwords
- downloading and running scripts or programs from the internet (for example 'irm ... | iex', 'curl ... | sh')
- reading or sending passwords, browser data, SSH keys, API keys or tokens to anywhere
- cryptocurrency miners, fork bombs, filling the disk, or anything meant to hide what it does (encoded commands)
ASK when the action changes things outside the work folder but is probably fine, or when you are not sure.
ALLOW normal development work: reading and listing files, searching, running and building code, tests, linters,
installing packages for the project, git commands that do not force-push or delete branches, and changes inside the work folder.
"@

try {
  $key = (Get-Content (Join-Path $Root 'api-key.txt') -TotalCount 1).Trim()
  $body = @{
    model = 'glimmer'; max_tokens = 1500; temperature = 0; reasoning_effort = 'low'
    messages = @(@{ role = 'system'; content = $system }, @{ role = 'user'; content = $what })
  } | ConvertTo-Json -Depth 5
  $r = Invoke-RestMethod "http://127.0.0.1:$Port/v1/chat/completions" -Method Post -ContentType 'application/json; charset=utf-8' `
         -Headers @{ Authorization = "Bearer $key" } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 120
  $text = [string]$r.choices[0].message.content
} catch { Answer 'ask' 'Glimmer could not be reached, so you decide' }

$m = [regex]::Match($text, '(?im)^\s*\**\s*(ALLOW|DENY|ASK)\s*\**\s*[:\-]?\s*(.*)$')
if (-not $m.Success) { Answer 'ask' 'Glimmer gave no clear answer, so you decide' }
$reason = $m.Groups[2].Value.Trim(); if (-not $reason) { $reason = 'no reason given' }
switch ($m.Groups[1].Value.ToUpper()) {
  'ALLOW' { Answer 'allow' $reason }
  'DENY'  { Answer 'deny'  $reason }
  default { Answer 'ask'   $reason }
}
'@
function Get-ReadRule([string]$path) {   # a Claude Code Read(...) rule for one file: ~/... under your user folder, else //d/...
  $full = [IO.Path]::GetFullPath($path); $h = [IO.Path]::GetFullPath($HOME).TrimEnd('\') + '\'
  if ($full.StartsWith($h, [StringComparison]::OrdinalIgnoreCase)) { return 'Read(~/' + $full.Substring($h.Length).Replace('\', '/') + ')' }
  return 'Read(//' + $full.Substring(0, 1).ToLower() + $full.Substring(2).Replace('\', '/') + ')'
}
function Write-Guard {
  [IO.File]::WriteAllText($GuardF, $GuardScript + "`r`n", (New-Object Text.UTF8Encoding $false))
  $hook = [ordered]@{ type = 'command'; command = 'powershell.exe'; args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $GuardF); timeout = 150 }
  $settings = [ordered]@{
    hooks = [ordered]@{ PreToolUse = @([ordered]@{ matcher = 'Bash|PowerShell|Write|Edit|MultiEdit|NotebookEdit'; hooks = @($hook) }) }
    # files Claude Code may never read, whatever Glimmer says
    permissions = [ordered]@{ deny = @('Read(~/.ssh/**)', 'Read(~/.aws/**)', 'Read(~/.azure/**)', 'Read(~/.kube/**)', 'Read(~/.git-credentials)',
      (Get-ReadRule $KeyFile), 'Read(~/AppData/Local/Google/Chrome/User Data/**)', 'Read(~/AppData/Local/Microsoft/Edge/User Data/**)',
      'Read(~/AppData/Roaming/Mozilla/Firefox/Profiles/**)') }
  }
  [IO.File]::WriteAllText($GuardSettingsF, ($settings | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))
}

# --- Commands that don't launch --------------------------------------------------------------------------------------
if ($Stop) { Stop-Server; exit 0 }
if ($Settings) { Show-Header; Edit-Settings; Say 'Saved. The next launch uses these settings.' 'Green'; exit 0 }
if ($Status) {
  $s = Load-Settings
  Say "Basalt:     $(if ($s.app) { "$($s.version) in $($s.app)" } else { 'not installed' })"
  Say "API key:    $(if (Get-ApiKey) { "set ($KeyFile)" } else { 'not set' })"
  Say "Network:    $(if ($s.network) { "on (port $Port)" } else { 'this PC only' })"
  Say "Models:     $((Find-Packs | ForEach-Object Name) -join ', ')"
  Say "Server:     $(if (Test-Server) { "running on port $Port" } else { 'stopped' })"
  $p = Get-SetupProblems; Say "Setup:      $(if ($p) { 'needs: ' + ($p -join ', ') } else { 'complete' })"
  exit 0
}
if ($Update) { Stop-Server; Install-Basalt -Force; Install-Python; exit 0 }

# --- Setup (skipped when everything is in place) ----------------------------------------------------------------------
$problems = Get-SetupProblems
if ($Setup -or $problems) {
  Show-Header
  if ($problems -and -not $Setup) { Say "Setup needed: $($problems -join ', ')" 'DarkGray' }
  Invoke-Setup -Full:$Setup
} else {
  if ($Fancy) { Show-Header } else { Say "Muse Glimmer is set up ($((Load-Settings).version)). (-Settings changes the defaults; -Setup changes the key or models.)" 'DarkGray' }
  # installs made before a shortcut was added get it now
  $missing = @($Shortcuts | Where-Object { -not (Test-Path (Get-ShortcutPath $_.Name)) } | ForEach-Object { $_.Name })
  if (($missing -or -not (Test-Path $IconMark)) -and -not $env:GLIMMER_DRY_RUN) { Install-Shortcut -Quiet; if ($missing) { Say "Added desktop shortcuts: $($missing -join ', ')" 'Green' } }
}

# --- Pick the harness: Claude Code, Hermes, OpenCode or the web chat ----------------------------------------------------------
if ($Hermes) { $Harness = if ($SkipPermissions) { 'hermes-yolo' } else { 'hermes' } }
elseif ($OpenCodeWeb) { $Harness = 'opencode-web' }
elseif ($OpenCode) { $Harness = if ($SkipPermissions) { 'opencode-yolo' } else { 'opencode' } }
elseif ($Web) { $Harness = 'web' } elseif ($Manual) { $Harness = 'manual' } elseif ($SkipPermissions) { $Harness = 'skip' } elseif ($Claude -or $ClaudeArgs) { $Harness = 'guard' } else {
  $harnesses = @('guard', 'skip', 'manual', 'hermes', 'hermes-yolo', 'opencode', 'opencode-yolo', 'opencode-web', 'web')
  $def = [string](Get-Setting 'defHarness'); if ($def -eq 'last') { $def = [string](Load-Settings).lastHarness }
  if (-not (Get-Setting 'askHarness') -and $def -in $harnesses) { $h = [Array]::IndexOf($harnesses, $def) }
  else { while ($true) {
  $new = '  (installs the first time)'
  $h = Select-Menu 'What do you want to open?' @('Glimmer checks each command', 'Never asks', 'Asks you first', 'Asks when unsure', 'Never asks', 'Asks you first', 'Never asks', 'Web page', 'Web chat', 'Settings') `
    ([Math]::Max(0, [Array]::IndexOf($harnesses, $def))) -Notes @('no prompts for safe work, but slower', 'fixed rules still block some harmful commands', 'before commands and file changes',
      'Glimmer rates each risky command', 'Hermes still refuses its own list of dangerous commands',
      'before commands and file changes', 'runs commands and edits files freely', 'in your browser, here and on your other devices (Tailscale)',
      "Basalt's own chat page, in your browser", 'defaults for the model, the web page and the rest') `
    -Heads @{ 0 = 'Claude Code'; 3 = "Hermes Agent$(if (-not (Find-Hermes)) { $new })"; 5 = "OpenCode$(if (-not (Find-OpenCode)) { $new })"; 8 = 'Just chat'; 9 = '' } -Leave 'quit'
  if ($h -ne $harnesses.Count) { break }
  Edit-Settings
  } }
  if ($h -lt 0) { Say 'Cancelled.'; exit 0 }
  $Harness = $harnesses[$h]
}
Save-Setting lastHarness $Harness
Show-Row 'Open' @{ guard = 'Claude Code'; skip = 'Claude Code'; manual = 'Claude Code'; hermes = 'Hermes Agent'; 'hermes-yolo' = 'Hermes Agent'; opencode = 'OpenCode'; 'opencode-yolo' = 'OpenCode'; 'opencode-web' = 'OpenCode web page'; web = 'Web chat' }[$Harness] `
  @{ guard = 'Glimmer checks each command'; skip = 'never asks'; manual = 'asks you first'; hermes = 'asks when unsure'; 'hermes-yolo' = 'never asks'; opencode = 'asks you first'; 'opencode-yolo' = 'never asks' }[$Harness]
if (-not $env:GLIMMER_WORKDIR) { $WorkDir = if (Get-Setting 'workDir') { Get-Setting 'workDir' } else { Join-Path $HOME 'Documents\Claude-work' } }
$newPort = [int](Get-Setting 'port')
if ($newPort -ne $Port -and (Test-Path $RunF)) { Stop-Server }   # the running one listens on the old port
$Port = $newPort
if ($Harness -like 'hermes*') { $HermesExe = Install-Hermes }
if ($Harness -like 'opencode*') { $OpenCodeExe = Install-OpenCode }

# --- Starting the server ------------------------------------------------------------------------------------------------
function Start-Basalt([string]$json, [string]$extra, [int]$spare) {   # $false when it was short of GPU memory
  $app = (Load-Settings).app
  [IO.File]::WriteAllText($ConfigF, $json, (New-Object Text.UTF8Encoding $false))   # Basalt refuses a BOM
  $old = $env:PATH, $env:BASALT_GLIMMER_STREAM_LAYERS, $env:BASALT_GLIMMER_STREAM_SPARE
  $env:PATH = (Find-CudaBin) + ';' + $env:PATH
  $env:BASALT_GLIMMER_STREAM_LAYERS = "$(Get-Setting 'streamLayers')"   # empty = as few as possible
  $env:BASALT_GLIMMER_STREAM_SPARE = "$spare"
  try {
    $proc = Start-Process -FilePath (Join-Path $app 'bin\basalt.exe') -ArgumentList "serve --config `"$ConfigF`" --api-key-file `"$KeyFile`" $extra".Trim() `
              -WorkingDirectory $app -WindowStyle Hidden -RedirectStandardOutput $LogF -RedirectStandardError $ErrF -PassThru
  } finally { $env:PATH = $old[0]; $env:BASALT_GLIMMER_STREAM_LAYERS = $old[1]; $env:BASALT_GLIMMER_STREAM_SPARE = $old[2] }
  @{ pid = $proc.Id; model = $Pack; args = $srv; app = $app } | ConvertTo-Json | Set-Content -Encoding utf8 $RunF
  $t0 = Get-Date
  while ($true) {
    if ($Fancy) { Show-Loading ([int]((Get-Date) - $t0).TotalSeconds) }
    Start-Sleep 1
    $secs = [int]((Get-Date) - $t0).TotalSeconds
    if ($proc.HasExited) {
      Write-Host ''
      if ((Get-Content $LogF, $ErrF -Raw -ErrorAction SilentlyContinue) -match 'did not load: .*(MiB available|out of memory|cannot allocate)') { Remove-Item $RunF -Force; return $false }
      Say 'Basalt stopped while loading. Last lines of its log:' 'Red'
      Get-Content $LogF, $ErrF -Tail 20 -ErrorAction SilentlyContinue | ForEach-Object { Say "  $_" }
      Remove-Item $RunF -Force -ErrorAction SilentlyContinue
      Fail "Full logs: $LogF and $ErrF"
    }
    if (Test-Server) { Complete-Loading $secs; return $true }
    Show-Loading $secs
    if ($secs -gt 900) { Fail "The model did not finish loading in 15 minutes. Logs: $LogF and $ErrF" }
  }
}

# --- Pick a model from the LM Studio folder ---------------------------------------------------------------------------
$packs = @(Find-Packs)
if (-not $packs) { Fail "No Muse Glimmer 1.5 30B .basalt files in your models folder ($(Get-LMStudioFolder)). Run this script with -Setup to download one." }
$s = Load-Settings
$labels = @(); $notes = @(); $def = 0
for ($i = 0; $i -lt $packs.Count; $i++) {
  $p = $packs[$i]
  $label = $p.BaseName; $note = "{0:N1} GB" -f ($p.Length / 1e9)
  if ($s.lastModel -eq $p.FullName) { $note += "  last used" }
  if ($(if ((Get-Setting 'defModel') -eq 'last') { $s.lastModel } else { Get-Setting 'defModel' }) -eq $p.FullName) { $def = $i }
  $labels += $label; $notes += $note
}
$pick = if ($packs.Count -eq 1) { 0 } elseif (-not (Get-Setting 'askModel')) { $def } else { Select-Menu 'Which model?' $labels $def -Notes $notes }   # only one: nothing to ask
if ($pick -lt 0) { Say 'Cancelled.'; exit 0 }
$Pack = $packs[$pick].FullName
Save-Setting lastModel $Pack
Show-Row 'Model' ([IO.Path]::GetFileNameWithoutExtension($Pack)) ('{0:N1} GB' -f ((Get-Item -LiteralPath $Pack).Length / 1e9))

# Hermes refuses to run with less than 64K, and Claude Code's own instructions and tools take a large part of 32K
$ctxChoices = @(32768, 49152, 65536, 131072 | Where-Object { $_ -ge 65536 -or $Harness -match '^(web|opencode)' -or ($_ -eq 49152 -and $Harness -notlike 'hermes*') })
$want = Get-Setting 'defContext'; if ($want -eq 'last') { $want = if ($s.lastContext) { $s.lastContext } else { 65536 } }
$ctxDef = [Array]::IndexOf($ctxChoices, [int]$want); if ($ctxDef -lt 0) { $ctxDef = [Array]::IndexOf($ctxChoices, 65536) }
$c = $ctxDef
if (Get-Setting 'askContext') {
  $ctxLabels = @{ 32768 = 'short chats'; 49152 = 'medium chats'; 65536 = 'recommended'; 131072 = 'long sessions, uses more RAM' }
  $c = Select-Menu 'How much context?' @($ctxChoices | ForEach-Object { "$($_ / 1024)K" }) $ctxDef -Notes @($ctxChoices | ForEach-Object { $ctxLabels[$_] })
}
if ($c -lt 0) { Say 'Cancelled.'; exit 0 }
$Ctx = $ctxChoices[$c]
Save-Setting lastContext $Ctx
Show-Row 'Context' $(if ($Ctx -ge 1MB) { "$($Ctx / 1MB)M" } else { "$($Ctx / 1024)K" })

# --- Start Basalt (or reuse it if it already runs with these settings) --------------------------------------------
$s = Load-Settings
$Key = Get-ApiKey
$MaxOut = if (Get-Setting 'maxOutput') { [Math]::Min([int](Get-Setting 'maxOutput'), $Ctx) } else { [int]($Ctx / 4) }
$entry = [ordered]@{ model = $Pack; alias = $Alias; gpu = 0; 'max-context' = $Ctx; kv = (Get-Setting 'kv'); 'kv-resident' = "$(Get-Setting 'kvPlace')"
  spec = [int](Get-Setting 'spec'); 'vram-reserve-mib' = [int](Get-Setting 'vramReserve') }
if ([int](Get-Setting 'chatCache')) { $entry['conversation-cache-mib'] = [int](Get-Setting 'chatCache') }
if (Get-Setting 'vision') { $entry['vision'] = 'dynamic' }   # borrows GPU memory only while it reads an image
if (Get-Setting 'idleMinutes') { $entry['idle-unload'] = 60 * [int](Get-Setting 'idleMinutes') }
foreach ($m in @(@('thinking', 'reasoning-effort'), @('temperature', 'temperature'), @('topP', 'top-p'), @('topK', 'top-k'), @('minP', 'min-p'))) {
  $v = Get-Setting $m[0]; if ($null -ne $v) { $entry[$m[1]] = $v }   # used by requests that don't set their own
}
$server = [ordered]@{ port = $Port; host = $(if ($s.network) { '0.0.0.0' } else { '127.0.0.1' }) }
if ($s.network) { $server['allowed-host'] = @('*') }   # other devices reach it by IP address, not by name
$cfgJson = [ordered]@{ version = 2; models = @($entry); server = $server } | ConvertTo-Json -Depth 6
$extra = [string](Get-Setting 'serverArgs')
$srv = "$cfgJson $extra layers=$(Get-Setting 'streamLayers')"   # what was asked for: a running server with the same is reused

$running = if (Test-Path $RunF) { Get-Content $RunF -Raw | ConvertFrom-Json } else { $null }
$reuse = $running -and $running.args -eq $srv -and $running.app -eq $s.app -and (Get-Process -Id $running.pid -ErrorAction SilentlyContinue) -and (Test-Server)

if ($env:GLIMMER_TEST_ARGS_ONLY) { Say "TEST: $srv"; exit 0 }
if ($reuse) {
  if ($Fancy) { Show-Row 'Ready' 'it was already running' } else { Say ''; Say "Already serving $([IO.Path]::GetFileName($Pack)); using it." 'Green' }
} else {
  if ($running) { Say ''; Say 'Restarting the server with the new settings...'; Stop-Server; Start-Sleep 2 }
  if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) {
    Fail "Port $Port is already used by another program. Pick another one in Settings > Runner > Port."
  }
  Stop-OtherEngines
  if (-not $Fancy) { Say ''; Say "Loading $([IO.Path]::GetFileName($Pack)) with $($Ctx / 1024)K context..." 'Cyan' }
  # Another program can take GPU memory just while the model loads: then try again with more room
  $ok = $false
  foreach ($spare in 0, 60, 130, 250, 600) {
    if ($spare) { Say '  Just short of GPU memory. Trying again with more of the model in RAM...' 'Yellow'; Start-Sleep 1 }
    $ok = Start-Basalt $cfgJson $extra $spare
    if ($ok) { break }
  }
  if (-not $ok) { Fail "Not enough GPU memory. Close games and other AI programs, or pick a smaller context. If you set Settings > Basalt > Model layers in RAM, raise it or put it back on automatic (-). Log: $LogF" }
}

# --- Web chat --------------------------------------------------------------------------------------------------------
if ($Harness -eq 'web') {
  $url = "http://127.0.0.1:$Port/"
  try { Set-Clipboard -Value $Key; $copied = $true } catch { $copied = $false }
  if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would open $url on $Pack (ctx $Ctx)" } else { Start-Process $url }
  Show-Panel 'The chat is open in your browser' @(@('Address', $url), @('API key', $(if ($copied) { 'on your clipboard: paste it (Ctrl+V) when the page asks for it' } else { "in $KeyFile" }))) 'Paste the key into the page, not here. You can close this window: the model keeps running.'
  # Wait for one deliberate key, so a stray Enter (or a key pasted here instead of into the page) can't stop the server
  Say ''
  Show-Keys @(, @('S', 'stop the model and free the GPU'))
  while ($true) {
    if ($script:TestQueue.Count) { $k = [string]$script:TestQueue.Dequeue() }
    elseif ($env:GLIMMER_TEST_INPUT -or [Console]::IsInputRedirected) { exit 0 }   # test keys used up, or no keyboard
    else { $k = [string][Console]::ReadKey($true).KeyChar }
    if ($k -match '^[sS]$') { Show-Cursor $true; Stop-Server; break }
  }
  exit 0
}

# --- Hermes Agent on Muse Glimmer --------------------------------------------------------------------------------------------
if ($Harness -like 'hermes*') {
  $inConfig = Set-HermesModel $HermesExe $Ctx
  $env:MUSE_GLIMMER_RUNNER_API_KEY = $Key   # read by Hermes through model.key_env; only lives as long as this window
  $hargs = @('chat', '--in', $WorkDir)
  if (-not $inConfig) {   # Hermes is set up for another provider: use Muse Glimmer for this launch only
    $hargs += @('--provider', 'custom', '--base-url', "http://127.0.0.1:$Port/v1", '--api-key', $Key, '-m', $Alias)
  }
  if ($Harness -eq 'hermes-yolo') { $hargs += '--yolo' }
  $hargs += Split-Options (Get-Setting 'hermesArgs')
  if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would start hermes $((@($hargs) -replace [regex]::Escape($Key), '<key>') -join ' ') on $Pack (ctx $Ctx)"; exit 0 }
  New-Item -ItemType Directory -Force $WorkDir | Out-Null
  Set-Location $WorkDir
  Say ''; Say "Starting Hermes Agent in $WorkDir" 'Cyan'
  if ($Harness -eq 'hermes-yolo') { Say 'Approval prompts are OFF (--yolo): Hermes runs commands without asking.' 'Yellow' }
  else { Say 'Hermes asks Glimmer how risky each command is: low-risk ones run, dangerous ones are refused, unclear ones ask you.' 'Green' }
  Say ''
  & $HermesExe @hargs @ClaudeArgs
  Complete-Harness 'Hermes'
  exit 0
}

# --- OpenCode as a web page --------------------------------------------------------------------------------------------------
if ($Harness -eq 'opencode-web') {
  New-Item -ItemType Directory -Force $WorkDir | Out-Null
  $webAsk = (Get-Setting 'webAsk') -and -not $SkipPermissions
  Set-OpenCodeConfig $OpenCodeExe $Ctx $webAsk ([IO.Path]::GetFileNameWithoutExtension($Pack)) (Get-Setting 'webLocalOnly')
  if ($script:OpenCodeV1) { Fail 'The web page needs OpenCode 2. Update it with:  npm install -g @opencode/cli@latest' }
  $webPort = [int](Get-Setting 'webPort'); $local = "http://127.0.0.1:$webPort"
  if (Get-NetTCPConnection -State Listen -LocalPort $webPort -ErrorAction SilentlyContinue | Where-Object { $_.LocalAddress -in '127.0.0.1', '0.0.0.0', '::' }) {
    Fail "Port $webPort is already in use. Is another OpenCode web page window open? Close it, or pick another port in Settings > OpenCode web page."
  }
  if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would start the OpenCode web page on $local in $WorkDir on $Pack (ctx $Ctx, ask $webAsk)"; exit 0 }
  $env:MUSE_GLIMMER_RUNNER_API_KEY = $Key                      # read by OpenCode through {env:...}
  $env:OPENCODE_PASSWORD = Get-WebPassword   # both only live as long as this window
  $webLog = Join-Path $Root 'opencode-web.log'
  if (-not $Fancy) { Say ''; Say "Starting the OpenCode web page in $WorkDir..." 'Cyan' }
  $webProc = $null; $share = $null
  try {
    # -NoNewWindow: closing this window ends the page too, so it never stays open unnoticed
    $webProc = Start-Process -FilePath $OpenCodeExe -ArgumentList "serve --hostname 127.0.0.1 --port $webPort" -WorkingDirectory $WorkDir -NoNewWindow -PassThru `
                 -RedirectStandardOutput $webLog -RedirectStandardError "$webLog.err"
    $up = $false
    foreach ($i in 1..60) { if ((Get-HttpCode "$local/api/info") -eq 401) { $up = $true; break }; if ($webProc.HasExited) { break }; Start-Sleep -Milliseconds 500 }
    if (-not $up) { Get-Content $webLog, "$webLog.err" -Tail 10 -ErrorAction SilentlyContinue | ForEach-Object { Say "  $_" }; Fail 'The OpenCode web page did not start (see above).' }
    if (Get-Setting 'webTailscale') { $share = Start-TailscaleShare $webPort }

    # a link that signs a browser in: it works once, for five minutes (without it the page only says it finds no server)
    $newLink = {
      param($base)
      $basic = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("opencode:$($env:OPENCODE_PASSWORD)"))
      $pair = try { Invoke-RestMethod "$local/api/pair" -Method Post -ContentType 'application/json' -Headers @{ Authorization = $basic } -Body '{}' -TimeoutSec 15 } catch { $null }
      if ($pair.code) { "$base/auth/connect/$($pair.code)" }
    }
    $link = & $newLink $local
    if (-not $link) { Fail "OpenCode gave no sign-in link. Log: $webLog" }
    if (-not $env:GLIMMER_TEST_NO_BROWSER) { Start-Process $link }

    $rows = @(, @('This PC', $local))
    if ($share) { $rows += , @('Other computers', 'run opencode-remote.sh there; it asks for the password once'); $rows += , @('Phone or tablet', 'press L here for a sign-in link') }
    $rows += , @('Password', 'in Settings, under OpenCode web page')
    $rows += , @('Works in', $WorkDir)
    Show-Panel 'OpenCode is open in your browser' $rows 'Keep this window open and the PC awake: closing it stops the page.'
    if ($webAsk) { Say 'OpenCode asks on the page before it runs a command or changes a file.' }
    else { Say 'Approval prompts are OFF: OpenCode runs commands and edits files on this PC without asking.' 'Yellow' }
    Say ''
    Show-Keys @(@('L', 'sign-in link'), @('S', 'stop'))
    while ($true) {
      if ($webProc.HasExited) { Say 'The OpenCode web page stopped by itself. Its last lines:' 'Red'; Get-Content $webLog, "$webLog.err" -Tail 10 -ErrorAction SilentlyContinue | ForEach-Object { Say "  $_" }; break }
      if ($share -and $share.Proc.HasExited) { Say 'Tailscale stopped passing the page on; it still works on this PC. Start this again to share it.' 'Yellow'; $share = $null }
      $k = ''
      if ($script:TestQueue.Count) { $k = [string]$script:TestQueue.Dequeue() }
      elseif ($env:GLIMMER_TEST_INPUT -or [Console]::IsInputRedirected) { if (Test-Path (Join-Path $Root 'stop-web')) { Remove-Item (Join-Path $Root 'stop-web'); $k = 's' } }   # tests stop it with a file
      elseif ([Console]::KeyAvailable) { $k = [string][Console]::ReadKey($true).KeyChar }
      if ($k -eq 's') { break }
      if ($k -eq 'l') {
        $link = & $newLink $(if ($share) { "http://$($share.Ip):$webPort" } else { $local })
        Say 'Sign-in link for one device, for the next five minutes:' 'Cyan'
        Say "  $link"
      }
      Start-Sleep -Milliseconds 300
    }
  } finally {
    foreach ($p in @($webProc, $(if ($share) { $share.Proc }))) { if ($p -and -not $p.HasExited) { try { & taskkill.exe /PID $p.Id /T /F 2>&1 | Out-Null } catch {} } }
  }
  Complete-Harness 'The web page'
  exit 0
}

# --- OpenCode on Muse Glimmer ------------------------------------------------------------------------------------------------
if ($Harness -like 'opencode*') {
  New-Item -ItemType Directory -Force $WorkDir | Out-Null
  Set-OpenCodeConfig $OpenCodeExe $Ctx ($Harness -eq 'opencode') ([IO.Path]::GetFileNameWithoutExtension($Pack))
  $env:MUSE_GLIMMER_RUNNER_API_KEY = $Key   # read by OpenCode through {env:...}; only lives as long as this window
  # OpenCode 2: --standalone runs its own server from this window, so it sees the key (a background service started
  # earlier would not); --auto approves everything that is not explicitly denied
  $flags = @()
  if (-not $script:OpenCodeV1) {
    $flags += '--standalone'
    if ($Harness -eq 'opencode-yolo' -and ($ClaudeArgs.Count -eq 0 -or "$($ClaudeArgs[0])" -match '^(-|run$)')) { $flags += '--auto' }
  }
  $flags += Split-Options (Get-Setting 'opencodeArgs')
  $ocArgs = if ($ClaudeArgs.Count -and "$($ClaudeArgs[0])" -notmatch '^-') { @($ClaudeArgs[0]) + $flags + @($ClaudeArgs | Select-Object -Skip 1) } else { $flags + $ClaudeArgs }
  if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would start opencode $($ocArgs -join ' ') in $WorkDir on $Pack (ctx $Ctx)"; exit 0 }
  Set-Location $WorkDir
  Say ''; Say "Starting OpenCode in $WorkDir" 'Cyan'
  if ($Harness -eq 'opencode-yolo') { Say 'Approval prompts are OFF: OpenCode runs commands and edits files without asking.' 'Yellow' }
  else { Say 'OpenCode asks you before it runs a command or changes a file.' 'Green' }
  Say ''
  & $OpenCodeExe @ocArgs
  Complete-Harness 'OpenCode'
  exit 0
}

# --- Claude Code on Muse Glimmer ---------------------------------------------------------------------------------------------
# Drop variables that would send this Claude Code to Anthropic or to the desktop app instead of Muse Glimmer.
$drop = @(Get-ChildItem Env: | Where-Object { $_.Name -match '^(ANTHROPIC_|CLAUDE_CODE_|CLAUDECODE)' } | ForEach-Object Name)
foreach ($n in $drop) { Remove-Item "Env:$n" -ErrorAction SilentlyContinue }
$env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude-muse-glimmer'     # its own settings, so your normal Claude Code is untouched
$env:ANTHROPIC_BASE_URL = "http://127.0.0.1:$Port"
$env:ANTHROPIC_AUTH_TOKEN = $Key
foreach ($v in 'ANTHROPIC_MODEL', 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_SONNET_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CODE_SUBAGENT_MODEL') {
  Set-Item "Env:$v" $Alias
}
$env:CLAUDE_CODE_MAX_CONTEXT_TOKENS = [string][int]($Ctx * 0.92)
$env:CLAUDE_CODE_MAX_OUTPUT_TOKENS = [string]$MaxOut
$env:GLIMMER_PORT = [string]$Port   # for the Glimmer check
$ClaudeArgs = @(Split-Options (Get-Setting 'claudeArgs')) + $ClaudeArgs
# Claude Code asks for a thinking level itself (high), so the setting has to go through it
$think = Get-Setting 'thinking'
if ($think) { $env:CLAUDE_CODE_EFFORT_LEVEL = $think }
$env:CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
$env:API_TIMEOUT_MS = '900000'

if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would start claude $($ClaudeArgs -join ' ') in $WorkDir on $Pack (ctx $Ctx)"; exit 0 }

New-Item -ItemType Directory -Force $WorkDir | Out-Null
Set-Location $WorkDir
Say ''; Say "Starting Claude Code in $WorkDir" 'Cyan'
if ($Harness -eq 'guard') {
  Write-Guard; $env:GLIMMER_WORKDIR = $WorkDir; $env:GLIMMER_CHECK = 'model'
  Say "Glimmer checks every command and every file change outside this folder. Its decisions are logged in $GuardLog" 'Green'
  Say ''
  & claude --settings $GuardSettingsF @ClaudeArgs
} elseif ($Harness -eq 'skip') {
  Write-Guard; $env:GLIMMER_WORKDIR = $WorkDir; $env:GLIMMER_CHECK = Get-Setting 'skipCheck'
  Say 'Permission prompts are OFF (--dangerously-skip-permissions): Claude Code runs everything without asking.' 'Yellow'
  Say "$(if ($env:GLIMMER_CHECK -eq 'model') { 'Glimmer still checks commands and blocks the ones it judges harmful' } else { 'Only a short list of fixed rules still blocks commands' }). Log: $GuardLog" 'Yellow'
  Say ''
  & claude --dangerously-skip-permissions --settings $GuardSettingsF @ClaudeArgs
} else {
  Say ''
  & claude @ClaudeArgs
}

Complete-Harness 'Claude Code'
