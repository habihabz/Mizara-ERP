using System.Text;
using Microsoft.Extensions.Configuration;
using Microsoft.SqlServer.Dac;

namespace AzureSqlBackupTool;

internal class Program
{
    private static StreamWriter? _logWriter;

    private static int Main(string[] args)
    {
        var startTime = DateTime.Now;
        var baseDir = AppDomain.CurrentDomain.BaseDirectory;
        var isInteractive = args.Contains("--interactive") || args.Contains("/interactive");

        try
        {
            // 1. Load configuration from appsettings.json if present
            var configBuilder = new ConfigurationBuilder()
                .SetBasePath(baseDir)
                .AddJsonFile("appsettings.json", optional: true, reloadOnChange: false);

            var config = configBuilder.Build();

            var server = config["AzureSql:Server"] ?? throw new InvalidOperationException("AzureSql:Server is missing");
            var database = config["AzureSql:Database"] ?? "mizara-erp";
            var user = config["AzureSql:User"] ?? throw new InvalidOperationException("AzureSql:User is missing");
            var password = config["AzureSql:Password"] ?? throw new InvalidOperationException("AzureSql:Password is missing");
            var configuredFolder = config["AzureSql:ExportFolder"];
            var exportFolder = string.IsNullOrWhiteSpace(configuredFolder)
                ? Path.Combine(baseDir, "exports")
                : (Path.IsPathRooted(configuredFolder) ? configuredFolder : Path.GetFullPath(configuredFolder, baseDir));

            if (!int.TryParse(config["AzureSql:RetentionDays"], out var retentionDays))
            {
                retentionDays = 30;
            }

            // 2. Ensure directories exist
            var logFolder = Path.Combine(exportFolder, "Logs");
            Directory.CreateDirectory(exportFolder);
            Directory.CreateDirectory(logFolder);

            // 3. Setup log file
            var timestamp = DateTime.Now.ToString("yyyyMMdd_HHmmss");
            var bacpacFileName = $"{database}_{timestamp}.bacpac";
            var bacpacPath = Path.Combine(exportFolder, bacpacFileName);
            var logFilePath = Path.Combine(logFolder, $"{database}_{timestamp}.log");

            _logWriter = new StreamWriter(new FileStream(logFilePath, FileMode.Create, FileAccess.Write, FileShare.Read), Encoding.UTF8);

            Log("=========================================================================");
            Log($"[START] Azure SQL Database Export: {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
            Log($"Server       : {server}");
            Log($"Database     : {database}");
            Log($"User         : {user}");
            Log($"Target File  : {bacpacPath}");
            Log($"Log File     : {logFilePath}");
            Log($"Retention    : {retentionDays} days");
            Log("=========================================================================");
            Console.WriteLine();

            // 4. Build connection string
            var connStr = $"Server=tcp:{server},1433;Database={database};User ID={user};Password={password};Encrypt=True;TrustServerCertificate=True;Connection Timeout=120;";

            Log("[INFO] Initializing DacServices engine...");
            var dacServices = new DacServices(connStr);

            dacServices.Message += (s, e) =>
            {
                if (e.Message != null)
                {
                    Log($"[DacFx] {e.Message.MessageType}: {e.Message.Message}");
                }
            };

            dacServices.ProgressChanged += (s, e) =>
            {
                if (!string.IsNullOrWhiteSpace(e.Message))
                {
                    Log($"[PROGRESS] {e.Message}");
                }
            };

            Log($"[INFO] Exporting '{database}' to '{bacpacPath}'... This may take a few minutes.");

            dacServices.ExportBacpac(bacpacPath, database);

            var elapsed = DateTime.Now - startTime;
            Console.WriteLine();
            LogSuccess($"[SUCCESS] Database export completed successfully in {elapsed.TotalMinutes:F1} minutes ({elapsed.TotalSeconds:F0} seconds)!");
            LogSuccess($"[SUCCESS] BACPAC saved to: {bacpacPath}");

            // 5. Retention cleanup
            if (retentionDays > 0)
            {
                CleanOldBackups(exportFolder, retentionDays);
            }

            Log("=========================================================================");
            Log($"[END] Finished at {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
            Log("=========================================================================");

            if (isInteractive)
            {
                Console.WriteLine("\nPress any key to exit...");
                Console.ReadKey();
            }

            return 0;
        }
        catch (Exception ex)
        {
            Console.WriteLine();
            LogError($"[ERROR] Export failed with error: {ex.Message}");
            if (ex.InnerException != null)
            {
                LogError($"[ERROR Details] {ex.InnerException.Message}");
            }
            LogError(ex.ToString());

            if (isInteractive)
            {
                Console.WriteLine("\nPress any key to exit...");
                Console.ReadKey();
            }

            return 1;
        }
        finally
        {
            _logWriter?.Flush();
            _logWriter?.Dispose();
        }
    }

    private static void CleanOldBackups(string exportFolder, int retentionDays)
    {
        try
        {
            Log($"[INFO] Checking for backups older than {retentionDays} days in '{exportFolder}'...");
            var cutoffDate = DateTime.Now.AddDays(-retentionDays);
            var dir = new DirectoryInfo(exportFolder);
            var oldFiles = dir.GetFiles("*.bacpac")
                .Where(f => f.LastWriteTime < cutoffDate)
                .ToList();

            if (oldFiles.Count == 0)
            {
                Log("[INFO] No old backups found to clean up.");
                return;
            }

            foreach (var file in oldFiles)
            {
                try
                {
                    file.Delete();
                    Log($"[CLEANUP] Deleted old backup: {file.Name} (Created: {file.LastWriteTime:yyyy-MM-dd})");
                }
                catch (Exception ex)
                {
                    LogError($"[WARNING] Could not delete {file.Name}: {ex.Message}");
                }
            }
        }
        catch (Exception ex)
        {
            LogError($"[WARNING] Error during retention cleanup: {ex.Message}");
        }
    }

    private static void Log(string message)
    {
        Console.WriteLine(message);
        _logWriter?.WriteLine(message);
    }

    private static void LogSuccess(string message)
    {
        var prev = Console.ForegroundColor;
        Console.ForegroundColor = ConsoleColor.Green;
        Console.WriteLine(message);
        Console.ForegroundColor = prev;
        _logWriter?.WriteLine(message);
    }

    private static void LogError(string message)
    {
        var prev = Console.ForegroundColor;
        Console.ForegroundColor = ConsoleColor.Red;
        Console.WriteLine(message);
        Console.ForegroundColor = prev;
        _logWriter?.WriteLine(message);
    }
}
