using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Product master (db/create_products.sql): categories, brands, attributes, products, variants, stock.
    /// Reads return rows as dictionaries (column name -> value, SQL NULL -> null); writes send one JSON object to the SP.
    /// </summary>
    public interface ICatalog
    {
        List<Dictionary<string, object?>> getCategories(bool activeOnly);
        DbResult createOrUpdateCategory(string json, int user);
        DbResult deleteCategory(int id);

        List<Dictionary<string, object?>> getBrands(bool activeOnly);
        DbResult createOrUpdateBrand(string json, int user);
        DbResult deleteBrand(int id);

        List<Dictionary<string, object?>> getAttributes(bool activeOnly);
        List<Dictionary<string, object?>> getAttributeValues(int attribute, bool activeOnly);
        DbResult createOrUpdateAttribute(string json, int user);
        DbResult deleteAttribute(int id);

        List<Dictionary<string, object?>> getProducts(ProductFilter filter);
        ProductDetail? getProduct(int id);
        DbResult saveProduct(string json, int user);
        DbResult deleteProduct(int id);

        DbResult adjustStock(StockAdjustRequest request);
        List<Dictionary<string, object?>> getStockLedger(int variant);
    }
}
