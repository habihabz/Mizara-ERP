import { Component } from '@angular/core';
import { ICellRendererParams } from 'ag-grid-community';

@Component({
  selector: 'app-buttons-renderer',
  template: `
    <div class="btn-group">
      <ng-container *ngFor="let btn of actions">
        <button *ngIf="!isHidden(btn)"
                [class]="btn.cssClass" 
                (click)="onButtonClick(btn)"
                [title]="btn.name">
          <i [class]="btn.icon"></i> {{ btn.name }}
        </button>
      </ng-container>
    </div>
  `,
  styles: [`
    .btn-group button {
      margin-right: 5px;
    }
  `]
})
export class ButtonsRendererComponent {
  params!: ICellRendererParams;
  actions: any[] = [];

  agInit(params: any): void {
    this.params = params;
    this.actions = params.actions || [];
  }

  isHidden(btn: any): boolean {
    if (typeof btn.hide === 'function') {
      return btn.hide(this.params?.data);
    }
    return !!btn.hide;
  }

  onButtonClick(btn: any): void {
    if (btn.action && typeof btn[btn.action] === 'function') {
      btn[btn.action](this.params.data);
    } else if (btn.onEdit) {
      btn.onEdit(this.params.data);
    } else if (btn.onDelete) {
      btn.onDelete(this.params.data);
    } else if (btn.action && (this.params as any)[btn.action]) {
      (this.params as any)[btn.action](this.params.data);
    }
  }

  refresh(params: any): boolean {
    return false;
  }
}
