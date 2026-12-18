import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnDestroy, OnInit, ViewChild } from '@angular/core';
import { Subject, Subscription } from 'rxjs';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { MasterData } from '../../models/master.data.model';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import { IMasterDataService } from '../../services/imaster.data.service';
import { MasterType } from '../../models/master.type.model';
import { RequestParms } from '../../models/requestParms';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { AgGridAngular } from 'ag-grid-angular';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { ButtonsRendererComponent } from '../../directives/buttons.renderer';
import { format } from 'date-fns';
import { SnackBarService } from '../../services/isnackbar.service';

declare var $: any;

@Component({
  selector: 'app-master-data',
  templateUrl: './master-data.component.html',
  styleUrl: './master-data.component.css'
})
export class MasterDataComponent implements OnInit, OnDestroy {
  pageLink: string = 'master-data';
  pagination = true;
  paginationPageSize15 = 15;
  paginationPageSizeSelector15 = [15, 30, 50, 100];
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';
  masterDatas: MasterData[] = [];
  masterData: MasterData = new MasterData();
  masterTypes: MasterType[] = [];
  masterType: string = "";
  searchTerm: string = "";
  filteredMasterTypes: MasterType[] = [];
  requestParms: RequestParms = new RequestParms()
  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  private subscription: Subscription = new Subscription();

  @ViewChild('menuGrid') menuGrid!: AgGridAngular;

  constructor(private iuserService: IuserService,
    private imasterDataService: IMasterDataService,
    private ierrorLog: IErrorLogService,
    private snackBarService: SnackBarService,
    private router: Router) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }


  }

  ngOnInit(): void {

    this.LoadMasterTypes();
    this.subscription.add(
      this.imasterDataService.refreshMasterDatas$.subscribe(() => {
        this.getMasterDatasByType();
      })
    );

  }


  colDefs: ColDef[] = [
    { headerName: "Id", width: 100, field: "md_id" },
    { headerName: "Name", field: "md_name" },
    { headerName: "Type", field: "md_type" },
    { headerName: "Created By", field: "md_cre_by_name" },
    {
      headerName: "Created On",
      field: "md_cre_date",
      valueFormatter: (params) => {
        return format(new Date(params.value), 'yyyy-MM-dd hh:mm:ss a');
      },
    },
    {
      headerName: 'Action', cellRenderer: 'buttonsRenderer', cellRendererParams: {
        actions: [
          { name: 'Edit', action: 'onEdit', cssClass: 'btn btn-info', icon: 'fa fa-edit', onEdit: (data: any) => this.onAction('edit', data) },
          { name: 'Delete', action: 'onDelete', cssClass: 'btn btn-danger', icon: 'fa fa-trash', onDelete: (data: any) => this.onAction('delete', data) }
        ]
      }
    }
  ];

  frameworkComponents = {
    actionRenderer: ActionRendererComponent,
    buttonsRenderer: ButtonsRendererComponent
  };
  defaultColDef = {
    sortable: true,
    filter: true,
    flex: 1
  };

  onAction(action: string, data: any) {
    switch (action) {
      case 'edit':
        this.onEdit(data);
        break;
      case 'delete':
        this.onDelete(data);
        break;
      default:
        console.warn(`Unknown action: ${action}`);
    }
  }

  onGridReady(event: GridReadyEvent) {
    this.menuGrid.api.sizeColumnsToFit();
  }

  onEdit(data: any) {
    this.imasterDataService.getMasterData(data.md_id).subscribe(
      (data: MasterData) => {
        this.masterData = data;
        $('#masterDataFormModal').modal('show');
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getMasterData', error.message, this.currentUser.u_id);
      }
    );
  }

  async onDelete(data: any) {
    if (!(await confirmDelete('master data entry', data.md_name))) return;
    this.imasterDataService.deleteMasterData(data.md_id).subscribe(
      (result: DbResult) => {

        if (result.message === "Success") {
          this.masterDatas = this.masterDatas.filter(masterData => masterData.md_id !== data.md_id);
          this.imasterDataService.refreshMasterDatas();
          this.snackBarService.showSuccess("Successfully removed.");
        } else {
          this.snackBarService.showError(result.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'deleteMasterData', error.message, this.currentUser.u_id);
      }
    );
  }


  LoadMasterTypes(): void {
    this.imasterDataService.getMasterDataTypes().subscribe(
      (data: MasterType[]) => {
        this.masterTypes = data;
        this.filteredMasterTypes = data;
        if (this.masterTypes.length > 0) {
          this.masterType = this.masterTypes[0].type;
          this.getMasterDatasByType();
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getMasterDataTypes', error.message, this.currentUser.u_id);

      }
    );
  }

  filterMasterTypes() {
    if (this.searchTerm) {
      this.filteredMasterTypes = this.masterTypes.filter(mt => mt.type.toLowerCase().includes(this.searchTerm.toLowerCase()));
    } else {
      this.filteredMasterTypes = [...this.masterTypes];
    }
  }
  ngOnDestroy(): void {
    this.subscription.unsubscribe(); // Unsubscribe to avoid memory leaks
  }

  loadMasterDatas(): void {
    this.imasterDataService.getMasterDatas().subscribe(
      (data: MasterData[]) => {
        this.masterDatas = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getMasterDatas', error.message, this.currentUser.u_id);
      }
    );
  }

  createOrUpdateMasterData(): void {
    this.masterData.md_cre_by = this.currentUser.u_id;
    this.imasterDataService.createOrUpdateMasterData(this.masterData).subscribe(
      (data: DbResult) => {
        this.dbResult = data;
        if (data.message === "Success") {
          this.imasterDataService.refreshMasterDatas();
          this.snackBarService.showSuccess("Successfully Saved.");
          $('#masterDataFormModal').modal('hide');

        } else {
           this.snackBarService.showError(data.message);
        }
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'createOrUpdateMasterData', error.message, this.currentUser.u_id);
      }
    );
  }

 
  createMasterData(): void {
    this.masterData = new MasterData();
    this.masterData.md_type = this.masterType;
    $('#masterDataFormModal').modal('show');
  }

  onOptionChange(option: any) {
    this.masterType = option;
    this.getMasterDatasByType();
  }

  getMasterDatasByType(): void {
    this.requestParms.type = this.masterType;
    this.imasterDataService.getMasterDatasByType(this.requestParms).subscribe(
      (data: MasterData[]) => {
        this.masterDatas = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getMasterDatasByType', error.message, this.currentUser.u_id);
      }
    );
  }

}
