using Mizara_Erp.Server.Models;
using System.Data;

namespace Mizara_Erp.Server.Services
{
    public interface IChat
    {
        DbResult CreateChat(Chat chat);
        Chat GetChat(int ct_id);
        List<Chat> GetChatsBySession(string sessionId,int userId);
        List<Chat> GetChats();
        DbResult DeleteChat(int ct_id);
        List<string> getMyMostUsedPrompts(int id);
        DbResult clearSavedPrompt(int id);
        DbResult savePrompt(int id);
        DbResult reportPrompt(int id);
        List<Chat> getMySavedChats(int id);
    }
}
