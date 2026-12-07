using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class TableRemark
    {
        [Key]
        [Display(Name = "Id")]
        public int tr_id { get; set; }

        [Display(Name = "Table Name")]
        public string? tr_table_name { get; set; } = string.Empty;

        [Display(Name = "Remarks")]
        public string? tr_remarks { get; set; } = string.Empty;

    }
}
