using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IUser
    {
        DbResult createOrUpdateUser(User user);
        DbResult deleteUser(int id);
        User getUser(int id);
        User getUserByUsername(string username);
        public IEnumerable<User> getUsers();
        DbResult updateUserPassword(User user);
    }
}
