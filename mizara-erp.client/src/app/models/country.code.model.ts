export class CountryCode {
  cc_id: number;
  cc_name: string;
  cc_code: string;
  cc_cre_by: number;
  cc_cre_by_name: string;
  cc_cre_date: string;

  constructor() {
    this.cc_id = 0;
    this.cc_name = '';
    this.cc_code = '';
    this.cc_cre_by = 0;
    this.cc_cre_by_name = '';
    this.cc_cre_date = '';
  }
}