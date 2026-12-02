# Checks which CLAUDE_CONFIG_DIR the PowerShell claude wrapper hands to claude, with a stand-in
# claude.cmd that prints it, in folders with no .claude-account, a personal one and a work one.
# Each case runs in a fresh pwsh -NoProfile that dot-sources the script.
# Usage: pwsh -NoProfile -File tests/claude-wrapper.ps1 [path/to/switch-claude.ps1]; exits 1 on
# any mismatch.
param([string]$Script = (Join-Path $PSScriptRoot '..' 'switch-claude.ps1'))
$Script = (Resolve-Path -LiteralPath $Script).ProviderPath
$tmp = Join-Path ([IO.Path]::GetTempPath()) "claude-wrapper-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Path "$tmp\bin", "$tmp\none\sub", "$tmp\pers", "$tmp\work"
Set-Content -LiteralPath "$tmp\bin\claude.cmd" -Value @(
    '@if defined CLAUDE_CONFIG_DIR (echo %CLAUDE_CONFIG_DIR%) else (echo ^<unset^>)'
)
Set-Content -LiteralPath "$tmp\pers\.claude-account" -Value 'personal' -NoNewline
Set-Content -LiteralPath "$tmp\work\.claude-account" -Value 'work' -NoNewline

$fail = 0
try {
    # The "none" folder must have no .claude-account above it, or its cases test the wrong thing.
    $dir = "$tmp\none\sub"
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir '.claude-account')) {
            Write-Output "FAIL setup: $dir\.claude-account sits above the temp folder"
            exit 1
        }
        $dir = Split-Path $dir -Parent
    }

    # <name> <folder> <CLAUDE_CONFIG_DIR to set, or '-' for none> <'keep' to set
    # CLAUDE_CONFIG_KEEP=1, or '-' for none> <expected>
    function Test-Case($Name, $Folder, $Dir, $Keep, $Want) {
        $inner = @'
param($Script, $Bin, $Dir, $Keep)
$env:PATH = "$Bin;$env:PATH"
$first = (Get-Command claude -CommandType Application | Select-Object -First 1).Source
if ($first -ne (Join-Path $Bin 'claude.cmd')) { 'stand-in claude not first on PATH'; exit }
. $Script *> $null
if ($Dir -eq '-') { Remove-Item env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue } else { $env:CLAUDE_CONFIG_DIR = $Dir }
if ($Keep -eq 'keep') { $env:CLAUDE_CONFIG_KEEP = '1' } else { Remove-Item env:CLAUDE_CONFIG_KEEP -ErrorAction SilentlyContinue }
claude
'@
        $caseFile = Join-Path $tmp 'case.ps1'
        Set-Content -LiteralPath $caseFile -Value $inner
        Push-Location -LiteralPath $Folder
        try {
            $got = "$(pwsh -NoProfile -File $caseFile $Script "$tmp\bin" $Dir $Keep)".Trim()
        } finally {
            Pop-Location
        }
        if ($got -eq $Want) {
            Write-Output "ok   $Name"
        } else {
            Write-Output "FAIL ${Name}: got $got, want $Want"
            $script:fail = 1
        }
    }

    Test-Case 'no file, a set dir kept on CLAUDE_CONFIG_KEEP=1' "$tmp\none\sub" 'C:\x\cfg' keep 'C:\x\cfg'
    Test-Case 'no file, a set dir removed without the keep'      "$tmp\none\sub" 'C:\x\cfg' '-'  '<unset>'
    Test-Case 'no file, nothing set stays unset'                 "$tmp\none\sub" '-'        keep '<unset>'
    Test-Case 'personal file wins over a set dir'                "$tmp\pers"     'C:\x\cfg' keep "$HOME\.claude-personal"
    Test-Case 'work file removes a set dir'                      "$tmp\work"     'C:\x\cfg' keep '<unset>'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
exit $fail
