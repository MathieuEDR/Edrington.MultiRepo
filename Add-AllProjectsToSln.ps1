<#
.SYNOPSIS
    Adds every .csproj under this directory to Edrington.MultiRepo.All.slnx,
    mirroring the filesystem directory structure as nested solution folders.

.DESCRIPTION
    Skips build/output and tooling folders (bin, obj, node_modules, .git, .idea, copilot-worktrees).
    The .slnx is regenerated from scratch on each run, so it is idempotent.
    Writes the XML directly because `dotnet sln add` also pulls in ProjectReferences and
    places them in the folder of the command, which breaks the mirrored structure.

.EXAMPLE
    .\Add-AllProjectsToSln.ps1
#>
[CmdletBinding()]
param(
    [string]$SolutionName = 'Edrington.MultiRepo.All.slnx'
)

$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$solution = Join-Path $root $SolutionName
if (-not (Test-Path $solution)) {
    throw "Solution not found: $solution"
}

$excludedSegments = @('bin', 'obj', 'node_modules', '.git', '.idea', 'copilot-worktrees')

$projects = Get-ChildItem -Path $root -Recurse -Filter *.csproj -File |
    Where-Object {
        $relative = $_.FullName.Substring($root.Length).TrimStart('\')
        $segments = $relative.Split('\')
        -not ($segments | Where-Object { $excludedSegments -contains $_ })
    }

Write-Host "Found $($projects.Count) project(s)."

# Each project's solution folder is its directory relative to this root, e.g. "AcademyApi/Edrington.Academy.Api".
# Every ancestor folder is also emitted so the tree matches the filesystem, even where a folder has no direct projects.
$folderPaths = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::Ordinal)
$projectsByFolder = @{}

foreach ($project in $projects) {
    $relativeDir = $project.DirectoryName.Substring($root.Length).Trim('\').Replace('\', '/')
    $relativeProject = $project.FullName.Substring($root.Length).Trim('\').Replace('\', '/')

    if ($relativeDir) {
        $segments = $relativeDir.Split('/')
        for ($i = 1; $i -le $segments.Count; $i++) {
            [void]$folderPaths.Add(($segments[0..($i - 1)] -join '/'))
        }
    }

    if (-not $projectsByFolder.ContainsKey($relativeDir)) {
        $projectsByFolder[$relativeDir] = [System.Collections.Generic.List[string]]::new()
    }
    $projectsByFolder[$relativeDir].Add($relativeProject)
}

$settings = [System.Xml.XmlWriterSettings]@{ Indent = $true; IndentChars = '  '; Encoding = [System.Text.UTF8Encoding]::new($false) }
$writer = [System.Xml.XmlWriter]::Create($solution, $settings)
try {
    $writer.WriteStartElement('Solution')

    # Projects that live directly in the root folder go at solution root (no Folder wrapper).
    if ($projectsByFolder.ContainsKey('')) {
        foreach ($path in $projectsByFolder[''] | Sort-Object) {
            $writer.WriteStartElement('Project')
            $writer.WriteAttributeString('Path', $path)
            $writer.WriteEndElement()
        }
    }

    foreach ($folder in $folderPaths) {
        $writer.WriteStartElement('Folder')
        $writer.WriteAttributeString('Name', "/$folder/")

        if ($projectsByFolder.ContainsKey($folder)) {
            foreach ($path in $projectsByFolder[$folder] | Sort-Object) {
                $writer.WriteStartElement('Project')
                $writer.WriteAttributeString('Path', $path)
                $writer.WriteEndElement()
            }
        }

        $writer.WriteEndElement()
    }

    $writer.WriteEndElement()
}
finally {
    $writer.Close()
}

Write-Host "Wrote $($projects.Count) project(s) across $($folderPaths.Count) folder(s) to $solution"
