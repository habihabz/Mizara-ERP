import { Component, Input, forwardRef } from '@angular/core';
import { ControlValueAccessor, NG_VALUE_ACCESSOR } from '@angular/forms';

/**
 * Month + year dropdowns bound to a 'yyyy-MM' string ('' = no month).
 * Use instead of <input type="month">, whose Chrome popup has no visible way to change the year.
 * <app-month-picker [(ngModel)]="month" (ngModelChange)="load()"></app-month-picker>
 */
@Component({
  selector: 'app-month-picker',
  template: `
    <div class="d-flex">
      <select class="form-control mr-1" [class.form-control-sm]="small" [id]="inputId" aria-label="Month"
              [(ngModel)]="month" (ngModelChange)="emit()" (blur)="onTouched()" [disabled]="disabled">
        <option value="">—</option>
        <option *ngFor="let m of months" [value]="m.value">{{ m.label }}</option>
      </select>
      <select class="form-control" [class.form-control-sm]="small" aria-label="Year"
              [(ngModel)]="year" (ngModelChange)="emit()" (blur)="onTouched()" [disabled]="disabled">
        <option *ngFor="let y of years" [value]="y">{{ y }}</option>
      </select>
    </div>`,
  styles: [`
    :host { display: block; }
    select { flex: 1 1 0; min-width: 0; padding-left: 6px; padding-right: 2px; }
  `],
  providers: [{ provide: NG_VALUE_ACCESSOR, useExisting: forwardRef(() => MonthPickerComponent), multi: true }]
})
export class MonthPickerComponent implements ControlValueAccessor {
  /** id of the month dropdown, for <label for> */
  @Input() inputId = '';
  @Input() small = false;

  readonly months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    .map((label, i) => ({ label, value: String(i + 1).padStart(2, '0') }));
  month = '';
  year = String(new Date().getFullYear());
  years: string[] = this.yearList();
  disabled = false;

  private onChange: (v: string) => void = () => { };
  onTouched: () => void = () => { };

  writeValue(v: string | null): void {
    const m = /^(\d{4})-(\d{2})/.exec(v || '');
    this.month = m ? m[2] : '';
    if (m) { this.year = m[1]; }
    this.years = this.yearList();
  }
  registerOnChange(fn: (v: string) => void): void { this.onChange = fn; }
  registerOnTouched(fn: () => void): void { this.onTouched = fn; }
  setDisabledState(d: boolean): void { this.disabled = d; }

  emit() { this.onChange(this.month ? `${this.year}-${this.month}` : ''); }

  /** Next year down to five years back, always including the selected year. */
  private yearList(): string[] {
    const now = new Date().getFullYear();
    const list = Array.from({ length: 7 }, (_, i) => String(now + 1 - i));
    if (!list.includes(this.year)) { list.push(this.year); }
    return list.sort().reverse();
  }
}
