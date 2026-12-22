# muse-glimmer-run.ps1 - set up llama.cpp on this PC, pick a Muse Glimmer 1.5 30B Uncensored model from the LM Studio
# folder, serve it, and open Claude Code, Hermes Agent, OpenCode or a web chat on it.
#
# You need: an NVIDIA card with 8 GB or more (RTX 20 series or newer, driver 580 or newer) and about 10 GB of free disk.
# Setup installs everything else, asking first: llama.cpp (its official Windows CUDA build), the Visual C++ runtime (if
# missing), Claude Code (if missing) and the model.
#
# First run, from the folder you saved this file in (right-click the folder background > Open in Terminal):
#   Unblock-File .\muse-glimmer-run.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\muse-glimmer-run.ps1
# Setup then makes desktop shortcuts; use those afterwards: "Muse Glimmer" (asks which harness), "Claude Code + Muse Glimmer",
# "Hermes + Muse Glimmer", "OpenCode + Muse Glimmer", "Muse Glimmer Chat" (web chat) and "Muse Glimmer Settings".
#
#   muse-glimmer-run.ps1             first run: setup; later runs: skip setup and launch
#   muse-glimmer-run.ps1 -Setup      run the setup again (new API key, network access, download another model)
#   muse-glimmer-run.ps1 -Settings   change the defaults: context, thinking, temperature, harness, port, and so on
#   muse-glimmer-run.ps1 -Update     install the newest llama.cpp release
#   muse-glimmer-run.ps1 -Stop       stop the server (frees the GPU)
#   muse-glimmer-run.ps1 -Status     show what is installed and running
#   muse-glimmer-run.ps1 -Web        open the web chat
#   muse-glimmer-run.ps1 -Claude     Claude Code, with Muse Glimmer checking each command
#   muse-glimmer-run.ps1 -Manual     Claude Code that asks you before commands (no model check)
#   muse-glimmer-run.ps1 -SkipPermissions   Claude Code with --dangerously-skip-permissions (the model check stays on)
#   muse-glimmer-run.ps1 -Hermes     Hermes Agent (add -SkipPermissions for --yolo)
#   muse-glimmer-run.ps1 -OpenCode   OpenCode, asks before commands and file changes (add -SkipPermissions to never ask)
# Anything else is passed to claude (or hermes chat, or opencode), e.g.  muse-glimmer-run.ps1 --continue
# The options are read by hand, not with param(): PowerShell would take short flags meant for claude, hermes or opencode
# as its own (-p as -PipelineVariable) or as the start of one of these names (-c as -Claude, -m as -Manual).
$OwnSwitches = @('Setup', 'Web', 'Claude', 'Manual', 'SkipPermissions', 'Hermes', 'OpenCode', 'Settings', 'Update', 'Stop', 'Status')
foreach ($n in $OwnSwitches) { Set-Variable $n $false }
$ClaudeArgs = @(foreach ($a in $args) {   # everything else goes to claude (or hermes chat, or opencode)
  $own = if ("$a" -match '^-([A-Za-z]+)$') { $OwnSwitches | Where-Object { $_ -eq $Matches[1] } }
  if ($own) { Set-Variable $own $true } else { $a }
})

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

# --- Places ----------------------------------------------------------------------------------------------------------
# Everything lives in one MuseGlimmer-Runner folder; the first run asks where to make it (see Select-InstallFolder below).
$AppName = 'MuseGlimmer-Runner'
$UserDir = if ($env:GLIMMER_TEST_HOME) { $env:GLIMMER_TEST_HOME } else { $HOME }   # tests keep the pointer and shortcuts elsewhere
$Pointer = Join-Path $UserDir '.museglimmer-runner'   # one line: where the MuseGlimmer-Runner folder is
$Root    = $null
if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'settings.json'))) { $Root = $PSScriptRoot }   # the installed copy
elseif (Test-Path $Pointer) {
  $p = [string](Get-Content $Pointer -TotalCount 1)
  if ($p.Trim() -and (Test-Path (Join-Path $p.Trim() 'settings.json'))) { $Root = $p.Trim() }
}
$Alias     = 'glimmer'

$G_SEL = [string][char]0x276F; $G_UP = [string][char]0x2191; $G_DN = [string][char]0x2193; $G_DOT = [string][char]0x00B7

# The models offered for download. The percentages are AtomicChat's own: how often the file picks the same next word as
# the full-size model. The uncensoring is already inside the files, so the LoRA in that repo is not needed.
$ModelRepo = 'AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF'
$Catalog = @(
  @{ Name = '7.46 GB, for 8 GB cards (recommended there; 77% agreement)'; File = 'Muse-Glimmer-1.5-30B-Uncensored-RCO-7460M-IQ2_XXS_RXS.gguf'
     Bytes = 7459971264; Sha = '2275fae5cdac851d5c3420b20be505d5be8760ab7004cad2e08a12fdd81136d5' },
  @{ Name = '7.95 GB, for 8 GB cards: a little more exact, slower from 64K context up (81%)'; File = 'Muse-Glimmer-1.5-30B-Uncensored-GSQ-RCO-7950M-IQ2_XXS_S.gguf'
     Bytes = 7949829568; Sha = '0caea143a0a77ed5ddce4221e2de6d09802fe788ec6647052108eae297cc15e6' },
  @{ Name = '10.65 GB, for 12 GB cards (90%)'; File = 'Muse-Glimmer-1.5-30B-Uncensored-RCO-10650M-IQ3_S_RCO.gguf'
     Bytes = 10649952448; Sha = '4f6695bf45e374ca2115ba8c8c2989314474f6d72f16bd2af273a53f2ddf69f8' },
  @{ Name = '15.22 GB, for 20 GB cards and up (95%)'; File = 'Muse-Glimmer-1.5-30B-Uncensored-IQ4_XS.gguf'
     Bytes = 15218454464; Sha = 'be1dfc821e7e89b16e372dff19dd22302385d3dde77ecf9c0e4290695734f9c7' }
)
$DrafterFile = @{ Name = 'The DFlash 2 drafter'; File = 'dflash-Muse-Glimmer-1.5-30B-Q4_0.gguf'
  Bytes = 1573620736; Sha = 'ade49be1cfe1eb9c697431ebd0c86533529207ce19bebc8b98d1ecabe755611a' }
$VisionFile  = @{ Name = 'Image input'; File = 'mmproj-Muse-Glimmer-1.5-30B-Uncensored-BF16.gguf'
  Bytes = 3852786720; Sha = '96ae317bb6741636efe642451abe709c223b6d435977b0ba3134e0483ad2f057' }

# The llama.cpp release this script was tested with; -Update moves to the newest one
$LlamaTag = 'b13584'

# --- Small helpers ---------------------------------------------------------------------------------------------------
# GLIMMER_TEST_INPUT="Down|Enter|some text" feeds keys and typed lines for testing without a keyboard.
$script:TestQueue = New-Object System.Collections.Queue
if ($env:GLIMMER_TEST_INPUT) { $env:GLIMMER_TEST_INPUT.Split('|') | ForEach-Object { $script:TestQueue.Enqueue($_) } }

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }
function Fail([string]$text) {
  Say ''; Say $text 'Red'
  if (-not $script:TestQueue.Count -and -not [Console]::IsInputRedirected) { [void](Read-Host 'Press Enter to close') }
  exit 1
}

function Read-Line([string]$prompt, [switch]$Secret) {
  if ($script:TestQueue.Count) { $v = [string]$script:TestQueue.Dequeue(); Write-Host "${prompt}: (test input)"; if ($v -eq '<enter>') { return '' } return $v }
  if ($Secret) {
    $s = Read-Host -Prompt $prompt -AsSecureString
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
  }
  return Read-Host -Prompt $prompt
}

function Read-MenuKey {
  if ($script:TestQueue.Count) { return [string]$script:TestQueue.Dequeue() }
  $k = [Console]::ReadKey($true)
  switch ($k.Key) {
    'UpArrow' { return 'Up' } 'DownArrow' { return 'Down' } 'Enter' { return 'Enter' } 'Escape' { return 'Esc' }
    default   { return [string]$k.KeyChar }
  }
}

# Arrow-key selector, like Claude Code's own prompts. Returns the chosen index, or -1 on Esc.
function Select-Menu([string]$title, [string[]]$items, [int]$default = 0) {
  $n = $items.Count; $sel = [Math]::Max(0, [Math]::Min($default, $n - 1))
  Say ''; Say $title 'Yellow'; Say ''
  $interactive = $script:TestQueue.Count -or -not [Console]::IsInputRedirected
  if (-not $interactive) {   # no keyboard: type a number
    for ($i = 0; $i -lt $n; $i++) { Say ("  {0}. {1}" -f ($i + 1), $items[$i]) }
    $pick = Read-Host "Number [$($sel + 1)]"
    if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $n) { $sel = [int]$pick - 1 }
    return $sel
  }
  if ([Console]::IsOutputRedirected) {   # output captured (tests): print each state instead of redrawing in place
    while ($true) {
      for ($i = 0; $i -lt $n; $i++) { Say ("{0} {1}. {2}" -f $(if ($i -eq $sel) { $G_SEL } else { ' ' }), ($i + 1), $items[$i]) }
      $key = Read-MenuKey
      switch -Regex ($key) {
        '^(Up|k)$'   { $sel = ($sel - 1 + $n) % $n }
        '^(Down|j)$' { $sel = ($sel + 1) % $n }
        '^[1-9]$'    { if ([int]$key -le $n) { $sel = [int]$key - 1 } }
        '^Enter$'    { return $sel }
        '^Esc$'      { return -1 }
      }
      Say '--'
    }
  }
  $width = [Math]::Max(20, [Console]::WindowWidth - 1)
  for ($i = 0; $i -le $n; $i++) { Write-Host '' }       # make room first, so scrolling can't move the menu
  $top = [Console]::CursorTop - ($n + 1)
  $draw = {
    for ($i = 0; $i -lt $n; $i++) {
      [Console]::SetCursorPosition(0, $top + $i)
      if ($i -eq $sel) { Write-Host ("$G_SEL {0}. {1}" -f ($i + 1), $items[$i]).PadRight($width).Substring(0, $width) -ForegroundColor Cyan -NoNewline }
      else             { Write-Host ("  {0}. {1}" -f ($i + 1), $items[$i]).PadRight($width).Substring(0, $width) -NoNewline }
    }
    [Console]::SetCursorPosition(0, $top + $n)
    Write-Host ("$G_UP/$G_DN to move $G_DOT enter to confirm $G_DOT esc to cancel").PadRight($width).Substring(0, $width) -ForegroundColor DarkGray -NoNewline
  }
  try { [Console]::CursorVisible = $false } catch {}
  try {
    while ($true) {
      & $draw
      $key = Read-MenuKey
      switch -Regex ($key) {
        '^(Up|k)$'   { $sel = ($sel - 1 + $n) % $n; continue }
        '^(Down|j)$' { $sel = ($sel + 1) % $n; continue }
        '^[1-9]$'    { if ([int]$key -le $n) { $sel = [int]$key - 1 }; continue }
        '^Enter$'    { [Console]::SetCursorPosition(0, $top + $n + 1); return $sel }
        '^Esc$'      { [Console]::SetCursorPosition(0, $top + $n + 1); return -1 }
      }
    }
  } finally { try { [Console]::CursorVisible = $true } catch {} }
}

function Load-Settings {
  if (Test-Path $SettingsF) { try { return Get-Content $SettingsF -Raw | ConvertFrom-Json } catch {} }
  return [pscustomobject]@{}
}
function Save-Setting([string]$name, $value) {
  $s = Load-Settings
  $s | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
  New-Item -ItemType Directory -Force $Root | Out-Null
  $s | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 $SettingsF
}

# First run: where to make the MuseGlimmer-Runner folder (llama.cpp, about 1 GB; models stay in LM Studio's models folder)
function Select-InstallFolder {
  $docs = [Environment]::GetFolderPath('MyDocuments')
  $choices = @([IO.Path]::Combine($HOME, $AppName), [IO.Path]::Combine($docs, $AppName))
  $docsNote = if ($docs -match 'OneDrive') { '  (synced by OneDrive: uploads ~1 GB)' } else { '' }
  $i = Select-Menu "Where should the $AppName folder go? (about 1 GB; the model itself goes in LM Studio's models folder)" @(
    "$($choices[0])  (recommended)", "$($choices[1])$docsNote", 'Somewhere else (pick a folder)...')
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
  if ([IO.Path]::GetFileName($parent.TrimEnd('\')) -eq $AppName) { return $parent.TrimEnd('\') }   # picked an existing MuseGlimmer-Runner folder
  return [IO.Path]::Combine($parent, $AppName)
}

if (-not $Root) {
  if ($Stop -or $Status) { Say "$AppName is not set up yet. Run this script without options to set it up."; exit 0 }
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

# --- Settings: the defaults you can change with -Settings (or "Settings" in the harness menu) -------------------------
# Each is stored in settings.json only once you change it. $null as a default means "leave it to the model".
$SettingGroups = [ordered]@{ ai = 'AI model'; harness = 'Harness'; runner = 'Runner' }
$SettingDefs = @(
  @{ Group = 'ai'; Key = 'defModel'; Label = 'Model'; Type = 'model'; Default = 'last' }
  @{ Group = 'ai'; Key = 'askModel'; Label = 'Ask which model at start'; Type = 'yesno'; Default = $true; Help = 'Only asked when you have more than one.' }
  @{ Group = 'ai'; Key = 'defContext'; Label = 'Context size'; Type = 'choice'; Default = 'last'
     Values = @('last', 32768, 65536, 131072, 262144); Names = @('same as last time', '32K (web chat and OpenCode only)', '64K', '128K', '256K')
     Help = 'More context takes GPU memory. When the model no longer fits on the GPU, replies get slower.' }
  @{ Group = 'ai'; Key = 'askContext'; Label = 'Ask how much context at start'; Type = 'yesno'; Default = $true }
  @{ Group = 'ai'; Key = 'thinking'; Label = 'Thinking effort'; Type = 'choice'; Default = $null
     Values = @($null, 'off', 'low', 'medium', 'high', 'xhigh'); Names = @('model default', 'off (fastest)', 'low', 'medium', 'high', 'xhigh')
     Help = 'For Claude Code, OpenCode and the web chat. Hermes has its own setting (agent.reasoning_effort in its config).' }
  @{ Group = 'ai'; Key = 'temperature'; Label = 'Temperature'; Type = 'number'; Default = 0.4; Min = 0; Max = 2
     Help = '0 = always the likeliest word, higher = more varied. Meta suggests 1, but these small files wrote much better code at 0.4.' }
  @{ Group = 'ai'; Key = 'topP'; Label = 'Top P'; Type = 'number'; Default = $null; Min = 0.01; Max = 1; Help = '1 = off. The model file says 0.95.' }
  @{ Group = 'ai'; Key = 'topK'; Label = 'Top K'; Type = 'number'; Default = $null; Min = 0; Max = 1000; Whole = $true; Help = '0 = off. The model file says 64.' }
  @{ Group = 'ai'; Key = 'minP'; Label = 'Min P'; Type = 'number'; Default = $null; Min = 0; Max = 1; Help = '0 = off.' }
  @{ Group = 'ai'; Key = 'repeatPenalty'; Label = 'Repetition penalty'; Type = 'number'; Default = $null; Min = 0.5; Max = 2; Help = '1 = off.' }
  @{ Group = 'ai'; Key = 'maxOutput'; Label = 'Longest reply (tokens)'; Type = 'number'; Default = $null; Min = 256; Max = 262144; Whole = $true
     Blank = 'a quarter of the context'; Help = 'For Claude Code and OpenCode. Hermes has its own setting.' }
  @{ Group = 'ai'; Key = 'vision'; Label = 'Image input'; Type = 'yesno'; Default = $false; Help = 'Needs a 3.9 GB download (offered at the next launch) and about 4 GB of RAM.' }
  @{ Group = 'ai'; Key = 'drafter'; Label = 'DFlash 2 drafter'; Type = 'yesno'; Default = $false
     Help = 'For cards with room to spare. On an 8 GB card it pushes layers off the GPU and made replies SLOWER.' }
  @{ Group = 'ai'; Key = 'kv'; Label = 'Context memory format'; Type = 'choice'; Default = 'auto'
     Values = @('auto', 'q4_0', 'q8_0', 'f16'); Names = @('best that fits on the GPU', 'q4_0 (smallest)', 'q8_0', 'f16 (most exact, most memory)') }

  @{ Group = 'harness'; Key = 'defHarness'; Label = 'Harness'; Type = 'choice'; Default = 'last'
     Values = @('last', 'guard', 'skip', 'manual', 'hermes', 'hermes-yolo', 'opencode', 'opencode-yolo', 'web')
     Names = @('same as last time', 'Claude Code, Glimmer checks commands', 'Claude Code, never asks', 'Claude Code, asks you', 'Hermes Agent', 'Hermes Agent, --yolo', 'OpenCode, asks you', 'OpenCode, never asks', 'web chat') }
  @{ Group = 'harness'; Key = 'askHarness'; Label = 'Ask which harness at start'; Type = 'yesno'; Default = $true; Help = 'The "Muse Glimmer" shortcut only; the others always open their own harness.' }
  @{ Group = 'harness'; Key = 'workDir'; Label = 'Work folder'; Type = 'folder'; Default = $null; Blank = 'Documents\Claude-work' }
  @{ Group = 'harness'; Key = 'claudeArgs'; Label = 'Extra Claude Code options'; Type = 'text'; Default = $null; Blank = 'none'; Help = 'Added to every launch, for example: --verbose' }
  @{ Group = 'harness'; Key = 'hermesArgs'; Label = 'Extra Hermes options'; Type = 'text'; Default = $null; Blank = 'none'; Help = 'Added to every "hermes chat".' }
  @{ Group = 'harness'; Key = 'opencodeArgs'; Label = 'Extra OpenCode options'; Type = 'text'; Default = $null; Blank = 'none' }
  @{ Group = 'harness'; Key = 'afterClose'; Label = 'When the harness closes'; Type = 'choice'; Default = 'ask'
     Values = @('ask', 'stop', 'keep'); Names = @('ask me', 'stop the server (frees the GPU)', 'keep the server running') }

  @{ Group = 'runner'; Key = 'port'; Label = 'Port'; Type = 'number'; Default = 8090; Min = 1024; Max = 65535; Whole = $true }
  @{ Group = 'runner'; Key = 'network'; Label = 'Let other devices use it'; Type = 'yesno'; Default = $false; Help = 'They need the API key, and Windows Firewall must allow the port.' }
  @{ Group = 'runner'; Key = 'gpuLayers'; Label = 'Layers on the GPU'; Type = 'number'; Default = $null; Min = 0; Max = 99; Whole = $true
     Blank = 'automatic'; Help = 'The model has 52 layers plus the output layer; 99 = all of them. Lower it if other programs need the GPU.' }
  @{ Group = 'runner'; Key = 'speedTest'; Label = 'Quick speed check after loading'; Type = 'yesno'; Default = $true; Help = 'Takes a few seconds and warns you when something else is slowing the GPU down.' }
  @{ Group = 'runner'; Key = 'idleMinutes'; Label = 'Unload when idle (minutes)'; Type = 'number'; Default = $null; Min = 1; Max = 1440; Whole = $true
     Blank = 'never'; Help = 'Frees the GPU after this long without requests; the next one loads the model again.' }
  @{ Group = 'runner'; Key = 'modelsDir'; Label = 'Models folder'; Type = 'folder'; Default = $null; Blank = "LM Studio's" }
  @{ Group = 'runner'; Key = 'serverArgs'; Label = 'Extra llama-server options'; Type = 'text'; Default = $null; Blank = 'none'
     Help = 'For example: --threads 6. A wrong one stops the server from starting.' }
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
  if ($def.Help) { Say ''; Say "  $($def.Help)" 'DarkGray' }
  $now = Get-Setting $def.Key
  if ($def.Type -in 'yesno', 'choice', 'model') {
    if ($def.Type -eq 'yesno') { $values = @($true, $false); $names = @('Yes', 'No') }
    elseif ($def.Type -eq 'choice') { $values = $def.Values; $names = $def.Names }
    else { $found = @(Find-Packs); $values = @('last') + @($found | ForEach-Object { $_.FullName }); $names = @('same as last time') + @($found | ForEach-Object { $_.BaseName }) }
    $at = 0; for ($i = 0; $i -lt $values.Count; $i++) { if ("$($values[$i])" -eq "$now") { $at = $i } }
    $i = Select-Menu $def.Label $names $at
    if ($i -ge 0) { Save-Setting $def.Key $values[$i] }
    return
  }
  $blank = if ($def.Blank) { $def.Blank } elseif ($null -ne $def.Default) { $def.Default } else { 'model default' }
  while ($true) {
    $in = "$(Read-Line "$($def.Label), now $(Format-Setting $def). New value (Enter = no change, - = $blank)")".Trim()
    if (-not $in) { return }
    if ($in -eq '-') { Save-Setting $def.Key $null; return }
    if ($def.Type -eq 'number') {
      $n = 0.0
      $ok = [double]::TryParse($in.Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)
      if (-not $ok -or $n -lt $def.Min -or $n -gt $def.Max -or ($def.Whole -and $n -ne [Math]::Floor($n))) {
        Say "  Type a $(if ($def.Whole) { 'whole ' })number from $($def.Min) to $($def.Max)." 'Yellow'; continue
      }
      Save-Setting $def.Key $(if ($def.Whole) { [int]$n } else { $n }); return
    }
    if ($def.Type -eq 'folder') {
      $in = [Environment]::ExpandEnvironmentVariables($in.Trim('"'))
      if (-not [IO.Path]::IsPathRooted($in) -or -not (Test-Path ([IO.Path]::GetPathRoot($in)))) { Say '  Type a full folder path, for example D:\Work.' 'Yellow'; continue }
    }
    Save-Setting $def.Key $in; return
  }
}

function Edit-Settings {
  $at = 0
  while ($true) {
    $keys = @($SettingGroups.Keys)
    $i = Select-Menu 'Settings: what do you want to change?' (@($SettingGroups.Values) + @('Put everything back to the defaults', 'Done')) $at
    if ($i -lt 0 -or $i -eq $keys.Count + 1) { return }
    if ($i -eq $keys.Count) {
      if ((Select-Menu 'Put all settings back to the defaults? (your API key and models stay)' @('No', 'Yes, reset them')) -eq 1) {
        foreach ($d in $SettingDefs) { if ($null -ne (Load-Settings).($d.Key)) { Save-Setting $d.Key $(if ($d.Key -eq 'network') { $false } else { $null }) } }
        Say '  Done: everything is back to the defaults.' 'Green'
      }
      continue
    }
    $at = $i; $row = 0
    $defs = @($SettingDefs | Where-Object { $_.Group -eq $keys[$i] })
    while ($true) {
      $r = Select-Menu "$($SettingGroups[$keys[$i]]) settings (Enter to change one)" (@($defs | ForEach-Object { '{0,-31} {1}' -f $_.Label, (Format-Setting $_) }) + 'Back') $row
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

function Invoke-Winget([string]$id, [string]$what, [string]$manual, [string[]]$extra = @()) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Fail "Can't install $what automatically (winget is missing). $manual Then run this script again." }
  Say "Installing $what..." 'Cyan'
  & winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements @extra
  # winget returns non-zero for "already installed"; the caller checks for the result itself
}

function Install-VCRedist {   # llama.cpp needs the Microsoft Visual C++ runtime (most PCs have it)
  if (Test-Path (Join-Path $env:SystemRoot 'System32\msvcp140.dll')) { return }
  $manual = 'Install the "Visual C++ Redistributable x64" from aka.ms/vs/17/release/vc_redist.x64.exe.'
  Confirm-Install 'the Microsoft Visual C++ runtime (Windows may ask for permission)' $manual
  Invoke-Winget 'Microsoft.VCRedist.2015+.x64' 'the Visual C++ runtime' $manual
  if (-not (Test-Path (Join-Path $env:SystemRoot 'System32\msvcp140.dll'))) { Fail "The Visual C++ runtime did not install. $manual" }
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
$OpenCodeMark = '// Written by muse-glimmer-run.ps1 for OpenCode on Muse Glimmer'
function Set-OpenCodeConfig([string]$opencode, [int]$ctx, [bool]$ask, [string]$name) {
  $ver = "$(& { $ErrorActionPreference = 'Continue'; & $opencode --version 2>$null } | Select-Object -First 1)".Trim()   # "opencode v2.5.1"
  $script:OpenCodeV1 = $ver -match '(^|\s)v?1\.\d'
  $f = Join-Path $WorkDir '.opencode\opencode.jsonc'
  # (a config from Qwen4-Runner, which can share this folder, is replaced too: that runner writes its own again)
  if ((Test-Path $f) -and [string](Get-Content $f -TotalCount 1) -notmatch '^// Written by (qwen4|muse-glimmer)-run\.ps1') {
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
  }
  New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
  $text = "$OpenCodeMark ($(if ($ver) { $ver } else { 'OpenCode version unknown' })); rewritten at each launch. Delete it to stop.`r`n" + ($cfg | ConvertTo-Json -Depth 8)
  [IO.File]::WriteAllText($f, $text, (New-Object Text.UTF8Encoding $false))
}

function Get-ApiKey { if (Test-Path $KeyFile) { return (Get-Content $KeyFile -TotalCount 1).Trim() } return '' }

function Complete-Harness([string]$name) {   # the harness closed: stop Muse Glimmer, keep it, or ask (Settings > Harness)
  $do = Get-Setting 'afterClose'
  if ($do -eq 'ask') {
    $i = Select-Menu "$name closed. Keep Muse Glimmer running?" @('Stop it (frees the GPU)', 'Keep it running (the next launch starts instantly)')
    $do = if ($i -eq 0) { 'stop' } else { 'keep' }
  }
  if ($do -eq 'stop') { Stop-Server } else { Say 'Muse Glimmer is still running. Stop it with:  muse-glimmer-run.ps1 -Stop' 'DarkGray' }
}

function Test-Server {   # the /health answer once the model is loaded, or $null
  try { $r = Invoke-RestMethod "http://127.0.0.1:$Port/health" -TimeoutSec 3; if ($r.status -eq 'ok') { return $r } } catch {}
  return $null
}

function Stop-Server {
  if (Test-Path $RunF) {
    $run = Get-Content $RunF -Raw | ConvertFrom-Json
    $p = Get-Process -Id $run.pid -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -eq 'llama-server') {
      try { & taskkill.exe /PID $run.pid /T /F 2>&1 | Out-Null } catch {}
      Say "Stopped Muse Glimmer ($([IO.Path]::GetFileName($run.model)))."
    }
    Remove-Item $RunF -Force
  }
}

# --- What fits on the GPU --------------------------------------------------------------------------------------------
# With every layer on the GPU replies are fastest, but going even a little over makes Windows swap GPU memory and replies
# crawl; then a few layers on the CPU are much faster. Measured on an RTX 5060 Ti 8 GB (reading / writing, tokens a second):
#   7.46 GB file: 64K and 128K context 1,080 / 42 with all layers on the GPU, 256K 790 / 19 with 49 of 53
#   7.95 GB file: 32K 1,065 / 41; 64K crawls with all layers, 750 / 25 with 51; 128K 780 / 18 with 49
function Get-GpuTotal { return [int]"$(& nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1)".Trim() }

function Get-GpuNeed([string]$path, [int]$ctx, [string]$kv) {   # MiB
  $perK = @{ q4_0 = 3.7; q8_0 = 6.9; f16 = 13.0 }[$kv]          # the 13 layers that remember the whole context
  $need = (Get-Item $path).Length / 1MB - 421 + 150 + $perK * $ctx / 1024   # the word table stays in RAM; 150: the other layers and buffers
  if (Get-Setting 'drafter') { $need += 1900 }
  return [int]$need
}

function Get-GpuPlan([string]$path, [int]$ctx) {
  $room = (Get-GpuTotal) - 700   # what Windows and the desktop need
  $kv = Get-Setting 'kv'
  if ($kv -eq 'auto') { $kv = if ((Get-GpuNeed $path $ctx 'q8_0') + 300 -le $room) { 'q8_0' } else { 'q4_0' } }
  $need = Get-GpuNeed $path $ctx $kv; $spare = $room - $need
  $layers = 99
  if ($spare -lt 0) { $layers = [Math]::Max(0, 53 - 1 - [int][Math]::Ceiling(-$spare / ($need / 53))) }   # 52 layers and the output layer
  if ($null -ne (Get-Setting 'gpuLayers')) { $layers = [int](Get-Setting 'gpuLayers') }
  # the batch (-ub) also takes GPU memory: a small one leaves more for the model
  return @{ Kv = $kv; Layers = $layers; Full = ($layers -ge 53); Args = "-ub $(if ($spare -gt 1500) { 512 } elseif ($spare -ge 0) { 128 } else { 256 }) --fit off -ngl $layers" }
}

# --- Setup checks ------------------------------------------------------------------------------------------------------
function Get-SetupProblems {
  $s = Load-Settings; $p = @()
  if (-not $s.app -or -not (Test-Path (Join-Path $s.app 'llama-server.exe'))) { $p += 'llama.cpp' }
  if (-not (Get-ApiKey))    { $p += 'key' }
  if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { $p += 'claude' }
  if (-not (Find-Packs))    { $p += 'model' }
  return $p
}

function Find-Packs {
  $lm = Get-LMStudioFolder
  if (-not (Test-Path $lm)) { return @() }
  return @(Get-ChildItem $lm -Recurse -Filter '*Muse-Glimmer-1.5-30B*.gguf' -File -ErrorAction SilentlyContinue |
           Where-Object { $_.Length -gt 1GB -and $_.Name -notmatch '^(dflash|mmproj)' } | Sort-Object Length)
}

function Find-Extra($x) {   # the drafter or image reader, wherever it is in the models folder
  $f = Get-ChildItem (Get-LMStudioFolder) -Recurse -Filter $x.File -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -eq $x.Bytes } | Select-Object -First 1
  if ($f) { return $f.FullName }
  return $null
}

function Install-Llama([switch]$Latest) {   # llama.cpp's official CUDA 13 build for Windows, plus the NVIDIA runtime files it needs
  $api = if ($Latest) { 'latest' } else { "tags/$LlamaTag" }
  $rel = Invoke-RestMethod "https://api.github.com/repos/ggml-org/llama.cpp/releases/$api" -Headers @{ 'User-Agent' = 'muse-glimmer-run' }
  $dest = Join-Path $Root "app\llama-$($rel.tag_name)"
  if (-not (Test-Path (Join-Path $dest 'llama-server.exe'))) {
    $dl = Join-Path $Root ("downloads\" + [guid]::NewGuid().ToString('N')); $x = Join-Path $dl 'x'   # a new, empty folder for the download
    New-Item -ItemType Directory -Force $x | Out-Null
    foreach ($pat in '^llama-.*-bin-win-cuda-13[\d.]*-x64\.zip$', '^cudart-llama-bin-win-cuda-13[\d.]*-x64\.zip$') {
      $asset = $rel.assets | Where-Object { $_.name -match $pat } | Select-Object -First 1
      if (-not $asset) { Fail "The llama.cpp release $($rel.tag_name) has no Windows CUDA 13 download." }
      Say "Downloading $($asset.name) ($([math]::Round($asset.size / 1MB)) MB)..." 'Cyan'
      $zip = Join-Path $dl $asset.name
      & curl.exe -L --fail --progress-bar -o $zip $asset.browser_download_url
      if ($LASTEXITCODE -ne 0) { Fail 'The download failed. Check the internet connection and run the script again.' }
      if ($asset.digest -match '^sha256:(.+)$') {
        $want = $Matches[1]; $got = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if ($got -ne $want) { Fail "The download is damaged (checksum $got, expected $want). Run the script again." }
        Say '  checksum OK'
      }
      Expand-Archive $zip -DestinationPath $x -Force
    }
    $exe = Get-ChildItem $x -Recurse -Filter 'llama-server.exe' | Select-Object -First 1
    if (-not $exe) { Fail 'The download has no llama-server.exe in it.' }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Move-Item $exe.DirectoryName $dest
    Remove-Item $dl -Recurse -Force
  }
  Save-Setting app $dest
  Save-Setting version $rel.tag_name
  Say "  llama.cpp $($rel.tag_name) is in $dest" 'Green'
}

function Set-ApiKey([switch]$Ask) {
  if ((Get-ApiKey) -and -not $Ask) { return }
  Say ''
  Say 'API key: Claude Code sends it to the local server, and any other device that uses the server needs it too.' 'Yellow'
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
  $i = Select-Menu 'Should other devices (your laptop) be able to use Muse Glimmer too?' @(
    'No, only this PC (safest)',
    'Yes, also devices on my network or Tailscale (needs the API key)')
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
  $dir = Join-Path (Get-LMStudioFolder) ($ModelRepo -replace '/', '\')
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
    & curl.exe -L --fail --progress-bar --retry 5 -C - -o $part "https://huggingface.co/$ModelRepo/resolve/main/$($m.File)" | Out-Host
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
  $total = Get-GpuTotal; $def = if ($total -ge 19000) { 3 } elseif ($total -ge 11500) { 2 } else { 0 }
  $i = Select-Menu "Download a Muse Glimmer 1.5 30B Uncensored model into your LM Studio folder? (this card has $([math]::Round($total / 1024)) GB)" $items $def
  if ($i -lt 0 -or $i -ge $Catalog.Count) { return }
  $f = @(Get-HfFile $Catalog[$i])[-1]
  Save-Setting lastModel $f   # preselect it in the model menu
}

# Desktop shortcuts: "Muse Glimmer" asks which harness; the others go straight to one harness
$Shortcuts = @(
  @{ Name = 'Muse Glimmer';               Extra = '';           Icon = 'cmd.exe,0' },
  @{ Name = 'Claude Code + Muse Glimmer'; Extra = ' -Claude';   Icon = 'shell32.dll,24' },
  @{ Name = 'Hermes + Muse Glimmer';      Extra = ' -Hermes';   Icon = 'shell32.dll,27' },
  @{ Name = 'OpenCode + Muse Glimmer';    Extra = ' -OpenCode'; Icon = 'shell32.dll,165' },
  @{ Name = 'Muse Glimmer Chat';          Extra = ' -Web';      Icon = 'shell32.dll,13' },
  @{ Name = 'Muse Glimmer Settings';      Extra = ' -Settings'; Icon = 'shell32.dll,21' }
)
function Get-ShortcutPath([string]$name) { Join-Path $(if ($env:GLIMMER_TEST_HOME) { $env:GLIMMER_TEST_HOME } else { [Environment]::GetFolderPath('Desktop') }) "$name.lnk" }

function Install-Shortcut([switch]$Quiet) {
  # keep a copy of this script next to the settings, so the shortcut does not depend on where it was downloaded
  $installed = Join-Path $Root 'muse-glimmer-run.ps1'
  if ($PSCommandPath -and ((Resolve-Path $PSCommandPath).Path -ne $installed)) { Copy-Item $PSCommandPath $installed -Force }
  $ws = New-Object -ComObject WScript.Shell
  foreach ($s in $Shortcuts) {
    $sc = $ws.CreateShortcut((Get-ShortcutPath $s.Name))
    $sc.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$installed`"$($s.Extra)"
    $sc.WorkingDirectory = $WorkDir
    $sc.IconLocation = "$env:SystemRoot\System32\$($s.Icon)"
    $sc.Save()
  }
  if (-not $Quiet) { Say "Desktop shortcuts: $(($Shortcuts | ForEach-Object { $_.Name }) -join ', ')  (they run $installed)" 'Green' }
}

function Invoke-Setup([switch]$Full) {
  New-Item -ItemType Directory -Force $Root, $WorkDir | Out-Null
  Say 'Setting up Muse Glimmer...' 'Yellow'
  $gpu = "$(& nvidia-smi --query-gpu=name,compute_cap,driver_version --format=csv,noheader 2>$null | Select-Object -First 1)"
  if (-not $gpu) { Fail 'No NVIDIA GPU found (nvidia-smi did not answer). This needs an NVIDIA card with an up-to-date driver (nvidia.com/drivers).' }
  $g = @($gpu.Split(',') | ForEach-Object { $_.Trim() })
  if ([version]$g[1] -lt [version]'7.5') { Fail "llama.cpp's CUDA 13 build needs an RTX 20 series card or newer; this PC has: $($g[0])" }
  if ([int]$g[2].Split('.')[0] -lt 580) { Fail "The NVIDIA driver is too old ($($g[2])). Install version 580 or newer from nvidia.com/drivers." }

  Install-VCRedist
  if ('llama.cpp' -in @(Get-SetupProblems)) { Install-Llama }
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
# could harm this computer, and answers allow / deny / ask. Written by muse-glimmer-run.ps1; edits here are overwritten.
# If the server can't be reached or the answer can't be read, the answer is "ask", so you get the normal prompt.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot   # written into the MuseGlimmer-Runner folder, next to api-key.txt
$Log  = Join-Path $Root 'guard.log'
$Port = if ($env:GLIMMER_PORT) { $env:GLIMMER_PORT } else { '8090' }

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

# Fixed rules first: things that are blocked no matter what Glimmer says (the model is uncensored and can be talked into anything)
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
if ($Settings) { Edit-Settings; Say ''; Say 'Saved. The next launch uses these settings.' 'Green'; exit 0 }
if ($Status) {
  $s = Load-Settings
  Say "llama.cpp:  $(if ($s.app) { "$($s.version) in $($s.app)" } else { 'not installed' })"
  Say "API key:    $(if (Get-ApiKey) { "set ($KeyFile)" } else { 'not set' })"
  Say "Network:    $(if ($s.network) { "on (port $Port)" } else { 'this PC only' })"
  Say "Models:     $((Find-Packs | ForEach-Object Name) -join ', ')"
  Say "Server:     $(if (Test-Server) { "running on port $Port" } else { 'stopped' })"
  $p = Get-SetupProblems; Say "Setup:      $(if ($p) { 'needs: ' + ($p -join ', ') } else { 'complete' })"
  exit 0
}
if ($Update) { Stop-Server; Install-Llama -Latest; exit 0 }

# --- Setup (skipped when everything is in place) ----------------------------------------------------------------------
$problems = Get-SetupProblems
if ($Setup -or $problems) {
  if ($problems -and -not $Setup) { Say "Setup needed: $($problems -join ', ')" 'DarkGray' }
  Invoke-Setup -Full:$Setup
} else {
  Say "Muse Glimmer is set up (llama.cpp $((Load-Settings).version)). (-Settings changes the defaults; -Setup changes the key or models.)" 'DarkGray'
  # installs made before a shortcut was added get it now
  $missing = @($Shortcuts | Where-Object { -not (Test-Path (Get-ShortcutPath $_.Name)) } | ForEach-Object { $_.Name })
  if ($missing -and -not $env:GLIMMER_DRY_RUN) { Install-Shortcut -Quiet; Say "Added desktop shortcuts: $($missing -join ', ')" 'Green' }
}

# --- Pick the harness: Claude Code, Hermes, OpenCode or the web chat ----------------------------------------------------------
if ($Hermes) { $Harness = if ($SkipPermissions) { 'hermes-yolo' } else { 'hermes' } }
elseif ($OpenCode) { $Harness = if ($SkipPermissions) { 'opencode-yolo' } else { 'opencode' } }
elseif ($Web) { $Harness = 'web' } elseif ($Manual) { $Harness = 'manual' } elseif ($SkipPermissions) { $Harness = 'skip' } elseif ($Claude -or $ClaudeArgs) { $Harness = 'guard' } else {
  $harnesses = @('guard', 'skip', 'manual', 'hermes', 'hermes-yolo', 'opencode', 'opencode-yolo', 'web')
  $def = [string](Get-Setting 'defHarness'); if ($def -eq 'last') { $def = [string](Load-Settings).lastHarness }
  if (-not (Get-Setting 'askHarness') -and $def -in $harnesses) { $h = [Array]::IndexOf($harnesses, $def) }
  else { while ($true) {
  $h = Select-Menu 'Which harness?' @(
    'Claude Code, Glimmer checks each command (no prompts for safe work; harmful commands are blocked)',
    'Claude Code, --dangerously-skip-permissions (never asks; Glimmer check still blocks harmful commands)',
    'Claude Code, asks you before commands (no Glimmer check)',
    'Hermes Agent (Nous Research): Glimmer rates risky commands, asks you when unsure (installs the first time)',
    'Hermes Agent, --yolo (never asks before commands; Hermes still refuses its hard-blocked list)',
    'OpenCode: asks you before commands and file changes (installs the first time)',
    'OpenCode, never asks (OpenCode''s own default: runs commands and edits files freely)',
    "Web chat (llama.cpp's own chat page, in your browser)",
    'Settings (defaults for the AI, the harness and the runner)') ([Math]::Max(0, [Array]::IndexOf($harnesses, $def)))
  if ($h -ne $harnesses.Count) { break }
  Edit-Settings
  } }
  if ($h -lt 0) { Say 'Cancelled.'; exit 0 }
  $Harness = $harnesses[$h]
}
Save-Setting lastHarness $Harness
if (-not $env:GLIMMER_WORKDIR) { $WorkDir = if (Get-Setting 'workDir') { Get-Setting 'workDir' } else { Join-Path $HOME 'Documents\Claude-work' } }
$newPort = [int](Get-Setting 'port')
if ($newPort -ne $Port -and (Test-Path $RunF)) { Stop-Server }   # the running one listens on the old port
$Port = $newPort
if ($Harness -like 'hermes*') { $HermesExe = Install-Hermes }
if ($Harness -like 'opencode*') { $OpenCodeExe = Install-OpenCode }

# --- Starting the server ------------------------------------------------------------------------------------------------
function Start-Llama([string]$a) {
  $app = (Load-Settings).app
  $proc = Start-Process -FilePath (Join-Path $app 'llama-server.exe') -ArgumentList $a -WorkingDirectory $app -WindowStyle Hidden `
            -RedirectStandardOutput $LogF -RedirectStandardError $ErrF -PassThru
  @{ pid = $proc.Id; model = $Pack; args = $srv; app = $app } | ConvertTo-Json | Set-Content -Encoding utf8 $RunF   # $srv: what was asked for
  $t0 = Get-Date
  while ($true) {
    Start-Sleep 1
    $secs = [int]((Get-Date) - $t0).TotalSeconds
    if ($proc.HasExited) {
      Write-Host ''
      Say 'llama-server stopped while loading. Last lines of its log:' 'Red'
      Get-Content $LogF, $ErrF -Tail 25 -ErrorAction SilentlyContinue | ForEach-Object { Say "  $_" }
      Remove-Item $RunF -Force -ErrorAction SilentlyContinue
      Fail "Full logs: $LogF and $ErrF"
    }
    if (Test-Server) { Write-Host ("`r  ready after {0}s            " -f $secs) -ForegroundColor Green; return }
    Write-Host ("`r  loading... {0}s" -f $secs) -NoNewline
    if ($secs -gt 900) { Fail "The model did not finish loading in 15 minutes. Logs: $ErrF" }
  }
}

function Test-Speed {   # reads about 2,000 tokens and writes 32; $false when that is far slower than this setup should be
  $text = (1..130 | ForEach-Object { "Row $_`: the quick brown fox jumps over the lazy dog." }) -join "`n"
  $b = @{ model = $Alias; max_tokens = 32; temperature = 0; messages = @(@{ role = 'user'; content = "$text`nCount from 1 to 40." }) } | ConvertTo-Json -Depth 4
  try {
    $t = (Invoke-RestMethod "http://127.0.0.1:$Port/v1/chat/completions" -Method Post -ContentType 'application/json' -Headers @{ Authorization = "Bearer $Key" } -Body $b -TimeoutSec 45).timings
  } catch { Say '  speed check: no answer in 45 seconds'; return $false }
  Say ("  speed: reads {0:N0} and writes {1:N0} tokens a second" -f $t.prompt_per_second, $t.predicted_per_second)
  return (-not $plan.Full -or ($t.prompt_per_second -gt 250 -and $t.predicted_per_second -gt 12))
}

# --- Pick a model from the LM Studio folder ---------------------------------------------------------------------------
$packs = @(Find-Packs)
if (-not $packs) { Fail "No Muse Glimmer 1.5 30B .gguf files in your models folder ($(Get-LMStudioFolder)). Run this script with -Setup to download one." }
$s = Load-Settings
$labels = @(); $def = 0
for ($i = 0; $i -lt $packs.Count; $i++) {
  $p = $packs[$i]
  $label = "{0}  ({1:N2} GB)" -f $p.BaseName, ($p.Length / 1e9)
  if ($s.lastModel -eq $p.FullName) { $label += "  $G_DOT last used" }
  if ($(if ((Get-Setting 'defModel') -eq 'last') { $s.lastModel } else { Get-Setting 'defModel' }) -eq $p.FullName) { $def = $i }
  $labels += $label
}
$pick = if ($packs.Count -eq 1) { 0 } elseif (-not (Get-Setting 'askModel')) { $def } else { Select-Menu 'Which model?' $labels $def }   # only one: nothing to ask
if ($pick -lt 0) { Say 'Cancelled.'; exit 0 }
$Pack = $packs[$pick].FullName
Save-Setting lastModel $Pack

# Hermes refuses to run with less than 64K, and Claude Code's own instructions and tools take a large part of 32K
$ctxChoices = @(32768, 65536, 131072, 262144 | Where-Object { $_ -ge 65536 -or $Harness -match '^(web|opencode)' })
$want = Get-Setting 'defContext'; if ($want -eq 'last') { $want = if ($s.lastContext) { $s.lastContext } else { 65536 } }
$ctxDef = [Array]::IndexOf($ctxChoices, [int]$want); if ($ctxDef -lt 0) { $ctxDef = [Array]::IndexOf($ctxChoices, 65536) }
$c = $ctxDef
if (Get-Setting 'askContext') {
  $c = Select-Menu 'How much context?' @($ctxChoices | ForEach-Object {
    $_plan = Get-GpuPlan $Pack $_
    '{0,-5} {1}' -f "$($_ / 1024)K", $(if ($_plan.Full) { 'fits on the GPU (fast)' } else { "slower: $([Math]::Max(0, 53 - $_plan.Layers)) of 53 layers go to the CPU" }) }) $ctxDef
}
if ($c -lt 0) { Say 'Cancelled.'; exit 0 }
$Ctx = $ctxChoices[$c]
Save-Setting lastContext $Ctx

# --- Start llama-server (or reuse it if it already runs with these settings) --------------------------------------------
$s = Load-Settings
$Key = Get-ApiKey
$MaxOut = if (Get-Setting 'maxOutput') { [Math]::Min([int](Get-Setting 'maxOutput'), $Ctx) } else { [int]($Ctx / 4) }
$plan = Get-GpuPlan $Pack $Ctx
$srv = "-m `"$Pack`" -a $Alias --host $(if ($s.network) { '0.0.0.0' } else { '127.0.0.1' }) --port $Port --api-key-file `"$KeyFile`" --jinja -np 1 -fa on -c $Ctx -ctk $($plan.Kv) -ctv $($plan.Kv) --cache-ram 4096 $($plan.Args)"
$think = Get-Setting 'thinking'
if ($think -eq 'off') { $srv += ' --reasoning-budget 0' } elseif ($think) { $srv += " --reasoning-effort $think" }
foreach ($m in @(@('temperature', '--temp'), @('topP', '--top-p'), @('topK', '--top-k'), @('minP', '--min-p'), @('repeatPenalty', '--repeat-penalty'))) {
  $v = Get-Setting $m[0]; if ($null -ne $v) { $srv += " $($m[1]) $([Convert]::ToString($v, [Globalization.CultureInfo]::InvariantCulture))" }   # used by requests that don't set their own
}
foreach ($x in @(@('drafter', $DrafterFile), @('vision', $VisionFile))) {
  if (-not (Get-Setting $x[0])) { continue }
  $f = Find-Extra $x[1]
  if (-not $f -and (Select-Menu "$($x[1].Name) is on in Settings but its file is missing ($([math]::Round($x[1].Bytes / 1e9, 1)) GB). Download it now?" @('Yes', 'No, go on without it')) -eq 0) { $f = @(Get-HfFile $x[1])[-1] }
  if (-not $f) { continue }
  if ($x[0] -eq 'drafter') { $srv += " -md `"$f`" --spec-type draft-dflash2 --spec-draft-n-max 15" }
  else { $srv += " --mmproj `"$f`" --no-mmproj-offload --image-max-tokens 1024" }   # images are read on the CPU, so the model keeps the GPU
}
if (Get-Setting 'idleMinutes') { $srv += " --sleep-idle-seconds $(60 * [int](Get-Setting 'idleMinutes'))" }
if (Get-Setting 'serverArgs') { $srv += " $(Get-Setting 'serverArgs')" }

$running = if (Test-Path $RunF) { Get-Content $RunF -Raw | ConvertFrom-Json } else { $null }
$reuse = $running -and $running.args -eq $srv -and $running.app -eq $s.app -and (Get-Process -Id $running.pid -ErrorAction SilentlyContinue) -and (Test-Server)

if ($env:GLIMMER_TEST_ARGS_ONLY) { Say "TEST: llama-server $srv"; exit 0 }
if ($reuse) {
  Say ''; Say "Already serving $([IO.Path]::GetFileName($Pack)); using it." 'Green'
} else {
  if ($running) { Say ''; Say 'Restarting the server with the new settings...'; Stop-Server; Start-Sleep 2 }
  if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) {
    Fail "Port $Port is already used by another program. Pick another one in Settings > Runner > Port."
  }
  # Basalt (Qwen4-Runner): an 8 GB card can't hold both models
  $other = @(Get-Process basalt -ErrorAction SilentlyContinue)
  if ($other) {
    $i = Select-Menu 'Basalt (Qwen) is running. Both rarely fit on one GPU. Stop Basalt?' @('Yes, stop it', 'No, leave it running')
    if ($i -lt 0) { Say 'Cancelled.'; exit 0 }
    if ($i -eq 0) { foreach ($o in $other) { try { & taskkill.exe /PID $o.Id /T /F 2>&1 | Out-Null } catch {} }; Start-Sleep 2 }
  }
  Say ''; Say "Loading $([IO.Path]::GetFileName($Pack)) with $($Ctx / 1024)K context..." 'Cyan'
  if (-not $plan.Full) { Say "  $([Math]::Max(0, 53 - $plan.Layers)) of the 53 layers run on the CPU with these settings, so replies are slower." 'Yellow' }
  Start-Llama $srv
  if (Get-Setting 'speedTest') {
    $ok = Test-Speed
    if (-not $ok -and $plan.Layers -gt 4 -and $null -eq (Get-Setting 'gpuLayers')) {
      $n = [Math]::Min(53, $plan.Layers) - 4
      Say "  Too slow: other programs are probably using GPU memory. Trying again with $n of 53 layers on the GPU..." 'Yellow'
      Stop-Server; Start-Sleep 2
      Start-Llama ($srv -replace '-ngl \d+', "-ngl $n")
      $ok = Test-Speed
    }
    if (-not $ok) { Say '  Still slow. Close games and other AI programs, or choose less context.' 'Yellow' }
  }
}

# --- Web chat --------------------------------------------------------------------------------------------------------
if ($Harness -eq 'web') {
  $url = "http://127.0.0.1:$Port/"
  try { Set-Clipboard -Value $Key; $copied = $true } catch { $copied = $false }
  Say ''; Say "Opening the chat page: $url" 'Cyan'
  if ($copied) { Say '  The API key is on your clipboard: click "Enter API Key" on the page and paste it (Ctrl+V).' 'Yellow' }
  else         { Say "  When the page asks for the API key, paste the one in $KeyFile." 'Yellow' }
  if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would open $url on $Pack (ctx $Ctx)" } else { Start-Process $url }
  # Wait for one deliberate key, so a stray Enter (or a key pasted here instead of into the page) can't stop the server
  Say ''
  Say 'The server keeps running while you chat. Paste the key into the browser page, not here.' 'Green'
  Say 'When you are done: press S here to stop the server, or just close this window to leave it running.' 'Gray'
  while ($true) {
    if ($script:TestQueue.Count) { $k = [string]$script:TestQueue.Dequeue() }
    elseif ($env:GLIMMER_TEST_INPUT -or [Console]::IsInputRedirected) { exit 0 }   # test keys used up, or no keyboard
    else { $k = [string][Console]::ReadKey($true).KeyChar }
    if ($k -match '^[sS]$') { Stop-Server; break }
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
  Say ''; Say "Starting Hermes Agent in $WorkDir on $([IO.Path]::GetFileNameWithoutExtension($Pack))..." 'Cyan'
  if ($Harness -eq 'hermes-yolo') { Say 'Approval prompts are OFF (--yolo): Hermes runs commands without asking.' 'Yellow' }
  else { Say 'Hermes asks Glimmer how risky each command is: low-risk ones run, dangerous ones are refused, unclear ones ask you.' 'Green' }
  Say ''
  & $HermesExe @hargs @ClaudeArgs
  Complete-Harness 'Hermes'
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
  Say ''; Say "Starting OpenCode in $WorkDir on $([IO.Path]::GetFileNameWithoutExtension($Pack))..." 'Cyan'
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
if ($think -in 'none', 'off') { $env:MAX_THINKING_TOKENS = '0'; $env:CLAUDE_CODE_EFFORT_LEVEL = 'unset' } elseif ($think) { $env:CLAUDE_CODE_EFFORT_LEVEL = $think }
$env:CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
$env:API_TIMEOUT_MS = '900000'

if ($env:GLIMMER_DRY_RUN) { Say "DRY RUN: would start claude $($ClaudeArgs -join ' ') in $WorkDir on $Pack (ctx $Ctx)"; exit 0 }

New-Item -ItemType Directory -Force $WorkDir | Out-Null
Set-Location $WorkDir
Say ''; Say "Starting Claude Code in $WorkDir on $([IO.Path]::GetFileNameWithoutExtension($Pack))..." 'Cyan'
if ($Harness -eq 'guard') {
  Write-Guard; $env:GLIMMER_WORKDIR = $WorkDir
  Say "Glimmer checks every command and every file change outside this folder. Its decisions are logged in $GuardLog" 'Green'
  Say ''
  & claude --settings $GuardSettingsF @ClaudeArgs
} elseif ($Harness -eq 'skip') {
  Write-Guard; $env:GLIMMER_WORKDIR = $WorkDir
  Say 'Permission prompts are OFF (--dangerously-skip-permissions): Claude Code runs everything without asking.' 'Yellow'
  Say "Glimmer still checks commands and blocks the ones it judges harmful. Log: $GuardLog" 'Yellow'
  Say ''
  & claude --dangerously-skip-permissions --settings $GuardSettingsF @ClaudeArgs
} else {
  Say ''
  & claude @ClaudeArgs
}

Complete-Harness 'Claude Code'
