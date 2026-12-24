# tool/generate_app_icons.ps1
# (tache 2, plan refonte Liquid Glass 2026-10-20)
#
# Genere la configuration visuelle d'identite d'AnyMusic a partir du logo
# racine `logo.png` (1254x1254, coins transparents) -- AUCUNE dependance
# externe, uniquement System.Drawing :
#
#   - icones Android historiques  mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/
#     ic_launcher.png                48/72/96/144/192  (logo SANS fond,
#     coins transparents : l'icone mobile n'a aucun fond opaque) ;
#   - foreground d'icone adaptative  mipmap-*/ic_launcher_foreground.png
#     108/162/216/324/432          (logo redimensionne a 55% du canvas,
#     centre, fond TRANSPARENT -- le A tient entier sous un masque rond) ;
#   - lancement Android drawable-nodpi/launch_logo.png 512 (transparent, logo a
#     55% : le splash Android 12+ masque aussi en rond) ;
#   - Windows windows/runner/resources/app_icon.ico : ICO multi-tailles
#     16/24/32/48/64/128/256, chaque image etant un PNG encapsule (entete
#     6 octets + repertoire de 16 octets par entree, planes 1, bitCount 32).
#
# Idempotent : re-executer le script regenere exactement les memes fichiers.
# Echoue avec un message clair si le logo manque, puis verifie ses propres
# sorties (dimensions ET coin transparent relus au disque, structure
# byte-a-byte de l'ICO).
#requires -Version 5.1
param(
    # Racine du depot (par defaut : un niveau au-dessus de tool/).
    [string] $RepositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing

# ----------------------------------------------------------------- logo source
$logoPath = Join-Path $RepositoryRoot 'logo.png'
if (-not (Test-Path -LiteralPath $logoPath)) {
    Write-Error "generate_app_icons: logo introuvable a l'emplacement attendu '$logoPath'. Le script refuse de generer des icones sans la source d'origine ; placez logo.png (1254x1254, coins transparents) a la racine du depot puis relancez."
    exit 1
}
$source = New-Object System.Drawing.Bitmap($logoPath)
Write-Output ("Logo source: {0} ({1}x{2})" -f $logoPath, $source.Width, $source.Height)

# ----------------------------------------------------------------- sous-routines
function Set-DrawingQuality {
    param([System.Drawing.Graphics] $graphics)
    $graphics.SmoothingMode      = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::AssumeLinear
}

# Rectangle source carre centre (recadrage implicite si la source n'etait pas
# carree ; ici 1254x1254 deja carree).
function Get-SquareSourceRect {
    param([System.Drawing.Image] $image)
    $side = [Math]::Min($image.Width, $image.Height)
    $x = [Math]::Floor(($image.Width - $side) / 2)
    $y = [Math]::Floor(($image.Height - $side) / 2)
    return New-Object System.Drawing.Rectangle($x, $y, $side, $side)
}

# Dessine le logo recadre sur un canvas (edge x edge) et le renvoie.
# backgroundColor non null -> canvas rempli AVANT le dessin (icones opaques) ;
# sinon le canvas reste transparent (foreground adapatif, launch logo) : les
# coins du logo source sont alpha 0, ils le restent donc, proprement.
function New-LogoBitmap {
    param(
        [System.Drawing.Image] $source,
        [int] $edge,
        $backgroundColor = $null
    )
    $bitmap = New-Object System.Drawing.Bitmap($edge, $edge)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        Set-DrawingQuality $graphics
        if ($null -ne $backgroundColor) {
            $brush = New-Object System.Drawing.SolidBrush($backgroundColor)
            try { $graphics.FillRectangle($brush, 0, 0, $edge, $edge) } finally { $brush.Dispose() }
        }
        $destination = New-Object System.Drawing.Rectangle(0, 0, $edge, $edge)
        $srcRect = Get-SquareSourceRect $source
        $graphics.DrawImage($source, $destination, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally {
        $graphics.Dispose()
    }
    return $bitmap
}

# Variante foreground adaptative : logo a 55% du canvas, centre, transparent.
function New-ForegroundBitmap {
    param(
        [System.Drawing.Image] $source,
        [int] $edge,
        [double] $innerRatio = 0.55
    )
    $bitmap = New-Object System.Drawing.Bitmap($edge, $edge)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        Set-DrawingQuality $graphics
        $inner = [Math]::Round($edge * $innerRatio)
        $offset = [Math]::Floor(($edge - $inner) / 2)
        $destination = New-Object System.Drawing.Rectangle($offset, $offset, $inner, $inner)
        $srcRect = Get-SquareSourceRect $source
        $graphics.DrawImage($source, $destination, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally {
        $graphics.Dispose()
    }
    return $bitmap
}

function Save-Png {
    param(
        [System.Drawing.Bitmap] $bitmap,
        [string] $path
    )
    $directory = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory | Out-Null
    }
    $stream = New-Object System.IO.MemoryStream
    try {
        $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
        [System.IO.File]::WriteAllBytes($path, $stream.ToArray())
    } finally {
        $stream.Dispose()
    }
}

# Construit l'ICO multi-entrees Windows : chaque image est un PNG encapsule
# (format pris en charge depuis Windows Vista).
#   - entete 6 octets          : reserved=0, type=1, nbEntrees=N ;
#   - repertoire 16 octets/entree : width/height (0 pour 256), colorCount=0,
#     reserved=0, planes=1, bitCount=32, bytesInRes, offset d'image ;
#   - puis les PNG enfilees dans l'ordre des entrees.
function Write-Ico {
    param(
        [System.Drawing.Image] $source,
        [string] $path,
        [int[]] $sizes = @(16, 24, 32, 48, 64, 128, 256)
    )

    $payloads = @()
    foreach ($size in $sizes) {
        # Icônes Windows : logo sans fond (transparent), pas de backgroundColor
        $bitmap = New-LogoBitmap -source $source -edge $size
        try {
            $stream = New-Object System.IO.MemoryStream
            try {
                $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
                $payloads += , @{ Size = $size; Bytes = $stream.ToArray() }
            } finally { $stream.Dispose() }
        } finally { $bitmap.Dispose() }
    }

    $stream = New-Object System.IO.MemoryStream
    $writer = New-Object System.IO.BinaryWriter($stream)
    try {
        $writer.Write([UInt16] 0)                       # reserved
        $writer.Write([UInt16] 1)                       # type : icone
        $writer.Write([UInt16] $payloads.Count)         # nombre d'entrees
        $offset = 6 + 16 * $payloads.Count              # images apres le repertoire
        foreach ($payload in $payloads) {
            $sizeByte = $payload.Size
            if ($sizeByte -eq 256) { $sizeByte = 0 }    # convention ICO : 0 -> 256
            $writer.Write([byte] $sizeByte)             # width
            $writer.Write([byte] $sizeByte)             # height
            $writer.Write([byte] 0)                     # colorCount (sans palette)
            $writer.Write([byte] 0)                     # reserved
            $writer.Write([UInt16] 1)                   # planes
            $writer.Write([UInt16] 32)                  # bitCount
            $writer.Write([UInt32] $payload.Bytes.Length)
            $writer.Write([UInt32] $offset)
            $offset += $payload.Bytes.Length
        }
        foreach ($payload in $payloads) {
            $writer.Write($payload.Bytes)
        }
        $writer.Flush()
        $directory = Split-Path -Parent $path
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory | Out-Null
        }
        [System.IO.File]::WriteAllBytes($path, $stream.ToArray())
    } finally {
        $writer.Dispose()
        $stream.Dispose()
    }
}

function Assert-Ico {
    param([bool] $condition, [string] $message)
    if (-not $condition) { throw "ICO invalide: $message" }
}

# ---------------------------------------------------------- cibles de generation
$resRoot = Join-Path $RepositoryRoot 'android\app\src\main\res'
$windowsDir = Join-Path $RepositoryRoot 'windows\runner\resources'

# Densites Android historiques -> taille du canvas en pixels.
$legacyMap = @{
    'mdpi'    = 48
    'hdpi'    = 72
    'xhdpi'   = 96
    'xxhdpi'  = 144
    'xxxhdpi' = 192
}
# Densites du foreground adaptatif (canvas 108dp a chaque densite).
$foregroundMap = @{
    'mdpi'    = 108
    'hdpi'    = 162
    'xhdpi'   = 216
    'xxhdpi'  = 324
    'xxxhdpi' = 432
}

$written = @()

foreach ($dpi in @('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi')) {
    $target = Join-Path $resRoot ("mipmap-$dpi\ic_launcher.png")
    $bitmap = New-LogoBitmap -source $source -edge $legacyMap[$dpi]
    try { Save-Png -bitmap $bitmap -path $target } finally { $bitmap.Dispose() }
    $written += , @{ Path = $target; Expected = $legacyMap[$dpi] }
}
foreach ($dpi in @('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi')) {
    $target = Join-Path $resRoot ("mipmap-$dpi\ic_launcher_foreground.png")
    $bitmap = New-ForegroundBitmap -source $source -edge $foregroundMap[$dpi]
    try { Save-Png -bitmap $bitmap -path $target } finally { $bitmap.Dispose() }
    $written += , @{ Path = $target; Expected = $foregroundMap[$dpi] }
}

$launchLogo = Join-Path $resRoot 'drawable-nodpi\launch_logo.png'
$bitmap = New-ForegroundBitmap -source $source -edge 512
try { Save-Png -bitmap $bitmap -path $launchLogo } finally { $bitmap.Dispose() }
$written += , @{ Path = $launchLogo; Expected = 512 }

$icoPath = Join-Path $windowsDir 'app_icon.ico'
Write-Ico -source $source -path $icoPath
$source.Dispose()

Write-Output ''
Write-Output '--- Verification des PNG generes (relus au disque) ---'
$pngChecksPassed = $true
foreach ($item in $written) {
    $reloaded = New-Object System.Drawing.Bitmap($item.Path)
    $actualW = $reloaded.Width
    $actualH = $reloaded.Height
    # Transparence : l'icone mobile n'a JAMAIS de fond (coins alpha 0) --
    # coin (0,0) relu au disque, preuve mesuree et pas deduite.
    $cornerAlpha = $reloaded.GetPixel(0, 0).A
    $reloaded.Dispose()
    $ok = ($actualW -eq $item.Expected) -and ($actualH -eq $item.Expected) -and ($cornerAlpha -eq 0)
    if (-not $ok) { $pngChecksPassed = $false }
    $status = 'OK'
    if (-not $ok) { $status = 'ECHEC' }
    Write-Output ("{0,-5} {1}x{2} (attendu {3}x{3})  coin alpha={4} (attendu 0)  {5}" -f $status, $actualW, $actualH, $item.Expected, $cornerAlpha, $item.Path)
}

Write-Output ''
Write-Output '--- Verification de la structure de l ICO (octet par octet) ---'
$icoBytes = [System.IO.File]::ReadAllBytes($icoPath)
$expectedSizes = @(16, 24, 32, 48, 64, 128, 256)
$entryCount = [System.BitConverter]::ToUInt16($icoBytes, 4)

Assert-Ico ($icoBytes[0] -eq 0 -and $icoBytes[1] -eq 0 -and $icoBytes[2] -eq 1 -and $icoBytes[3] -eq 0) 'les 4 premiers octets doivent etre 00 00 01 00'
Assert-Ico ($entryCount -eq $expectedSizes.Count) ("nombre d entrees " + $entryCount + " != " + $expectedSizes.Count)

$previousEnd = 6 + 16 * $entryCount
for ($i = 0; $i -lt $entryCount; $i++) {
    $base = 6 + 16 * $i
    $widthByte = $icoBytes[$base]
    $heightByte = $icoBytes[$base + 1]
    $planes = [System.BitConverter]::ToUInt16($icoBytes, $base + 4)
    $bitCount = [System.BitConverter]::ToUInt16($icoBytes, $base + 6)
    $bytesInRes = [System.BitConverter]::ToUInt32($icoBytes, $base + 8)
    $imageOffset = [System.BitConverter]::ToUInt32($icoBytes, $base + 12)
    $size = $expectedSizes[$i]
    $expectedSizeByte = $size
    if ($expectedSizeByte -eq 256) { $expectedSizeByte = 0 }
    Assert-Ico ($widthByte -eq $expectedSizeByte -and $heightByte -eq $expectedSizeByte) ("entree " + $i + ": taille attendue " + $size)
    Assert-Ico ($planes -eq 1 -and $bitCount -eq 32) ("entree " + $i + ": planes=1 bitCount=32 attendus")
    Assert-Ico ($imageOffset -eq $previousEnd) ("entree " + $i + ": offset croissant et contiguous (ici " + $imageOffset + ", attendu " + $previousEnd + ")")
    Assert-Ico ($imageOffset + 8 -le $icoBytes.Length) ("entree " + $i + ": offset dans le fichier")
    Assert-Ico ($icoBytes[$imageOffset] -eq 0x89 -and $icoBytes[$imageOffset + 1] -eq 0x50 -and
        $icoBytes[$imageOffset + 2] -eq 0x4E -and $icoBytes[$imageOffset + 3] -eq 0x47 -and
        $icoBytes[$imageOffset + 4] -eq 0x0D -and $icoBytes[$imageOffset + 5] -eq 0x0A) ("entree " + $i + ": payload pas un PNG (attendu signature 89 50 4E 47 0D 0A)")
    $previousEnd = $imageOffset + $bytesInRes
    Write-Output ("{0,4}px  planes={1} bitCount={2}  octets={3,7}  offset={4,8}  PNG ok" -f $size, $planes, $bitCount, $bytesInRes, $imageOffset)
}
Assert-Ico ($previousEnd -eq $icoBytes.Length) ("fin de fichier : " + $icoBytes.Length + " != " + $previousEnd + " (dernier offset + taille)")
Write-Output ("Fichier: {0} octets ; {1} entrees valides." -f $icoBytes.Length, $entryCount)

if (-not $pngChecksPassed) {
    throw 'generate_app_icons: au moins un PNG genere a une dimension inattendue ou avec un coin opaque (fond non autorise).'
}
Write-Output ''
Write-Output 'generate_app_icons: generation complete et verifiee.'
