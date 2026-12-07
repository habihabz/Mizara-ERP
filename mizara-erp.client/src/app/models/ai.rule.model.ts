export class AiRule {
  ar_id: number;
  ar_details: string;
  ar_active_yn: string;
  ar_cre_by: number;
  ar_cre_by_name: string;
  ar_cre_date: string;
  constructor() {
    this.ar_id = 0;
    this.ar_details='',
    this.ar_active_yn = 'Y';
    this.ar_cre_by = 0;
    this.ar_cre_by_name = '';
    this.ar_cre_date = '';
  }

}
