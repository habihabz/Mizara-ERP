using Mizara_Erp.Server.Models;

namespace Mizara_Erp.Server.Services
{
    public interface IExpense
    {
        List<Expense> getExpenses(ExpenseFilter filter);
        Expense getExpense(int id);
        DbResult createOrUpdateExpense(Expense expense);
        DbResult deleteExpense(int id);
    }
}
