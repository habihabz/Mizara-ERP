export class Chat {
  ct_id: number;
  ct_session_id: string;
  ct_question: string;
  ct_response: string;
  ct_prompt: string;
  ct_sql: string;
  ct_cre_by: number | null;
  ct_cre_by_name: string;
  ct_cre_date: string;

  constructor() {
    this.ct_id = 0;
    this.ct_session_id = '';
    this.ct_question = '';
    this.ct_response = '';
    this.ct_prompt = '';
    this.ct_sql = '';
    this.ct_cre_by = null;
    this.ct_cre_by_name = '';
    this.ct_cre_date = '';
  }
}