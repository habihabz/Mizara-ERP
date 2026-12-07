using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class TableDetail
    {
        [Key]
        [Display(Name = "Id")]
        public int td_id { get; set; }

        [Display(Name = "Table Name")]
        public string? td_table_name { get; set; } = string.Empty;

        [Display(Name = "Column Name")]
        public string? td_column_name { get; set; } = string.Empty;

        [Display(Name = "Remarks")]
        public string? td_remarks { get; set; } = string.Empty;

    }
}
