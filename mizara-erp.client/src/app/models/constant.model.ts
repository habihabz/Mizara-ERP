export class AppConstant {
  cn_id: number;
  cn_key: string;
  cn_name: string;
  cn_value_type: string;
  cn_value: string;
  cn_description: string;
  cn_cre_by: number;
  cn_cre_by_name: string;
  cn_cre_date: string;
  cn_upd_by?: number;
  cn_upd_by_name?: string;
  cn_upd_date?: string;

  constructor() {
    this.cn_id = 0;
    this.cn_key = '';
    this.cn_name = '';
    this.cn_value_type = 'Text';
    this.cn_value = '';
    this.cn_description = '';
    this.cn_cre_by = 0;
    this.cn_cre_by_name = '';
    this.cn_cre_date = '';
    this.cn_upd_by = undefined;
    this.cn_upd_by_name = '';
    this.cn_upd_date = undefined;
  }
}
