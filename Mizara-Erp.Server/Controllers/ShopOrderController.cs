using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>ERP > Online Shop > Orders: list, status, notes, refunds and Delhivery shipments.</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class ShopOrderController : ControllerBase
    {
        private readonly IShopOrder orders;
        private readonly ShopOrderFlow flow;
        private readonly DelhiveryClient delhivery;
        private readonly RazorpayClient razorpay;

        public ShopOrderController(IShopOrder _orders, ShopOrderFlow _flow, DelhiveryClient _delhivery, RazorpayClient _razorpay)
        {
            orders = _orders;
            flow = _flow;
            delhivery = _delhivery;
            razorpay = _razorpay;
        }

        /// <summary>Which integrations are switched on (shown as a setup checklist on the Orders page).</summary>
        [HttpPost("getSetup")]
        public IActionResult getSetup() => Ok(new
        {
            delhivery = delhivery.IsConfigured,
            delhiveryStaging = delhivery.IsStaging,
            pickupLocation = orders.getConstant("DELHIVERY_PICKUP_LOCATION"),
            autoPush = flow.AutoPush,
            razorpay = razorpay.IsConfigured,
            razorpayLive = razorpay.KeyId.StartsWith("rzp_live_"),
            razorpayWebhook = razorpay.HasWebhook,
        });

        [HttpPost("getShopOrders")]
        public IActionResult getShopOrders([FromBody] ShopOrderFilter f) => Ok(orders.getShopOrders(f));

        [HttpPost("getCounts")]
        public IActionResult getCounts() => Ok(orders.getShopOrderCounts());

        [HttpPost("getShopOrder")]
        public IActionResult getShopOrder([FromBody] ShopOrderIdRequest r)
        {
            var s = orders.getShopOrder(r.id);
            var o = s.ElementAtOrDefault(0)?.FirstOrDefault();
            if (o == null) return NotFound();
            return Ok(new { order = o, items = s.ElementAtOrDefault(1), events = s.ElementAtOrDefault(2) });
        }

        [HttpPost("updateStatus")]
        public IActionResult updateStatus([FromBody] ShopOrderStatusRequest r) => Ok(orders.updateStatus(r.id, r.status ?? "", r.note, r.user));

        [HttpPost("cancel")]
        public async Task<IActionResult> cancel([FromBody] ShopOrderNoteRequest r) => Ok(await flow.CancelOrder(r.id, r.reason ?? "", r.user));

        [HttpPost("addNote")]
        public IActionResult addNote([FromBody] ShopOrderNoteRequest r) => Ok(orders.addNote(r.id, r.note ?? "", r.is_public, r.user));

        [HttpPost("markRefunded")]
        public IActionResult markRefunded([FromBody] ShopOrderNoteRequest r) => Ok(orders.markRefunded(r.id, r.note, r.user));

        [HttpPost("updatePackage")]
        public IActionResult updatePackage([FromBody] ShopOrderPackageRequest r) =>
            Ok(orders.updatePackage(r.id, r.weight, r.length, r.width, r.height, r.user));

        [HttpPost("sendToDelhivery")]
        public async Task<IActionResult> sendToDelhivery([FromBody] ShopOrderIdRequest r) => Ok(await flow.PushToDelhivery(r.id, r.user));

        [HttpPost("refreshTracking")]
        public async Task<IActionResult> refreshTracking([FromBody] ShopOrderIdRequest r) => Ok(await flow.Refresh(r.id));

        [HttpPost("cancelShipment")]
        public async Task<IActionResult> cancelShipment([FromBody] ShopOrderIdRequest r) => Ok(await flow.CancelShipment(r.id, r.user));

        /// <summary>Delhivery shipping label (PDF link) for the order's AWB.</summary>
        [HttpPost("label")]
        public async Task<IActionResult> label([FromBody] ShopOrderIdRequest r)
        {
            var awb = orders.getShopOrder(r.id).ElementAtOrDefault(0)?.FirstOrDefault()?["so_awb"]?.ToString();
            if (string.IsNullOrEmpty(awb)) return Ok(new { id = 0, message = "This order has no Delhivery shipment" });
            var (url, error) = await delhivery.LabelUrl(awb);
            return Ok(url != null ? new { id = r.id, message = url } : new { id = 0, message = error ?? "No label" });
        }

        /// <summary>Books a Delhivery pickup from the shop's pickup location.</summary>
        [HttpPost("requestPickup")]
        public async Task<IActionResult> requestPickup([FromBody] ShopPickupRequest r)
        {
            var time = System.Text.RegularExpressions.Regex.IsMatch(r.time ?? "", @"^\d{2}:\d{2}$") ? r.time + ":00" : "14:00:00";
            var (ok, msg) = await delhivery.RequestPickup(orders.getConstant("DELHIVERY_PICKUP_LOCATION"), r.date, time, r.count);
            return Ok(new { id = ok ? 1 : 0, message = msg });
        }
    }
}
