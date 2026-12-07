import { Injectable } from '@angular/core';
import * as XLSX from 'xlsx';

@Injectable({
  providedIn: 'root'
})
export class IExcelService {

  constructor() { }

  readExcelFile(file: File): Promise<any[]> {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = (event: any) => {
        try {
          // Parse the file
          const data = new Uint8Array(event.target.result);
          const workbook = XLSX.read(data, { type: 'array', codepage: 65001 });
          const sheetName = workbook.SheetNames[0];
          const worksheet = workbook.Sheets[sheetName];
          
          // Convert to JSON (with raw: false to get formatted text)
          const json = XLSX.utils.sheet_to_json(worksheet, { header: 1, raw: false });
          
          // Process JSON
          const result = this.processJson(json);
          resolve(result);
        } catch (error) {
          console.log(JSON.stringify(error));
          reject(error);
        }
      };
      reader.readAsArrayBuffer(file);
    });
  }

  private processJson(json: any[]): any[] {
    if (!json || json.length === 0) {
      return [];
    }

    const headers = json[0];
    const data = json.slice(1);
    const result: any[] = [];

    data.forEach(row => {
      if (!row || row.length === 0) return;
      const isRowEmpty = row.every((c: any) => c === null || c === undefined || (typeof c === 'string' && c.trim() === ''));
      if (isRowEmpty) return;

      const obj: any = {};
      headers.forEach((header: any, index: number) => {
        if (!header && header !== 0) return;
        const val = row[index] !== undefined && row[index] !== '' ? row[index] : null;
        const key = typeof header === 'string' ? header.trim() : header;

        obj[key] = val;
        if (typeof header === 'string' && key !== header) {
          obj[header] = val;
        }

        // Additional logic to handle specific columns like date
        if (typeof key === 'string' && key.toLowerCase().includes('date') && val !== null) {
          const dateStr = val.toString();
          obj[key] = dateStr;
          if (key !== header) obj[header] = dateStr;
        }
      });
      result.push(obj);
    });

    return result;
  }

  exportToExcel(data: any[], fileName: string): void {
    const worksheet = XLSX.utils.json_to_sheet(data);
    const workbook = XLSX.utils.book_new();
    XLSX.utils.book_append_sheet(workbook, worksheet, 'Sheet1');
    XLSX.writeFile(workbook, `${fileName}.xlsx`);
  }

  readExcelFileRaw(file: File): Promise<any[]> {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = (event: any) => {
        try {
          const data = new Uint8Array(event.target.result);
          const workbook = XLSX.read(data, { type: 'array', codepage: 65001 });
          const sheetName = workbook.SheetNames[0];
          const worksheet = workbook.Sheets[sheetName];
          const json = XLSX.utils.sheet_to_json(worksheet, { header: 1, raw: true });
          const result = this.processJson(json);
          resolve(result);
        } catch (error) {
          console.log(JSON.stringify(error));
          reject(error);
        }
      };
      reader.readAsArrayBuffer(file);
    });
  }

}
