export class Shop {
  s_id: number = 0;
  s_name: string = '';
  s_active_yn: string = 'Y';

  // legal / registration
  s_code: string | null = null;
  s_legal_name: string | null = null;
  s_owner_name: string | null = null;
  s_gst_no: string | null = null;
  s_pan_no: string | null = null;
  s_licence_no: string | null = null;
  s_licence_expiry: string | null = null;
  s_shop_est_no: string | null = null;
  s_shop_est_expiry: string | null = null;

  // address & contact
  s_address: string | null = null;
  s_city: string | null = null;
  s_state: string | null = null;
  s_pincode: string | null = null;
  s_country: string | null = 'India';
  s_phone: string | null = null;
  s_email: string | null = null;

  // defaults for new staff, bills and payments
  s_country_code: string | null = '+91';
  s_nationality: string | null = 'Indian';
  s_currency: string | null = 'INR';
  s_bank_account: number | null = null;
  s_bank_account_name: string | null = null;
  s_bill_footer: string | null = null;

  /** Documents attached; documents / registrations expired or expiring within 30 days. */
  s_doc_count: number = 0;
  s_doc_alerts: number = 0;

  s_cre_by: number = 0;
  s_cre_by_name: string = '';
  s_cre_date: string = '';
}

/** A legal document attached to a shop. sd_status: Expired / Expiring / Valid / No expiry. */
export class ShopDocument {
  sd_id: number = 0;
  sd_shop: number = 0;
  sd_shop_name: string = '';
  sd_type: string = '';
  sd_number: string | null = null;
  sd_issue_date: string | null = null;
  sd_expiry_date: string | null = null;
  sd_file_path: string | null = null;
  sd_file_name: string | null = null;
  sd_remarks: string | null = null;
  sd_days_left: number | null = null;
  sd_status: string = '';
  sd_cre_by_name: string = '';
  sd_cre_date: string | null = null;
  sd_upd_by_name: string | null = null;
  sd_upd_date: string | null = null;
}

export interface ShopFileResult { file_path: string | null; file_name: string | null; message: string; }

/** Document types offered in the list (any other text can be typed). */
export const SHOP_DOCUMENT_TYPES = [
  'Trade Licence', 'GST Certificate', 'PAN Card', 'Shops & Establishment Registration', 'Udyam (MSME) Certificate',
  'Rent / Lease Agreement', 'Fire Safety Certificate', 'Drug / Cosmetics Licence', 'Signboard / Advertisement Licence',
  'Bank Account Proof', 'Insurance Policy', 'Partnership Deed', 'Other'
];
