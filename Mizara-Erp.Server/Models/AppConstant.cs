using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class AppConstant
    {
        [Key]
        [Display(Name = "Id")]
        public int cn_id { get; set; }

        [Display(Name = "Key")]
        public string cn_key { get; set; } = string.Empty;

        [Display(Name = "Name")]
        public string cn_name { get; set; } = string.Empty;

        [Display(Name = "Value Type")]
        public string cn_value_type { get; set; } = "Text";

        [Display(Name = "Value")]
        public string? cn_value { get; set; } = string.Empty;

        [Display(Name = "Description")]
        public string? cn_description { get; set; } = string.Empty;

        [Display(Name = "Created By")]
        public int cn_cre_by { get; set; }

        [Display(Name = "Created By Name")]
        public string? cn_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        public DateTime cn_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;

        [Display(Name = "Updated By")]
        public int? cn_upd_by { get; set; }

        [Display(Name = "Updated By Name")]
        public string? cn_upd_by_name { get; set; } = string.Empty;

        [Display(Name = "Updated On")]
        public DateTime? cn_upd_date { get; set; }
    }
}
