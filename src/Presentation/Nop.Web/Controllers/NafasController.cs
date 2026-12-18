using Nop.Services.Common.Pdf;
using PdfRpt.Core.Contracts;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc;
using Nop.Core;
using Nop.Core.Domain.Catalog;
using Nop.Services.Catalog;
using Nop.Services.Localization;
using Nop.Services.Media;
using Nop.Services.Seo;
using Nop.Web.Factories;

namespace Nop.Web.Controllers;

/// <summary>Locally hosted neural semantic retrieval over the live perfume catalog.</summary>
public class NafasController(
    IProductService productService,
    ICategoryService categoryService,
    IUrlRecordService urlRecordService,
    IPictureService pictureService,
    ILocalizationService localizationService,
    IProductModelFactory productModelFactory,
    IStoreContext storeContext,
    ILogger<NafasController> logger) : BasePublicController
{
    [HttpGet("/nafas/sample-invoice")]
    [ResponseCache(Duration = 300, VaryByHeader = "Cookie")]
    public async Task<IActionResult> SampleInvoice([FromServices] IWorkContext context)
    {
        var language = await context.GetWorkingLanguageAsync();
        var ar = language.Rtl;
        var address = ar ? "عمّان، الأردن" : "Amman, Jordan";
        var sample = ar ? "نموذج تجريبي" : "Sample only";
        var document = new InvoiceDocument
        {
            Language = language, FontName = ar ? "Vazirmatn" : "OpenSans", FontSize = 10,
            ImageTargetSize = 60, PageSize = PdfPageSize.A4, OrderNumberText = "DEMO-001",
            OrderDateUser = DateTime.Today.ToString("yyyy-MM-dd"), StoreUrl = "http://localhost:5090",
            BillingAddress = new() { Name = sample, AddressLine = address, PaymentMethod = "PayPal Sandbox" },
            ShippingAddress = new() { Name = sample, AddressLine = address, ShippingMethod = ar ? "توصيل محلي" : "Local delivery" },
            Products = [new() { Name = "Ethiopian Yirgacheffe V60", Price = "12.000 JOD", Quantity = "1", Total = "12.000 JOD" }],
            Totals = new() { SubTotal = "12.000 JOD", Discount = "-1.200 JOD", Shipping = "3.000 JOD", OrderTotal = "13.800 JOD" },
            OrderNotes = [], CheckoutAttributes = sample, FooterTextColumn1 = [sample], FooterTextColumn2 = ["MAZAAQ"],
            GetResourceAsync = (key, id) => localizationService.GetResourceAsync(key, id)
        };
        using var stream = new MemoryStream();
        document.Generate(stream);
        return File(stream.ToArray(), "application/pdf");
    }

    private static readonly HttpClient AiClient = new() { Timeout = TimeSpan.FromSeconds(80) };
    private static readonly SemaphoreSlim IndexLock = new(1, 1);
    private static readonly SemaphoreSlim RequestSlots = new(2, 2);
    private static string _indexKey;
    private static float[][] _indexVectors;
    private static readonly string[] CategorySlugs = ["filter-coffee", "espresso-beans", "arabic-coffee", "brewing-gear"];

    [HttpGet("coffee-finder")]
    [HttpGet("fragrance-finder")]
    public IActionResult Index() => View();

    [HttpGet("coffee")]
    [HttpGet("perfumes")]
    public async Task<IActionResult> Catalog()
    {
        var store = await storeContext.GetCurrentStoreAsync();
        var products = await productService.SearchProductsAsync(pageSize: 200, storeId: store.Id, visibleIndividuallyOnly: true);
        return View(await productModelFactory.PrepareProductOverviewModelsAsync(products));
    }

    [HttpPost("nafas/recommend")]
    [ValidateAntiForgeryToken]
    [RequestSizeLimit(16384)]
    public async Task<IActionResult> Recommend(string query, decimal? budget, string category, string language, CancellationToken cancellationToken, bool chat = false)
    {
        var ar = language == "ar";
        if (string.IsNullOrWhiteSpace(query) || query.Trim().Length < 3 || query.Length > 500 || budget is <= 0 or > 10000 ||
            (!string.IsNullOrEmpty(category) && !CategorySlugs.Contains(category)))
            return BadRequest(new { message = ar ? "اكتب تفضيلاتك (٣–٥٠٠ حرف) وحدّد ميزانية موجبة بالدينار." : "Describe your preferences in 3–500 characters and use a positive JOD budget." });

        if (!await RequestSlots.WaitAsync(0, cancellationToken))
            return StatusCode(429, new { message = ar ? "المساعد مشغول الآن. جرّب بعد لحظات." : "The assistant is busy. Please try again shortly." });

        try
        {
            // Published products are searched through nopCommerce so ACL/store visibility still applies.
            var store = await storeContext.GetCurrentStoreAsync();
            var allProducts = (await productService.SearchProductsAsync(pageSize: 200, storeId: store.Id, visibleIndividuallyOnly: true))
                .Where(p => p.Sku?.StartsWith("MAZAAQ-", StringComparison.Ordinal) == true && !p.DisableBuyButton && !p.CallForPrice &&
                    (p.ManageInventoryMethodId == 0 || p.StockQuantity > 0))
                .OrderBy(p => p.Id).ToList();
            var eligibleIds = allProducts.Select(p => p.Id).ToHashSet();
            if (!string.IsNullOrEmpty(category))
            {
                int? categoryId = null;
                foreach (var c in await categoryService.GetAllCategoriesAsync(store.Id))
                    if (await urlRecordService.GetSeNameAsync(c, 0) == category) { categoryId = c.Id; break; }
                if (!categoryId.HasValue) eligibleIds.Clear();
                else eligibleIds.IntersectWith((await productService.SearchProductsAsync(pageSize: 200, storeId: store.Id,
                    categoryIds: [categoryId.Value], visibleIndividuallyOnly: true)).Select(p => p.Id));
            }
            var candidates = allProducts.Where(p => eligibleIds.Contains(p.Id) && (!budget.HasValue || p.Price <= budget.Value)).ToList();
            if (candidates.Count == 0)
                return Json(new { message = ar ? "ما لقينا قهوة ضمن هالميزانية والمجموعة. جرّب ترفع الميزانية أو تختار كل الأقسام." : "No coffee matches this budget and category. Try a higher budget or any category.", products = Array.Empty<object>() });

            // EmbeddingGemma's query/document prefixes distinguish retrieval roles. No keyword fallback is called AI.
            var documents = allProducts.Select(p => $"title: {p.Name} | text: {PlainText(p.ShortDescription)} {PlainText(p.FullDescription).Split("Photograph shows")[0]}").ToArray();
            var key = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join('\n', documents))));
            float[][] vectors;
            await IndexLock.WaitAsync(cancellationToken);
            try
            {
                if (_indexKey != key)
                {
                    _indexVectors = await EmbedAsync(documents, cancellationToken);
                    _indexKey = key;
                }
                vectors = _indexVectors;
            }
            finally { IndexLock.Release(); }
            var queryVector = (await EmbedAsync([$"task: search result | query: {query.Trim()}"], cancellationToken))[0];
            var top = allProducts.Select((p, i) => new { Product = p, Score = Cosine(queryVector, vectors[i]) })
                .Where(p => candidates.Any(c => c.Id == p.Product.Id))
                .OrderByDescending(p => p.Score).Take(chat ? 9 : 3).ToList();
            var products = new List<object>();
            foreach (var item in top)
            {
                var product = item.Product;
                var picture = (await pictureService.GetPicturesByProductIdAsync(product.Id, 1)).FirstOrDefault();
                var image = await pictureService.GetPictureUrlAsync(picture?.Id ?? 0, 180);
                var description = await localizationService.GetLocalizedAsync(product, p => p.ShortDescription);
                products.Add(new
                {
                    id = product.Id, name = await localizationService.GetLocalizedAsync(product, p => p.Name),
                    url = "/" + await urlRecordService.GetSeNameAsync(product),
                    image,
                    price = product.Price.ToString("0.000", System.Globalization.CultureInfo.InvariantCulture) + " JOD",
                    reason = PlainText(description)
                });
            }
            return Json(new { message = ar ? "هاي أقرب اختيارات لذوقك في القهوة بحسب التشابه الدلالي." : "These are the closest semantic matches to your coffee preferences.", products });
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException or JsonException or InvalidDataException)
        {
            logger.LogWarning("MAZAAQ local embedding service unavailable: {Type}", exception.GetType().Name);
            return StatusCode(503, new { message = ar ? "مستشار القهوة غير متاح حاليًا. شغّل Ollama ونموذج embeddinggemma:300m على جهاز المتجر وحاول ثانية، أو تصفّح المجموعات." : "The coffee finder is unavailable. Start Ollama with embeddinggemma:300m on the store computer and try again, or browse the collections." });
        }
        finally { RequestSlots.Release(); }
    }

    private static string PlainText(string value) => System.Net.WebUtility.HtmlDecode(Regex.Replace(value ?? "", "<[^>]+>", " "));

    private static async Task<float[][]> EmbedAsync(string[] inputs, CancellationToken cancellationToken)
    {
        using var response = await AiClient.PostAsJsonAsync("http://127.0.0.1:11434/api/embed", new
        {
            model = "embeddinggemma:300m", input = inputs, keep_alive = "15m", truncate = true
        }, cancellationToken);
        response.EnsureSuccessStatusCode();
        using var document = await JsonDocument.ParseAsync(await response.Content.ReadAsStreamAsync(cancellationToken), cancellationToken: cancellationToken);
        var vectors = document.RootElement.GetProperty("embeddings").Deserialize<float[][]>();
        if (vectors is null || vectors.Length != inputs.Length || vectors.Any(v => v.Length == 0 || v.Any(x => !float.IsFinite(x))))
            throw new InvalidDataException("Invalid embedding response");
        return vectors;
    }

    private static double Cosine(float[] a, float[] b)
    {
        if (a.Length != b.Length) throw new InvalidDataException("Embedding dimension mismatch");
        double dot = 0, normA = 0, normB = 0;
        for (var i = 0; i < a.Length; i++) { dot += a[i] * b[i]; normA += a[i] * a[i]; normB += b[i] * b[i]; }
        return normA > 0 && normB > 0 ? dot / Math.Sqrt(normA * normB) : 0;
    }
}

