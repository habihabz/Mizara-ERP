using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Mizara_Erp.Server.Services;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>
    /// Online-shop checkout and the customer's orders (anonymous route; the signed-in customer comes from the mz_c cookie).
    /// Order status, payment and Delhivery tracking shown on /account/orders and the public /track page.
    /// </summary>
    [Route("api/Store/order")]
    [ApiController]
    [AllowAnonymous]
    [EnableRateLimiting("store")]
    public class StoreOrderController : ControllerBase
    {
        private readonly IShopOrder orders;
        private readonly IStoreAccount iacc;
        private readonly CustomerAuth auth;
        private readonly DelhiveryClient delhivery;
        private readonly RazorpayClient razorpay;
        private readonly ILogger<StoreOrderController> logger;

        private static readonly Regex OrderNoRx = new(@"^MZ\d{8}$", RegexOptions.Compiled);

        public StoreOrderController(IShopOrder _orders, IStoreAccount _iacc, CustomerAuth _auth, DelhiveryClient _delhivery,
                                    RazorpayClient _razorpay, ILogger<StoreOrderController> _logger)
        {
            orders = _orders;
            iacc = _iacc;
            auth = _auth;
            delhivery = _delhivery;
            razorpay = _razorpay;
            logger = _logger;
        }

        // ───────── helpers ─────────
        private void noStore() => Response.Headers.CacheControl = "no-store";

        private Dictionary<string, object?>? current()
        {
            var t = auth.ReadToken(Request.Cookies[CustomerAuth.CookieName]);
            if (t == null) return null;
            var c = iacc.getCustomer(t.Value.id);
            if (c == null || c["sc_active_yn"]?.ToString() != "Y" || Convert.ToInt32(c["sc_token_version"]) != t.Value.ver) return null;
            return c;
        }

        private IActionResult fail(string message) => Ok(new { ok = false, message });
        private IActionResult signIn() => StatusCode(401, new { ok = false, message = "Please sign in" });

        private decimal constNum(string key) =>
            decimal.TryParse(orders.getConstant(key), NumberStyles.Number, CultureInfo.InvariantCulture, out var d) ? d : 0;

        private static string orderNo(string? no) => (no ?? "").Trim().ToUpperInvariant();

        /// <summary>What the Razorpay checkout script needs to open for this order.</summary>
        private object payData(string no, string rzpOrder, decimal total, Dictionary<string, object?> c) => new
        {
            key = razorpay.KeyId,
            order_id = rzpOrder,
            amount = (long)Math.Round(total * 100m, MidpointRounding.AwayFromZero),
            currency = "INR",
            name = "Mizara Fancy Store",
            description = "Order " + no,
            order_no = no,
            prefill = new { name = c["sc_name"]?.ToString(), email = c["sc_email"]?.ToString(), contact = c["sc_phone"]?.ToString() },
        };

        // ───────── checkout ─────────

        /// <summary>Payment options and delivery charges for the checkout page.</summary>
        [HttpGet("config")]
        public IActionResult config()
        {
            noStore();
            return Ok(new
            {
                online = razorpay.IsConfigured,
                cod = orders.getConstant("SHOP_COD_ENABLED") != "N",
                codFee = constNum("SHOP_COD_FEE"),
                codMax = constNum("SHOP_COD_MAX"),
                shippingFee = constNum("SHOP_SHIPPING_FEE"),
                freeShippingAbove = constNum("SHOP_FREE_SHIPPING_ABOVE"),
                minOrder = constNum("SHOP_MIN_ORDER"),
            });
        }

        /// <summary>Can Delhivery deliver to this PIN code (and collect cash there)? Unknown = allowed.</summary>
        [HttpGet("serviceability")]
        public async Task<IActionResult> serviceability([FromQuery] string? pin)
        {
            if (!Regex.IsMatch(pin ?? "", @"^\d{6}$")) return fail("Enter a 6-digit PIN code");
            var info = await delhivery.CheckPincode(pin!);
            return Ok(new { ok = true, checkedWithCourier = info != null, serviceable = info?.Serviceable ?? true, cod = info?.Cod ?? true });
        }

        public class PlaceRequest
        {
            public int address_id { get; set; }
            public string? payment_mode { get; set; }
            public string? notes { get; set; }
            public List<PlaceItem>? items { get; set; }
        }
        public class PlaceItem { public int variant { get; set; } public int qty { get; set; } }

        [HttpPost("place")]
        [EnableRateLimiting("auth")]
        public async Task<IActionResult> place([FromBody] PlaceRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return signIn();
            var mode = r.payment_mode == "COD" ? "COD" : r.payment_mode == "Prepaid" ? "Prepaid" : null;
            if (mode == null) return fail("Choose a payment method");
            if (mode == "Prepaid" && !razorpay.IsConfigured) return fail("Online payment is not available right now — please choose cash on delivery");
            if (r.items == null || r.items.Count == 0) return fail("Your cart is empty");

            var cid = Convert.ToInt32(c["sc_id"]);
            var address = iacc.getAddresses(cid).FirstOrDefault(a => Convert.ToInt32(a["sca_id"]) == r.address_id);
            if (address == null) return fail("Choose a delivery address");
            var pin = await delhivery.CheckPincode(address["sca_pincode"]?.ToString() ?? "");
            if (pin != null && !pin.Serviceable) return fail($"Sorry, we cannot deliver to PIN code {address["sca_pincode"]} yet");
            if (pin != null && mode == "COD" && !pin.Cod) return fail($"Cash on delivery is not available at PIN code {address["sca_pincode"]} — please pay online");

            var json = JsonSerializer.Serialize(new
            {
                address_id = r.address_id,
                payment_mode = mode,
                notes = r.notes,
                items = r.items.Take(30).Select(i => new { variant = i.variant, qty = i.qty }),
            });
            var res = orders.placeOrder(cid, json);
            if (res == null || Convert.ToInt32(res["id"]) <= 0) return fail(res?["message"]?.ToString() ?? "Could not place the order");

            var id = Convert.ToInt32(res["id"]);
            var no = res["so_no"]?.ToString() ?? "";
            var total = Convert.ToDecimal(res["so_total"], CultureInfo.InvariantCulture);
            if (mode == "COD") return Ok(new { ok = true, no });

            var (rzp, error) = await razorpay.CreateOrder(total, no);
            if (rzp == null) return Ok(new { ok = true, no, payError = error });   // order kept as "Pending Payment"; the customer can retry from the order page
            orders.setRazorpayOrder(id, rzp);
            return Ok(new { ok = true, no, pay = payData(no, rzp, total, c) });
        }

        public class NoRequest { public string? no { get; set; } public string? reason { get; set; } }

        /// <summary>Pay (again) for an order that is waiting for its online payment.</summary>
        [HttpPost("pay")]
        [EnableRateLimiting("auth")]
        public async Task<IActionResult> pay([FromBody] NoRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return signIn();
            var o = orders.getOrder(orderNo(r.no), Convert.ToInt32(c["sc_id"]), null).ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return fail("Order not found");
            if (o["can_pay"]?.ToString() != "Y") return fail("This order is not waiting for payment");
            var no = o["so_no"]!.ToString()!;
            var total = Convert.ToDecimal(o["so_total"], CultureInfo.InvariantCulture);
            var rzp = o["so_razorpay_order_id"]?.ToString();
            if (string.IsNullOrEmpty(rzp))
            {
                var (created, error) = await razorpay.CreateOrder(total, no);
                if (created == null) return fail(error ?? "Could not start the payment");
                var set = orders.setRazorpayOrder(Convert.ToInt32(o["so_id"]), created);
                if (set.id <= 0) return fail(set.message);
                rzp = created;
            }
            return Ok(new { ok = true, no, pay = payData(no, rzp, total, c) });
        }

        public class VerifyRequest { public string? razorpay_order_id { get; set; } public string? razorpay_payment_id { get; set; } public string? razorpay_signature { get; set; } }

        /// <summary>Razorpay checkout success callback: the signature proves the payment, then the order is placed.</summary>
        [HttpPost("verify")]
        public IActionResult verify([FromBody] VerifyRequest r)
        {
            noStore();
            if (string.IsNullOrWhiteSpace(r.razorpay_order_id) || string.IsNullOrWhiteSpace(r.razorpay_payment_id)
                || !razorpay.VerifyPayment(r.razorpay_order_id, r.razorpay_payment_id, r.razorpay_signature ?? ""))
                return fail("We could not confirm this payment. If money was taken it will be confirmed automatically in a few minutes.");
            var res = orders.markOrderPaid(r.razorpay_order_id, r.razorpay_payment_id, "Razorpay");
            if (res == null || Convert.ToInt32(res["id"]) <= 0) return fail(res?["message"]?.ToString() ?? "Order not found");
            return Ok(new { ok = true, no = res["message"]?.ToString(), status = res["so_status"]?.ToString() });
        }

        /// <summary>
        /// Razorpay webhook (Dashboard > Webhooks: URL https://shop.mizarafancy.com/api/Store/order/razorpayWebhook,
        /// events payment.captured + order.paid, secret = Razorpay__WebhookSecret). Confirms payments even if the browser closed.
        /// </summary>
        [HttpPost("razorpayWebhook")]
        public async Task<IActionResult> razorpayWebhook()
        {
            using var reader = new StreamReader(Request.Body);
            var body = await reader.ReadToEndAsync();
            if (body.Length > 200_000 || !razorpay.VerifyWebhook(body, Request.Headers["X-Razorpay-Signature"].ToString()))
                return BadRequest();
            try
            {
                using var doc = JsonDocument.Parse(body);
                var ev = doc.RootElement.GetProperty("event").GetString();
                if ((ev == "payment.captured" || ev == "order.paid")
                    && doc.RootElement.TryGetProperty("payload", out var pl) && pl.TryGetProperty("payment", out var pay)
                    && pay.TryGetProperty("entity", out var en))
                {
                    var rzpOrder = en.TryGetProperty("order_id", out var oi) ? oi.GetString() : null;
                    var paymentId = en.TryGetProperty("id", out var pi) ? pi.GetString() : null;
                    if (!string.IsNullOrEmpty(rzpOrder) && !string.IsNullOrEmpty(paymentId))
                        orders.markOrderPaid(rzpOrder, paymentId, "Razorpay");
                }
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Razorpay webhook could not be read");
            }
            return Ok();
        }

        // ───────── my orders ─────────
        [HttpGet("list")]
        public IActionResult list()
        {
            noStore();
            var c = current();
            if (c == null) return signIn();
            return Ok(orders.getOrders(Convert.ToInt32(c["sc_id"])));
        }

        [HttpGet("detail")]
        public IActionResult detail([FromQuery] string? no)
        {
            noStore();
            var c = current();
            if (c == null) return signIn();
            var s = orders.getOrder(orderNo(no), Convert.ToInt32(c["sc_id"]), null);
            var o = s.ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return NotFound(new { ok = false, message = "Order not found" });
            o.Remove("so_razorpay_order_id");
            return Ok(new { order = o, items = s.ElementAtOrDefault(1), events = s.ElementAtOrDefault(2) });
        }

        [HttpPost("cancel")]
        [EnableRateLimiting("auth")]
        public IActionResult cancel([FromBody] NoRequest r)
        {
            noStore();
            var c = current();
            if (c == null) return signIn();
            var reason = (r.reason ?? "").Trim();
            if (reason.Length > 300) reason = reason[..300];
            var res = orders.customerCancel(Convert.ToInt32(c["sc_id"]), orderNo(r.no), reason.Length == 0 ? "Cancelled by customer" : reason);
            return res.id > 0 ? Ok(new { ok = true }) : fail(res.message);
        }

        /// <summary>Public tracking: order no. + the delivery mobile number. Shows status only — no full address.</summary>
        [HttpGet("track")]
        [EnableRateLimiting("auth")]
        public IActionResult track([FromQuery] string? no, [FromQuery] string? phone)
        {
            noStore();
            var n = orderNo(no);
            var digits = Regex.Replace(phone ?? "", @"\D", "");
            if (!OrderNoRx.IsMatch(n) || digits.Length < 10) return fail("Enter your order number (e.g. MZ26000123) and the 10-digit mobile number used for delivery");
            var s = orders.getOrder(n, null, digits[^10..]);
            var o = s.ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return fail("No order matches this order number and mobile number");
            var name = o["so_ship_name"]?.ToString() ?? "";
            return Ok(new
            {
                ok = true,
                order = new
                {
                    so_no = o["so_no"], so_date = o["so_date"], so_status = o["so_status"], so_payment_mode = o["so_payment_mode"],
                    so_total = o["so_total"], so_item_count = o["so_item_count"],
                    ship_to = $"{name.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault()}, {o["so_ship_city"]} – {o["so_ship_pincode"]}",
                    so_courier = o["so_courier"], so_awb = o["so_awb"], so_courier_status = o["so_courier_status"],
                    so_courier_location = o["so_courier_location"], so_expected_date = o["so_expected_date"], so_delivered_date = o["so_delivered_date"],
                },
                items = s.ElementAtOrDefault(1)?.Select(i => new { soi_name = i["soi_name"], soi_variant_name = i["soi_variant_name"], soi_qty = i["soi_qty"], soi_image = i["soi_image"], soi_slug = i["soi_slug"] }),
                events = s.ElementAtOrDefault(2),
            });
        }
    }
}
