param(
    [Parameter(Mandatory = $true)][string]$Lnk,
    [string]$Target,
    [string]$WorkDir,
    [string]$Icon,
    [string]$Desc
)

$shell = New-Object -ComObject WScript.Shell

if (-not $Target) {
    $l = $shell.CreateShortcut($Lnk)
    "== $Lnk"
    "  target  = $($l.TargetPath)"
    "  args    = $($l.Arguments)"
    "  workdir = $($l.WorkingDirectory)"
    "  icon    = $($l.IconLocation)"
    "  desc    = $($l.Description)"
    exit 0
}

$l = $shell.CreateShortcut($Lnk)
$l.TargetPath = $Target
$l.WorkingDirectory = $WorkDir
$l.IconLocation = $Icon
$l.Description = $Desc
$l.WindowStyle = 1
$l.Save()
"created $Lnk"
"  target  = $($l.TargetPath)"
"  workdir = $($l.WorkingDirectory)"
"  icon    = $($l.IconLocation)"
"  desc    = $($l.Description)"
