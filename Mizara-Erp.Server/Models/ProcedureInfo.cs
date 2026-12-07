using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class ProcedureInfo { 
    
        [Key]
        [Display(Name = "Id")]
        public int pi_id { get; set; }

        [Display(Name = "Name")]
        public string? pi_name { get; set; } = string.Empty;

        [Display(Name = "Definitions")]
        public string? pi_definitions { get; set; } = string.Empty;

    }
}
