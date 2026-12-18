import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit } from '@angular/core';
import { Make } from '../../models/make.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { Subject, Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { IMakeService } from '../../services/imake.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { format } from 'date-fns';
import { SnackBarService } from '../../services/isnackbar.service';
declare var $: any;


@Component({
  selector: 'app-make',
  templateUrl: './make.component.html',
  styleUrl: './make.component.css'
})
export class MakeComponent  implements OnInit, OnDestroy  {
  pageLink:string='make';
  makes: Make[] = [];
  make: Make = new Make();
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
    { headerName: "Id", field: "ma_id" },
    { headerName: "Name", field: "ma_name" },
    { headerName: "Created By", field: "ma_cre_by_name" },
    {
      headerName: "Created On",
      field: "ma_cre_date",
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
  
  constructor(private iuserService: IuserService,private router: Router,
    private ierrorLog : IErrorLogService,
    private snackBarService: SnackBarService,
    private imakeService: IMakeService) { 

    this.currentUser = iuserService.getCurrentUser();
    if(this.currentUser.u_id==0) { 
      this.router.navigate(['login']);
    }
    
  }

  ngOnInit(): void {
    this.loadMakes();
    this.subscription.add(
      this.imakeService.refreshMakes$.subscribe(() => {
        this.loadMakes();
      })
    );
  }

  loadMakes(): void {
    this.imakeService.getMakes().subscribe(
      (data: Make[]) => {
        this.makes = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink,'getMakes',error.message,this.currentUser.u_id);
      }
    );
  }

  createOrUpdateMake(): void {
   
    this.make.ma_cre_by = this.currentUser.u_id;
    this.imakeService.createOrUpdateMake(this.make).subscribe(
      (data: DbResult) => {
        this.dbResult = data;
        if (data.message === "Success") {
          this.imakeService.refreshMakes();
          $('#makeFormModal').modal('hide');
      
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink,'createOrUpdateMake',error.message,this.currentUser.u_id);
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
    this.imakeService.getMake(data.ma_id).subscribe(
      (makeData: Make) => {
        this.make = makeData;
        $('#makeFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink,'getMake',error.message,this.currentUser.u_id);
      }
    );
  }

  async onDelete(data: any): Promise<void> {
    if (!(await confirmDelete('make', data.ma_name))) return;
    this.imakeService.deleteMake(data.ma_id).subscribe(
      (dbResult: DbResult) => {
        this.dbResult = dbResult;
        if (this.dbResult.message === "Success") {
          this.makes = this.makes.filter(make => make.ma_id !== data.ma_id);
          this.imakeService.refreshMakes();
          this.snackBarService.showSuccess("Successfully Removed");
        } else {
          this.snackBarService.showError(this.dbResult.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink,'deleteMake',error.message,this.currentUser.u_id);
      }
    );
  }

  createMake(): void {
    this.make = new Make();
    $('#makeFormModal').modal('show');
  }


  ngOnDestroy(): void {
    this.subscription.unsubscribe(); // Unsubscribe to avoid memory leaks
  }
  
  onGridReady(event: GridReadyEvent) {
  }
}
