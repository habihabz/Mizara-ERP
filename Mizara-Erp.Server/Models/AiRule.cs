using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class AiRule
    {
        [Key]
        [Display(Name = "Rule ID")]
        public int ar_id { get; set; }

        [Display(Name = "Rule Details")]
        public string? ar_details { get; set; } = string.Empty;

        [Display(Name = "Active (Y/N)")]
        public string? ar_active_yn { get; set; } = "Y";

        [Display(Name = "Created By")]
        public int? ar_cre_by { get; set; }

        [Display(Name = "Created By Name")]
        public string? ar_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.DateTime)]
        [DisplayFormat(DataFormatString = "{0:yyyy-MM-dd HH:mm:ss}", ApplyFormatInEditMode = true)]
        public DateTime ar_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;
    }
}
