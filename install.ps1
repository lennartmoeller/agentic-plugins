#Requires -Version 5.1
#Requires -PSEdition Desktop

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repository = 'lennartmoeller/agentic-plugins'
$marketplace = 'lennartmoeller'
$plugins = 'ethos', 'empty-house-refactoring', 'list-github-findings'
$labels = @{ claude = 'Claude Code'; copilot = 'Copilot CLI'; stop = 'Stop'; proceed = 'Proceed anyway'; yes = 'Yes'; no = 'No' }

# The Windows PowerShell JSON cmdlets cannot round-trip arbitrary settings keys.
$jsonObject = [Windows.Data.Json.JsonObject,Windows.Data.Json,ContentType=WindowsRuntime]
$jsonArray = [Windows.Data.Json.JsonArray,Windows.Data.Json,ContentType=WindowsRuntime]
$jsonValue = [Windows.Data.Json.JsonValue,Windows.Data.Json,ContentType=WindowsRuntime]

function Select-Option($Question, [string[]]$Options) {
    Write-Host "`n$Question"
    for ($i = 0; $i -lt $Options.Count; $i++) {
        Write-Host "  $($i + 1)) $($labels[$Options[$i]])"
    }
    do {
        $answer = Read-Host '>'
        $number = 0
    } until ($answer -match '^[0-9]+$' -and [int]::TryParse($answer, [ref]$number) -and
        $number -ge 1 -and $number -le $Options.Count)
    return $Options[$number - 1]
}

function Find-Tool($Name) {
    $tool = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($tool -or $Name -eq 'git') { return $tool }
    # Git for Windows puts only its cmd folder on PATH, while Claude Code runs hooks with the sh from Git's own folders.
    $git = Find-Tool git
    if (-not $git) { return }
    $ErrorActionPreference = 'Continue'
    $execPath = & $git --exec-path 2>$null
    if ($LASTEXITCODE -ne 0) { return }
    $gitRoot = Split-Path (Split-Path (Split-Path $execPath))
    foreach ($candidate in $Name) {
        foreach ($folder in 'bin', 'usr\bin') {
            $path = Join-Path $gitRoot (Join-Path $folder ([IO.Path]::ChangeExtension($candidate, 'exe')))
            if (Test-Path -LiteralPath $path) { return Get-Command $path -CommandType Application }
        }
    }
}

function Get-ToolVersion($Name) {
    $tool = Find-Tool $Name
    if ($tool) {
        $ErrorActionPreference = 'Continue'
        $text = & $tool --version 2>$null
        if ($LASTEXITCODE -eq 0) { [regex]::Match(($text -join "`n"), '\d+(?:\.\d+)+').Value }
    }
}

function Get-RepositoryRoot {
    $git = Find-Tool git
    if ($git) {
        $ErrorActionPreference = 'Continue'
        $encoding = [Console]::OutputEncoding
        try {
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            $path = & $git rev-parse --show-toplevel 2>$null
            if ($LASTEXITCODE -eq 0) { return [IO.Path]::GetFullPath($path) }
        } finally {
            [Console]::OutputEncoding = $encoding
        }
    }
    throw 'install.ps1 needs Git and must run inside the Git repository that should use the plugins.'
}

function Read-Settings {
    if (-not (Test-Path -LiteralPath $settingsPath)) { return ,($jsonObject::new()) }
    $text = [IO.File]::ReadAllText($settingsPath)
    try {
        return ,($jsonObject::Parse($text))
    } catch [System.Management.Automation.MethodInvocationException] {
        throw "Invalid JSON in ${settings}: $($_.Exception.Message)"
    }
}

function New-SettingsPatch($Selected) {
    $entry = @{ source = @{ source = 'github'; repo = $repository } }
    if ($agent -eq 'claude') { $entry.autoUpdate = $true }
    $enabled = @{}
    foreach ($plugin in $Selected) { $enabled["$plugin@$marketplace"] = $true }
    $patch = @{ extraKnownMarketplaces = @{ $marketplace = $entry }; enabledPlugins = $enabled }
    return ,($jsonObject::Parse((ConvertTo-Json -InputObject $patch -Depth 5 -Compress)))
}

function Merge-Settings($Target, $Patch) {
    $changed = $false
    foreach ($key in $Patch.Keys) {
        $desired = $Patch.GetNamedValue($key)
        if ($Target.ContainsKey($key)) {
            $current = $Target.GetNamedValue($key)
            if ($current.ValueType -eq 'Object' -and $desired.ValueType -eq 'Object') {
                if (Merge-Settings ($current.GetObject()) ($desired.GetObject())) { $changed = $true }
                continue
            }
            if ($current.Stringify() -ceq $desired.Stringify()) { continue }
        }
        $Target.SetNamedValue($key, $desired)
        $changed = $true
    }
    return $changed
}

function Format-Settings($Value, [int]$Level = 0) {
    $indent = '  ' * $Level
    switch ($Value.ValueType) {
        Object {
            $object = $Value.GetObject()
            [string[]]$keys = @($object.Keys)
            if (-not $keys.Count) { return '{}' }
            [Array]::Sort($keys, [StringComparer]::Ordinal)
            $entries = foreach ($key in $keys) {
                $quoted = $jsonValue::CreateStringValue($key).Stringify()
                "  ${indent}${quoted}: $(Format-Settings ($object.GetNamedValue($key)) ($Level + 1))"
            }
            return "{`n$($entries -join ",`n")`n$indent}"
        }
        Array {
            $array = $Value.GetArray()
            if (-not $array.Count) { return '[]' }
            $entries = foreach ($item in $array) { "  $indent$(Format-Settings $item ($Level + 1))" }
            return "[`n$($entries -join ",`n")`n$indent]"
        }
        default { return $Value.Stringify() }
    }
}

function Write-Settings($Selected) {
    $document = Read-Settings
    if (Merge-Settings $document (New-SettingsPatch $Selected)) {
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($settingsPath))
        [IO.File]::WriteAllText($settingsPath, "$(Format-Settings $document)`n")
    }
}

function Get-PluginField($Item, $Name) {
    if ($Item.ContainsKey($Name)) {
        $value = $Item.GetNamedValue($Name)
        if ($value.ValueType -eq 'String') { return $value.GetString() }
    }
    return ''
}

function Test-PluginInstalled($Plugin) {
    if (-not $agentTool) { return $false }
    $ErrorActionPreference = 'Continue'
    $encoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $text = & $agentTool plugin list --json
    } finally {
        [Console]::OutputEncoding = $encoding
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "$agent plugin list --json failed (exit code $LASTEXITCODE)."
        return $false
    }
    try {
        $list = $jsonArray::Parse(($text -join "`n"))
    } catch [System.Management.Automation.MethodInvocationException] {
        Write-Warning "$agent plugin list --json returned invalid JSON: $($_.Exception.Message)"
        return $false
    }
    foreach ($entry in $list) {
        if ($entry.ValueType -ne 'Object') { continue }
        $item = $entry.GetObject()
        if ($agent -eq 'claude') {
            if ((Get-PluginField $item 'id') -cne "$Plugin@$marketplace") { continue }
            $projectPath = Get-PluginField $item 'projectPath'
            if ($projectPath.Replace('/', '\') -eq $root) { return $true }
        } elseif ((Get-PluginField $item 'name') -ceq $Plugin -and
            (Get-PluginField $item 'marketplace') -ceq $marketplace) {
            return $true
        }
    }
    return $false
}

function Test-Requirements($Selected) {
    $rows = @()
    $allMet = $true
    foreach ($requirement in @(
        @{ label = 'a POSIX shell'; plugins = 'ethos', 'list-github-findings'; tool = 'sh' }
        @{ label = 'Git 2.31 or later'; plugins = 'ethos'; tool = 'git'; minimum = '2.31' }
        @{ label = 'GitHub CLI 2.50 or later'; plugins = 'ethos', 'list-github-findings'; tool = 'gh'; minimum = '2.50' }
        @{ label = 'uuidgen, /proc/sys/kernel/random/uuid or powershell.exe'; plugins = 'ethos'; tool = 'uuidgen', 'powershell.exe' }
    )) {
        if (-not ($Selected | Where-Object { $_ -in $requirement.plugins })) { continue }
        $label = $requirement.label
        if ($requirement.ContainsKey('minimum')) {
            $version = Get-ToolVersion $requirement.tool
            $met = $version -and [version]$version -ge [version]$requirement.minimum
            if ($version) { $label += " ($version)" }
        } else {
            $met = $null -ne (Find-Tool $requirement.tool)
        }
        $mark = if ($met) { [char]0x2713 } else { $allMet = $false; [char]0x2717 }
        $rows += "  $mark $label"
    }
    if ($rows.Count) {
        Write-Host "`nRequirements of the plugins:"
        $rows | ForEach-Object { Write-Host $_ }
    }
    return ($allMet -or
        (Select-Option 'Some skills will not work until every requirement is met.' @('stop', 'proceed')) -eq 'proceed')
}

function Add-UserPath($Folder) {
    # The registry keeps PATH entries such as %USERPROFILE%\... unexpanded, which [Environment]::SetEnvironmentVariable would expand for good.
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
    try {
        $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
        if ($key.GetValueNames() -contains 'Path') { $kind = $key.GetValueKind('Path') }
        $entries = @(([string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')) -split ';' | Where-Object { $_ })
        $key.SetValue('Path', (($entries + $Folder) -join ';'), $kind)
    } finally {
        $key.Close()
    }
    # Programs started later read the new PATH only after Windows announces the change.
    Add-Type -Namespace AgenticPlugins -Name Native -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, UIntPtr wParam, string lParam, uint flags, uint timeout, out UIntPtr result);'
    $result = [UIntPtr]::Zero
    $null = [AgenticPlugins.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
}

# Copilot CLI runs the skills' sh commands in PowerShell, which finds sh only on PATH, and Git for Windows puts only its cmd folder there.
function Confirm-ShellOnPath($Selected) {
    if ($agent -ne 'copilot' -or -not ($Selected | Where-Object { $_ -in 'ethos', 'list-github-findings' })) { return }
    if (Get-Command sh -CommandType Application -ErrorAction SilentlyContinue) { return }
    $sh = Find-Tool sh
    if (-not $sh) { return }
    $folder = Split-Path $sh.Source
    if ((Select-Option "PowerShell finds no sh, so Copilot CLI cannot run the skills' scripts. Add $folder to your user PATH?" @('yes', 'no')) -eq 'yes') {
        Add-UserPath $folder
        Write-Host 'Added. Restart your terminals and editors so they see the new PATH.'
    } else {
        Write-Host "Before starting copilot, run: `$env:PATH = '$folder;' + `$env:PATH"
    }
}

function Invoke-PluginCommand {
    $ErrorActionPreference = 'Continue'
    & $agentTool plugin @args
    if ($LASTEXITCODE -ne 0) { throw "$agent plugin $args failed (exit code $LASTEXITCODE)." }
}

if ([Console]::IsInputRedirected) { throw 'install.ps1 asks questions, so run it in a terminal.' }
$root = Get-RepositoryRoot

$claude = Find-Tool claude
$copilot = Find-Tool copilot
$agent = if ($claude -and $copilot) {
    Select-Option 'Claude Code and Copilot CLI are installed. Set up the plugins for:' @('claude', 'copilot')
} elseif ($claude) {
    Select-Option 'Claude Code is installed, Copilot CLI is not. Set up the plugins for:' @('claude', 'copilot')
} elseif ($copilot) {
    Select-Option 'Copilot CLI is installed, Claude Code is not. Set up the plugins for:' @('copilot', 'claude')
} else {
    Select-Option 'Neither Claude Code nor Copilot CLI is installed. Proceed anyway with:' @('stop', 'claude', 'copilot')
}
if ($agent -eq 'stop') { return }
if ($agent -eq 'claude') {
    $agentTool = $claude
    $settings = '.claude\settings.json'
} else {
    $agentTool = $copilot
    $settings = '.github\copilot\settings.json'
}
$settingsPath = Join-Path $root $settings

Push-Location -LiteralPath $root
try {
    $installed = @()
    $chosen = @()
    foreach ($plugin in $plugins) {
        if (-not (Merge-Settings (Read-Settings) (New-SettingsPatch $plugin)) -and (Test-PluginInstalled $plugin)) {
            $installed += $plugin
        } elseif ((Select-Option "Set up the $plugin plugin?" @('yes', 'no')) -eq 'yes') {
            $chosen += $plugin
        }
    }
    $selected = $installed + $chosen
    if (-not $selected.Count) {
        Write-Host "`nNothing to set up."
        return
    }
    if (-not (Test-Requirements $selected)) { return }
    Confirm-ShellOnPath $selected

    $original = $null
    if (Test-Path -LiteralPath $settingsPath) {
        $original = [IO.File]::ReadAllBytes($settingsPath)
        $before = Format-Settings (Read-Settings)
    }

    Write-Host
    if ($installed.Count) { Write-Host "Set up for $($labels[$agent]) already, checking for a newer version: $installed" }
    if ($chosen.Count) { Write-Host "Setting up for $($labels[$agent]): $chosen" }
    if ($agent -eq 'claude') {
        if ($claude) {
            if ($chosen.Count) { Invoke-PluginCommand marketplace add $repository --scope project }
            Invoke-PluginCommand marketplace update $marketplace | Out-Null
            foreach ($plugin in $chosen) { Invoke-PluginCommand install "$plugin@$marketplace" --scope project }
            foreach ($plugin in $installed) { Invoke-PluginCommand update "$plugin@$marketplace" --scope project }
        }
        Write-Settings $selected
        if (-not $claude) {
            foreach ($plugin in $chosen) {
                Write-Host "Once Claude Code is installed, run in this repository: claude plugin install $plugin@$marketplace --scope project"
            }
        }
    } else {
        Write-Settings $selected
        if ($installed.Count) {
            Invoke-PluginCommand marketplace update $marketplace | Out-Null
            foreach ($plugin in $installed) { Invoke-PluginCommand update "$plugin@$marketplace" }
        }
        if ($chosen.Count) {
            Write-Host 'Copilot CLI installs the new plugins when you next start it in this repository and trust the folder.'
        }
    }

    Write-Host
    if ($null -ne $original -and $before -ceq (Format-Settings (Read-Settings))) {
        [IO.File]::WriteAllBytes($settingsPath, $original)
        Write-Host 'Done.'
    } else {
        Write-Host "Done. Commit $settings so everyone working in this repository gets the plugins."
    }
} finally {
    Pop-Location
}
