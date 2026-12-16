import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { Attribute, AttributeValue } from '../../models/catalog.model';
import { User } from '../../models/user.model';
import { ICatalogService } from '../../services/icatalog.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';
declare var $: any;

/**
 * Catalog > Attributes: Colour, Size, Material, Shade, Volume … with their values.
 * Used for product variants (each variant picks one value per attribute) and product specs (shop filters).
 */
@Component({
  selector: 'app-attributes',
  templateUrl: './attributes.component.html'
})
export class AttributesComponent implements OnInit {
  pageLink = 'attributes';
  currentUser: User = new User();
  attributes: any[] = [];
  allValues: AttributeValue[] = [];
  attribute: Attribute = new Attribute();
  newValue = '';

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: true, filter: true, resizable: true };

  colDefs: ColDef[] = [
    { headerName: 'Attribute', field: 'at_name', width: 170, cellStyle: { fontWeight: 'bold' } },
    {
      headerName: 'Values', field: 'at_id', flex: 1, minWidth: 260, filter: false, sortable: false,
      cellRenderer: (p: any) => this.allValues.filter(v => v.av_attribute === p.value).map(v => {
        const sw = v.av_color ? `<span style="display:inline-block;width:11px;height:11px;border-radius:50%;background:${this.esc(v.av_color)};border:1px solid #ccc;margin-right:4px;vertical-align:-1px"></span>` : '';
        return `<span class="badge badge-light border mr-1" style="font-weight:normal;${v.av_active_yn === 'N' ? 'opacity:.45' : ''}">${sw}${this.esc(v.av_value)}</span>`;
      }).join('')
    },
    { headerName: 'Type', field: 'at_type', width: 90, valueFormatter: p => p.value === 'color' ? 'Colour' : 'Text' },
    { headerName: 'Shop filter', field: 'at_filterable_yn', width: 105, valueFormatter: p => p.value === 'Y' ? 'Yes' : 'No' },
    { headerName: 'Order', field: 'at_sort', width: 80, cellStyle: { textAlign: 'right' } },
    { headerName: 'Status', field: 'at_active_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Active' : 'Inactive' },
    {
      headerName: 'Edit', width: 95, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: (d: any) => this.edit(d) }
    },
    {
      headerName: 'Delete', width: 105, sortable: false, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (d: any) => this.remove(d) }
    },
  ];

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private icat: ICatalogService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.load();
  }

  load() {
    // values first, so the grid's Values column can render them
    this.icat.getAttributeValues().subscribe(v => {
      this.allValues = v;
      this.icat.getAttributes().subscribe(d => this.attributes = d, e => this.log('getAttributes', e));
    }, e => this.log('getAttributeValues', e));
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.grid?.api?.sizeColumnsToFit(), 100);
  }

  add() {
    this.attribute = Object.assign(new Attribute(), { at_sort: (this.attributes.length + 1) * 10, values: [] });
    this.newValue = '';
    $('#attributeModal').modal('show');
  }

  edit(a: any) {
    this.attribute = Object.assign(new Attribute(), a, {
      values: this.allValues.filter(v => v.av_attribute === a.at_id).map(v => ({ ...v }))
    });
    this.newValue = '';
    $('#attributeModal').modal('show');
  }

  /** Add one or more values (comma separated). */
  addValue() {
    const names = this.newValue.split(',').map(s => s.trim()).filter(s => s);
    for (const n of names) {
      if (this.attribute.values.some(v => v.av_value.toLowerCase() === n.toLowerCase())) continue;
      const maxSort = Math.max(0, ...this.attribute.values.map(v => +v.av_sort || 0));
      this.attribute.values.push(Object.assign(new AttributeValue(), {
        av_value: n, av_sort: maxSort + 10, av_color: this.attribute.at_type === 'color' ? '#cccccc' : null
      }));
    }
    this.newValue = '';
  }

  removeValue(v: AttributeValue) {
    if (v.av_used_count) {
      // used by products: the SP hides it instead of deleting
      v.av_active_yn = 'N';
      this.snackBarService.showError(`"${v.av_value}" is used by products, so it was set Inactive instead`);
      return;
    }
    this.attribute.values = this.attribute.values.filter(x => x !== v);
  }

  move(v: AttributeValue, dir: number) {
    const list = this.attribute.values;
    const i = list.indexOf(v), j = i + dir;
    if (j < 0 || j >= list.length) return;
    [list[i], list[j]] = [list[j], list[i]];
    list.forEach((x, k) => x.av_sort = (k + 1) * 10);
  }

  save() {
    const a = this.attribute;
    if (this.newValue.trim()) this.addValue();
    if (!a.at_name?.trim()) { this.snackBarService.showError('Please enter the attribute name'); return; }
    if (a.values.some(v => !v.av_value?.trim())) { this.snackBarService.showError('A value is empty'); return; }
    const item = {
      at_id: a.at_id, at_name: a.at_name, at_type: a.at_type, at_filterable_yn: a.at_filterable_yn, at_sort: +a.at_sort || 0,
      at_active_yn: a.at_active_yn,
      values: a.values.map(v => ({
        av_id: v.av_id, av_value: v.av_value, av_color: a.at_type === 'color' ? v.av_color : null,
        av_sort: +v.av_sort || 0, av_active_yn: v.av_active_yn
      }))
    };
    this.icat.saveAttribute(item, this.currentUser.u_id).subscribe(
      r => {
        if (r.id > 0) {
          this.snackBarService.showSuccess('Saved');
          $('#attributeModal').modal('hide');
          this.load();
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => this.log('createOrUpdateAttribute', e)
    );
  }

  remove(a: any) {
    Swal.fire({
      title: `Delete "${a.at_name}"?`, text: 'All its values are deleted too.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.icat.deleteAttribute(a.at_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('deleteAttribute', e)
      );
    });
  }

  private esc(s: any): string {
    return String(s ?? '').replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as any)[ch]);
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
