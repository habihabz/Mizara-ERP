import { Component, OnDestroy, OnInit, ViewChild, viewChild } from '@angular/core';
import { Subject, Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { Select2Directive } from '../../directives/select2.directive';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { format } from 'date-fns';
import { SnackBarService } from '../../services/isnackbar.service';
import { GridService } from '../../services/igrid.service';
import { CountryCode } from '../../models/country.code.model';
import { User } from '../../models/user.model';
import { DbResult } from '../../models/dbresult.model';
import { ICountryCodeSerivice } from '../../services/icountry.code.service';
declare var $: any;

@Component({
  selector: 'app-country.codes',
  templateUrl: './country.codes.component.html',
  styleUrl: './country.codes.component.css'
})
export class CountryCodesComponent {
  pageLink: string = 'country-codes';
  pagination = true;
  paginationPageSize5 = 5;
  paginationPageSizeSelector5 = [5, 10, 20, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  countrycodes: CountryCode[] = [];
  countrycode: CountryCode = new CountryCode();
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  private subscription: Subscription = new Subscription();
  make: number = 0;

  @ViewChild('countrycodeGrid') countrycodeGrid!: AgGridAngular;

  constructor(
    private iuserService: IuserService,
    private router: Router,
    private ierrorLog: IErrorLogService,
    private icountrycodeService: ICountryCodeSerivice,
    private snackBarService: SnackBarService,
    private igridService: GridService,
  ) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }

  }

  colDefs: ColDef[] = [
    { headerName: "Id", field: "cc_id" },
    { headerName: "Country Name", field: "cc_name" },
    { headerName: "Country Code", field: "cc_code" },
    { headerName: "Created By", field: "cc_cre_by_name" },
    {
      headerName: "Created On",
      field: "cc_cre_date",
      valueFormatter: (params) => {
        return format(new Date(params.value), 'yyyy-MM-dd hh:mm:ss a');
      },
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
    },
  ]

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true
  };

  onGridReady(event: GridReadyEvent) {
    setTimeout(() => {
      this.countrycodeGrid.api.sizeColumnsToFit();
    }, 100);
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

  onEdit(data: any) {
    this.icountrycodeService.getCountryCode(data.cc_id).subscribe(
      (data: CountryCode) => {
        this.countrycode = data;
        $('#countrycodeFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getCountryCode', error.message, this.currentUser.u_id);
      }
    );
  }

  onDelete(data: any) {
    this.icountrycodeService.deleteCountryCode(data.cc_id).subscribe(
      (result: DbResult) => {
        if (result.message === "Success") {
          this.countrycodes = this.countrycodes.filter(countrycode => countrycode.cc_id !== data.cc_id);
          this.icountrycodeService.refreshCountryCodes();
          this.snackBarService.showSuccess("Successfully Removed");
        } else {

          this.snackBarService.showSuccess(result.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'deleteCountryCode', error.message, this.currentUser.u_id);
      }
    );
  }


  ngOnInit(): void {

    this.getCountryCodes();
    this.subscription.add(
      this.icountrycodeService.refreshCountryCodes$.subscribe(() => {
        this.getCountryCodes();
      })
    );
  }

  getCountryCodes(): void {
    this.icountrycodeService.getCountryCodes().subscribe(
      (data: CountryCode[]) => {
        this.countrycodes = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getCountryCodes', error.message, this.currentUser.u_id);
      }
    );
  }



  createOrUpdateCountryCode(): void {
    this.countrycode.cc_cre_by = this.currentUser.u_id;
    this.icountrycodeService.createOrUpdateCountryCode(this.countrycode).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.icountrycodeService.refreshCountryCodes();
          this.snackBarService.showSuccess("Successfully Created");
          $('#countrycodeFormModal').modal('hide');

        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'createOrUpdateCountryCode', error.message, this.currentUser.u_id);
      }
    );
  }

  createCountryCode(): void {
    this.countrycode = new CountryCode();
    $('#countrycodeFormModal').modal('show');
  }

  ngOnDestroy(): void {
    this.subscription.unsubscribe(); // Unsubscribe to avoid memory leaks
  }

}
