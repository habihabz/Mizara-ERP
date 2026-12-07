import { Component, ViewEncapsulation } from '@angular/core';
import { IFilterAngularComp } from 'ag-grid-angular';
import { IDoesFilterPassParams, IFilterParams, IRowNode } from 'ag-grid-community';

@Component({
  selector: 'app-distinct-filter',
  encapsulation: ViewEncapsulation.None,
  template: `
    <div class="distinct-filter">
      <input type="text" class="form-control" [(ngModel)]="searchText" (ngModelChange)="onSearch()" placeholder="Search" />
      <div class="distinct-list">
        <div class="distinct-item">
          <input type="checkbox" [checked]="allSelected" (change)="selectAll($any($event.target).checked)" />
          <span class="distinct-text" (click)="selectAll(!allSelected)">(Select All)</span>
        </div>
        <div class="distinct-item" *ngFor="let value of visibleValues; trackBy: trackValue">
          <input type="checkbox" [checked]="!excluded.has(value)" (change)="setValue(value, $any($event.target).checked)" />
          <span class="distinct-text" [title]="value" (click)="setValue(value, excluded.has(value))">{{ value }}</span>
        </div>
      </div>
    </div>
  `,
  styles: [`
    .distinct-filter { display: block; width: 260px; padding: 10px; box-sizing: border-box; font-family: var(--ag-font-family); font-size: 15px; color: var(--ag-foreground-color); }
    .distinct-filter .form-control { height: 34px; font-size: 15px; }
    .distinct-filter .distinct-list { display: flex; flex-direction: column; gap: 4px; max-height: 280px; overflow-y: auto; overflow-x: hidden; margin-top: 8px; }
    .distinct-filter .distinct-item { display: flex; flex-direction: row; align-items: center; width: 100%; min-height: 30px; padding: 3px 0; cursor: pointer; }
    .distinct-filter .distinct-item input[type=checkbox] { position: static; flex: 0 0 16px; width: 16px; height: 16px; margin: 0 12px 0 0; top: auto; }
    .distinct-filter .distinct-item .distinct-text { flex: 1 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; line-height: 1.4; }
  `]
})
export class DistinctFilterComponent implements IFilterAngularComp {
  params!: IFilterParams;
  values: string[] = [];
  visibleValues: string[] = [];
  excluded = new Set<string>();
  searchText = '';
  allSelected = true;

  agInit(params: IFilterParams): void {
    this.params = params;
    this.loadValues();
  }

  afterGuiAttached(): void {
    this.searchText = '';
    this.loadValues();
  }

  loadValues() {
    const list = new Set<string>();
    this.params.api.forEachNode(node => list.add(this.getText(node)));
    this.values = Array.from(list).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
    this.onSearch();
  }

  getText(node: IRowNode): string {
    let value = this.params.getValue(node);
    const formatter = this.params.colDef.valueFormatter;
    if (typeof formatter === 'function') {
      value = formatter({
        value, data: node.data, node, colDef: this.params.colDef,
        column: this.params.column, api: this.params.api, context: this.params.context
      } as any);
    }
    return value === null || value === undefined || value === '' ? '(Blanks)' : value.toString();
  }

  onSearch() {
    const search = (this.searchText || '').toLowerCase();
    this.visibleValues = this.values.filter(v => v.toLowerCase().includes(search));
    this.updateAllSelected();
  }

  updateAllSelected() {
    this.allSelected = this.visibleValues.every(v => !this.excluded.has(v));
  }

  setValue(value: string, checked: boolean) {
    const excluded = this.excludeOutsideSearch();
    if (checked) {
      excluded.delete(value);
    } else {
      excluded.add(value);
    }
    this.excluded = excluded;
    this.updateAllSelected();
    this.params.filterChangedCallback();
  }

  selectAll(checked: boolean) {
    const excluded = this.excludeOutsideSearch();
    this.visibleValues.forEach(v => checked ? excluded.delete(v) : excluded.add(v));
    this.excluded = excluded;
    this.updateAllSelected();
    this.params.filterChangedCallback();
  }

  excludeOutsideSearch(): Set<string> {
    const excluded = new Set(this.excluded);
    if (this.searchText) {
      this.values.filter(v => !this.visibleValues.includes(v)).forEach(v => excluded.add(v));
    }
    return excluded;
  }

  trackValue(index: number, value: string) {
    return value;
  }

  isFilterActive(): boolean {
    return this.excluded.size > 0;
  }

  doesFilterPass(params: IDoesFilterPassParams): boolean {
    return !this.excluded.has(this.getText(params.node));
  }

  getModel(): any {
    return this.isFilterActive() ? { excluded: Array.from(this.excluded) } : null;
  }

  setModel(model: any): void {
    this.excluded = new Set(model ? model.excluded : []);
    this.updateAllSelected();
  }
}

const distinctColumns = [
  'Category', 'Sub Category', 'Product Type', 'Brand', 'Make', 'Collection',
  'Size', 'Volume', 'Shade', 'Colour', 'Color', 'Fragrance Family', 'Gender',
  'Metal', 'Karat', 'Stone', 'Material', 'Unit',
  'Shop', 'Location', 'Supplier', 'Customer Type', 'Status',
  'Sale Type', 'Sales Type', 'Payment Mode', 'Country Code'
];

export function applyDistinctFilter(colDefs: any[]): any[] {
  return colDefs.map(col =>
    distinctColumns.includes(col.headerName) || distinctColumns.includes(col.field)
      ? { ...col, filter: DistinctFilterComponent }
      : col
  );
}