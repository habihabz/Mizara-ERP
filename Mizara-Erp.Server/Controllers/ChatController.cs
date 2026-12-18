using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Middleware;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Rewrite;
using Microsoft.Extensions.Configuration;
using System;
using System.Collections.Generic;
using System.Data;
using System.Diagnostics;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Threading;

namespace Mizara_Erp.Server.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    [MobileMenu("ai_assistant")]
    public class ChatController : ControllerBase
    {
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly IAIService _aiService;
        private readonly IAiRule _aiRule;
        private readonly IChat ichat;
        private readonly string _apiKey;

        private readonly DataTableConvert _dataTableConvert = new();

        // 🔥 Cached helpers (loaded once per app)
        private static object? CachedSchema;
        private static object? CachedRules;
        //private static object? CachedProcedures;


        public ChatController(
            IHttpClientFactory httpClientFactory,
            IConfiguration configuration,
            IAIService aiService,
            IAiRule aiRule,
            IChat _ichat)
        {
            _httpClientFactory = httpClientFactory;
            _aiService = aiService;
            _aiRule = aiRule;
            ichat = _ichat;

            _apiKey = configuration["OpenAi:ApiKey"]
                ?? throw new Exception("Missing OpenAI API key");
        }

        // ===================== MAIN ENDPOINT =====================
        [HttpPost("ask")]
        public async Task<IActionResult> Ask([FromBody] ChatRequest req)
        {
            string aiSql = "";
            string sqlPrompt = "";
            DbResult dbResult = new DbResult();
            string randomId = $"CT{DateTime.UtcNow:yyyyMMddHHmmss}{Random.Shared.Next(1000, 9999)}";


            Chat chat = new()
            {
                ct_session_id = req.sessionId,
                ct_question = req.message,
                ct_cre_by = req.userId

            };

            try
            {

                var previousMessages = ichat
                    .GetChatsBySession(req.sessionId, req.userId)
                    .Select(x => new { x.ct_question, x.ct_sql,x.ct_response })
                    .ToList();
          
                bool isErp = await _aiService.IsErpIntent(req.message);


           
                if (!isErp)
                {
                   
                    string normalAnswer = await _aiService.CallOpenAI_Normal(req.message);

                    chat.ct_response = normalAnswer;
                    dbResult= ichat.CreateChat(chat);

                    return Ok(new { Sql = "", Html = normalAnswer, GenPrompt = sqlPrompt, RandomId = randomId,ctId= dbResult.id });
                }

                bool isFirstErpQuery = !previousMessages.Any(x => !string.IsNullOrWhiteSpace(x.ct_sql));

          
                if (isFirstErpQuery && CachedSchema == null)
                {
                    CachedSchema = _aiService.getTableInformations()
                      .GroupBy(x => new { x.TableName, x.TableRemarks })
                      .Select(g => new
                      {
                          TableName = g.Key.TableName,
                          TableRemarks = g.Key.TableRemarks,
                          Columns = g.Select(c => new
                          {
                              ColumnName = c.ColumnName,
                              ColumnRemarks = c.ColumnRemarks
                          }).ToList()
                      })
                      .ToList();

                    CachedRules = _aiRule.getAiRules()
                        .Where(x => x.ar_active_yn == "Y")
                        .Select((x, i) => $"{i + 1}. {x.ar_details}")
                        .ToList();
                }
                var sqlPromptObj = new
                {
                    role = "system",
                    name = "ERP_SQL_Generator",
                    instructions = new
                    {
                        intent_check = new
                        {
                            rule = "Generate SQL only for ERP-related data questions",
                            non_erp_behavior = "Return empty sql string"
                        },
                        hard_rules = new[]
                        {
                            "Never return plain SQL",
                            "Do not explain",
                            "Do not output markdown"
                        },
                        business_context = new
                        {
                            domain = "Retail ERP for a fancy store selling jewellery, cosmetics and perfume",
                            stock_granularity = "Products are stocked by quantity per SKU and shop",
                            calculation_level = "Stock, sales and availability are quantity-based (SUM of qty), per product and shop"
                        },
                        data_rules = new[]
                        {
                            new {
                                rule = "_yn columns",
                                handling = "Treat NULL as default logical value",
                                example = "ISNULL(column_yn,'N') = 'N'"
                            },
                            new {
                                rule = "Column prefixes",
                                handling = "Use prefixes to identify table ownership",
                                example = ""
                            },
                             new {
                                rule = "Column Should be alias ",
                                handling = "Make User Friendly",
                                example = "column_name =Column Name"
                            }
                            
                        },
                        reference_context = new
                        {
                            ai_rules = CachedRules,
                            schema = CachedSchema,
                            previous_messages = previousMessages
                        },
                        user_question = req.message,
                        output_contract = new
                        {
                            sql = ""
                        }
                    }
                };

                var jsonOptions = new JsonSerializerOptions
                {
                    Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
                    WriteIndented = true
                };

                 sqlPrompt = JsonSerializer.Serialize(sqlPromptObj, jsonOptions);
              
                string aiResponse = await _aiService.CallOpenAI_Sql(sqlPrompt);

                aiSql = _aiService.CleanSql(aiResponse);
            
                DataTable dt = _aiService.ExecuteDynamicQuery(aiSql);

                if (dt.Rows.Count == 0)
                {
                    chat.ct_response = "No Data";
                    chat.ct_sql = JsonSerializer.Serialize(
                            aiSql,
                            new JsonSerializerOptions { WriteIndented = false }
                    );
                    dbResult = ichat.CreateChat(chat);
                    return Ok(new
                    {
                        Sql = aiSql,
                        Html = chat.ct_response,
                        GenPrompt = sqlPrompt,
                        RandomId = randomId,
                        ctId = dbResult.id

                    });
                }

               // string html = _dataTableConvert.ToBootstrapTable(dt, randomId);

                object? aiVisual = null;
                try
                {
                    aiVisual = await _aiService.CallOpenAI_Visual(req.message, dt);

                }
                catch(Exception )
                {
                    aiVisual = null;
                }

                chat.ct_response = JsonSerializer.Serialize(
                        aiVisual,
                        new JsonSerializerOptions { WriteIndented = false }
                );
                chat.ct_sql = JsonSerializer.Serialize(
                        aiSql,
                        new JsonSerializerOptions { WriteIndented = false }
                );
                dbResult=ichat.CreateChat(chat);

                return Ok(new
                {
                    Sql = aiSql,
                   // Html = html,
                    GenPrompt = sqlPrompt,
                    AiVisual = aiVisual,
                    RandomId = randomId,
                    ctId = dbResult.id
                });
            }
            catch (Exception ex)
            {
                chat.ct_response = JsonSerializer.Serialize(ex.InnerException);
                dbResult=ichat.CreateChat(chat);
                return Ok(new { Sql = aiSql, Html = ex.Message, GenPrompt = sqlPrompt, RandomId = randomId, ctId = dbResult.id });
            }
        }


        [HttpPost("getMyMostUsedPrompts")]
        [Authorize]
        public List<string> getMyMostUsedPrompts(int id)
        {
            List<string> chats =new  List<string>();
            chats = ichat.getMyMostUsedPrompts(id);
            return chats;
        }

        [HttpPost("clearCache")]
        [Authorize]
        public DbResult clearCache()
        {
            DbResult dbResult = new DbResult();
            CachedSchema = null;
            CachedRules = null;
            dbResult.message = "Success";
            return dbResult;
        }


        [HttpPost("savePrompt")]
        [Authorize]
        public DbResult savePrompt([FromBody] int id)
        {
            DbResult dbResult = new DbResult();
            dbResult = ichat.savePrompt(id);
            return dbResult;
        }


        [HttpPost("clearSavedPrompt")]
        [Authorize]
        public DbResult clearSavedPrompt([FromBody]  int id)
        {
            DbResult dbResult = new DbResult();
            dbResult = ichat.clearSavedPrompt(id);
            return dbResult;
        }

        [HttpPost("reportPrompt")]
        [Authorize]
        public DbResult reportPrompt([FromBody] int id)
        {
            DbResult dbResult = new DbResult();
            dbResult = ichat.reportPrompt(id);
            return dbResult;
        }


        [HttpPost("getMySavedChats")]
        [Authorize]
        public List<Chat> getMySavedChats([FromBody]  int id)
        {
            List<Chat> chats = new List<Chat>();
            chats = ichat.getMySavedChats(id);
            return chats;
        }

        // ===================== REQUEST MODEL =====================
        public class ChatRequest
        {
            public int userId { get; set; }
            public string sessionId { get; set; } = "";
            public string message { get; set; } = "";
        }
    }
}
