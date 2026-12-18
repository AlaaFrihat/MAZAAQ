param([string]$Server = 'localhost', [string]$Database = 'NafasStore')
$ErrorActionPreference = 'Stop'
if ($Database -in @('master','model','msdb','tempdb')) { throw 'Choose a new nopCommerce application database.' }
$projectRoot = Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Web.Extensions
function Read-JsonHashtable([string]$Path) {
    $ser = [System.Web.Script.Serialization.JavaScriptSerializer]::new()
    $ser.MaxJsonLength = 67108864
    return $ser.DeserializeObject([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8))
}
$catalog = [IO.File]::ReadAllText((Join-Path $projectRoot 'store-data/catalog.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
$arabicNotes = Read-JsonHashtable (Join-Path $PSScriptRoot 'arabic-notes.json')
$connection = [System.Data.SqlClient.SqlConnection]::new("Server=$Server;Database=$Database;Integrated Security=True;TrustServerCertificate=True")
$connection.Open()
$transaction = $connection.BeginTransaction()
function Query([string]$Sql, [hashtable]$Params = @{}) {
    $command = $connection.CreateCommand(); $command.Transaction = $transaction; $command.CommandText = $Sql
    foreach ($key in $Params.Keys) { $value = $Params[$key]; if ($null -eq $value) { $value = [DBNull]::Value }; $null = $command.Parameters.AddWithValue("@$key", $value) }
    $table = [System.Data.DataTable]::new(); $reader = $command.ExecuteReader()
    try { $table.Load($reader) } finally { $reader.Dispose(); $command.Dispose() }
    return ,$table
}
$schemas = @{}
function InsertRow([string]$Table, [hashtable]$Values) {
    if (!$schemas.ContainsKey($Table)) {
        $schemas[$Table] = Query 'SELECT c.name,t.name AS datatype,c.is_nullable FROM sys.columns c JOIN sys.types t ON c.user_type_id=t.user_type_id WHERE c.object_id=OBJECT_ID(@table) AND c.is_identity=0 AND c.is_computed=0' @{table=$Table}
    }
    $all = @{}
    foreach ($column in $schemas[$Table].Rows) {
        if ($Values.ContainsKey($column.name)) { $all[$column.name] = $Values[$column.name] }
        elseif (!$column.is_nullable) {
            $all[$column.name] = switch ($column.datatype) {
                { $_ -in 'datetime','datetime2','date' } { [DateTime]::UtcNow; break }
                'uniqueidentifier' { [Guid]::NewGuid(); break }
                { $_ -in 'nvarchar','varchar','nchar','char','text','ntext' } { ''; break }
                default { 0 }
            }
        }
    }
    $names = @($all.Keys)
    $columns = ($names | ForEach-Object { "[$_]" }) -join ','
    $parameters = ($names | ForEach-Object { "@$_" }) -join ','
    $result = Query "INSERT INTO [$Table] ($columns) OUTPUT INSERTED.Id VALUES ($parameters)" $all
    return [int]$result.Rows[0][0]
}
function Setting([string]$Name,[string]$Value) {
    $null = Query 'IF EXISTS(SELECT 1 FROM Setting WHERE Name=@name AND StoreId=0) UPDATE Setting SET Value=@value WHERE Name=@name AND StoreId=0 ELSE INSERT INTO Setting(Name,Value,StoreId) VALUES(@name,@value,0)' @{name=$Name.ToLowerInvariant();value=$Value}
}
function Localize([string]$Group,[int]$Id,[string]$Key,[string]$Value,[int]$LanguageId=$script:arabicId) {
    $null = Query 'IF EXISTS(SELECT 1 FROM LocalizedProperty WHERE EntityId=@id AND LocaleKeyGroup=@grp AND LocaleKey=@key AND LanguageId=@lang) UPDATE LocalizedProperty SET LocaleValue=@value WHERE EntityId=@id AND LocaleKeyGroup=@grp AND LocaleKey=@key AND LanguageId=@lang ELSE INSERT INTO LocalizedProperty(EntityId,LocaleKeyGroup,LocaleKey,LocaleValue,LanguageId) VALUES(@id,@grp,@key,@value,@lang)' @{id=$Id;grp=$Group;key=$Key;value=$Value;lang=$LanguageId}
}
function Resource([string]$Name,[string]$Value,[int]$LanguageId) {
    $null = Query 'IF EXISTS(SELECT 1 FROM LocaleStringResource WHERE ResourceName=@name AND LanguageId=@lang) UPDATE LocaleStringResource SET ResourceValue=@value WHERE ResourceName=@name AND LanguageId=@lang ELSE INSERT INTO LocaleStringResource(ResourceName,ResourceValue,LanguageId) VALUES(@name,@value,@lang)' @{name=$Name;value=$Value;lang=$LanguageId}
}
function Slug([string]$Entity,[int]$Id,[string]$Value) {
    $null = Query 'IF NOT EXISTS(SELECT 1 FROM UrlRecord WHERE EntityId=@id AND EntityName=@entity AND LanguageId=0) INSERT INTO UrlRecord(EntityId,EntityName,Slug,IsActive,LanguageId) VALUES(@id,@entity,@slug,1,0)' @{id=$Id;entity=$Entity;slug=$Value}
}
function Topic([string]$SystemName,[string]$Title,[string]$Body,[string]$TitleAr,[string]$BodyAr) {
    $result = Query 'SELECT Id FROM Topic WHERE SystemName=@name' @{name=$SystemName}
    if ($result.Rows.Count) { $id=[int]$result.Rows[0][0]; $null=Query 'UPDATE Topic SET Title=@title,Body=@body,Published=1 WHERE Id=@id' @{title=$Title;body=$Body;id=$id} }
    else { $id=InsertRow 'Topic' @{SystemName=$SystemName;Title=$Title;Body=$Body;Published=1;TopicTemplateId=1;IncludeInSitemap=1} }
    Localize 'Topic' $id 'Title' $TitleAr; Localize 'Topic' $id 'Body' $BodyAr
    Slug 'Topic' $id $SystemName.ToLowerInvariant()
}
try {
    $english = Query "SELECT TOP 1 Id FROM Language WHERE LanguageCulture LIKE 'en-%'"
    if (!$english.Rows.Count) { throw 'Complete the nopCommerce installer with English and no sample data before importing ABAQ.' }
    $englishId = [int]$english.Rows[0][0]
    $arabic = Query "SELECT Id FROM Language WHERE LanguageCulture='ar-JO'"
    $script:arabicId = if ($arabic.Rows.Count) { [int]$arabic.Rows[0][0] } else {
        InsertRow 'Language' @{Name='العربية';LanguageCulture='ar-JO';UniqueSeoCode='ar';FlagImageFileName='jo.png';Rtl=1;Published=1;DisplayOrder=0}
    }
    $jod = Query "SELECT Id FROM Currency WHERE CurrencyCode='JOD'"
    $jodId = if ($jod.Rows.Count) { [int]$jod.Rows[0][0] } else {
        InsertRow 'Currency' @{Name='Jordanian Dinar';CurrencyCode='JOD';Rate=1;DisplayLocale='en-JO';CustomFormatting='0.000 JOD';Published=1;DisplayOrder=0}
    }
    $seedResources = Read-JsonHashtable (Join-Path $projectRoot 'store-data/localization/ar-JO.json')
    $resourceTable = [System.Data.DataTable]::new()
    $null = $resourceTable.Columns.Add('ResourceName', [string])
    $null = $resourceTable.Columns.Add('ResourceValue', [string])
    foreach ($entry in $seedResources.GetEnumerator()) { $null = $resourceTable.Rows.Add([string]$entry.Key, [string]$entry.Value) }
    $null = Query 'CREATE TABLE #AbaqArabicSeed(ResourceName nvarchar(400) NOT NULL,ResourceValue nvarchar(max) NOT NULL)'
    $bulk = [System.Data.SqlClient.SqlBulkCopy]::new($connection, [System.Data.SqlClient.SqlBulkCopyOptions]::Default, $transaction)
    try { $bulk.DestinationTableName='#AbaqArabicSeed'; $bulk.WriteToServer($resourceTable) } finally { $bulk.Dispose(); $resourceTable.Dispose() }
    $null = Query 'UPDATE target SET ResourceValue=seed.ResourceValue FROM LocaleStringResource target JOIN #AbaqArabicSeed seed ON seed.ResourceName=target.ResourceName WHERE target.LanguageId=@lang; INSERT INTO LocaleStringResource(ResourceName,ResourceValue,LanguageId) SELECT seed.ResourceName,seed.ResourceValue,@lang FROM #AbaqArabicSeed seed WHERE NOT EXISTS(SELECT 1 FROM LocaleStringResource target WHERE target.ResourceName=seed.ResourceName AND target.LanguageId=@lang)' @{lang=$script:arabicId}
    $seedSettings = Read-JsonHashtable (Join-Path $projectRoot 'store-data/store-settings.json')
    foreach ($entry in $seedSettings.GetEnumerator()) { Setting $entry.Key $entry.Value }
    $storeId = [int](Query 'SELECT TOP 1 Id FROM Store ORDER BY Id').Rows[0][0]
    $null = Query "UPDATE Store SET Name=N'MAZAAQ | مَذاق',CompanyName=N'MAZAAQ | مَذاق',Url='http://localhost:5090/',SslEnabled=0,DefaultLanguageId=@lang,DefaultTitle='MAZAAQ — Coffee roasted for your ritual',DefaultMetaDescription='Explore filter coffee, espresso beans, Arabic coffee and brewing gear at MAZAAQ. Find your coffee with our AI coffee finder.',HomepageTitle='Find your ideal roast',HomepageDescription='Discover specialty coffee at MAZAAQ.' WHERE Id=@id; UPDATE Currency SET Published=CASE WHEN Id=@jod THEN 1 ELSE 0 END; UPDATE Currency SET Rate=1,CustomFormatting='0.000 JOD',DisplayLocale='en-JO' WHERE Id=@jod; UPDATE Language SET Published=1,DisplayOrder=CASE WHEN Id=@lang THEN 0 ELSE 1 END;" @{lang=$script:arabicId;id=$storeId;jod=$jodId}
    Localize 'Store' $storeId 'Name' 'مَذاق | MAZAAQ'
    Localize 'Store' $storeId 'DefaultTitle' 'مَذاق — قهوة تليق بمزاجك'
    Localize 'Store' $storeId 'HomepageTitle' 'اكتشف قهوتك المفضلة'
    Localize 'Store' $storeId 'HomepageDescription' 'قهوة فلتر وإسبريسو وقهوة عربية وأدوات تحضير. اكتشف اختيارك مع مستشار مَذاق الذكي.'
    $null = Query "UPDATE Product SET Published=0, ShowOnHomepage=0, Deleted=1 WHERE Sku LIKE 'NAFAS-%'; UPDATE Category SET Published=0, ShowOnHomepage=0, Deleted=1 WHERE Id IN (SELECT EntityId FROM UrlRecord WHERE EntityName='Category' AND Slug IN ('woody-perfumes','floral-perfumes','fresh-perfumes','amber-perfumes'));"
    foreach ($entry in @{
        'storeinformationsettings.defaultstoretheme'='Nafas'; 'currencysettings.primarystorecurrencyid'="$jodId";
        'currencysettings.primaryexchangeratecurrencyid'="$jodId"; 'currencysettings.autoupdateenabled'='False';
        'localizationsettings.useimagesforlanguageselection'='False'; 'localizationsettings.automaticallydetectlanguage'='False';
        'localizationsettings.seofriendlyurlsforlanguagesenabled'='False';
        'catalogsettings.showbestsellersonhomepage'='False'; 'catalogsettings.showproductsfromsubcategories'='True';
        'catalogsettings.homepageproductsnumber'='8'; 'catalogsettings.productreviewsmustbeapproved'='True';
        'commonsettings.displayjavascriptdisabledwarning'='True'; 'seosettings.defaulttitle'='MAZAAQ | مَذاق';
        'shippingsettings.allowpickupinstore'='False'; 'shippingsettings.freeshippingoverxenabled'='True';
        'shippingsettings.freeshippingoverxvalue'='100'; 'shippingsettings.freeshippingoverxincludingtax'='True';
        'shippingsettings.activeshippingratecomputationmethodsystemnames'='Shipping.FixedByWeightByTotal';
        'paymentsettings.activepaymentmethodsystemnames'='Payments.CheckMoneyOrder,Payments.NafasSandbox';
        'paymentsettings.bypasspaymentmethodselectionifonlyone'='True';
        'checkmoneyorderpaymentsettings.descriptiontext'='<p>الدفع عند الاستلام — طلب تجريبي للمشروع الدراسي، ولا يتم تحصيل أي مبلغ أو شحن منتجات فعلية.</p><p>Cash on delivery — educational demonstration. No money is collected and no real shipment is made.</p>';
        'checkmoneyorderpaymentsettings.additionalfee'='0'; 'checkmoneyorderpaymentsettings.shippableproductrequired'='False';
        'ordersettings.termsofserviceonshoppingcartpage'='True'; 'customersettings.usernamesenabled'='False';
        'taxsettings.shippingistaxable'='False'; 'taxsettings.paymentmethodadditionalfeeistaxable'='False';
        'fixedbyweightbytotalsettings.shippingbyweightbytotalenabled'='False'
        'widgetsettings.activewidgetsystemnames'=''
    }.GetEnumerator()) { Setting $entry.Key $entry.Value }
    $categoryIds = @{}
    foreach ($group in $catalog.categories) {
        $existing = Query "SELECT EntityId FROM UrlRecord WHERE EntityName='Category' AND Slug=@slug AND LanguageId=0" @{slug=$group.slug}
        if ($existing.Rows.Count) { $categoryId = [int]$existing.Rows[0][0] }
        else { $categoryId=InsertRow 'Category' @{Name=$group.name;Description="<p>$($group.en). Explore the MAZAAQ collection.</p>";CategoryTemplateId=1;PageSize=12;PageSizeOptions='12,24,36';AllowCustomersToSelectPageSize=1;ShowOnHomepage=1;Published=1;DisplayOrder=$categoryIds.Count;PriceRangeFiltering=1;PriceTo=200} }
        Slug 'Category' $categoryId $group.slug
        Localize 'Category' $categoryId 'Name' $group.ar
        Localize 'Category' $categoryId 'Description' "<p>$($group.notes). اكتشف مجموعة مَذاق واختر القهوة الأقرب لذوقك.</p>"
        $categoryIds[$group.slug]=$categoryId
    }
    $index=0
    foreach ($product in $catalog.products) {
        $existing=Query 'SELECT Id FROM Product WHERE Sku=@sku' @{sku=$product.sku}
        $notes=[System.Net.WebUtility]::HtmlEncode(($product.notes -join ', '))
        $translatedNotes = ($product.notes | ForEach-Object { if ($arabicNotes.ContainsKey($_)) { $arabicNotes[$_] } else { $_ } }) -join '، '
        $descriptionAr = $product.descriptionAr.Replace(($product.notes -join '، '), $translatedNotes)
        $name=[System.Net.WebUtility]::HtmlEncode($product.name)
        $en="<p>$([System.Net.WebUtility]::HtmlEncode($product.descriptionEn))</p><h3>Coffee profile</h3><ul><li>Origin / Brand: $([System.Net.WebUtility]::HtmlEncode($product.brand))</li><li>Collection: $($product.family) / $($product.subfamily)</li><li>Notes & Specs: $notes</li><li>Roast / Type: $($product.gender)</li></ul><p>Prices and availability are demonstration values for this MAZAAQ specialty coffee store.</p>"
        $ar="<p>$([System.Net.WebUtility]::HtmlEncode($descriptionAr))</p><h3>ملف القهوة والمواصفات</h3><ul><li>المصدر / العلامة: $([System.Net.WebUtility]::HtmlEncode($product.brand))</li><li>الإيحاءات والمواصفات: $translatedNotes</li></ul><p>الأسعار والمخزون تجريبيان لمتجر مَذاق للقهوة المختصة.</p>"
        if ($existing.Rows.Count) { $productId=[int]$existing.Rows[0][0] }
        else {
            $productId=InsertRow 'Product' @{Name=$product.name;Sku=$product.sku;ProductTypeId=5;VisibleIndividually=1;ProductTemplateId=1;ShortDescription=$product.descriptionEn;FullDescription=$en;Published=1;ShowOnHomepage=($index % 8 -eq 0);AllowCustomerReviews=1;IsShipEnabled=1;IsTaxExempt=1;ManageInventoryMethodId=1;StockQuantity=25;DisplayStockAvailability=1;MinStockQuantity=2;OrderMinimumQuantity=1;OrderMaximumQuantity=10;Price=[decimal]$product.price;Weight=[decimal]0.4;MarkAsNew=($index -lt 4);DisplayOrder=$index}
        }
        $slug=($product.name.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD) -replace '\p{M}','' -replace '[^a-z0-9]+','-').Trim('-')
        Slug 'Product' $productId "$slug-$($product.sku.ToLowerInvariant())"
        Localize 'Product' $productId 'Name' $product.name
        Localize 'Product' $productId 'ShortDescription' $descriptionAr
        Localize 'Product' $productId 'FullDescription' $ar
        $categoryId=$categoryIds[$product.category]
        if (!(Query 'SELECT Id FROM Product_Category_Mapping WHERE ProductId=@id AND CategoryId=@cat' @{id=$productId;cat=$categoryId}).Rows.Count) { $null=InsertRow 'Product_Category_Mapping' @{ProductId=$productId;CategoryId=$categoryId;DisplayOrder=$index} }
        $picture=(Query 'SELECT TOP 1 PictureId FROM Product_Picture_Mapping WHERE ProductId=@id ORDER BY DisplayOrder' @{id=$productId})
        if ($picture.Rows.Count) { $pictureId=[int]$picture.Rows[0][0] }
        else {
            $pictureId=InsertRow 'Picture' @{MimeType='image/jpeg';SeoFilename=$slug;AltAttribute=$product.name;TitleAttribute=$product.name;IsNew=1}
            $bytes=[IO.File]::ReadAllBytes((Join-Path $projectRoot "store-data/$($product.image)"))
            $null=InsertRow 'PictureBinary' @{PictureId=$pictureId;BinaryData=$bytes}
            $null=InsertRow 'Product_Picture_Mapping' @{PictureId=$pictureId;ProductId=$productId;DisplayOrder=0}
        }
        if ($index % 15 -eq 0) { $null=Query 'UPDATE Category SET PictureId=@picture WHERE Id=@id' @{picture=$pictureId;id=$categoryId} }
        $index++
    }
    $shipping=Query 'SELECT TOP 1 Id FROM ShippingMethod ORDER BY DisplayOrder,Id'
    $shippingId=if ($shipping.Rows.Count) { [int]$shipping.Rows[0][0] } else { InsertRow 'ShippingMethod' @{Name='Jordan delivery';DisplayOrder=0} }
    $null=Query "UPDATE ShippingMethod SET Name='Jordan delivery',Description='Demo delivery within Jordan. Free on orders of 100 JOD or more.',DisplayOrder=0 WHERE Id=@id" @{id=$shippingId}
    Localize 'ShippingMethod' $shippingId 'Name' 'توصيل داخل الأردن'
    Localize 'ShippingMethod' $shippingId 'Description' 'توصيل تجريبي داخل الأردن. مجاني للطلبات بقيمة ١٠٠ دينار أو أكثر.'
    $null=Query "DELETE FROM ShippingMethodRestrictions WHERE ShippingMethod_Id IN (SELECT Id FROM ShippingMethod WHERE Id<>@id AND Name IN ('Next Day Air','2nd Day Air')); DELETE FROM ShippingMethod WHERE Id<>@id AND Name IN ('Next Day Air','2nd Day Air')" @{id=$shippingId}
    Setting "ShippingRateComputationMethod.FixedByWeightByTotal.Rate.ShippingMethodId$shippingId" '3'
    Setting "ShippingRateComputationMethod.FixedByWeightByTotal.TransitDays.ShippingMethodId$shippingId" '2'
    $jordanId=[int](Query "SELECT Id FROM Country WHERE TwoLetterIsoCode='JO'").Rows[0][0]
    $null=Query 'UPDATE Country SET AllowsShipping=CASE WHEN Id=@id THEN 1 ELSE 0 END' @{id=$jordanId}
    Resource 'Plugins.Payment.CheckMoneyOrder.PaymentMethodDescription' 'Cash on delivery (demo)' $englishId
    Resource 'Plugins.Payment.CheckMoneyOrder.PaymentMethodDescription' 'الدفع عند الاستلام (تجريبي)' $script:arabicId
    Resource 'Search.SearchBox.Tooltip' 'ابحث عن قهوة أو أداة تحضير' $script:arabicId
    Resource 'Search.SearchBox.Text.Label' 'ابحث عن قهوة أو أداة تحضير' $script:arabicId
    Resource 'Pdf.Address.Name' 'الاسم' $script:arabicId
    Resource 'Pdf.Product.Name' 'المنتج' $script:arabicId
    Resource 'Wishlist' 'المفضلة' $script:arabicId
    foreach ($discount in @(@{code='MAZAAQ10';name='MAZAAQ 10% welcome';percent=1;value=10;amount=0},@{code='MAZAAQ5';name='MAZAAQ 5 JOD';percent=0;value=0;amount=5})) {
        if (!(Query 'SELECT Id FROM Discount WHERE CouponCode=@code' @{code=$discount.code}).Rows.Count) { $null=InsertRow 'Discount' @{Name=$discount.name;CouponCode=$discount.code;DiscountTypeId=20;UsePercentage=$discount.percent;DiscountPercentage=$discount.value;DiscountAmount=$discount.amount;RequiresCouponCode=1;IsActive=1;LimitationTimes=1} }
    }
    Topic 'AboutUs' 'About MAZAAQ' '<p>MAZAAQ is a specialty coffee roastery and boutique created in Jordan. Explore filter roasts, espresso beans, traditional Arabic coffee, and brewing gear, and find a personal match with our local AI coffee finder.</p><p>This project demonstrates nopCommerce. Prices, stock, orders and delivery are for demonstration only.</p>' 'عن مَذاق' '<p>مَذاق محمصة ومتجر قهوة مختصة أُنشئ في الأردن. استكشف محاصيل الفلتر والإسبريسو والقهوة العربية وأدوات التحضير، واكتشف ما يناسب ذوقك مع مستشارنا الذكي المحلي.</p><p>الأسعار والمخزون والطلبات والتوصيل تجريبية.</p>'
    Topic 'ShippingInfo' 'Delivery & returns' '<p>Demonstration delivery within Jordan: 3.000 JOD, free from 100.000 JOD. Estimated demonstration delivery: 2–4 business days. Cash on delivery is an offline demonstration; no real shipments or payments are made.</p>' 'التوصيل والإرجاع' '<p>توصيل تجريبي داخل الأردن: ٣ دنانير، ومجاني للطلبات من ١٠٠ دينار. المدة التقديرية التجريبية ٢–٤ أيام عمل. الدفع عند الاستلام للتجربة فقط؛ لا تُشحن منتجات ولا تُحصّل مبالغ فعلية.</p>'
    Topic 'PrivacyInfo' 'Privacy' '<p>This local store stores the account, address and order information you enter in its local database. The coffee finder processes your preferences using Ollama on the host computer; it does not send them to a paid AI service.</p>' 'الخصوصية' '<p>يخزّن هذا المتجر المحلي معلومات الحساب والعنوان والطلبات التي تدخلها في قاعدة بيانات محلية. يعالج مستشار القهوة تفضيلاتك باستخدام Ollama على جهاز التشغيل، ولا يرسلها إلى خدمة ذكاء اصطناعي مدفوعة.</p>'
    Topic 'ConditionsOfUse' 'Terms of use' '<p>MAZAAQ is an e-commerce demonstration. Prices, inventory, orders and delivery are illustrative. Submitting an order does not create a real purchase or payment.</p>' 'شروط الاستخدام' '<p>مَذاق متجر إلكتروني تجريبي. الأسعار والمخزون والطلبات والتوصيل للتوضيح فقط. إرسال طلب لا ينشئ عملية شراء أو دفع حقيقية.</p>'
    $transaction.Commit()
    Write-Output "Imported $index products, $($categoryIds.Count) categories. JOD configured. Administrator credentials preserved. Restart the app to clear cached settings."
} catch { $transaction.Rollback(); throw } finally { $connection.Dispose() }
