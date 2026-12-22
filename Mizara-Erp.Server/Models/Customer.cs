using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Customer
    {
        [Key]
        [Display(Name = "Id")]
        public int c_id { get; set; }

        [Display(Name = "Full Name")]
        public string? c_name { get; set; } = string.Empty;

        [Display(Name = "Type")]
        public int? c_type { get; set; }

        [Display(Name = "Type")]
        public string? c_type_name { get; set; } = string.Empty;



        [Display(Name = "Country Code")]
        public string? c_country_code { get; set; }

        [Display(Name = "Phone")]
        public string? c_phone { get; set; }

        [Display(Name = "WhatsApp Country Code")]
        public string? c_w_country_code { get; set; }

        [Display(Name = "WhatsApp")]
        public string? c_whatsapp { get; set; }

        [Display(Name = "Email")]
        public string? c_email { get; set; }

 

        [Display(Name = "Active")]
        public string? c_active_yn { get; set; } = "Y";

        [Display(Name = "Created By")]
        public int? c_cre_by { get; set; }

        [Display(Name = "Created By")]
        public string? c_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.Date)]
        public DateTime c_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;
    }

}
