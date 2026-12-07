// Mirrors Mizara-Erp.Server/Models/RequestParams.cs — keep both in sync.
export class RequestParms {
  id: number;
  sku: string;
  name: string;
  type: string;
  details: string;
  user: number;
  orderno: number;
  shop: number;
  category: number;
  dateRange: string;
  flag: string;
  make: number;
  status: number;
  remarks: string;
  ref_id: number;

  constructor() {
    this.id = 0;
    this.sku = '';
    this.name = '';
    this.type = '';
    this.details = '';
    this.user = 0;
    this.orderno = 0;
    this.shop = 0;
    this.category = 0;
    this.dateRange = '';
    this.flag = 'true';
    this.make = 0;
    this.status = 0;
    this.remarks = '';
    this.ref_id = 0;
  }
}
