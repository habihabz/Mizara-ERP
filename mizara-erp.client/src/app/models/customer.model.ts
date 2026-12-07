export class Customer {
  c_id: number;
  c_name: string;
  c_type:number;
  c_type_name :string;
  c_country_code :string;
  c_phone :string;
  c_w_country_code :string;
  c_whatsapp :string;
  c_email :string;
  c_active_yn: string;
  c_cre_by: number;
  c_cre_by_name: string;
  c_cre_date: string;

  constructor() {
    this.c_id = 0;
    this.c_name = '';
    this.c_type=0;
    this.c_type_name='';
    this.c_country_code='';
    this.c_phone='';
    this.c_w_country_code='';
    this.c_whatsapp='';
    this.c_email='';
    this.c_active_yn = '';
    this.c_cre_by = 0;
    this.c_cre_by_name = '';
    this.c_cre_date = '';
  }
  
}
