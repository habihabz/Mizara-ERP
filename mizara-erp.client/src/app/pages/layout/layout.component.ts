import { Component, HostListener, OnDestroy, OnInit, ViewEncapsulation } from '@angular/core';
import { ChatPanelService } from '../../services/chat-panel.service';

/**
 * Logged-in page shell (top bar, sidebar, page, AI Assistant popup). The template CSS keys the sidebar off a
 * class on <body>: nav-md = wide sidebar, nav-sm = 70px icon bar (topnav toggleClicked() swaps them). Pages
 * outside the layout (login, forgot password) get a clean <body> back.
 */
@Component({
  selector: 'app-layout',
  templateUrl: './layout.component.html',
  styleUrl: './layout.component.css',
  encapsulation: ViewEncapsulation.None
})
export class LayoutComponent implements OnInit, OnDestroy {
  constructor(public chatPanel: ChatPanelService) { }

  ngOnInit(): void {
    const b = document.body.classList;
    if (!b.contains('nav-md') && !b.contains('nav-sm')) b.add('nav-md');
    b.add('mat-typography');
  }

  ngOnDestroy(): void {
    document.body.classList.remove('nav-md', 'nav-sm');
    this.chatPanel.close();
  }

  @HostListener('document:keydown.escape')
  onEscape(): void { if (this.chatPanel.open) this.chatPanel.close(); }
}
