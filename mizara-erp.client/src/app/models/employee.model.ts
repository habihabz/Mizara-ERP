export class Employee {
  e_id: number;
  e_code: string;
  e_name: string;
  e_designation: number;
  e_designation_name: string;
  e_shop: number;
  e_shop_name: string;
  e_country_code: string;
  e_phone: string;
  e_home_country_code: string;
  e_home_phone: string;
  e_email: string;
  e_nationality: string;
  e_join_date: string | null;
  e_pay_type: string;
  e_salary: number | null;
  e_aadhaar_no: string;
  e_aadhaar_details: string;
  e_passport_no: string;
  e_passport_expiry: string | null;
  e_visa_expiry: string | null;
  e_user: number;
  e_user_name: string;
  /** Other shops the staff member may work at (comma separated Shops.s_id); the home shop is e_shop. */
  e_other_shops: string | null;
  e_other_shop_names: string | null;
  e_remarks: string;
  e_active_yn: string;
  e_cre_by: number;
  e_cre_by_name: string;
  e_cre_date: string;

  constructor() {
    this.e_id = 0;
    this.e_code = '';
    this.e_name = '';
    this.e_designation = 0;
    this.e_designation_name = '';
    this.e_shop = 0;
    this.e_shop_name = '';
    this.e_country_code = '';
    this.e_phone = '';
    this.e_home_country_code = '';
    this.e_home_phone = '';
    this.e_email = '';
    this.e_nationality = '';
    this.e_join_date = null;
    this.e_pay_type = 'Fixed';
    this.e_salary = null;
    this.e_aadhaar_no = '';
    this.e_aadhaar_details = '';
    this.e_passport_no = '';
    this.e_passport_expiry = null;
    this.e_visa_expiry = null;
    this.e_user = 0;
    this.e_user_name = '';
    this.e_other_shops = '';
    this.e_other_shop_names = '';
    this.e_remarks = '';
    this.e_active_yn = 'Y';
    this.e_cre_by = 0;
    this.e_cre_by_name = '';
    this.e_cre_date = '';
  }
}
