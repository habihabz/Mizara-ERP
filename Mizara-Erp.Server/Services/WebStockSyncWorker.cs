namespace Mizara_Erp.Server.Services
{
    /// <summary>
    /// Every 30 minutes copies selling price, MRP and stock from Qbizo to the website products linked to a Qbizo item
    /// (WebProducts.wp_qbizo_item) and to the online shop variants linked to one (ProductVariants.pv_qbizo_item), so
    /// mizarafancy.com and shop.mizarafancy.com show current prices and stock. Skipped when Qbizo is not set up;
    /// a shop PC that is off just leaves the last values. Same work as the "Update from Qbizo" buttons.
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
                // each sync in its own scope, so one failing never stops the other
                if (!await run("Website", sp => sp.GetRequiredService<IWebsite>().syncWebProductsFromQbizo(stop), stop)) return;
                if (!await run("Shop", sp => sp.GetRequiredService<IShopQbizo>().syncFromQbizo(stop), stop)) return;
                try { await Task.Delay(TimeSpan.FromMinutes(30), stop); } catch (OperationCanceledException) { return; }
            }
        }

        /// <summary>Runs one sync; false only when the app is stopping.</summary>
        private async Task<bool> run(string what, Func<IServiceProvider, Task<Models.DbResult>> sync, CancellationToken stop)
        {
            try
            {
                using var scope = scopes.CreateScope();
                if (!scope.ServiceProvider.GetRequiredService<IQbizo>().getStatus().configured) return true;
                var r = await sync(scope.ServiceProvider);
                if (r.id > 0) logger.LogInformation("{What} products from Qbizo: {Message}", what, r.message);
            }
            catch (OperationCanceledException) when (stop.IsCancellationRequested) { return false; }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "{What} stock sync from Qbizo failed", what);
            }
            return true;
        }
    }
}
