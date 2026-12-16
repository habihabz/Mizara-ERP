import { AfterViewInit, Directive, ElementRef, EventEmitter, Input, OnDestroy, Output } from '@angular/core';
declare var $: any;
declare var moment: any;

export interface DateRange { from: string; to: string; }

// Single-input date range picker with presets (bootstrap-daterangepicker + moment, loaded globally in angular.json).
// Usage: <input type="text" class="form-control" appDateRange [from]="f.from_date" [to]="f.to_date" (rangeChanged)="onRange($event)">
@Directive({
  selector: '[appDateRange]'
})
export class DateRangeDirective implements AfterViewInit, OnDestroy {
  @Input() from: string | null = null;
  @Input() to: string | null = null;
  @Output() rangeChanged = new EventEmitter<DateRange>();

  private static readonly FORMAT = 'DD MMM YYYY';

  constructor(private el: ElementRef) { }

  ngAfterViewInit(): void {
    const $el = $(this.el.nativeElement);
    $el.attr('readonly', true).css({ cursor: 'pointer', backgroundColor: '#fff' });

    $el.daterangepicker({
      startDate: this.from ? moment(this.from) : moment().startOf('month'),
      endDate: this.to ? moment(this.to) : moment(),
      opens: 'left',
      alwaysShowCalendars: true,
      showDropdowns: true,
      linkedCalendars: false,
      locale: { format: DateRangeDirective.FORMAT, firstDay: 1 },
      ranges: {
        'Today': [moment(), moment()],
        'Yesterday': [moment().subtract(1, 'days'), moment().subtract(1, 'days')],
        'This Week': [moment().startOf('isoWeek'), moment()],
        'Last 7 Days': [moment().subtract(6, 'days'), moment()],
        'This Month': [moment().startOf('month'), moment().endOf('month')],
        'Last Month': [moment().subtract(1, 'month').startOf('month'), moment().subtract(1, 'month').endOf('month')],
        'Last 30 Days': [moment().subtract(29, 'days'), moment()],
        'This Year': [moment().startOf('year'), moment()],
        'Last Year': [moment().subtract(1, 'year').startOf('year'), moment().subtract(1, 'year').endOf('year')],
      }
    }, (start: any, end: any) => {
      this.rangeChanged.emit({ from: start.format('YYYY-MM-DD'), to: end.format('YYYY-MM-DD') });
    });
  }

  ngOnDestroy(): void {
    const picker = $(this.el.nativeElement).data('daterangepicker');
    if (picker) picker.remove();
  }
}
