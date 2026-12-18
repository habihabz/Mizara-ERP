using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Services;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Data;

namespace Mizara_Erp.Server.Repository
{
    public class AttendanceRepository : IAttendance
    {
        private DBContext db;
        public AttendanceRepository(DBContext _db)
        {
            db = _db;
        }

        private static SqlParameter param(string name, SqlDbType type, object? value) =>
            new SqlParameter(name, type) { Value = value ?? DBNull.Value };

        public List<Attendance> getAttendances(AttendanceFilter filter)
        {
            var parms = new[]
            {
                param("employee", SqlDbType.Int, filter.employee),
                param("from_date", SqlDbType.Date, filter.from_date),
                param("to_date", SqlDbType.Date, filter.to_date),
            };
            return db.Set<Attendance>().FromSqlRaw("EXEC dbo.getAttendances @employee, @from_date, @to_date", parms).ToList();
        }

        public Attendance getAttendance(int id)
        {
            var _id = new SqlParameter("id", id);
            return db.Set<Attendance>().FromSqlRaw("EXEC dbo.getAttendance @id", _id).ToList().FirstOrDefault() ?? new Attendance();
        }

        public DbResult createOrUpdateAttendance(Attendance a)
        {
            TimeSpan? startTime = TimeSpan.TryParse(a.a_start_time, out var st) ? st : null;
            TimeSpan? endTime = !string.IsNullOrEmpty(a.a_end_time) && TimeSpan.TryParse(a.a_end_time, out var et) ? et : null;

            var parms = new[]
            {
                param("a_id", SqlDbType.Int, a.a_id),
                param("a_employee", SqlDbType.Int, a.a_employee),
                param("a_date", SqlDbType.Date, a.a_date),
                param("a_start_time", SqlDbType.Time, startTime),
                param("a_end_time", SqlDbType.Time, endTime),
                param("a_remarks", SqlDbType.NVarChar, a.a_remarks ?? ""),
                param("a_cre_by", SqlDbType.Int, a.a_cre_by),
                param("a_shop", SqlDbType.Int, a.a_shop ?? 0),
            };
            return db.Set<DbResult>().FromSqlRaw(
                "EXEC dbo.createOrUpdateAttendance @a_id,@a_employee,@a_date,@a_start_time,@a_end_time,@a_remarks,@a_cre_by,@a_shop",
                parms
            ).ToList().FirstOrDefault() ?? new DbResult();
        }

        public DbResult deleteAttendance(int id)
        {
            var _id = new SqlParameter("id", id);
            return db.Set<DbResult>().FromSqlRaw("EXEC dbo.deleteAttendance @id", _id).ToList().FirstOrDefault() ?? new DbResult();
        }
    }
}
