using System.Collections.Concurrent;
using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Delhivery B2C API (singleton). Configuration (server env file, never in code / DB):
    ///   Delhivery__Token   API token from Delhivery One > Settings > API setup
    ///   Delhivery__BaseUrl https://track.delhivery.com (live, default) or https://staging-express.dlv.delhivery.com (test)
    /// The pickup location name, shipping mode and seller name are ERP Constants (DELHIVERY_*, SHOP_SELLER_NAME).
    /// Times from Delhivery are India time, the same as the ERP clock (dbo.GetIndiaTime / dbo.GetGulfTime, UTC+5:30).
    /// </summary>
    public class DelhiveryClient
    {
        private readonly IHttpClientFactory http;
        private readonly ILogger<DelhiveryClient> logger;
        private readonly string token;
        public string BaseUrl { get; }
        public bool IsConfigured => token.Length > 0;
        public bool IsStaging => BaseUrl.Contains("staging", StringComparison.OrdinalIgnoreCase);

        private static readonly TimeSpan IstToErp = TimeSpan.Zero;   // ERP clock is India time too
        private readonly ConcurrentDictionary<string, (DateTime at, PinInfo info)> pinCache = new();

        public record PinInfo(bool Serviceable, bool Cod, bool Prepaid);
        public record TrackInfo(string Awb, string? RefNo, string? Status, string? StatusType, DateTime? StatusDate,
                                string? Location, string? Instructions, DateTime? Expected);

        public DelhiveryClient(IHttpClientFactory _http, IConfiguration config, ILogger<DelhiveryClient> _logger)
        {
            http = _http;
            logger = _logger;
            token = (config["Delhivery:Token"] ?? "").Trim();
            BaseUrl = (config["Delhivery:BaseUrl"] ?? "").Trim().TrimEnd('/');
            if (BaseUrl.Length == 0) BaseUrl = "https://track.delhivery.com";
        }

        private HttpClient client()
        {
            var c = http.CreateClient("delhivery");
            c.Timeout = TimeSpan.FromSeconds(30);
            c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Token", token);
            c.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            return c;
        }

        /// <summary>Delhivery's manifest parser breaks on some characters; keep text plain.</summary>
        private static string clean(object? v, int max = 250)
        {
            var s = (v?.ToString() ?? "").Replace("&", " and ").Replace("#", " No. ");
            s = Regex.Replace(s, @"[%;\\""'<>\r\n\t]+", " ");
            s = Regex.Replace(s, @"\s{2,}", " ").Trim();
            return s.Length > max ? s[..max] : s;
        }

        private static string digits10(object? v)
        {
            var d = Regex.Replace(v?.ToString() ?? "", @"\D", "");
            return d.Length > 10 ? d[^10..] : d;
        }

        private static decimal num(object? v) => v == null ? 0 : Convert.ToDecimal(v, CultureInfo.InvariantCulture);

        // ───────── pincode serviceability (cached 12 h) ─────────
        public async Task<PinInfo?> CheckPincode(string pin)
        {
            if (!IsConfigured || !Regex.IsMatch(pin ?? "", @"^\d{6}$")) return null;
            if (pinCache.TryGetValue(pin!, out var hit) && hit.at > DateTime.UtcNow.AddHours(-12)) return hit.info;
            try
            {
                var res = await client().GetAsync($"{BaseUrl}/c/api/pin-codes/json/?filter_codes={pin}");
                if (!res.IsSuccessStatusCode) { logger.LogWarning("Delhivery pincode {Pin}: HTTP {Code}", pin, (int)res.StatusCode); return null; }
                using var doc = JsonDocument.Parse(await res.Content.ReadAsStringAsync());
                PinInfo info = new(false, false, false);
                if (doc.RootElement.TryGetProperty("delivery_codes", out var codes) && codes.ValueKind == JsonValueKind.Array && codes.GetArrayLength() > 0
                    && codes[0].TryGetProperty("postal_code", out var pc))
                {
                    string flag(string name) => pc.TryGetProperty(name, out var x) ? (x.ToString() ?? "") : "";
                    var cod = flag("cod").Equals("Y", StringComparison.OrdinalIgnoreCase);
                    var pre = flag("pre_paid").Equals("Y", StringComparison.OrdinalIgnoreCase);
                    info = new(cod || pre, cod, pre);
                }
                pinCache[pin!] = (DateTime.UtcNow, info);
                return info;
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Delhivery pincode check failed");
                return null;   // unknown: never block checkout because Delhivery is slow
            }
        }

        // ───────── create shipment (manifest) ─────────
        public async Task<(string? awb, string? error)> CreateShipment(Dictionary<string, object?> o, List<Dictionary<string, object?>> items,
                                                                       string pickupLocation, string shippingMode, string sellerName)
        {
            if (!IsConfigured) return (null, "Delhivery is not set up (Delhivery__Token is missing on the server)");
            if (string.IsNullOrWhiteSpace(pickupLocation)) return (null, "Set the Delhivery pickup location name in ERP > Constants (DELHIVERY_PICKUP_LOCATION)");

            var no = o["so_no"]?.ToString() ?? "";
            var cod = o["so_payment_mode"]?.ToString() == "COD";
            var address = string.Join(", ", new[] { o["so_ship_line1"], o["so_ship_line2"], o["so_ship_landmark"] is { } lm ? "Near " + lm : null }
                                             .Select(x => x?.ToString()).Where(x => !string.IsNullOrWhiteSpace(x)));
            var desc = string.Join(", ", items.Select(i => $"{i["soi_name"]}{(i["soi_variant_name"] is { } vn ? " " + vn : "")} x{i["soi_qty"]}"));
            var hsn = items.Select(i => i["soi_hsn"]?.ToString()).FirstOrDefault(h => !string.IsNullOrWhiteSpace(h)) ?? "";

            var shipment = new Dictionary<string, object?>
            {
                ["name"] = clean(o["so_ship_name"], 100),
                ["add"] = clean(address, 400),
                ["pin"] = o["so_ship_pincode"]?.ToString(),
                ["city"] = clean(o["so_ship_city"], 60),
                ["state"] = clean(o["so_ship_state"], 60),
                ["country"] = "India",
                ["phone"] = digits10(o["so_ship_phone"]),
                ["order"] = no,
                ["payment_mode"] = cod ? "COD" : "Prepaid",
                ["products_desc"] = clean(desc, 300),
                ["hsn_code"] = hsn,
                ["cod_amount"] = cod ? num(o["so_total"]).ToString("0.##", CultureInfo.InvariantCulture) : "0",
                ["order_date"] = o["so_date"] is DateTime d ? d.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) : "",
                ["total_amount"] = num(o["so_total"]).ToString("0.##", CultureInfo.InvariantCulture),
                ["seller_name"] = clean(sellerName, 100),
                ["seller_inv"] = no,
                ["quantity"] = Convert.ToInt32(o["so_item_count"] ?? 1).ToString(CultureInfo.InvariantCulture),
                ["waybill"] = "",
                ["weight"] = Convert.ToInt32(o["so_weight_g"] ?? 200).ToString(CultureInfo.InvariantCulture),
                ["shipment_length"] = o["so_length_cm"] == null ? "" : num(o["so_length_cm"]).ToString("0.#", CultureInfo.InvariantCulture),
                ["shipment_width"] = o["so_width_cm"] == null ? "" : num(o["so_width_cm"]).ToString("0.#", CultureInfo.InvariantCulture),
                ["shipment_height"] = o["so_height_cm"] == null ? "" : num(o["so_height_cm"]).ToString("0.#", CultureInfo.InvariantCulture),
                ["shipping_mode"] = shippingMode.Equals("Express", StringComparison.OrdinalIgnoreCase) ? "Express" : "Surface",
                ["address_type"] = "home",
            };
            var data = JsonSerializer.Serialize(new { shipments = new[] { shipment }, pickup_location = new { name = pickupLocation.Trim() } });

            try
            {
                var body = new StringContent("format=json&data=" + data, Encoding.UTF8, "application/json");
                var res = await client().PostAsync($"{BaseUrl}/api/cmu/create.json", body);
                var text = await res.Content.ReadAsStringAsync();
                if (!res.IsSuccessStatusCode) return (null, $"Delhivery HTTP {(int)res.StatusCode}: {shorten(text)}");

                using var doc = JsonDocument.Parse(text);
                var root = doc.RootElement;
                string? remark = root.TryGetProperty("rmk", out var rmk) ? rmk.ToString() : null;
                if (root.TryGetProperty("packages", out var pk) && pk.ValueKind == JsonValueKind.Array && pk.GetArrayLength() > 0)
                {
                    var p0 = pk[0];
                    var awb = p0.TryGetProperty("waybill", out var w) ? w.ToString() : "";
                    var status = p0.TryGetProperty("status", out var st) ? st.ToString() : "";
                    if (status.Equals("Success", StringComparison.OrdinalIgnoreCase) && awb.Length > 0) return (awb, null);
                    if (p0.TryGetProperty("remarks", out var rm))
                        remark = rm.ValueKind == JsonValueKind.Array ? string.Join("; ", rm.EnumerateArray().Select(x => x.ToString()).Where(x => x.Length > 0)) : rm.ToString();
                }
                // Sent before but the reply was lost: Delhivery refuses the duplicate, so look the AWB up by order no.
                if ((remark ?? "").Contains("duplicate", StringComparison.OrdinalIgnoreCase))
                {
                    var found = (await Track(Array.Empty<string>(), new[] { no })).FirstOrDefault();
                    if (found != null && found.Awb.Length > 0) return (found.Awb, null);
                }
                return (null, string.IsNullOrWhiteSpace(remark) ? "Delhivery did not accept the shipment: " + shorten(text) : remark);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Delhivery create shipment {No} failed", no);
                return (null, "Could not reach Delhivery: " + ex.Message);
            }
        }

        // ───────── tracking (up to 50 waybills per call) ─────────
        public async Task<List<TrackInfo>> Track(IEnumerable<string> awbs, IEnumerable<string>? refNos = null)
        {
            var list = new List<TrackInfo>();
            if (!IsConfigured) return list;
            var w = string.Join(",", awbs.Where(a => !string.IsNullOrWhiteSpace(a)).Take(50));
            var r = string.Join(",", (refNos ?? Array.Empty<string>()).Where(a => !string.IsNullOrWhiteSpace(a)).Take(50));
            if (w.Length == 0 && r.Length == 0) return list;
            var url = $"{BaseUrl}/api/v1/packages/json/?" + (w.Length > 0 ? "waybill=" + Uri.EscapeDataString(w) : "ref_ids=" + Uri.EscapeDataString(r));
            var res = await client().GetAsync(url);
            var text = await res.Content.ReadAsStringAsync();
            if (!res.IsSuccessStatusCode) throw new InvalidOperationException($"Delhivery tracking HTTP {(int)res.StatusCode}: {shorten(text)}");

            using var doc = JsonDocument.Parse(text);
            if (!doc.RootElement.TryGetProperty("ShipmentData", out var data) || data.ValueKind != JsonValueKind.Array) return list;
            foreach (var item in data.EnumerateArray())
            {
                if (!item.TryGetProperty("Shipment", out var s)) continue;
                string? str(JsonElement e, string name) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var x) && x.ValueKind != JsonValueKind.Null ? x.ToString() : null;
                var st = s.TryGetProperty("Status", out var stEl) ? stEl : default;
                list.Add(new TrackInfo(
                    str(s, "AWB") ?? "", str(s, "ReferenceNo"),
                    str(st, "Status"), str(st, "StatusType"), istToErp(str(st, "StatusDateTime")),
                    str(st, "StatusLocation"), str(st, "Instructions"),
                    istToErp(str(s, "ExpectedDeliveryDate") ?? str(s, "PromisedDeliveryDate"))));
            }
            return list;
        }

        private static DateTime? istToErp(string? s) =>
            DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) && d.Year > 2000 ? d.Add(IstToErp) : null;

        // ───────── cancel, label, pickup ─────────
        public async Task<(bool ok, string message)> Cancel(string awb)
        {
            if (!IsConfigured) return (false, "Delhivery is not set up");
            try
            {
                var body = new StringContent(JsonSerializer.Serialize(new { waybill = awb, cancellation = "true" }), Encoding.UTF8, "application/json");
                var res = await client().PostAsync($"{BaseUrl}/api/p/edit", body);
                var text = await res.Content.ReadAsStringAsync();
                if (!res.IsSuccessStatusCode) return (false, $"Delhivery HTTP {(int)res.StatusCode}: {shorten(text)}");
                using var doc = JsonDocument.Parse(text);
                var root = doc.RootElement;
                var ok = root.TryGetProperty("status", out var s) && (s.ValueKind == JsonValueKind.True || s.ToString().Equals("true", StringComparison.OrdinalIgnoreCase));
                var msg = root.TryGetProperty("remark", out var r) ? r.ToString() : shorten(text);
                if (!ok && msg.Contains("already", StringComparison.OrdinalIgnoreCase) && msg.Contains("cancel", StringComparison.OrdinalIgnoreCase)) ok = true;
                return (ok, msg);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Delhivery cancel {Awb} failed", awb);
                return (false, "Could not reach Delhivery: " + ex.Message);
            }
        }

        public async Task<(string? url, string? error)> LabelUrl(string awb)
        {
            if (!IsConfigured) return (null, "Delhivery is not set up");
            try
            {
                var res = await client().GetAsync($"{BaseUrl}/api/p/packing_slip?wbns={Uri.EscapeDataString(awb)}&pdf=true");
                var text = await res.Content.ReadAsStringAsync();
                if (!res.IsSuccessStatusCode) return (null, $"Delhivery HTTP {(int)res.StatusCode}: {shorten(text)}");
                using var doc = JsonDocument.Parse(text);
                if (doc.RootElement.TryGetProperty("packages", out var pk) && pk.ValueKind == JsonValueKind.Array && pk.GetArrayLength() > 0
                    && pk[0].TryGetProperty("pdf_download_link", out var link) && link.ToString().StartsWith("https://"))
                    return (link.ToString(), null);
                return (null, "Delhivery did not return a label yet — try again in a minute");
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Delhivery label {Awb} failed", awb);
                return (null, "Could not reach Delhivery: " + ex.Message);
            }
        }

        public async Task<(bool ok, string message)> RequestPickup(string pickupLocation, DateTime date, string time, int count)
        {
            if (!IsConfigured) return (false, "Delhivery is not set up");
            if (string.IsNullOrWhiteSpace(pickupLocation)) return (false, "Set DELHIVERY_PICKUP_LOCATION in ERP > Constants");
            try
            {
                var body = new StringContent(JsonSerializer.Serialize(new
                {
                    pickup_time = time,
                    pickup_date = date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                    pickup_location = pickupLocation.Trim(),
                    expected_package_count = Math.Max(1, count),
                }), Encoding.UTF8, "application/json");
                var res = await client().PostAsync($"{BaseUrl}/fm/request/new/", body);
                var text = await res.Content.ReadAsStringAsync();
                if (res.IsSuccessStatusCode && text.Contains("pickup_id", StringComparison.OrdinalIgnoreCase))
                {
                    using var doc = JsonDocument.Parse(text);
                    var id = doc.RootElement.TryGetProperty("pickup_id", out var pid) ? pid.ToString() : "";
                    return (true, $"Pickup booked (Delhivery pickup id {id})");
                }
                return (false, "Delhivery: " + shorten(text));
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Delhivery pickup request failed");
                return (false, "Could not reach Delhivery: " + ex.Message);
            }
        }

        private static string shorten(string s) { s = Regex.Replace(s ?? "", @"\s+", " ").Trim(); return s.Length > 300 ? s[..300] : s; }
    }
}
