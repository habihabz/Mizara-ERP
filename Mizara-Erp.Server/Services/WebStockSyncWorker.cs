namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Every 30 minutes copies selling price, MRP and stock from Qbizo to the website products linked to a Qbizo item
    /// (WebProducts.wp_qbizo_item), so mizarafancy.com shows current prices and stock. Skipped when Qbizo is not set up;
    /// a shop PC that is off just leaves the last values. Same work as the "Update from Qbizo" button in Website Products.
    /// </summary>
    public class WebStockSyncWorker : BackgroundService
    {
        private readonly IServiceScopeFactory scopes;
        private readonly ILogger<WebStockSyncWorker> logger;

        public WebStockSyncWorker(IServiceScopeFactory _scopes, ILogger<WebStockSyncWorker> _logger)
        {
            scopes = _scopes;
            logger = _logger;
        }

        protected override async Task ExecuteAsync(CancellationToken stop)
        {
            try { await Task.Delay(TimeSpan.FromMinutes(1), stop); } catch (OperationCanceledException) { return; }
            while (!stop.IsCancellationRequested)
            {
                try
                {
                    using var scope = scopes.CreateScope();
                    if (scope.ServiceProvider.GetRequiredService<IQbizo>().getStatus().configured)
                    {
                        var r = await scope.ServiceProvider.GetRequiredService<IWebsite>().syncWebProductsFromQbizo(stop);
                        if (r.id > 0) logger.LogInformation("Website products from Qbizo: {Message}", r.message);
                    }
                }
                catch (OperationCanceledException) { return; }
                catch (Exception ex)
                {
                    logger.LogWarning(ex, "Website stock sync from Qbizo failed");
                }
                try { await Task.Delay(TimeSpan.FromMinutes(30), stop); } catch (OperationCanceledException) { return; }
            }
        }
    }
}
