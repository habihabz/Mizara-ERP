using System.ComponentModel.DataAnnotations;

namespace Mizara_Erp.Server.Models
{
    public class Employee
    {
        [Key]
        [Display(Name = "Id")]
        public int e_id { get; set; }

        [Display(Name = "Employee Code")]
        public string? e_code { get; set; } = string.Empty;

        [Display(Name = "Name")]
        public string? e_name { get; set; } = string.Empty;

        [Display(Name = "Designation")]
        public int? e_designation { get; set; }

        [Display(Name = "Designation")]
        public string? e_designation_name { get; set; } = string.Empty;

        [Display(Name = "Shop")]
        public int? e_shop { get; set; }

        [Display(Name = "Shop")]
        public string? e_shop_name { get; set; } = string.Empty;

        [Display(Name = "Country Code")]
        public string? e_country_code { get; set; }

        [Display(Name = "Phone")]
        public string? e_phone { get; set; }

        [Display(Name = "Home Country Code")]
        public string? e_home_country_code { get; set; }

        [Display(Name = "Home Phone")]
        public string? e_home_phone { get; set; }

        [Display(Name = "Email")]
        public string? e_email { get; set; }

        [Display(Name = "Nationality")]
        public string? e_nationality { get; set; }

        [Display(Name = "Joining Date")]
        public DateTime? e_join_date { get; set; }

        [Display(Name = "Pay Type")]
        public string? e_pay_type { get; set; } = "Fixed";   // Fixed (monthly) | Hourly

        [Display(Name = "Salary / Hourly Rate")]
        public decimal? e_salary { get; set; }

        [Display(Name = "Aadhaar No")]
        public string? e_aadhaar_no { get; set; }

        [Display(Name = "Aadhaar Details")]
        public string? e_aadhaar_details { get; set; }

        [Display(Name = "Passport No")]
        public string? e_passport_no { get; set; }

        [Display(Name = "Passport Expiry")]
        public DateTime? e_passport_expiry { get; set; }

        [Display(Name = "Visa Expiry")]
        public DateTime? e_visa_expiry { get; set; }

        [Display(Name = "Login User")]
        public int? e_user { get; set; }

        [Display(Name = "Login User")]
        public string? e_user_name { get; set; } = string.Empty;

        /// <summary>Other shops the staff member may work at, comma separated Shops.s_id (home shop = e_shop). Null on save = unchanged.</summary>
        public string? e_other_shops { get; set; }
        public string? e_other_shop_names { get; set; }

        [Display(Name = "Remarks")]
        public string? e_remarks { get; set; }

        [Display(Name = "Active")]
        public string? e_active_yn { get; set; } = "Y";

        [Display(Name = "Created By")]
        public int? e_cre_by { get; set; }

        [Display(Name = "Created By")]
        public string? e_cre_by_name { get; set; } = string.Empty;

        [Display(Name = "Created On")]
        [DataType(DataType.Date)]
        public DateTime e_cre_date { get; set; } = Mizara_Erp.Server.Services.IndiaTime.Now;
    }
}
