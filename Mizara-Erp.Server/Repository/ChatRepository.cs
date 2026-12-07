using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class ChatRepository : IChat
    {
        private readonly DBContext db;
        private readonly string _connectionString;

        public ChatRepository(DBContext _db,IConfiguration config)
        {
            db = _db;
            _connectionString = config.GetConnectionString("DevelopmentConnectionStr");
        }

        public DbResult CreateChat(Chat chat)
        {
            using var con = new SqlConnection(_connectionString);
            using var cmd = new SqlCommand("dbo.createOrUpdateChat", con);

            cmd.CommandType = CommandType.StoredProcedure;

            cmd.Parameters.Add("@ct_id", SqlDbType.Int).Value = chat.ct_id ;
            cmd.Parameters.Add("@ct_session_id", SqlDbType.NVarChar).Value = chat.ct_session_id ?? "";
            cmd.Parameters.Add("@ct_question", SqlDbType.NVarChar).Value = chat.ct_question ?? "";
            cmd.Parameters.Add("@ct_response", SqlDbType.NVarChar).Value = chat.ct_response ?? "";
            cmd.Parameters.Add("@ct_prompt", SqlDbType.NVarChar).Value = chat.ct_prompt ?? "";
            cmd.Parameters.Add("@ct_sql", SqlDbType.NVarChar).Value = chat.ct_sql ?? "";
            cmd.Parameters.Add("@ct_cre_by", SqlDbType.Int).Value = chat.ct_cre_by ?? 0;

            con.Open();

            using var reader = cmd.ExecuteReader();

            if (reader.Read())
            {
                return new DbResult
                {
                    id = reader["id"] != DBNull.Value ? Convert.ToInt32(reader["id"]) : 0,
                    message = reader["message"]?.ToString() ?? ""
                };
            }

            return new DbResult
            {
                id = 0,
                message = "No response from procedure"
            };
        }

        // GET BY ID
        public Chat GetChat(int ct_id)
        {
            var param = new SqlParameter("ct_id", ct_id);

            return db.Set<Chat>()
                .FromSqlRaw("EXEC dbo.getChat @ct_id", param)
                .ToList()
                .FirstOrDefault() ?? new Chat();
        }

        // GET BY SESSION
        public List<Chat> GetChatsBySession(string sessionId,int userId)
        {
            var _sessionId = new SqlParameter("sessionId", sessionId);
            var _userId = new SqlParameter("userId", userId);

            return db.Set<Chat>()
                .FromSqlRaw("EXEC dbo.getChatsBySession @sessionId,@userId", _sessionId, _userId)
                .ToList();
        }

        // GET ALL
        public List<Chat> GetChats()
        {
            return db.Set<Chat>()
                .FromSqlRaw("EXEC dbo.getChats")
                .ToList();
        }

        // DELETE
        public DbResult DeleteChat(int ct_id)
        {
            var param = new SqlParameter("ct_id", ct_id);

            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.deleteChat @ct_id", param)
                 .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public List<string> getMyMostUsedPrompts(int id)
        {
            var param = new SqlParameter("id", id);

            return db.Set<string>()
                .FromSqlRaw("EXEC dbo.getMyMostUsedPrompts @id", param)
                 .ToList();
        }

        public DbResult clearSavedPrompt(int id)
        {
            var _id = new SqlParameter("id", id);

            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.clearSavedPrompt @id", _id)
                 .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public DbResult savePrompt(int id)
        {
            var _id = new SqlParameter("id", id);

            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.savePrompt @id", _id)
                 .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public DbResult reportPrompt(int id)
        {
            var _id = new SqlParameter("id", id);

            return db.Set<DbResult>()
                .FromSqlRaw("EXEC dbo.reportPrompt @id", _id)
                 .ToList()
                .FirstOrDefault() ?? new DbResult();
        }

        public List<Chat> getMySavedChats(int id)
        {
            var _id = new SqlParameter("id", id);

            return db.Set<Chat>()
                .FromSqlRaw("EXEC dbo.getMySavedChats @id", _id)
                .ToList();
        }
    }
}
