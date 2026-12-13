# Run from the distribution repository root on Windows. Theme archives are data only.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Add-Type -AssemblyName System.Drawing
$repo = 'jiahaomax/hajimi_setup'
$commit = git rev-parse HEAD
if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Missing source commit' }
$official = @{maodie='耄耋主题'; naiwa='奶蛙汽水铺'; capybara='水豚泡汤'; moon='团子月台'}
$themes = Join-Path (Get-Location).Path 'themes'
$catalog = Join-Path $themes 'catalog.json'
foreach ($path in @($themes, $catalog)) {
    if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected link in theme directory'
    }
}
[void][IO.Directory]::CreateDirectory($themes)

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

function Test-ThemePath([string]$name) {
    if ($name -notmatch '^[\p{L}\p{N}_-][\p{L}\p{N}_. -]{0,119}$' -or $name.EndsWith('.') -or $name.EndsWith(' ')) {
        throw 'Invalid folder or illustration name'
    }
}
function Assert-PlainFile($item, [long]$limit) {
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -gt $limit -or $item.Length -lt 1) {
        throw 'Unexpected file size or link'
    }
}

$old = if (Test-Path -LiteralPath $catalog) { Get-Content -Raw -LiteralPath $catalog | ConvertFrom-Json -Depth 8 }
$changed = [long](git show -s --format=%ct HEAD)
$folders = @(Get-ChildItem -LiteralPath $themes -Directory | Sort-Object Name)
if ($folders.Count -gt 1000) { throw 'Too many themes' }
if (Get-ChildItem -LiteralPath $themes -File -Filter '*.hajimitheme') { throw 'Use themes/<folder>/<file>.hajimitheme' }
$records = @(foreach ($folder in $folders) {
    if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected theme link' }
    Test-ThemePath $folder.Name
    $files = @(Get-ChildItem -LiteralPath $folder.FullName -File -Filter '*.hajimitheme')
    if (!$files.Count) { continue }
    if ($files.Count -ne 1) { throw 'Only one package per theme folder is supported' }
    $file = $files[0]
    Assert-PlainFile $file 24MB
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
    $target = Join-Path $folder.FullName 'thumbnail.jpg'
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected thumbnail link'
    }
    [IO.File]::WriteAllBytes($target, $picture)
    $blob = git hash-object --no-filters -- $file.FullName
    if ($blob -cnotmatch '^[0-9a-f]{40}$' -or $blob -cne (git rev-parse "HEAD:themes/$($folder.Name)/$($file.Name)")) { throw 'Commit the package before publishing' }
    $author = '未署名'
    $copy = [Collections.Generic.List[string]]::new()
    $readme = Join-Path $folder.FullName 'README.md'
    if (Test-Path -LiteralPath $readme) {
        Assert-PlainFile (Get-Item -LiteralPath $readme) 64KB
        foreach ($line in (Get-Content -LiteralPath $readme -Encoding utf8)) {
            $s = $line.Trim()
            if ($s -match '^(?:开发者|作者|author)\s*[:：]\s*(.+)$') { $author = $Matches[1].Trim(); continue }
            if ($s -and !$s.StartsWith('#') -and !$s.StartsWith('![')) { $copy.Add($s) }
        }
    }
    $description = $copy -join [char]10
    if ($author.Length -gt 60 -or $description.Length -gt 1200 -or ($author + ($copy -join '')) -match '[\p{Cc}\u202a-\u202e\u2066-\u2069]') {
        throw 'Invalid README text. Developer 60 characters, body 1200 characters maximum.'
    }
    $images = Join-Path $folder.FullName 'images'
    $gallery = @(if (Test-Path -LiteralPath $images) {
        if ((Get-Item -LiteralPath $images -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected images link' }
        foreach ($photo in Get-ChildItem -LiteralPath $images -File | Sort-Object Name) {
            if ($photo.Extension -cnotin '.jpg','.jpeg','.png') { continue }
            Test-ThemePath $photo.Name
            Assert-PlainFile $photo 4MB
            [ordered]@{name=$photo.Name;size=$photo.Length;sha256=(Get-FileHash -LiteralPath $photo.FullName).Hash.ToLowerInvariant()}
        }
    })
    if ($gallery.Count -gt 6) { throw 'Up to six author images per theme' }
    $entry = [ordered]@{
        type='file'; folder=$folder.Name; name=$file.Name; size=$file.Length; sha=$blob; title=$title
        sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
        thumbnailSha256=$digest; author=$author; description=$description; images=$gallery
    }
    $previous = $old.themes | Where-Object folder -CEQ $folder.Name | Select-Object -First 1
    $entry.updatedAt = if ($previous) { $previous.updatedAt } else { $changed }
    if (($entry | ConvertTo-Json -Depth 6 -Compress) -cne ($previous | ConvertTo-Json -Depth 6 -Compress)) { $entry.updatedAt = $changed }
    $entry
})
$revision = $commit
if ($old.format -eq 2 -and $old.revision -cmatch '^[0-9a-f]{40}$' -and
    (ConvertTo-Json -InputObject $records -Depth 6 -Compress) -ceq (ConvertTo-Json -InputObject $old.themes -Depth 6 -Compress)) {
    $revision = $old.revision
}
$data = [ordered]@{format=2;repository=$repo;revision=$revision;themes=$records} | ConvertTo-Json -Depth 7
if ([Text.Encoding]::UTF8.GetByteCount($data) -gt 3MB-16) { throw 'Catalog exceeds 3 MiB' }
$data | Set-Content -LiteralPath $catalog -Encoding utf8NoBOM
Write-Host ("Published metadata for {0} themes" -f $records.Count)
