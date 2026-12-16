import { Component, OnInit } from '@angular/core';
import { Router } from '@angular/router';
import Swal from 'sweetalert2';
import { DbResult } from '../../models/dbresult.model';
import { User } from '../../models/user.model';
import { WEB_ICONS, WebCollection, WebSetting, WebSlide } from '../../models/website.model';
import { IuserService } from '../../services/iuser.service';
import { IErrorLogService } from '../../services/ierror.log.service';
import { SnackBarService } from '../../services/isnackbar.service';
import { IWebsiteService } from '../../services/iwebsite.service';
declare var $: any;

/** Website > Website Content: shop details + page texts, home slides, collections. */
@Component({
  selector: 'app-website-content',
  templateUrl: './website-content.component.html',
  styleUrls: ['./website-content.component.css']
})
export class WebsiteContentComponent implements OnInit {
  pageLink = 'website-content';
  readonly siteUrl = 'https://mizarafancy.com';
  currentUser: User = new User();
  icons = WEB_ICONS;

  settings: WebSetting[] = [];
  groups: { name: string; items: WebSetting[] }[] = [];
  savingSettings = false;

  slides: WebSlide[] = [];
  slide: WebSlide = new WebSlide();

  collections: WebCollection[] = [];
  collection: WebCollection = new WebCollection();

  constructor(
    private iuserService: IuserService,
    private ierrorLog: IErrorLogService,
    private router: Router,
    private snackBarService: SnackBarService,
    public iweb: IWebsiteService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }

  ngOnInit(): void {
    this.loadSettings();
    this.loadSlides();
    this.loadCollections();
  }

  // ─── Settings ───────────────────────────────────────────
  loadSettings() {
    this.iweb.getSettings().subscribe(
      data => {
        this.settings = data;
        const names = [...new Set(data.map(s => s.ws_group))];
        this.groups = names.map(name => ({ name, items: data.filter(s => s.ws_group === name) }));
      },
      error => this.log('getWebSettings', error)
    );
  }

  saveSettings() {
    this.savingSettings = true;
    this.iweb.saveSettings(this.settings, this.currentUser.u_id).subscribe(
      (r: DbResult) => {
        this.savingSettings = false;
        r.id > 0 ? this.snackBarService.showSuccess('Website details saved') : this.snackBarService.showError(r.message);
      },
      error => { this.savingSettings = false; this.log('saveWebSettings', error); }
    );
  }

  // ─── Slides ─────────────────────────────────────────────
  loadSlides() {
    this.iweb.getSlides().subscribe(d => this.slides = d, e => this.log('getWebSlides', e));
  }

  editSlide(s?: WebSlide) {
    this.slide = s ? { ...s } : Object.assign(new WebSlide(), { sl_sort: (this.slides.length + 1) * 10 });
    $('#slideModal').modal('show');
  }

  saveSlide() {
    if (!this.slide.sl_title?.trim()) { this.snackBarService.showError('Please enter a title'); return; }
    this.iweb.saveSlide(this.slide, this.currentUser.u_id).subscribe(
      r => this.afterSave(r, '#slideModal', () => this.loadSlides()),
      e => this.log('createOrUpdateWebSlide', e)
    );
  }

  deleteSlide(s: WebSlide) {
    this.confirm(`Delete slide "${s.sl_title}"?`, 'To keep it for later, set it to Hidden instead.', () =>
      this.iweb.deleteSlide(s.sl_id).subscribe(r => this.afterDelete(r, () => this.loadSlides()), e => this.log('deleteWebSlide', e)));
  }

  // ─── Collections ────────────────────────────────────────
  loadCollections() {
    this.iweb.getCollections().subscribe(d => this.collections = d, e => this.log('getWebCollections', e));
  }

  editCollection(c?: WebCollection) {
    this.collection = c ? { ...c } : Object.assign(new WebCollection(), { wc_sort: (this.collections.length + 1) * 10 });
    $('#collectionModal').modal('show');
  }

  saveCollection() {
    if (!this.collection.wc_name?.trim()) { this.snackBarService.showError('Please enter a name'); return; }
    this.iweb.saveCollection(this.collection, this.currentUser.u_id).subscribe(
      r => this.afterSave(r, '#collectionModal', () => this.loadCollections()),
      e => this.log('createOrUpdateWebCollection', e)
    );
  }

  deleteCollection(c: WebCollection) {
    this.confirm(`Delete collection "${c.wc_name}"?`, 'To hide it from the website, set it to Hidden instead.', () =>
      this.iweb.deleteCollection(c.wc_id).subscribe(r => this.afterDelete(r, () => this.loadCollections()), e => this.log('deleteWebCollection', e)));
  }

  // ─── Helpers ────────────────────────────────────────────
  private afterSave(r: DbResult, modal: string, reload: () => void) {
    if (r.id > 0) {
      this.snackBarService.showSuccess('Saved');
      $(modal).modal('hide');
      reload();
    } else {
      this.snackBarService.showError(r.message);
    }
  }

  private afterDelete(r: DbResult, reload: () => void) {
    if (r.id > 0) { this.snackBarService.showSuccess('Successfully Removed'); reload(); }
    else { this.snackBarService.showError(r.message); }
  }

  private confirm(title: string, text: string, ok: () => void) {
    Swal.fire({ title, text, icon: 'warning', showCancelButton: true, confirmButtonText: 'Delete', confirmButtonColor: '#d33' })
      .then(res => { if (res.isConfirmed) ok(); });
  }

  private log(action: string, error: any) {
    if (error?.status !== 401) {
      this.ierrorLog.createLog(this.pageLink, action, error.message, this.currentUser.u_id);
    }
  }
}
