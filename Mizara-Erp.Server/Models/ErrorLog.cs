using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class ErrorLog
    { 
    
        [Key]
        [Display(Name = "Id")]
        public int el_id { get; set; }

        [Display(Name = "Controller")]
        public string? el_controller { get; set; } = string.Empty;

        [Display(Name = "Page")]
        public string? el_page { get; set; } = string.Empty; 
        
        [Display(Name = "Action")]
        public string? el_action { get; set; } = string.Empty;

        [Display(Name = "Error")]
        public string? el_error { get; set; } = string.Empty;

        [Display(Name = "Created By")]
        public int? el_cre_by { get; set; }

        [Display(Name = "Created By")]
        public string? el_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.Date)]
        public DateTime el_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;

    }
}
