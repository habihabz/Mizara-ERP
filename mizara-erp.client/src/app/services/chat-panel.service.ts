import { Injectable } from '@angular/core';

/** Open / closed state of the AI Assistant chat-bot popup (button in the top bar, panel in the layout). */
@Injectable({ providedIn: 'root' })
export class ChatPanelService {
  open = false;
  /** Becomes true the first time the popup opens; the chat then stays alive so the conversation is kept. */
  started = false;

  toggle(): void { this.open ? this.close() : this.show(); }
  show(): void { this.open = true; this.started = true; }
  close(): void { this.open = false; }
}
