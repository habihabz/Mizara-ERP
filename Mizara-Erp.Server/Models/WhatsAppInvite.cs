using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    /// <summary>A customer invited to the Mizara WhatsApp community (table WhatsAppInvites, db/create_whatsapp_invites.sql).</summary>
    public class WhatsAppInvite
    {
        [Key]
        public int wi_id { get; set; }
        [Display(Name = "Phone")] public string wi_phone { get; set; } = string.Empty;
        [Display(Name = "Name")] public string? wi_name { get; set; }
        [Display(Name = "Source")] public string? wi_source { get; set; }
        [Display(Name = "Status")] public string? wi_status { get; set; }
        [Display(Name = "Invites sent")] public int wi_invite_count { get; set; }
        [Display(Name = "Last invited")] public DateTime? wi_last_invited { get; set; }
        public int? wi_cre_by { get; set; }
        public DateTime? wi_cre_date { get; set; }
        public int? wi_upd_by { get; set; }
        public DateTime? wi_upd_date { get; set; }
        public string? wi_upd_by_name { get; set; }
    }

    /// <summary>Input of createOrUpdateWhatsAppInvite / deleteWhatsAppInvite.</summary>
    public class WhatsAppInviteInput
    {
        public string? wi_phone { get; set; }
        public string? wi_name { get; set; }
        public string? wi_status { get; set; }
        public int wi_user { get; set; }
    }
}
