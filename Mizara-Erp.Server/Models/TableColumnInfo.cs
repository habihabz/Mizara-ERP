using System;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class TableColumnInfo
    {
        [Key]
        public int  Id { get; set; }
        public string TableName { get; set; } = string.Empty;

        public string? TableRemarks { get; set; } = string.Empty;

        public string ColumnName { get; set; } = string.Empty;

        public string? ColumnRemarks { get; set; } = string.Empty;

        public string DataType { get; set; } = string.Empty;

        public int MaxLength { get; set; }

        public int IsNullable { get; set; }

        public int IsIdentity { get; set; }

        public string DefaultValue { get; set; } = string.Empty;
    }
}
