# Run from the distribution repository root on Windows. Theme archives are data only.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Add-Type -AssemblyName System.Drawing
$repo = 'jiahaomax/hajimi_setup'
$commit = git rev-parse HEAD
if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Missing source commit' }
$official = @{maodie='耄耋主题'; naiwa='奶蛙汽水铺'; capybara='水豚泡汤'; moon='团子月台'}
$themes = Join-Path (Get-Location).Path 'themes'
$previews = Join-Path $themes 'previews'
$catalog = Join-Path $themes 'catalog.json'
foreach ($path in @($themes, $previews, $catalog)) {
    if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected link in theme directory'
    }
}
[void][IO.Directory]::CreateDirectory($previews)

function Read-ThemeMember($archive, [string]$name, [int]$limit) {
    $entry = $archive.GetEntry($name)
    if (!$entry -or $entry.Length -lt 1 -or $entry.Length -gt $limit) { throw "Invalid $name" }
    $buffer = [byte[]]::new($entry.Length)
    $stream = $entry.Open()
    try {
        $stream.ReadExactly($buffer, 0, $buffer.Length)
        if ($stream.ReadByte() -ne -1) { throw 'Unexpected data after ZIP member' }
        return ,$buffer
    } finally { $stream.Dispose() }
}

function New-ThemeThumbnail([byte[]]$jpeg) {
    $source = [IO.MemoryStream]::new($jpeg, $false)
    $target = [IO.MemoryStream]::new()
    $inputImage = $canvas = $graphics = $null
    try {
        if ($jpeg[0] -ne 255 -or $jpeg[1] -ne 216) { throw 'Invalid day.jpg' }
        $inputImage = [Drawing.Image]::FromStream($source, $false, $false)
        $w = $inputImage.Width
        $h = $inputImage.Height
        if ($w -lt 240 -or $w -gt 4096 -or $h -lt 135 -or $h -gt 4096 -or $w*$h -gt 12000000) {
            throw 'Invalid JPEG dimensions'
        }
        $canvas = [Drawing.Bitmap]::new(320, 180)
        $graphics = [Drawing.Graphics]::FromImage($canvas)
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $scale = [Math]::Max(320.0/$w, 180.0/$h)
        $rect = [Drawing.RectangleF]::new((320-$w*$scale)/2, (180-$h*$scale)/2, $w*$scale, $h*$scale)
        $graphics.DrawImage($inputImage, $rect)
        $canvas.Save($target, [Drawing.Imaging.ImageFormat]::Jpeg)
        return ,$target.ToArray()
    } finally {
        foreach ($resource in @($graphics,$canvas,$inputImage,$source,$target)) { if ($resource) { $resource.Dispose() } }
    }
}

$files = @(Get-ChildItem -LiteralPath $themes -File -Force -Filter '*.hajimitheme' | Sort-Object Name)
if ($files.Count -gt 1000) { throw 'Too many themes' }
$records = @(foreach ($file in $files) {
    if ($file.Length -le 0 -or $file.Length -gt 24MB -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Invalid theme file'
    }
    $archive = [IO.Compression.ZipFile]::OpenRead($file.FullName)
    try {
        if ($archive.Entries.Count -notin 5,7) { throw 'Invalid theme package' }
        if ($archive.GetEntry('official.json')) {
            $meta = [Text.Encoding]::UTF8.GetString((Read-ThemeMember $archive 'official.json' 16KB)) | ConvertFrom-Json -Depth 8
            if ($meta.Format -ne 2) { throw 'Unsupported official theme format' }
            $title = $official[$meta.Id]
            if (!$title) { $title = [string]$meta.Id }
        } else {
            $meta = [Text.Encoding]::UTF8.GetString((Read-ThemeMember $archive 'theme.json' 16KB)) | ConvertFrom-Json -Depth 8
            if ($meta.Version -ne 1) { throw 'Unsupported theme format' }
            $title = ([string]$meta.Name).Trim()
        }
        if (!$title -or $title.Length -gt 60 -or $title -match '[\p{Cc}\u202a-\u202e\u2066-\u2069]') { throw 'Invalid theme name' }
        $picture = New-ThemeThumbnail (Read-ThemeMember $archive 'day.jpg' 8MB)
    } finally { $archive.Dispose() }
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($picture)).ToLowerInvariant()
    $target = Join-Path $previews "$digest.jpg"
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected thumbnail link'
    }
    [IO.File]::WriteAllBytes($target, $picture)
    $blob = git hash-object --no-filters -- $file.FullName
    if ($blob -cnotmatch '^[0-9a-f]{40}$' -or $blob -cne (git rev-parse "HEAD:themes/$($file.Name)")) { throw 'Commit the package before publishing' }
    [ordered]@{
        type='file'; name=$file.Name; size=$file.Length; sha=$blob; title=$title
        sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
        thumbnailSha256=$digest
    }
})
$revision = $commit
if (Test-Path -LiteralPath $catalog) {
    $old = Get-Content -LiteralPath $catalog -Raw | ConvertFrom-Json -Depth 8
    if ($old.revision -cmatch '^[0-9a-f]{40}$' -and
        (ConvertTo-Json -InputObject $records -Depth 5 -Compress) -ceq (ConvertTo-Json -InputObject $old.themes -Depth 5 -Compress)) {
        $revision = $old.revision
    }
    foreach ($prior in $old.themes) {
        $hash = [string]$prior.thumbnailSha256
        if ($hash -cnotmatch '^[0-9a-f]{64}$' -or $records.thumbnailSha256 -contains $hash) { continue }
        $stale = Join-Path $previews "$hash.jpg"
        if ((Test-Path -LiteralPath $stale -PathType Leaf) -and
            !((Get-Item -LiteralPath $stale -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            (Get-FileHash -LiteralPath $stale).Hash -eq $hash) { Remove-Item -LiteralPath $stale }
    }
}
[ordered]@{format=1;repository=$repo;revision=$revision;themes=$records} |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $catalog -Encoding utf8NoBOM
Write-Host ("Generated {0} theme previews" -f $records.Count)
