using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;

namespace Mizara_Erp.Server.Controllers
{
    /// <summary>Product master for ERP pages: products, categories, brands, attributes (menu "Catalog").</summary>
    [Route("api/[controller]")]
    [ApiController]
    [Authorize]
    public class CatalogController : ControllerBase
    {
        private readonly ICatalog icat;
        private readonly IShopQbizo ishopq;
        private readonly ILogger<CatalogController> logger;

        public CatalogController(ICatalog _icat, IShopQbizo _ishopq, ILogger<CatalogController> _logger)
        {
            icat = _icat;
            ishopq = _ishopq;
            logger = _logger;
        }

        private IActionResult save(Func<string, int, DbResult> fn, CatalogSaveRequest r, string action)
        {
            if (r.item.ValueKind != System.Text.Json.JsonValueKind.Object) return BadRequest(new DbResult { message = "Invalid data" });
            try
            {
                return Ok(fn(r.item.GetRawText(), r.user));
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Catalog {Action} failed", action);
                return Ok(new DbResult { id = 0, message = ex.Message });
            }
        }

        // Categories
        [HttpPost("getCategories")]
        public IActionResult getCategories([FromBody] CatalogListRequest r) => Ok(icat.getCategories(r.active_only == "Y"));
        [HttpPost("createOrUpdateCategory")]
        public IActionResult createOrUpdateCategory([FromBody] CatalogSaveRequest r) => save(icat.createOrUpdateCategory, r, "category");
        [HttpPost("deleteCategory")]
        public IActionResult deleteCategory([FromBody] CatalogIdRequest r) => Ok(icat.deleteCategory(r.id));

        // Brands
        [HttpPost("getBrands")]
        public IActionResult getBrands([FromBody] CatalogListRequest r) => Ok(icat.getBrands(r.active_only == "Y"));
        [HttpPost("createOrUpdateBrand")]
        public IActionResult createOrUpdateBrand([FromBody] CatalogSaveRequest r) => save(icat.createOrUpdateBrand, r, "brand");
        [HttpPost("deleteBrand")]
        public IActionResult deleteBrand([FromBody] CatalogIdRequest r) => Ok(icat.deleteBrand(r.id));

        // Attributes
        [HttpPost("getAttributes")]
        public IActionResult getAttributes([FromBody] CatalogListRequest r) => Ok(icat.getAttributes(r.active_only == "Y"));
        [HttpPost("getAttributeValues")]
        public IActionResult getAttributeValues([FromBody] CatalogListRequest r) => Ok(icat.getAttributeValues(r.attribute, r.active_only == "Y"));
        [HttpPost("createOrUpdateAttribute")]
        public IActionResult createOrUpdateAttribute([FromBody] CatalogSaveRequest r) => save(icat.createOrUpdateAttribute, r, "attribute");
        [HttpPost("deleteAttribute")]
        public IActionResult deleteAttribute([FromBody] CatalogIdRequest r) => Ok(icat.deleteAttribute(r.id));

        // Products
        [HttpPost("getProducts")]
        public IActionResult getProducts([FromBody] ProductFilter f) => Ok(icat.getProducts(f));
        [HttpPost("getProduct")]
        public IActionResult getProduct([FromBody] CatalogIdRequest r)
        {
            var d = icat.getProduct(r.id);
            return d == null ? NotFound() : Ok(d);
        }
        [HttpPost("saveProduct")]
        public IActionResult saveProduct([FromBody] CatalogSaveRequest r) => save(icat.saveProduct, r, "product");
        [HttpPost("deleteProduct")]
        public IActionResult deleteProduct([FromBody] CatalogIdRequest r) => Ok(icat.deleteProduct(r.id));

        // Products from Qbizo (Add from Qbizo, Update from Qbizo, real photo by barcode)
        [HttpPost("importFromQbizo")]
        public async Task<IActionResult> importFromQbizo([FromBody] ShopImportRequest request, CancellationToken ct) =>
            request?.items == null || request.items.Count == 0 ? BadRequest() : Ok(await ishopq.importFromQbizo(request, ct));
        [HttpPost("getQbizoLinkedItems")]
        public IActionResult getQbizoLinkedItems() => Ok(ishopq.linkedItems());
        [HttpPost("syncFromQbizo")]
        public async Task<IActionResult> syncFromQbizo(CancellationToken ct) => Ok(await ishopq.syncFromQbizo(ct));
        [HttpPost("findProductPhoto")]
        public async Task<IActionResult> findProductPhoto([FromBody] CatalogIdRequest r, CancellationToken ct) => Ok(await ishopq.findProductPhoto(r.id, ct));

        // Stock
        [HttpPost("adjustStock")]
        public IActionResult adjustStock([FromBody] StockAdjustRequest r) => Ok(icat.adjustStock(r));
        [HttpPost("getStockLedger")]
        public IActionResult getStockLedger([FromBody] CatalogIdRequest r) => Ok(icat.getStockLedger(r.id));
    }
}
