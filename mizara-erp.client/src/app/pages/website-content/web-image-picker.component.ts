import { Component, EventEmitter, Input, Output } from '@angular/core';
import { IWebsiteService } from '../../services/iwebsite.service';
import { SnackBarService } from '../../services/isnackbar.service';

/** Upload / preview / remove one website image. Two-way bound to the stored file name: [(fileName)]. */
@Component({
  selector: 'app-web-image-picker',
  template: `
    <div class="wip">
      <div class="wip-preview" [class.empty]="!fileName" [style.aspect-ratio]="ratio">
        <img *ngIf="fileName" [src]="iweb.imageUrl(fileName)" alt="">
        <span *ngIf="!fileName"><i class="fa fa-picture-o"></i><br>No image</span>
      </div>
      <div class="wip-actions">
        <label class="btn btn-sm btn-outline-secondary mb-0" [class.disabled]="uploading">
          <i class="fa" [ngClass]="uploading ? 'fa-spinner fa-spin' : 'fa-upload'"></i> {{ fileName ? 'Change' : 'Upload' }}
          <input type="file" accept="image/jpeg,image/png,image/webp" hidden (change)="onFile($event)" [disabled]="uploading">
        </label>
        <button *ngIf="fileName" type="button" class="btn btn-sm btn-outline-danger" (click)="set(null)">
          <i class="fa fa-times"></i> Remove
        </button>
      </div>
      <small class="text-muted d-block">{{ hint }}</small>
    </div>
  `,
  styles: [`
    .wip-preview { width: 100%; max-width: 320px; border: 1px dashed #c9d1d9; border-radius: 6px; overflow: hidden;
                   background: #f7f9f8; display: flex; align-items: center; justify-content: center; color: #9aa5ad; text-align: center; }
    .wip-preview img { width: 100%; height: 100%; object-fit: cover; }
    .wip-preview.empty .fa { font-size: 26px; }
    .wip-actions { margin: 8px 0 4px; display: flex; gap: 6px; }
  `]
})
export class WebImagePickerComponent {
  @Input() fileName: string | null = null;
  @Output() fileNameChange = new EventEmitter<string | null>();
  @Input() ratio = '4 / 3';
  @Input() hint = 'JPG, PNG or WEBP, up to 5 MB';
  uploading = false;

  constructor(public iweb: IWebsiteService, private snackBarService: SnackBarService) { }

  set(name: string | null) {
    this.fileName = name;
    this.fileNameChange.emit(name);
  }

  onFile(event: Event) {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    if (file.size > 5 * 1024 * 1024) {
      this.snackBarService.showError('Image is too large (max 5 MB)');
      return;
    }
    this.uploading = true;
    this.iweb.uploadImage(file).subscribe(
      r => { this.uploading = false; this.set(r.file_name); },
      e => { this.uploading = false; this.snackBarService.showError(e?.error?.message || 'Upload failed'); }
    );
  }
}
