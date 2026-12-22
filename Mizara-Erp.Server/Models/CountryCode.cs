using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class CountryCode
    {
        [Key]
        [Display(Name = "Id")]
        public int cc_id { get; set; }

        [Display(Name = "Country Name")]
        public string? cc_name { get; set; } = string.Empty;

        [Display(Name = "Country Code")]
        public string? cc_code { get; set; } = string.Empty;

        [Display(Name = "Created By")]
        public int cc_cre_by { get; set; }

        [Display(Name = "Created By Name")]
        public string? cc_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.DateTime)]
        [DisplayFormat(DataFormatString = "{0:yyyy-MM-dd HH:mm:ss}", ApplyFormatInEditMode = true)]
        public DateTime cc_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;
    }

}
