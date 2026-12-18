import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnInit, OnDestroy } from '@angular/core';
import { Subject, Subscription } from 'rxjs';
import { Role } from '../../models/role.model';
import { IuserService } from '../../services/iuser.service';
import { IroleService } from '../../services/irole.service';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { Router } from '@angular/router';
import { SnackBarService } from '../../services/isnackbar.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { format } from 'date-fns';

declare var $: any;

@Component({
  selector: 'app-role',
  templateUrl: './role.component.html',
  styleUrls: ['./role.component.css']
})
export class RoleComponent implements OnInit, OnDestroy {
  pageLink: string = 'roles';
  roles: Role[] = [];
  role: Role = new Role();
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  private subscription: Subscription = new Subscription();

  pagination = true;
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };

  defaultColDef: ColDef = {
    sortable: true,
    filter: true,
    flex: 1,
    minWidth: 100,
    resizable: true
  };

  colDefs: ColDef[] = [
    { headerName: "Id", field: "r_id" },
    { headerName: "Name", field: "r_name" },
    { headerName: "Is Active", field: "r_active_yn" },
    { headerName: "Created By", field: "r_cre_by_name" },
    {
      headerName: "Created On",
      field: "r_cre_date",
      valueFormatter: (params) => {
        return params.value ? format(new Date(params.value), 'yyyy-MM-dd hh:mm:ss a') : '';
      }
    },
    {
      headerName: 'Edit', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEdit: (data: any) => this.onAction('edit', data)
      },
    },
    {
      headerName: 'Delete', cellRenderer: 'actionRenderer', cellRendererParams:
      {
        name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash', onDelete: (data: any) => this.onAction('delete', data)
      },
    }
  ];

  constructor(
    private iuserService: IuserService,
    private iroleService: IroleService,
    private router: Router,
    private ierrorLog: IErrorLogService,
    private snackBarService: SnackBarService) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }

  }

  ngOnInit(): void {
    this.loadRoles();
    this.subscription.add(
      this.iroleService.refreshRoles$.subscribe(() => {
        this.loadRoles();
      })
    );
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe(); // Unsubscribe to avoid memory leaks
  }

  loadRoles(): void {
    this.iroleService.getRoles().subscribe(
      (data: Role[]) => {
        this.roles = data;
      },
      (error: any) => {
        if (error.status !== 401) {
          this.ierrorLog.createLog(this.pageLink, 'getRoles', error.message, this.currentUser.u_id);
        }
      }
    );
  }

  createOrUpdateRole(): void {
    this.role.r_cre_by = this.currentUser.u_id;
    this.iroleService.createOrUpdateRole(this.role).subscribe(
      (data: DbResult) => {
        this.dbResult = data;
        if (data.message === "Success") {
          this.snackBarService.showSuccess('Successfully Created !!');
          this.iroleService.refreshRoles();
          $('#roleFormModal').modal('hide');
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'createOrUpdateRole', error.message, this.currentUser.u_id);
      }
    );
  }

  onAction(action: string, data: any) {
    switch (action) {
      case 'edit':
        this.onEdit(data);
        break;
      case 'delete':
        this.onDelete(data);
        break;
      default:
        this.snackBarService.showError("Unknown Action " + action);
    }
  }

  onEdit(data: any): void {
    this.iroleService.getRole(data.r_id).subscribe(
      (roleData: Role) => {
        this.role = roleData;
        $('#roleFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getRole', error.message, this.currentUser.u_id);
      }
    );
  }

  async onDelete(data: any): Promise<void> {
    if (!(await confirmDelete('role', data.r_name))) return;
    this.iroleService.deleteRole(data.r_id).subscribe(
      (dbResult: DbResult) => {
        this.dbResult = dbResult;
        if (this.dbResult.message === "Success") {
          this.roles = this.roles.filter(role => role.r_id !== data.r_id);
          this.iroleService.refreshRoles();
          this.snackBarService.showSuccess("Successfully Removed");
        } else {
          this.snackBarService.showError(this.dbResult.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'deleteRole', error.message, this.currentUser.u_id);
      }
    );
  }

  createRole(): void {
    this.role = new Role();
    $('#roleFormModal').modal('show');
  }

  onGridReady(event: GridReadyEvent) {
  }
}
