# Compile the two LaTeX assets and fail on any error, overfull/underfull box,
# undefined reference, missing output, or non-zero exit code.
#
#   powershell -File scripts/check.ps1            # Windows PowerShell 5.1+
#   pwsh -File scripts/check.ps1                  # PowerShell 7+
#   pwsh -File scripts/check.ps1 -XeLaTeX "C:\path\to\xelatex.exe"
#
# Exit code 0 means both files compiled cleanly.

param(
    [string]$XeLaTeX = "xelatex"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("nku-physics-report-check-" + [Guid]::NewGuid().ToString("N"))
$targets = @(
    @{ Name = "report-template";  Path = "assets/latex/report-template.tex"  },
    @{ Name = "figure-snippets";  Path = "assets/latex/figure-snippets.tex"  }
)

function Invoke-XeLaTeX([string]$tex, [string]$dir) {
    Push-Location $dir
    try {
        # Two passes so that references, labels, and page numbers settle.
        for ($pass = 1; $pass -le 2; $pass++) {
            $output = & $XeLaTeX -interaction=nonstopmode -halt-on-error $tex 2>&1
            if ($LASTEXITCODE -ne 0) {
                return @{ Ok = $false; Reason = "xelatex pass $pass exited with code $LASTEXITCODE"; Tail = ($output | Select-Object -Last 10) }
            }
        }
        $pdf = [System.IO.Path]::ChangeExtension($tex, ".pdf")
        if (-not (Test-Path $pdf)) {
            return @{ Ok = $false; Reason = "no PDF produced"; Tail = @() }
        }
        return @{ Ok = $true; Reason = ""; Tail = @() }
    }
    finally {
        Pop-Location
    }
}

New-Item -ItemType Directory -Path $work | Out-Null
$failed = 0

try {
    foreach ($t in $targets) {
        $src = Join-Path $root $t.Path
        if (-not (Test-Path $src)) {
            Write-Host ("MISSING  {0}" -f $t.Path) -ForegroundColor Red
            $failed++
            continue
        }

        $dir = Join-Path $work $t.Name
        New-Item -ItemType Directory -Path $dir | Out-Null
        Copy-Item $src (Join-Path $dir "main.tex")

        $res = Invoke-XeLaTeX "main.tex" $dir
        if (-not $res.Ok) {
            Write-Host ("FAIL     {0}  ({1})" -f $t.Name, $res.Reason) -ForegroundColor Red
            $res.Tail | ForEach-Object { Write-Host ("         " + $_) }
            $failed++
            continue
        }

        $log = Join-Path $dir "main.log"
        if (-not (Test-Path $log)) {
            Write-Host ("FAIL     {0}  (missing main.log)" -f $t.Name) -ForegroundColor Red
            $failed++
            continue
        }

        $outputMatch = Select-String -Path $log -Pattern 'Output written on .*\((\d+) page' | Select-Object -First 1
        if (-not $outputMatch) {
            Write-Host ("FAIL     {0}  (no 'Output written' line in log)" -f $t.Name) -ForegroundColor Red
            $failed++
            continue
        }
        $pages = $outputMatch.Matches[0].Groups[1].Value

        $issues = @(
            Select-String -Path $log -Pattern '^!|Overfull|Underfull|undefined|headheight is too small' |
            ForEach-Object { $_.Line.Trim() }
        )

        if ($issues.Count -gt 0) {
            Write-Host ("FAIL     {0}  ({1} issue(s))" -f $t.Name, $issues.Count) -ForegroundColor Red
            $issues | Select-Object -First 10 | ForEach-Object { Write-Host ("         " + $_) }
            $failed++
        }
        else {
            Write-Host ("OK       {0}  ({1} pages)" -f $t.Name, $pages) -ForegroundColor Green
        }
    }
}
finally {
    if (Test-Path $work) {
        Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($failed -gt 0) {
    Write-Host ("{0} target(s) failed" -f $failed) -ForegroundColor Red
    exit 1
}
Write-Host "all targets compiled cleanly" -ForegroundColor Green
exit 0
