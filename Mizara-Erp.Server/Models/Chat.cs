using System.ComponentModel.DataAnnotations.Schema;
using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Chat
    {

        [Key]
        [Display(Name = "Chat")]
        public int ct_id { get; set; }

        [Display(Name = "Session Id")]
        public string? ct_session_id { get; set; } = string.Empty;

        [Display(Name = "Question")]
        public string? ct_question { get; set; } = string.Empty;

        [Display(Name = "Response")]
        public string? ct_response { get; set; } = string.Empty;

        [Display(Name = "Prompt")]
        public string? ct_prompt { get; set; } = string.Empty;

        [Display(Name = "Sql Generated")]
        public string? ct_sql { get; set; } = string.Empty;

        [Display(Name = "Saved Y/N")]
        public string? ct_saved_yn { get; set; } = string.Empty;

        [Display(Name = "Reported Y/N")]
        public string? ct_reported_yn { get; set; } = string.Empty;

        [Display(Name = "Created By")]
        public int? ct_cre_by { get; set; }

        [Display(Name = "Created By")]
        public string? ct_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.Date)]
        public DateTime ct_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;

    }
}
