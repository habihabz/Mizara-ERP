using System.Globalization;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Razorpay Orders API + signature checks (singleton). Configuration (server env file only):
    ///   Razorpay__KeyId, Razorpay__KeySecret, Razorpay__WebhookSecret (optional, for the payment webhook).
    /// Without KeyId/KeySecret the shop offers cash on delivery only.
    /// </summary>
    public class RazorpayClient
    {
        private readonly IHttpClientFactory http;
        private readonly ILogger<RazorpayClient> logger;
        private readonly string secret;
        private readonly string webhookSecret;
        public string KeyId { get; }
        public bool IsConfigured => KeyId.Length > 0 && secret.Length > 0;
        public bool HasWebhook => webhookSecret.Length > 0;

        public RazorpayClient(IHttpClientFactory _http, IConfiguration config, ILogger<RazorpayClient> _logger)
        {
            http = _http;
            logger = _logger;
            KeyId = (config["Razorpay:KeyId"] ?? "").Trim();
            secret = (config["Razorpay:KeySecret"] ?? "").Trim();
            webhookSecret = (config["Razorpay:WebhookSecret"] ?? "").Trim();
        }

        /// <summary>Creates a Razorpay order for the amount in rupees. Returns its id ("order_…").</summary>
        public async Task<(string? id, string? error)> CreateOrder(decimal amount, string receipt)
        {
            if (!IsConfigured) return (null, "Online payment is not available right now");
            try
            {
                var c = http.CreateClient("razorpay");
                c.Timeout = TimeSpan.FromSeconds(20);
                c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Basic",
                    Convert.ToBase64String(Encoding.ASCII.GetBytes($"{KeyId}:{secret}")));
                var body = JsonSerializer.Serialize(new
                {
                    amount = (long)Math.Round(amount * 100m, MidpointRounding.AwayFromZero),
                    currency = "INR",
                    receipt,
                    notes = new { order_no = receipt },
                });
                var res = await c.PostAsync("https://api.razorpay.com/v1/orders", new StringContent(body, Encoding.UTF8, "application/json"));
                var text = await res.Content.ReadAsStringAsync();
                if (!res.IsSuccessStatusCode)
                {
                    logger.LogWarning("Razorpay create order {Receipt}: HTTP {Code} {Body}", receipt, (int)res.StatusCode, text.Length > 300 ? text[..300] : text);
                    return (null, "Could not start the online payment — please try again or choose cash on delivery");
                }
                using var doc = JsonDocument.Parse(text);
                return (doc.RootElement.GetProperty("id").GetString(), null);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Razorpay create order {Receipt} failed", receipt);
                return (null, "Could not start the online payment — please try again");
            }
        }

        /// <summary>Checkout callback: signature = HMAC-SHA256(order_id + "|" + payment_id, key secret).</summary>
        public bool VerifyPayment(string orderId, string paymentId, string signature) =>
            IsConfigured && same(hmac(secret, orderId + "|" + paymentId), signature);

        /// <summary>Webhook: X-Razorpay-Signature = HMAC-SHA256(raw body, webhook secret).</summary>
        public bool VerifyWebhook(string body, string signature) =>
            HasWebhook && same(hmac(webhookSecret, body), signature);

        private static string hmac(string key, string data)
        {
            using var h = new HMACSHA256(Encoding.UTF8.GetBytes(key));
            return Convert.ToHexString(h.ComputeHash(Encoding.UTF8.GetBytes(data))).ToLower(CultureInfo.InvariantCulture);
        }

        private static bool same(string a, string? b) =>
            b != null && CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(a), Encoding.ASCII.GetBytes(b.Trim().ToLowerInvariant()));
    }
}
