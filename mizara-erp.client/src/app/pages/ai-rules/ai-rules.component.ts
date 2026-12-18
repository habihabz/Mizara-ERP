import { confirmDelete } from '../../methods/confirm-delete';
import { Component, OnInit, OnDestroy } from '@angular/core';
import { Subscription } from 'rxjs';
import { IuserService } from '../../services/iuser.service';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { Router } from '@angular/router';
import { IErrorLogService } from '../../services/ierror.log.service';
import { ColDef, DomLayoutType, GridReadyEvent } from 'ag-grid-community';
import { format } from 'date-fns';
import { ActionRendererComponent } from '../../directives/action.renderer';
import { SnackBarService } from '../../services/isnackbar.service';
import { AiRule } from '../../models/ai.rule.model';
import { iAiRuleService } from '../../services/iai.rule.service';
declare var $: any;

@Component({
  selector: 'app-ai-rules',
  templateUrl: './ai-rules.component.html',
  styleUrl: './ai-rules.component.css'
})
export class AiRulesComponent implements OnInit, OnDestroy {

  pageLink: string = 'ai-rules';

  aiRules: AiRule[] = [];
  aiRule: AiRule = new AiRule();

  pagination = true;
  paginationPageSize10 = 10;
  paginationPageSizeSelector10 = [10, 20, 50, 100];
  domLayout: DomLayoutType = 'autoHeight';

  currentUser: User = new User();
  dbResult: DbResult = new DbResult();
  subscription: Subscription = new Subscription();

  constructor(
    private iuserService: IuserService,
    private snackBarService: SnackBarService,
    private iAiRuleService: iAiRuleService,
    private ierrorLog: IErrorLogService,
    private isnackbarService: SnackBarService,
    private router: Router
  ) {

    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.loadAiRules();

    this.subscription.add(
      this.iAiRuleService.refreshAiRules$.subscribe(() => {
        this.loadAiRules();
      })
    );
  }

  frameworkComponents = {
    actionRenderer: ActionRendererComponent
  };

  defaultColDef = {
    sortable: true,
    filter: true
  };

  colDefs: ColDef[] = [
    { headerName: "Rule ID", field: "ar_id" },
    { headerName: "Details", field: "ar_details" },
    { headerName: "Active (Y/N)", field: "ar_active_yn" },

    {
      headerName: "Edit",
      cellRenderer: "actionRenderer",
      cellRendererParams: {
        name: "Edit",
        action: "onEdit",
        cssClass: "btn btn-info",
        icon: "fa fa-edit",
        onEdit: (data: any) => this.onAction("edit", data)
      }
    },
    {
      headerName: "Delete",
      cellRenderer: "actionRenderer",
      cellRendererParams: {
        name: "Delete",
        action: "onDelete",
        cssClass: "btn btn-danger",
        icon: "fa fa-trash",
        onDelete: (data: any) => this.onAction("delete", data)
      }
    },

    { headerName: "Created By", field: "ar_cre_by_name" },

    {
      headerName: "Created Date",
      field: "ar_cre_date",
      valueFormatter: params =>
        params.value ? format(new Date(params.value), 'yyyy-MM-dd hh:mm:ss a') : ''
    }
  ];

  onAction(action: string, data: any) {
    switch (action) {
      case "edit":
        this.onEdit(data);
        break;

      case "delete":
        this.onDelete(data);
        break;

      default:
        this.isnackbarService.showError("Unknown Action " + action);
    }
  }

  onEdit(data: any) {
    this.iAiRuleService.getAiRule(data.ar_id).subscribe(
      (rule: AiRule) => {
        this.aiRule = rule;
        $("#AIRuleFormModal").modal("show");
      },
      (error: any) =>
        this.ierrorLog.createLog(this.pageLink, "getRule", error.message, this.currentUser.u_id)
    );
  }

  async onDelete(data: any) {
    if (!(await confirmDelete('AI rule', String(data.ar_details || '').slice(0, 120)))) return;
    this.iAiRuleService.deleteAiRule(data.ar_id).subscribe(
      (dbResult: DbResult) => {
        if (dbResult.message === "Success") {
          this.aiRules = this.aiRules.filter(aiRule => aiRule.ar_id !== data.ar_id);
          this.iAiRuleService.refreshAiRules();
        } else {
          this.snackBarService.showError(dbResult.message);
        }
      },
      (error: any) =>
        this.ierrorLog.createLog(this.pageLink, "deleteRule", error.message, this.currentUser.u_id)
    );
  }

  onGridReady(event: GridReadyEvent) {}

  ngOnDestroy(): void {
    this.subscription.unsubscribe();
  }

  loadAiRules(): void {
    this.iAiRuleService.getAiRules().subscribe(
      (rules: AiRule[]) => {
        this.aiRules = rules;
      },
      (error: any) =>
        this.ierrorLog.createLog(this.pageLink, "getAiRules", error.message, this.currentUser.u_id)
    );
  }

  createOrUpdateAIRule(): void {
    this.aiRule.ar_cre_by = this.currentUser.u_id;

    this.iAiRuleService.createOrUpdateAiRule(this.aiRule).subscribe(
      (data: DbResult) => {
        if (data.message === "Success") {
          this.iAiRuleService.refreshAiRules();
          $("#AIRuleFormModal").modal("hide");
        } else {
          this.snackBarService.showError(data.message);
        }
      },
      (error: any) =>
        this.ierrorLog.createLog(
          this.pageLink,
          "createOrUpdateRule",
          error.message,
          this.currentUser.u_id
        )
    );
  }

  createAIRule(): void {
    this.aiRule = new AiRule();
    $("#AIRuleFormModal").modal("show");
  }
}
