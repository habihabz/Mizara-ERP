import { Directive, ElementRef, Input, AfterViewInit, OnDestroy, Output, EventEmitter } from '@angular/core';
declare var $: any;

@Directive({
  selector: '[appSelect2]'
})
export class Select2Directive implements AfterViewInit, OnDestroy {
  @Input() options: any = {};
  @Output() selectionChanged = new EventEmitter<any>();

  constructor(private el: ElementRef) {}

  ngAfterViewInit(): void {
    const select2Options: any = {
      width: '100%',
      placeholder: 'Select an option',
      allowClear: true,
      ...this.options
    };

    // Only set dropdownParent if not already specified in options.
    // If inside a bootstrap modal, attach to the modal to prevent focus jump issues.
    // Otherwise, let select2 default to body so it doesn't get clipped by containers with overflow: hidden.
    if (!select2Options.dropdownParent) {
      const $modal = $(this.el.nativeElement).closest('.modal');
      if ($modal.length) {
        select2Options.dropdownParent = $modal;
      }
    }

    // Initialize Select2 with the provided options
    $(this.el.nativeElement).select2(select2Options);

    // Listen for the 'change' event and emit the selectionChanged event
    $(this.el.nativeElement).on('change', (e: any) => {
      const selectedValue = $(e.target).val();
      this.selectionChanged.emit(selectedValue);
    });

    $(this.el.nativeElement).on('select2:open', (e: any) => {
      const evt = "scroll.select2";
      $(e.target).parents().off(evt);
      $(window).off(evt);
      
      const searchField = document.querySelector('.select2-search__field') as HTMLElement;
      if (searchField) {
        searchField.focus({ preventScroll: true });
      }
    });
  }

  ngOnDestroy(): void {
    // Remove the event listener and destroy the Select2 instance
    $(this.el.nativeElement).off('change');
    $(this.el.nativeElement).select2('destroy');
  }

  // Method to get selected value
  public getSelectedValue(): any {
    return $(this.el.nativeElement).val();
  }
  public setValue(value: any): void {
    $(this.el.nativeElement).val(value).trigger('change');
  }
}
