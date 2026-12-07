import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, Subject } from 'rxjs';
import { environment } from '../../environments/environment';

@Injectable({
  providedIn: 'root'
})
export class ICommonService {


  convertToGulfTime(date: Date | string | number): string {
    let dateObj: Date;

    // Handle different types of input (Date object, string, or number)
    if (date instanceof Date) {
      dateObj = new Date(date);
    } else if (typeof date === 'string' || typeof date === 'number') {
      dateObj = new Date(date);
    } else {
      throw new Error('Invalid date format');
    }

    // Add 4 hours to convert to Gulf Standard Time (UTC+4)
    const gulfTime = new Date(dateObj);
    gulfTime.setHours(gulfTime.getHours() + 4);

    // Return the date as a string in Gulf Standard Time format
    return gulfTime.toLocaleString('en-US', {
      timeZone: 'Asia/Dubai',  // Use Dubai's time zone for GST
      hour12: false,           // 24-hour format
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
  }

  calculateVat(amountType: string, salesPrice: number, vatRate: number): { vatAmount: number; salesPriceExVat: number; totalPrice: number } {

    let vatAmount = 0;
    let salesPriceExVat = salesPrice;
    let totalPrice = salesPrice;

    switch (amountType) {
      
      case 'Inclusive':
        vatAmount = parseFloat(((salesPrice * vatRate) / (100 + vatRate)).toFixed(2));
        salesPriceExVat = parseFloat((salesPrice - vatAmount).toFixed(2));
        totalPrice = salesPrice;
        break;

      case 'Exclusive':
        vatAmount = parseFloat((salesPrice * (vatRate / 100)).toFixed(2));
        salesPriceExVat = salesPrice;
        totalPrice = parseFloat((vatAmount + salesPriceExVat).toFixed(2));
        break;

      case 'Import':
        vatAmount = 0;
        salesPriceExVat = salesPrice;
        totalPrice = salesPrice;
        break;

      case 'Export':
        vatAmount = 0;
        salesPriceExVat = salesPrice;
        totalPrice = salesPrice;
        break;

      default:
        vatAmount = 0;
        salesPriceExVat = parseFloat(salesPrice.toFixed(2));
        totalPrice = parseFloat(salesPrice.toFixed(2));
        break;
    }

    return {
      vatAmount,
      salesPriceExVat,
      totalPrice,
    };
  }

}



