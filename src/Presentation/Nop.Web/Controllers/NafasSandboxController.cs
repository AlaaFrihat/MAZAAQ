using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Nop.Core;
using Nop.Core.Domain.Orders;
using Nop.Core.Domain.Payments;
using Nop.Services.Orders;

namespace Nop.Web.Controllers;

[Route("nafas/paypal")]
public class NafasSandboxController(IOrderService orders, IOrderProcessingService processing,
    IWorkContext work, IStoreContext stores, ILogger<NafasSandboxController> logger) : BasePublicController
{
    private static readonly HttpClient Client = new(new HttpClientHandler { AllowAutoRedirect = false })
        { BaseAddress = new Uri("https://api-m.sandbox.paypal.com/"), Timeout = TimeSpan.FromSeconds(20) };
    private static readonly SemaphoreSlim Gate = new(1, 1);
    private static string Id => Environment.GetEnvironmentVariable("NAFAS_SANDBOX_CLIENT_ID");
    private static string Secret => Environment.GetEnvironmentVariable("NAFAS_SANDBOX_SECRET");
    public static bool Ready => !string.IsNullOrWhiteSpace(Id) && !string.IsNullOrWhiteSpace(Secret);
    public const decimal DemoRate = 1.41m;
    public static string Dollars(decimal total) => Math.Round(total * DemoRate, 2, MidpointRounding.AwayFromZero).ToString("F2", CultureInfo.InvariantCulture);

    private async Task<Order> Eligible(int id)
    {
        var order = await orders.GetOrderByIdAsync(id);
        return Ready && order is { Deleted: false, PaymentMethodSystemName: "Payments.NafasSandbox",
            CustomerCurrencyCode: "JOD", CurrencyRate: 1m, OrderTotal: > 0, PaymentStatus: PaymentStatus.Pending,
            OrderStatus: OrderStatus.Pending } && order.CustomerId == (await work.GetCurrentCustomerAsync()).Id &&
            order.StoreId == (await stores.GetCurrentStoreAsync()).Id && processing.CanMarkOrderAsPaid(order) ? order : null;
    }

    [HttpGet("{id:int}")]
    public async Task<IActionResult> Review(int id, string token = null, bool cancel = false)
    {
        var order = await Eligible(id);
        if (order == null) return NotFound();
        ViewBag.Approved = !string.IsNullOrEmpty(token) && token == order.AuthorizationTransactionId;
        ViewBag.Cancelled = cancel;
        Response.Headers.CacheControl = "no-store";
        return View("~/Views/Nafas/Sandbox.cshtml", order);
    }

    private static async Task<JsonElement> Send(string path, AuthenticationHeaderValue auth, HttpContent body, string key = null)
    {
        using var message = new HttpRequestMessage(HttpMethod.Post, path) { Content = body };
        message.Headers.Authorization = auth;
        if (key != null)
        {
            message.Headers.Add("PayPal-Request-Id", key);
            message.Headers.Add("Prefer", "return=representation");
        }
        using var response = await Client.SendAsync(message);
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadFromJsonAsync<JsonElement>();
    }

    [HttpPost("{id:int}"), ValidateAntiForgeryToken]
    public async Task<IActionResult> Pay(int id, string token = null)
    {
        if (!Ready) return NotFound();
        await Gate.WaitAsync();
        try
        {
            var order = await Eligible(id);
            if (order == null) return NotFound();
            var reference = order.OrderGuid.ToString("N");
            var usd = Dollars(order.OrderTotal);
            var oauth = await Send("v1/oauth2/token", new("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes(Id + ":" + Secret))),
                new FormUrlEncodedContent(new Dictionary<string,string> { ["grant_type"] = "client_credentials" }));
            var bearer = new AuthenticationHeaderValue("Bearer", oauth.GetProperty("access_token").GetString());
            if (string.IsNullOrEmpty(token))
            {
                var back = "http://localhost:5090/nafas/paypal/" + id;
                var payload = new
                {
                    intent = "CAPTURE",
                    purchase_units = new[] { new { custom_id = reference, amount = new { currency_code = "USD", value = usd } } },
                    payment_source = new { paypal = new { experience_context = new {
                        shipping_preference = "NO_SHIPPING", return_url = back, cancel_url = back + "?cancel=true",
                        user_action = "CONTINUE", brand_name = "MAZAAQ Sandbox" } } }
                };
                var result = await Send("v2/checkout/orders", bearer, JsonContent.Create(payload), reference + "-new");
                var link = new Uri(result.GetProperty("links").EnumerateArray()
                    .First(x => x.GetProperty("rel").GetString() is "payer-action" or "approve").GetProperty("href").GetString());
                if (link.Scheme != "https" || link.Host != "www.sandbox.paypal.com") return BadRequest();
                order.AuthorizationTransactionId = result.GetProperty("id").GetString();
                await orders.UpdateOrderAsync(order);
                return Redirect(link.AbsoluteUri);
            }
            if (token != order.AuthorizationTransactionId || !token.All(char.IsAsciiLetterOrDigit)) return BadRequest();
            var paid = await Send($"v2/checkout/orders/{token}/capture", bearer, JsonContent.Create(new { }), reference + "-cap");
            if (!Verified(paid, token, reference, usd)) return Redirect("/orderdetails/" + id);
            var current = await Eligible(id);
            if (current == null || current.AuthorizationTransactionId != token || current.OrderTotal != order.OrderTotal) return Conflict();
            current.CaptureTransactionId = paid.GetProperty("purchase_units")[0].GetProperty("payments").GetProperty("captures")[0].GetProperty("id").GetString();
            await orders.UpdateOrderAsync(current);
            await processing.MarkOrderAsPaidAsync(current);
            return Redirect("/orderdetails/" + id);
        }
        catch (Exception ex)
        {
            logger.LogWarning("Sandbox order {Id} failed ({Kind})", id, ex.GetType().Name);
            return StatusCode(502, "PayPal Sandbox unavailable. Check your order status before retrying. تعذر إكمال الدفع التجريبي، راجع حالة الطلب.");
        }
        finally { Gate.Release(); }
    }

    public static bool Verified(JsonElement paid, string token, string reference, string amount)
    {
        var unit = paid.GetProperty("purchase_units").EnumerateArray().Single();
        var capture = unit.GetProperty("payments").GetProperty("captures").EnumerateArray().Single();
        var money = capture.GetProperty("amount");
        return paid.GetProperty("id").GetString() == token && paid.GetProperty("status").GetString() == "COMPLETED"
            && unit.GetProperty("custom_id").GetString() == reference && capture.GetProperty("status").GetString() == "COMPLETED"
            && !string.IsNullOrEmpty(capture.GetProperty("id").GetString())
            && money.GetProperty("currency_code").GetString() == "USD" && money.GetProperty("value").GetString() == amount;
    }
}