$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$art = 'C:\Users\user\.gemini\antigravity\brain\29ec35dd-5b27-4e5a-a891-c5a395f10fcb'

$files = @{
    'mazaq-filter-1.jpg'   = "$art\mazaaq_coffee_pouch_1797589955151.jpg"
    'mazaq-espresso-1.jpg' = "$art\mazaaq_coffee_bag_1797589953215.jpg"
    'mazaq-arabic-1.jpg'   = "$art\mazaaq_qahwa_pouch_1797589965446.jpg"
    'mazaq-gear-1.jpg'     = "$art\mazaaq_v60_ecommerce_studio_1797590244287.jpg"
}

foreach ($name in $files.Keys) {
    Copy-Item $files[$name] (Join-Path $root "store-data\images\$name") -Force
    Copy-Item $files[$name] (Join-Path $root "src\Presentation\Nop.Web\Themes\Nafas\Content\images\perfumes\$name") -Force
}

$con = [System.Data.SqlClient.SqlConnection]::new('Server=localhost;Database=MazaqStore;Integrated Security=True;TrustServerCertificate=True')
$con.Open()
try {
    $groups = @(
        @{ file = 'mazaq-filter-1.jpg';   from = 1;  to = 15; slug = 'filter-coffee' },
        @{ file = 'mazaq-espresso-1.jpg'; from = 16; to = 30; slug = 'espresso-beans' },
        @{ file = 'mazaq-arabic-1.jpg';   from = 31; to = 45; slug = 'arabic-coffee' },
        @{ file = 'mazaq-gear-1.jpg';     from = 46; to = 60; slug = 'brewing-gear' }
    )
    foreach ($g in $groups) {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $root "store-data\images\$($g.file)"))
        $skus = ($g.from..$g.to | ForEach-Object { "'MAZAAQ-$($_.ToString('000'))'" }) -join ','
        $cmd = $con.CreateCommand()
        $cmd.CommandText = @"
UPDATE pb SET pb.BinaryData = @data
FROM PictureBinary pb
JOIN Product_Picture_Mapping ppm ON ppm.PictureId = pb.PictureId
JOIN Product p ON p.Id = ppm.ProductId
WHERE p.Sku IN ($skus);
UPDATE pic SET pic.IsNew = 1, pic.SeoFilename = CASE WHEN pic.SeoFilename LIKE '%-v2' THEN pic.SeoFilename ELSE LEFT(ISNULL(pic.SeoFilename,'coffee'), 350) + '-v2' END
FROM Picture pic
JOIN Product_Picture_Mapping ppm ON ppm.PictureId = pic.Id
JOIN Product p ON p.Id = ppm.ProductId
WHERE p.Sku IN ($skus);
UPDATE pb SET pb.BinaryData = @data
FROM PictureBinary pb
JOIN Category c ON c.PictureId = pb.PictureId
JOIN UrlRecord u ON u.EntityId = c.Id AND u.EntityName = 'Category' AND u.Slug = '$($g.slug)';
UPDATE pic SET pic.IsNew = 1, pic.SeoFilename = CASE WHEN pic.SeoFilename LIKE '%-v2' THEN pic.SeoFilename ELSE LEFT(ISNULL(pic.SeoFilename,'coffee'), 350) + '-v2' END
FROM Picture pic
JOIN Category c ON c.PictureId = pic.Id
JOIN UrlRecord u ON u.EntityId = c.Id AND u.EntityName = 'Category' AND u.Slug = '$($g.slug)';
"@
        $null = $cmd.Parameters.AddWithValue('@data', $bytes)
        $updated = $cmd.ExecuteNonQuery()
        $cmd.Dispose()
        Write-Output "Updated $updated picture rows for $($g.file)"
    }
} finally {
    $con.Dispose()
}

Get-ChildItem (Join-Path $root 'src\Presentation\Nop.Web\wwwroot\images\thumbs') -File -ErrorAction SilentlyContinue | Remove-Item -Force
Write-Output 'Done! Restart the app (Shift+F5 then F5) and refresh browser (Ctrl+F5).'
