import { Component, OnInit, ViewChild } from '@angular/core';
import { Router } from '@angular/router';
import { AgGridAngular } from 'ag-grid-angular';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import Swal from 'sweetalert2';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { CATEGORY_ICONS, Category } from '../../models/catalog.model';
import { User } from '../../models/user.model';
import { ICatalogService } from '../../services/icatalog.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IuserService } from '../../services/iuser.service';
import { IWebsiteService } from '../../services/iwebsite.service';
declare var $: any;

/** Catalog > Categories: category tree used by products and the online shop drill-down. */
@Component({
  selector: 'app-categories',
  templateUrl: './categories.component.html'
})
export class CategoriesComponent implements OnInit {
  pageLink = 'categories';
  currentUser: User = new User();
  categories: Category[] = [];
  category: Category = new Category();
  icons = CATEGORY_ICONS;
  showSeo = false;

  domLayout: DomLayoutType = 'autoHeight';
  @ViewChild('grid') grid!: AgGridAngular;
  frameworkComponents = { actionRenderer: ActionRendererComponent };
  defaultColDef = { sortable: false, filter: true, resizable: true };

  colDefs: ColDef[] = [
    {
      headerName: '', field: 'cat_image', width: 64, filter: false,
      cellRenderer: (p: any) => p.value
        ? `<img src="${this.iweb.imageUrl(p.value)}" style="width:40px;height:40px;object-fit:cover;border-radius:4px;margin-top:4px">`
        : `<span style="color:#bbb"><i class="fa fa-folder-o"></i></span>`
    },
    {
      headerName: 'Category', field: 'cat_name', flex: 1, minWidth: 220,
      cellRenderer: (p: any) => {
        const lvl = p.data.cat_level || 0;
        const name = this.esc(p.value);
        return `<span style="padding-left:${lvl * 22}px">${lvl ? '<span style="color:#aaa">└ </span>' : ''}` +
          `${lvl ? name : '<b>' + name + '</b>'}</span>`;
      }
    },
    { headerName: 'Full path', field: 'cat_path', flex: 1, minWidth: 200, cellStyle: { color: '#777' } },
    { headerName: 'Sub', field: 'cat_child_count', width: 75, cellStyle: { textAlign: 'right' } },
    { headerName: 'Products', field: 'cat_product_count', width: 95, cellStyle: { textAlign: 'right' } },
    { headerName: 'Order', field: 'cat_sort', width: 80, cellStyle: { textAlign: 'right' } },
    { headerName: 'Online', field: 'cat_show_online_yn', width: 85, valueFormatter: p => p.value === 'Y' ? 'Shown' : 'Hidden' },
    { headerName: 'Status', field: 'cat_active_yn', width: 90, valueFormatter: p => p.value === 'Y' ? 'Active' : 'Inactive' },
    {
      headerName: 'Sub-category', width: 125, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Add', action: 'onAdd', cssClass: 'btn btn-outline-secondary btn-sm', icon: 'fa fa-plus', onAdd: (d: any) => this.add(d) }
    },
    {
      headerName: 'Edit', width: 95, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info btn-sm', icon: 'fa fa-edit', onEdit: (d: any) => this.edit(d) }
    },
    {
      headerName: 'Delete', width: 105, filter: false, cellRenderer: 'actionRenderer', cellRendererParams:
        { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger btn-sm', icon: 'fa fa-trash', onDelete: (d: any) => this.remove(d) }
    },
  ];

  constructor(
    iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    private icat: ICatalogService,
    public iweb: IWebsiteService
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
    this.icat.getCategories().subscribe(d => this.categories = d, e => this.log('getCategories', e));
  }

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => this.grid?.api?.sizeColumnsToFit(), 100);
  }

  /** Parents the edited category may move under: not itself and not one of its own sub-categories. */
  get parentOptions(): Category[] {
    const id = this.category.cat_id;
    if (!id) return this.categories;
    const blocked = new Set<number>([id]);
    // categories come in tree order, so a child always follows its parent
    for (const c of this.categories) {
      if (c.cat_parent != null && blocked.has(c.cat_parent)) blocked.add(c.cat_id);
    }
    return this.categories.filter(c => !blocked.has(c.cat_id));
  }

  indent(c: Category): string {
    return '    '.repeat(c.cat_level || 0) + (c.cat_level ? '└ ' : '');
  }

  add(parent?: Category) {
    const siblings = this.categories.filter(c => c.cat_parent === (parent?.cat_id ?? null));
    this.category = Object.assign(new Category(), {
      cat_parent: parent?.cat_id ?? null,
      cat_icon: parent?.cat_icon ?? null,
      cat_sort: (siblings.length + 1) * 10
    });
    this.showSeo = false;
    $('#categoryModal').modal('show');
  }

  edit(c: Category) {
    this.category = { ...c };
    this.showSeo = !!(c.cat_seo_title || c.cat_seo_description);
    $('#categoryModal').modal('show');
  }

  save() {
    const c = this.category;
    if (!c.cat_name?.trim()) { this.snackBarService.showError('Please enter the category name'); return; }
    const item = {
      cat_id: c.cat_id, cat_name: c.cat_name, cat_slug: c.cat_slug, cat_parent: c.cat_parent ? +c.cat_parent : null,
      cat_description: c.cat_description, cat_image: c.cat_image, cat_icon: c.cat_icon, cat_sort: +c.cat_sort || 0,
      cat_show_online_yn: c.cat_show_online_yn, cat_seo_title: c.cat_seo_title, cat_seo_description: c.cat_seo_description,
      cat_active_yn: c.cat_active_yn
    };
    this.icat.saveCategory(item, this.currentUser.u_id).subscribe(
      r => {
        if (r.id > 0) {
          this.snackBarService.showSuccess('Saved');
          $('#categoryModal').modal('hide');
          this.load();
        } else {
          this.snackBarService.showError(r.message);
        }
      },
      e => this.log('createOrUpdateCategory', e)
    );
  }

  remove(c: Category) {
    Swal.fire({
      title: `Delete "${c.cat_name}"?`, text: 'To hide it for now, set it Inactive instead.',
      icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33'
    }).then(res => {
      if (!res.isConfirmed) return;
      this.icat.deleteCategory(c.cat_id).subscribe(
        r => { if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); this.load(); } else { this.snackBarService.showError(r.message); } },
        e => this.log('deleteCategory', e)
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
