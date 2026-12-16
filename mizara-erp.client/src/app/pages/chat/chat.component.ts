import { Component, AfterViewInit, ElementRef, HostBinding, Input, ViewChild } from '@angular/core';
import { ChatGptService } from '../../services/chatgpt.service';
import { User } from '../../models/user.model';
import { IuserService } from '../../services/iuser.service';
import { Router } from '@angular/router';
import Chart from 'chart.js/auto';
import * as XLSX from 'xlsx';
import { DomSanitizer, SafeHtml } from '@angular/platform-browser';
import { DbResult } from '../../models/dbresult.model';
import { SnackBarService } from '../../services/isnackbar.service';
import { Chat } from '../../models/chat.model';
import { IErrorLogService } from '../../services/ierror.log.service';
declare var $: any;

@Component({
  selector: 'app-chat',
  templateUrl: './chat.component.html',
  styleUrls: ['./chat.component.css']
})
export class ChatComponent implements AfterViewInit {
  pageLink: string = 'chat';
  /** Compact mode = inside the chat-bot popup (layout): no page title, saved prompts behind a button. */
  @Input() @HostBinding('class.compact') compact = false;
  showSaved = false;
  currentUser: User = new User();
  userInput = '';
  messages: any[] = [];
  sessionId = crypto.randomUUID();
  selectedPrompt = '';
  selectedSql = '';
  showVisual = true;
  chats: Chat[] = [];
  htmlContent!: SafeHtml;
  chart: Chart | null = null;
  savedPrompt = "habeeb ";
  canvasConfig = {
    "width": 700,
    "height": 600,
    "background": "#ffffff",
    "view": "table",   // "bar" | "line" | "pie" | "table"
    "graph": {},
    "table": {}
  };

  @ViewChild('scrollMe') private scrollContainer!: ElementRef;
  @ViewChild('chatCanvas') canvas!: ElementRef;
  @ViewChild('table', { static: false }) table!: ElementRef;

  constructor(
    private iuserService: IuserService, private chatService: ChatGptService,
    private router: Router, private sanitizer: DomSanitizer,
    private isnackbarService: SnackBarService,
    private ierrorLog: IErrorLogService
  ) {
    this.currentUser = iuserService.getCurrentUser();
    if (this.currentUser.u_id == 0) {
      this.router.navigate(['login']);
    }
  }
  ngOnInit(): void {
    this.getMySavedChats();
  }
  ngAfterViewInit() {

    this.scrollToBottom();

    setTimeout(() => {
      if (!this.canvas) {
        return;
      }

      // your existing canvas logic here
      const ctx = this.canvas.nativeElement.getContext('2d');
      console.log('Canvas ready', ctx);
    });

  }

  send() {
    if (!this.userInput.trim()) return;

    const question = this.userInput;

    // USER bubble
    this.messages.push({
      sender: 'user',
      text: question
    });

    this.userInput = '';
    this.resetTextareaHeight();
    this.scrollToBottom();

    this.chatService.askQuestion(question, this.sessionId, this.currentUser.u_id).subscribe({
      next: (res: any) => {
        this.messages.push({
          id: crypto.randomUUID(),
          sender: 'ai',
          html: this.sanitizer.bypassSecurityTrustHtml(
            res.html || '<p>No Data</p>'
          ),
          sql: res.sql || '',
          genPrompt: res.genPrompt || '',
          showPrompt: false,
          showVisual: true,
          aiVisual: res.aiVisual,
          randomId: res.randomId,
          ctId: res.ctId
        });
        this.canvasConfig = res.aiVisual;
        this.scrollToBottom();
      },
      error: (err) => {
        console.error(err);
        this.messages.push({
          sender: 'ai',
          text: `<p style="color:red;">Error</p>` + err
        });
        this.scrollToBottom();
      }
    });
  }

  togglePrompt(msg: any) {
    msg.showPrompt = !msg.showPrompt;
  }


  autoGrow(event: any) {
    const textarea = event.target;
    textarea.style.height = 'auto';
    textarea.style.height = textarea.scrollHeight + 'px';
  }

  resetTextareaHeight() {
    const textarea = document.querySelector('.chat-textarea') as HTMLTextAreaElement;
    if (textarea) {
      textarea.style.height = '40px';
    }
  }

  // Scroll to bottom
  scrollToBottom() {
    setTimeout(() => {
      try {
        this.scrollContainer.nativeElement.scrollTop =
          this.scrollContainer.nativeElement.scrollHeight;
      } catch { }
    }, 100);
  }

  openPromptSql(msg: any) {
    this.selectedPrompt = msg.genPrompt || '';
    this.selectedSql = msg.sql || '';

    setTimeout(() => {
      // Move the modal to <body> first: inside the chat-bot popup it would sit under the modal backdrop.
      $('#promptSqlModal').appendTo('body').modal('show');
    });
  }
  renderVisual(msg: any) {
    msg.showVisual = !msg.showVisual;

    if (!msg.showVisual || msg.aiVisual.type === 'table') return;

    setTimeout(() => {
      this.drawChart(msg);
    }, 300); // 🔥 must wait for DOM
  }

  drawChart(msg: any) {
    const canvasId = 'chart_' + msg.id;
    const canvas = document.getElementById(canvasId) as HTMLCanvasElement;

    console.log('Canvas:', canvasId, canvas);
    if (!canvas) return;

    // destroy old chart
    const oldChart = (canvas as any)._chart;
    if (oldChart) {
      oldChart.destroy();
    }

    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const v = msg.aiVisual;

    const chart = new Chart(ctx, {
      type: v.type === 'line' ? 'line'
        : v.type === 'pie' ? 'pie'
          : 'bar',

      data: {
        labels: v.data.map((r: any) => r[v.xField]),
        datasets: [{
          label: v.title,
          data: v.data.map((r: any) => r[v.yField]),

          // ✅ BAR COLOR
          backgroundColor: 'rgba(54, 162, 235, 0.7)',
          borderColor: 'rgba(54, 162, 235, 1)',
          borderWidth: 1,

          // ✅ HOVER COLOR
          hoverBackgroundColor: 'rgba(255, 99, 132, 0.9)',
          hoverBorderColor: 'rgba(255, 99, 132, 1)'
        }]
      },

      options: {
        responsive: true,
        maintainAspectRatio: false,

        // 🔥 REQUIRED FOR HOVER (Chart.js v4)
        interaction: {
          mode: 'nearest',
          intersect: true
        },

        animation: {
          duration: 900,
          easing: 'easeOutQuart'
        },

        plugins: {
          tooltip: {
            enabled: true,
            callbacks: {
              label: (context: any) => {
                return `${context.label}: ${context.parsed.y}`;
              }
            }
          },
          legend: {
            display: true
          }
        },

        scales: {
          x: {
            grid: { display: false }
          },
          y: {
            beginAtZero: true
          }
        }
      }
    });

    (canvas as any)._chart = chart;
  }


  getColumns(data: any[]): string[] {
    return data?.length ? Object.keys(data[0]) : [];
  }

  parseAiVisual(input: any) {
    if (!input) return null;

    try {
      // First parse (unwrap API string)
      let v = typeof input === 'string' ? JSON.parse(input) : input;

      // Second parse (unwrap AI string)
      if (typeof v === 'string') {
        v = JSON.parse(v);
      }

      return v;
    } catch (e) {
      console.error('AI Visual parse failed', e);
      return null;
    }
  }
  exportExcelById(randomId: string) {
    const table = document.getElementById('table_' + randomId) as HTMLTableElement;
    if (!table) {
      console.error('Table not found:', randomId);
      return;
    }
    const ws = XLSX.utils.table_to_sheet(table);
    const wb = XLSX.utils.book_new();
    XLSX.utils.book_append_sheet(wb, ws, 'Report');

    XLSX.writeFile(wb, 'Report.xlsx');
  }
  setHtml(html: string) {
    this.htmlContent = this.sanitizer.bypassSecurityTrustHtml(html);
  }

  clearChat() {
    this.messages = [];
    this.sessionId = crypto.randomUUID();
    this.chatService.clearCache().subscribe({
      next: (result: DbResult) => {
        if (result.message == "Success") {

        } else {
          this.isnackbarService.showError(result.message);
        }
      },
      error: (err) => {

      }
    });
  }
  savePrompt(msg: any) {
    this.chatService.savePrompt(msg.ctId).subscribe({
      next: (result: DbResult) => {
        if (result.message == "Success") {
          this.isnackbarService.showSuccess("Saved Successfully");
          this.getMySavedChats();

        } else {
          this.isnackbarService.showError(result.message);
        }
      },
      error: (err) => {

      }
    });
  }

  clearSavedPrompt(ct_id: number) {
    this.chatService.clearSavedPrompt(ct_id).subscribe({
      next: (result: DbResult) => {
        if (result.message == "Success") {
          this.chats = this.chats.filter(ct => ct.ct_id !== ct_id);
        } else {
          this.isnackbarService.showError(result.message);
        }
      },
      error: (err) => {

      }
    });
  }
  reportPrompt(msg: any) {
    this.chatService.reportPrompt(msg.ctId).subscribe({
      next: (result: DbResult) => {
        if (result.message == "Success") {
          this.isnackbarService.showSuccess("Issue Reported Successfully");
        } else {
          this.isnackbarService.showError(result.message);
        }
      },
      error: (err) => {

      }
    });
  }

  getMySavedChats(): void {
    var id = this.currentUser.u_id;
    this.chatService.getMySavedChats(id).subscribe(
      (data: Chat[]) => {
        this.chats = data;
      },
      (error: any) => {
        this.ierrorLog.createLog(this.pageLink, 'getMakes', error.message, this.currentUser.u_id);
      }
    );
  }
  openSavedPrompt(msg: any) {
    this.showSaved = false;
    this.userInput = msg.ct_question;
    this.send();
  }
}
