using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Internal;
using Newtonsoft.Json.Linq;
using System.Data;
using System.Diagnostics;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Mizara_Erp.Server.Repository
{
    public class AIRepository : IAIService
    {
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly IConfiguration _configuration;
        private readonly string _apiKey;
        private DBContext db;

        public AIRepository(DBContext _db, IHttpClientFactory httpClientFactory, IConfiguration configuration)
        {
            db = _db;
            _httpClientFactory = httpClientFactory?? throw new ArgumentNullException(nameof(httpClientFactory));

            _apiKey = configuration["OpenAi:ApiKey"]
                ?? throw new Exception("Missing OpenAI API key");
        }

        public DataTable ExecuteDynamicQuery(string aiSql)
        {
            if (string.IsNullOrWhiteSpace(aiSql))
                throw new Exception("Empty SQL query received.");

            string sql = aiSql.Trim();
            string sqlLower = sql.ToLowerInvariant();

            // -----------------------------------------
            // 1️⃣ Allow SELECT, ;WITH (CTE), or EXEC
            // -----------------------------------------
            bool isSelect = sqlLower.StartsWith("select");
            bool isCte = sqlLower.StartsWith(";with") || sqlLower.StartsWith("with");
            bool isExec = sqlLower.StartsWith("exec ") || sqlLower.StartsWith("execute ");

            if (!isSelect && !isCte && !isExec)
                throw new Exception("Only SELECT queries, CTEs (;WITH / WITH), or stored procedures (EXEC) are allowed.");

            // -----------------------------------------
            // 2️⃣ Block dangerous DML / DDL
            // -----------------------------------------
            string[] forbidden =
            {
        " insert ", " update ", " delete ", " drop ",
        " alter ", " truncate ", " merge ",
        " create ", " replace ", " rename ",
        " sp_executesql", " exec(", " execute(",
        "--", "/*", "*/"
    };

            foreach (var bad in forbidden)
            {
                if (sqlLower.Contains(bad))
                    throw new Exception($"Dangerous SQL detected: '{bad.Trim()}' is not allowed.");
            }

            // -----------------------------------------
            // 3️⃣ Semicolon rules
            // -----------------------------------------
            // Allowed cases:
            // - Leading ;WITH
            // - Single trailing semicolon
            // Disallowed: multiple statements

            if (sql.Contains(";"))
            {
                // Remove leading ; for CTE
                string normalized = sql.TrimStart();

                if (normalized.StartsWith(";"))
                    normalized = normalized.Substring(1).TrimStart();

                // Allow only one trailing semicolon
                int semicolonCount = normalized.Count(c => c == ';');

                if (semicolonCount > 1 || (semicolonCount == 1 && !normalized.EndsWith(";")))
                    throw new Exception("Multiple SQL statements are not allowed.");
            }

            // -----------------------------------------
            // 4️⃣ Execute safely
            // -----------------------------------------
            var dt = new DataTable();

            using (var conn = db.Database.GetDbConnection())
            {
                if (conn.State == ConnectionState.Closed)
                    conn.Open();

                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = sql;
                    cmd.CommandType = isExec
                        ? CommandType.StoredProcedure
                        : CommandType.Text;

                    using (var reader = cmd.ExecuteReader())
                    {
                        dt.Load(reader);
                    }
                }
            }

            return dt;
        }

        public List<ProcedureInfo> getProcedures()
        {
            List<ProcedureInfo> procedureInfos= db.Set<ProcedureInfo>()
                     .FromSqlRaw("EXEC dbo.getProcedures")
                     .ToList();

            return procedureInfos;
        }

        public ProcedureInfo getProcedure(string pi_name)
        {
            var _pi_name = new SqlParameter("pi_name", pi_name + "");
            ProcedureInfo procedureInfo = db.Set<ProcedureInfo>()
                     .FromSqlRaw("EXEC dbo.getProcedure @pi_name", _pi_name)
                     .ToList().FirstOrDefault() ?? new ProcedureInfo();

            return procedureInfo;
        }

        public List<TableColumnInfo> getTableInformations()
        {
            return db.Set<TableColumnInfo>()
                     .FromSqlRaw("EXEC dbo.getTableInformations")
                     .ToList();
        }

        public async Task<string> CallOpenAI_Sql(string prompt)
        {
            var client = _httpClientFactory.CreateClient();
            client.Timeout = TimeSpan.FromMinutes(3);

            client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _apiKey);

            var payload = new
            {
                model = "gpt-5.2",
                temperature = 0,
                max_completion_tokens = 800,
                messages = new[]
                {
                new {
                    role = "system",
                    content = @"You are an ERP SQL generator.
                    Return ONLY SQL.
                    If the request is not ERP-related, return EMPTY string.
                    No explanation. No markdown.
                    Should be Change the Output Column name to User Friendly name eg column_name To [Column Name]
                    Join Forien key Columns with master tables and take neccessory Column names  
                    Use ONLY tables and columns explicitly listed in the reference schema
                    Do not assume, infer, or create any table or column that is not present in the provided reference. Always use user-friendly aliases for selected columns.
                    if any where condition for any text value like name you should trim unwanted charectore from both sides 
                "
                 },
                 new {
                    role = "user",
                    content = prompt
                    }
                }
            };

            using var cts = new CancellationTokenSource(TimeSpan.FromMinutes(3));

            var body = new StringContent(
                JsonSerializer.Serialize(payload),
                Encoding.UTF8,
                "application/json"
            );

            var response = await client.PostAsync(
                "https://api.openai.com/v1/chat/completions",
                body,
                cts.Token
            );

            string json = await response.Content.ReadAsStringAsync(cts.Token);
            using var doc = JsonDocument.Parse(json);

            return doc.RootElement
                .GetProperty("choices")[0]
                .GetProperty("message")
                .GetProperty("content")
                .GetString() ?? "";
        }

        public async Task<object> CallOpenAI_Visual(string userMessage, DataTable data)
        {
            var client = _httpClientFactory.CreateClient();
            client.Timeout = TimeSpan.FromMinutes(2);
            client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _apiKey);

            // 1️⃣ Prepare SAFE data (schema + preview)
            var safeRows = DataTableToJson(data).ToList();

            var schema = data.Columns
                .Cast<DataColumn>()
                .Select(c => new { name = c.ColumnName, type = c.DataType.Name })
                .ToList();

            var inputPayload = new
            {
                schema,
                previewRows = safeRows
            };

            string dataJson = JsonSerializer.Serialize(inputPayload);

            // 2️⃣ STRICT prompt (NO full data echo)
            string prompt = $@"
            User Question:
            {userMessage}
            
            Result Data (JSON):
            {dataJson}
            
            TASK:
            Select the BEST UI view.
            
            RULES:
            - Use ONLY schema column names
            - If graph is not meaningful → table
            - Graph data MUST be aggregated
            - DO NOT repeat previewRows in output
            - Output VALID JSON ONLY
            - No markdown
            - No explanation
            
            OUTPUT FORMAT:
            {{
              ""view"": ""table|bar|line|pie"",
              ""graph"": {{
                ""type"": ""bar|line|pie"",
                ""xField"": ""column_or_null"",
                ""yField"": ""column_or_null"",
                ""data"": [ {{ ""x"": "", ""y"": 0 }} ]
              }},
              ""table"": {{
                ""columns"": [ {{ ""field"": ""column"", ""header"": ""Column Name"" }} ]
              }}
            }}
            ";
            
                        // 3️⃣ OpenAI call
            var payload = new
            {
                model = "gpt-4.1-mini",
                temperature = 0,
                max_completion_tokens = 400,
                messages = new[]
                {
            new { role = "system", content = "Return STRICT JSON only." },
            new { role = "user", content = prompt }
        }
            };

            var response = await client.PostAsync(
                "https://api.openai.com/v1/chat/completions",
                new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json")
            );

            var raw = await response.Content.ReadAsStringAsync();

            // 4️⃣ Extract AI content
            using var doc = JsonDocument.Parse(raw);
            string aiText = doc.RootElement
                .GetProperty("choices")[0]
                .GetProperty("message")
                .GetProperty("content")
                .GetString() ?? "";

            aiText = aiText.Trim();

            // 5️⃣ HARD JSON validation
            VisualAiResult aiResult;
            try
            {
                JsonDocument.Parse(aiText);
                aiResult = JsonSerializer.Deserialize<VisualAiResult>(
                    aiText,
                    new JsonSerializerOptions { PropertyNameCaseInsensitive = true }
                )!;
            }
            catch
            {
                // FAIL SAFE → TABLE ONLY
                return new
                {
                    width = 900,
                    height = 600,
                    view = "table",
                    table = new
                    {
                        columns = data.Columns
                            .Cast<DataColumn>()
                            .Select(c => new { field = c.ColumnName, header = c.ColumnName }),
                        data = safeRows
                    }
                };
            }

            var graphData = BuildGraphData(
                 safeRows,
                 aiResult.Graph.XField,
                 aiResult.Graph.YField
            );
            return new
            {
                width = 900,
                height = 600,
                background = "#ffffff",
                view = aiResult.View ?? "table",
                graph = aiResult.Graph == null ? null : new
                {
                    type = aiResult.Graph.Type,
                    xField = aiResult.Graph.XField,
                    yField = aiResult.Graph.YField,
                    data = graphData
                },
                table = new
                {
                    columns = data.Columns
              .Cast<DataColumn>()
              .Select(c => new { field = c.ColumnName, header = c.ColumnName }),
                    data = safeRows
                }
            };
        }
        public class VisualAiResult
        {
            public string? View { get; set; }
            public VisualGraph? Graph { get; set; }
            public VisualTable? Table { get; set; }
        }

        public class VisualGraph
        {
            public string? Type { get; set; }   // bar | line | pie
            public string? XField { get; set; }
            public string? YField { get; set; }

            // AI SHOULD NOT FILL THIS
            public List<VisualPoint>? Data { get; set; }
        }

        public class VisualPoint
        {
            public string? X { get; set; }
            public decimal Y { get; set; }
        }

        public class VisualTable
        {
            public List<VisualColumn>? Columns { get; set; }
        }

        public class VisualColumn
        {
            public string? Field { get; set; }
            public string? Header { get; set; }
        }

        private static List<Dictionary<string, object>> BuildGraphData(
       IEnumerable<Dictionary<string, object?>> rows,
       string? xField,
       string? yField)
        {
            if (string.IsNullOrWhiteSpace(xField) || string.IsNullOrWhiteSpace(yField))
                return new List<Dictionary<string, object>>();

            return rows
                .Where(r => r.ContainsKey(xField) && r.ContainsKey(yField))
                .GroupBy(r => r[xField]?.ToString() ?? "Unknown")
                .Select(g => new Dictionary<string, object>
                {
                    [xField] = g.Key,
                    [yField] = g.Sum(r =>
                        r[yField] == null ? 0 : Convert.ToDecimal(r[yField]))
                })
                .ToList();
        }
        public async Task<bool> IsErpIntent(string message)
        {
            var client = _httpClientFactory.CreateClient();
            client.Timeout = TimeSpan.FromMinutes(2);

            client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _apiKey);

            string prompt = $@"
                Message:
                {message}
                
                TASK:
                Classify whether the message requires ERP SYSTEM DATA.
                
                ERP means:
                - Requires data stored in ERP tables
                - Mentions list, show, get, fetch, count, report, available
                - Refers to ERP entities (users, customers, suppliers, stock, sales, roles, masters)
                
                Examples → ERP:
                - what are the customers available
                - list all users
                - show suppliers
                - role wise users count
                - available stock
                - sales report for last month
                
                NOT_ERP means:
                - Greetings (hi, hello)
                - Casual conversation
                - Personal questions
                - General knowledge
                - Mentions users/customers WITHOUT system intent
                
                RULES:
                - This is ONLY classification
                - DO NOT generate SQL
                - DO NOT explain
                
                Reply ONLY:
                ERP
                NOT_ERP
                ";

            var payload = new
            {
                model = "gpt-4.1-mini",
                temperature = 0,
                max_completion_tokens = 5,
                messages = new[]
                {
            new { role = "system", content = "You are a strict ERP intent classifier." },
            new { role = "user", content = prompt }
        }
            };

            var body = new StringContent(
                JsonSerializer.Serialize(payload),
                Encoding.UTF8,
                "application/json"
            );

            var response = await client.PostAsync(
                "https://api.openai.com/v1/chat/completions",
                body
            );

            var json = await response.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(json);

            var result = doc.RootElement
                .GetProperty("choices")[0]
                .GetProperty("message")
                .GetProperty("content")
                .GetString();

            return result?.Trim().Equals("ERP", StringComparison.OrdinalIgnoreCase) == true;
        }

        public async Task<string> CallOpenAI_Normal(string message)
        {
            if (string.IsNullOrWhiteSpace(message))
                return "";

            var client = _httpClientFactory.CreateClient();
            client.Timeout = TimeSpan.FromSeconds(30);

            client.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", _apiKey);

            var payload = new
            {
                model = "gpt-4.1-mini",   // fast & cheap for chat
                temperature = 0.7,
                max_completion_tokens = 300,
                messages = new[]
                {
            new {
                role = "system",
                content = @"You are a polite, concise ERP assistant.
                    If the message is a greeting, respond briefly.
                    Do NOT generate SQL.
                    Do NOT mention databases or ERP internals unless asked."
            },
            new {
                role = "user",
                content = message
            }
            }
            };

            var body = new StringContent(
                JsonSerializer.Serialize(payload),
                Encoding.UTF8,
                "application/json"
            );

            var response = await client.PostAsync(
                "https://api.openai.com/v1/chat/completions",
                body
            );

            var json = await response.Content.ReadAsStringAsync();

            using var doc = JsonDocument.Parse(json);
            return doc.RootElement
                .GetProperty("choices")[0]
                .GetProperty("message")
                .GetProperty("content")
                .GetString() ?? "";
        }

        public string CleanSql(string? sql)
        {
            if (string.IsNullOrWhiteSpace(sql))
                return string.Empty;

            // Remove markdown blocks (```sql, ```json, ```)
            sql = Regex.Replace(sql, @"```(sql|json)?", "", RegexOptions.IgnoreCase)
                       .Replace("```", "");

            // Remove backticks & smart quotes
            sql = sql.Replace("`", "")
                     .Replace("“", "\"")
                     .Replace("”", "\"");

            // Extract first SQL statement
            var match = Regex.Match(
                sql,
                @"\b(SELECT|WITH|INSERT|UPDATE|DELETE)\b[\s\S]*",
                RegexOptions.IgnoreCase
            );

            if (!match.Success)
                return string.Empty;

            sql = match.Value;

            // Block multi-statement execution
            int semicolonIndex = sql.IndexOf(';');
            if (semicolonIndex >= 0)
                sql = sql[..semicolonIndex];

            // Normalize whitespace
            sql = Regex.Replace(sql, @"\s+", " ").Trim();

            return sql;
        }

        private static List<Dictionary<string, object?>> DataTableToJson(DataTable table)
        {

            var rows = new List<Dictionary<string, object?>>();

            foreach (DataRow dr in table.Rows)
            {
                var row = new Dictionary<string, object?>();

                foreach (DataColumn col in table.Columns)
                {
                    var value = dr[col];

                    if (value == DBNull.Value)
                        row[col.ColumnName] = null;
                    else if (value is DateTime dt)
                        row[col.ColumnName] = dt.ToString("yyyy-MM-dd HH:mm:ss");
                    else if (value is TimeSpan ts)
                        row[col.ColumnName] = ts.ToString();
                    else
                        row[col.ColumnName] = Convert.ToString(value);
                   
                }
              
                rows.Add(row);
            }
           
            return rows;
        }

    }
}
