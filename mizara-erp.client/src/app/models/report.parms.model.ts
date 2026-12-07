// Mirrors Mizara-Erp.Server/Models/ReportParms.cs — keep both in sync.
export class ReportParm {
  rp_date_range: string;   // 'yyyy-MM-dd,yyyy-MM-dd'
  rp_report_type: string;
  rp_flag: string;
  rp_user: number;
  rp_shop: number;
  rp_category: number;
  rp_make: number;         // brand (Make table)
  rp_supplier: number;
  rp_customer: number;
  rp_sku: string;
  rp_invoice_no: string;
  rp_year: string;
  rp_month: string;
  rp_active_only: string;

  constructor() {
    this.rp_date_range = '';
    this.rp_report_type = '';
    this.rp_flag = '';
    this.rp_user = 0;
    this.rp_shop = 0;
    this.rp_category = 0;
    this.rp_make = 0;
    this.rp_supplier = 0;
    this.rp_customer = 0;
    this.rp_sku = '';
    this.rp_invoice_no = '';
    this.rp_year = '';
    this.rp_month = '';
    this.rp_active_only = 'Y';
  }
}
