using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Make { 
    
        [Key]
        [Display(Name = "Id")]
        public int ma_id { get; set; }

        [Display(Name = "Full Name")]
        public string? ma_name { get; set; } = string.Empty;

        [Display(Name = "Active")]
        public string? ma_active_yn { get; set; } = "Y";

        [Display(Name = "Created By")]
        public int? ma_cre_by { get; set; }

        [Display(Name = "Created By")]
        public string? ma_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.DateTime)]
        [DisplayFormat(DataFormatString = "{0:yyyy-MM-dd HH:mm:ss}", ApplyFormatInEditMode = true)]
        public DateTime  ma_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;

    }
}
