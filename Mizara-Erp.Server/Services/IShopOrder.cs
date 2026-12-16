using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>Online-shop orders (db/create_orders.sql): checkout, payments, status, Delhivery shipments.</summary>
    public interface IShopOrder
    {
        // shop (customer)
        Dictionary<string, object?>? placeOrder(int customer, string json);
        DbResult setRazorpayOrder(int id, string razorpayOrderId);
        Dictionary<string, object?>? markOrderPaid(string razorpayOrderId, string paymentId, string source);
        DbResult customerCancel(int customer, string no, string reason);
        void expirePendingOrders();
        List<Dictionary<string, object?>> getOrders(int customer);
        List<List<Dictionary<string, object?>>> getOrder(string no, int? customer, string? phone);

        // ERP
        List<Dictionary<string, object?>> getShopOrders(ShopOrderFilter f);
        List<Dictionary<string, object?>> getShopOrderCounts();
        List<List<Dictionary<string, object?>>> getShopOrder(int id);
        DbResult updateStatus(int id, string status, string? note, int user);
        DbResult cancel(int id, string reason, int user);
        DbResult addNote(int id, string note, bool isPublic, int user);
        DbResult markRefunded(int id, string? note, int user);
        DbResult updatePackage(int id, int weight, decimal? length, decimal? width, decimal? height, int user);

        // Delhivery
        List<int> getOrdersToPush();
        List<Dictionary<string, object?>> getOrdersToTrack();
        DbResult setShipment(int id, string? awb, string? error, int? user);
        DbResult clearShipment(int id, int? user);
        DbResult updateTracking(int id, string? newStatus, string? courierStatus, string? statusType, DateTime? statusDate,
                                string? location, string? instructions, DateTime? expected);

        string getConstant(string key);
    }
}
