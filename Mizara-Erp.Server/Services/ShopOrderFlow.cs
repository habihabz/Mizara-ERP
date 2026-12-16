using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Order steps that talk to Delhivery, shared by the ERP (ShopOrderController) and the background ShopOrderWorker.
    /// </summary>
    public class ShopOrderFlow
    {
        private readonly IShopOrder orders;
        private readonly DelhiveryClient delhivery;
        private readonly ILogger<ShopOrderFlow> logger;

        public ShopOrderFlow(IShopOrder _orders, DelhiveryClient _delhivery, ILogger<ShopOrderFlow> _logger)
        {
            orders = _orders;
            delhivery = _delhivery;
            logger = _logger;
        }

        public bool AutoPush => orders.getConstant("DELHIVERY_AUTO_PUSH").Equals("Y", StringComparison.OrdinalIgnoreCase);

        /// <summary>Creates the Delhivery shipment (AWB) for a paid / COD order.</summary>
        public async Task<DbResult> PushToDelhivery(int id, int? user)
        {
            var s = orders.getShopOrder(id);
            var o = s.ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return new DbResult { id = 0, message = "Order not found" };
            var status = o["so_status"]?.ToString();
            if (o["so_awb"] != null) return new DbResult { id = 0, message = "This order already has a Delhivery shipment" };
            if (status != "Placed" && status != "Confirmed") return new DbResult { id = 0, message = $"An order that is \"{status}\" cannot be shipped" };
            if (o["so_payment_mode"]?.ToString() != "COD" && o["so_payment_status"]?.ToString() != "Paid")
                return new DbResult { id = 0, message = "The online payment is not complete" };

            var (awb, error) = await delhivery.CreateShipment(o, s.ElementAtOrDefault(1) ?? new(),
                orders.getConstant("DELHIVERY_PICKUP_LOCATION"), orders.getConstant("DELHIVERY_SHIPPING_MODE"),
                orders.getConstant("SHOP_SELLER_NAME") is { Length: > 0 } seller ? seller : "Mizara Fancy Store");
            var r = orders.setShipment(id, awb, error, user);
            if (awb != null) logger.LogInformation("Order {No}: Delhivery AWB {Awb}", o["so_no"], awb);
            else logger.LogWarning("Order {No}: Delhivery refused: {Error}", o["so_no"], error);
            return awb != null ? new DbResult { id = id, message = $"Delhivery shipment created — AWB {awb}" } : new DbResult { id = 0, message = error ?? r.message };
        }

        /// <summary>Sends every due order (worker, when DELHIVERY_AUTO_PUSH = Y).</summary>
        public async Task<int> PushDue()
        {
            if (!delhivery.IsConfigured || !AutoPush || orders.getConstant("DELHIVERY_PICKUP_LOCATION").Length == 0) return 0;
            var n = 0;
            foreach (var id in orders.getOrdersToPush())
                if ((await PushToDelhivery(id, null)).id > 0) n++;
            return n;
        }

        /// <summary>
        /// Delhivery status → order status. StatusType: UD = forward journey, PU / PP = pickup, DL = delivered (forward or RTO), RT = returning, CN = cancelled.
        /// </summary>
        public static string? MapStatus(string? status, string? type)
        {
            var s = (status ?? "").Trim().ToLowerInvariant();
            var t = (type ?? "").Trim().ToUpperInvariant();
            if (t == "DL") return s.Contains("rto") || s.Contains("return") ? "Returned" : "Delivered";
            if (t == "RT" || s.StartsWith("rto")) return "RTO";
            if (t == "CN" || s.Contains("cancel")) return null;
            if (s == "delivered") return "Delivered";
            if (s == "dispatched" || s.Contains("out for delivery")) return "Out for Delivery";
            if (s == "in transit" || s == "pending" || s.Contains("picked") || t == "PU") return "Shipped";
            return null;   // Manifested, Not Picked, Open … : still waiting for pickup
        }

        /// <summary>Refreshes the given shipments (ids with their AWB). Returns how many orders changed status.</summary>
        public async Task<int> Track(List<(int id, string awb)> list)
        {
            if (!delhivery.IsConfigured || list.Count == 0) return 0;
            var changed = 0;
            foreach (var batch in list.Chunk(50))
            {
                var info = (await delhivery.Track(batch.Select(b => b.awb))).ToDictionary(i => i.Awb, StringComparer.OrdinalIgnoreCase);
                foreach (var (id, awb) in batch)
                {
                    if (!info.TryGetValue(awb, out var t))
                    {
                        orders.updateTracking(id, null, null, null, null, null, null, null);   // marks it checked
                        continue;
                    }
                    var r = orders.updateTracking(id, MapStatus(t.Status, t.StatusType), t.Status, t.StatusType, t.StatusDate, t.Location, t.Instructions, t.Expected);
                    if (r.id > 0 && r.message != "No change") changed++;
                }
            }
            return changed;
        }

        public Task<int> TrackDue() =>
            Track(orders.getOrdersToTrack().Select(r => (Convert.ToInt32(r["so_id"]), r["so_awb"]?.ToString() ?? "")).Where(x => x.Item2.Length > 0).ToList());

        public async Task<DbResult> Refresh(int id)
        {
            var o = orders.getShopOrder(id).ElementAtOrDefault(0)?.FirstOrDefault();
            var awb = o?["so_awb"]?.ToString();
            if (string.IsNullOrEmpty(awb)) return new DbResult { id = 0, message = "This order has no Delhivery shipment" };
            if (!delhivery.IsConfigured) return new DbResult { id = 0, message = "Delhivery is not set up" };
            var changed = await Track(new() { (id, awb) });
            return new DbResult { id = id, message = changed > 0 ? "Status updated from Delhivery" : "Delhivery status checked — no change" };
        }

        public async Task<DbResult> CancelShipment(int id, int? user)
        {
            var o = orders.getShopOrder(id).ElementAtOrDefault(0)?.FirstOrDefault();
            var awb = o?["so_awb"]?.ToString();
            if (string.IsNullOrEmpty(awb)) return new DbResult { id = 0, message = "This order has no Delhivery shipment" };
            var status = o!["so_status"]?.ToString();
            if (status != "Ready to Ship") return new DbResult { id = 0, message = "Delhivery has already picked up this parcel — it cannot be cancelled now" };
            var (ok, msg) = await delhivery.Cancel(awb);
            if (!ok) return new DbResult { id = 0, message = "Delhivery: " + msg };
            return orders.clearShipment(id, user);
        }

        /// <summary>Staff cancel: cancels the Delhivery shipment first when there is one.</summary>
        public async Task<DbResult> CancelOrder(int id, string reason, int user)
        {
            if (string.IsNullOrWhiteSpace(reason)) return new DbResult { id = 0, message = "Please give a reason" };
            var o = orders.getShopOrder(id).ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return new DbResult { id = 0, message = "Order not found" };
            if (o["so_awb"] != null)
            {
                var c = await CancelShipment(id, user);
                if (c.id <= 0) return c;
            }
            return orders.cancel(id, reason.Trim(), user);
        }
    }

    /// <summary>Every 2 minutes: expire unpaid orders, send new orders to Delhivery (when enabled), refresh shipment status.</summary>
    public class ShopOrderWorker : BackgroundService
    {
        private readonly IServiceScopeFactory scopes;
        private readonly ILogger<ShopOrderWorker> logger;

        public ShopOrderWorker(IServiceScopeFactory _scopes, ILogger<ShopOrderWorker> _logger)
        {
            scopes = _scopes;
            logger = _logger;
        }

        protected override async Task ExecuteAsync(CancellationToken stop)
        {
            try { await Task.Delay(TimeSpan.FromSeconds(30), stop); } catch (OperationCanceledException) { return; }
            while (!stop.IsCancellationRequested)
            {
                try
                {
                    using var scope = scopes.CreateScope();
                    var orders = scope.ServiceProvider.GetRequiredService<IShopOrder>();
                    var flow = scope.ServiceProvider.GetRequiredService<ShopOrderFlow>();
                    orders.expirePendingOrders();
                    var pushed = await flow.PushDue();
                    var moved = await flow.TrackDue();
                    if (pushed > 0 || moved > 0) logger.LogInformation("Shop orders: {Pushed} sent to Delhivery, {Moved} status changes", pushed, moved);
                }
                catch (Exception ex)
                {
                    logger.LogWarning(ex, "Shop order worker run failed");
                }
                try { await Task.Delay(TimeSpan.FromMinutes(2), stop); } catch (OperationCanceledException) { return; }
            }
        }
    }
}
