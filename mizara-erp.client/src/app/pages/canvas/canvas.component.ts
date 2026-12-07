import { Component, Input, ViewChild, ElementRef, AfterViewInit, OnChanges } from '@angular/core';

@Component({
  selector: 'app-canvas',
  templateUrl: './canvas.component.html'
})
export class CanvasComponent implements AfterViewInit, OnChanges {
  readonly PADDING = 100;
  readonly AXIS_COLOR = '#333';
  readonly LABEL_COLOR = '#333';
  readonly FONT = '11px Arial';
  hoverIndex: number | null = null;
  @Input() config!: any;
  @Input() id!: any;
  @ViewChild('canvas') canvas!: ElementRef<HTMLCanvasElement>;

  ngAfterViewInit() {
    this.draw();
  }

  ngOnChanges() {
    this.draw();
  }

  draw() {
    if (!this.canvas || !this.config?.graph) return;

    const ctx = this.canvas.nativeElement.getContext('2d');
    if (!ctx) return;

    const { width, height, background, graph } = this.config;

    // clear
    ctx.clearRect(0, 0, width, height);
    ctx.fillStyle = background || '#fff';
    ctx.fillRect(0, 0, width, height);

    if (graph.type === 'bar' || graph.type === 'line') {
      this.drawAxes(ctx);
      this.drawYAxisLabels(ctx, graph);
      this.drawXAxisLabels(ctx, graph);
    }

    switch (graph.type) {
      case 'bar':
        this.drawBar(ctx, graph);
        break;
      case 'line':
        this.drawLine(ctx, graph);
        break;
      case 'pie':
        this.drawPie(ctx, graph);
        break;
    }
  }

  drawBar(ctx: CanvasRenderingContext2D, g: any) {
    const padding = this.PADDING;
    const chartWidth = this.config.width - padding * 2;
    const chartHeight = this.config.height - padding * 2;
    const max = Math.max(...g.data.map((d: any) => d[g.yField]));
    const barWidth = chartWidth / g.data.length;

    g.data.forEach((d: any, i: number) => {
      const h = (d[g.yField] / max) * chartHeight;

      const x = padding + i * barWidth + barWidth * 0.15;
      const y = this.config.height - padding - h;
      const bw = barWidth * 0.7;

      // normal bar
      ctx.fillStyle = g.style?.barColor || '#245053ff';
      ctx.fillRect(x, y, bw, h);

      if (this.hoverIndex === i) {

        // highlight bar
        ctx.fillStyle = '#444';
        ctx.fillRect(x, y, bw, h);

        const text = `${d[g.xField]} : ${d[g.yField]}`;

        ctx.font = '11px Arial';
        const textWidth = ctx.measureText(text).width;
        const paddingX = 6;
        const paddingY = 4;

        const tooltipWidth = textWidth + paddingX * 2;
        const tooltipHeight = 18;

        const tx = x + bw / 2 - tooltipWidth / 2;
        const ty = y - tooltipHeight - 6;

        // tooltip background
        ctx.fillStyle = '#073f4dff';
        ctx.fillRect(tx, ty, tooltipWidth, tooltipHeight);

        // tooltip text
        ctx.fillStyle = '#fff';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(text, x + bw / 2, ty + tooltipHeight / 2);
      }
    });
  }

  drawLine(ctx: CanvasRenderingContext2D, g: any) {
    const padding = 40;
    const max = Math.max(...g.data.map((d: any) => d[g.yField]));

    ctx.beginPath();
    ctx.strokeStyle = g.style?.lineColor || '#000';

    g.data.forEach((d: any, i: number) => {
      const x = padding + (i * (this.config.width - padding * 2)) / (g.data.length - 1);
      const y = this.config.height - padding -
        (d[g.yField] / max) * (this.config.height - padding * 2);

      i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
      ctx.fillStyle = '#000';
      ctx.beginPath();
      ctx.arc(x, y, 4, 0, Math.PI * 2);
      ctx.fill();

      if (this.hoverIndex === i) {
        const text = `${d[g.xField]} : ${d[g.yField]}`;
        this.drawTooltip(ctx, x, y - 10, text);
      }
    });

    ctx.stroke();
  }

  drawPie(ctx: CanvasRenderingContext2D, g: any) {
    const total = g.data.reduce((s: number, d: any) => s + d[g.yField], 0);

    const cx = this.config.width / 2;
    const cy = this.config.height / 2;
    const r = Math.min(cx, cy) - 30;

    let startAngle = 0;

    g.data.forEach((d: any, i: number) => {
      const slice = (d[g.yField] / total) * Math.PI * 2;
      const endAngle = startAngle + slice;

      // draw slice
      ctx.beginPath();
      ctx.fillStyle = g.style?.colors?.[i] || `hsl(${i * 60},70%,60%)`;
      ctx.moveTo(cx, cy);
      ctx.arc(cx, cy, r, startAngle, endAngle);
      ctx.fill();

      // ✅ tooltip (correct midAngle)
      if (this.hoverIndex === i) {
        const midAngle = startAngle + slice / 2;

        // keep tooltip INSIDE pie
        const tx = cx + Math.cos(midAngle) * (r * 0.55);
        const ty = cy + Math.sin(midAngle) * (r * 0.55);

        const text = `${d[g.xField]} : ${d[g.yField]}`;
        this.drawTooltip(ctx, tx, ty, text);
      }

      startAngle = endAngle;
    });
  }
  drawAxes(ctx: CanvasRenderingContext2D) {
    const { width, height } = this.config;

    ctx.strokeStyle = this.AXIS_COLOR;
    ctx.lineWidth = 1;

    // Y axis
    ctx.beginPath();
    ctx.moveTo(this.PADDING, this.PADDING);
    ctx.lineTo(this.PADDING, height - this.PADDING);
    ctx.stroke();

    // X axis
    ctx.beginPath();
    ctx.moveTo(this.PADDING, height - this.PADDING);
    ctx.lineTo(width - this.PADDING, height - this.PADDING);
    ctx.stroke();
  }

  drawYAxisLabels(ctx: CanvasRenderingContext2D, g: any) {
    const { height, width } = this.config;
    const max = Math.max(...g.data.map((d: any) => d[g.yField]));
    const steps = 5;

    ctx.fillStyle = this.LABEL_COLOR;
    ctx.font = this.FONT;
    ctx.textAlign = 'right';
    ctx.textBaseline = 'middle';

    for (let i = 0; i <= steps; i++) {
      const value = Math.round((max / steps) * i);
      const y =
        height - this.PADDING -
        (i / steps) * (height - this.PADDING * 2);

      ctx.fillText(value.toString(), this.PADDING - 8, y);

      // grid line (optional)
      ctx.strokeStyle = '#e0e0e0';
      ctx.beginPath();
      ctx.moveTo(this.PADDING, y);
      ctx.lineTo(width - this.PADDING, y);
      ctx.stroke();
    }
  }
  drawXAxisLabels(ctx: CanvasRenderingContext2D, g: any) {
    const { width, height } = this.config;
    const count = g.data.length;
    const chartWidth = width - this.PADDING * 2;
    const step = chartWidth / count;

    ctx.fillStyle = this.LABEL_COLOR;
    ctx.font = this.FONT;
    ctx.textAlign = 'right';
    ctx.textBaseline = 'middle';

    g.data.forEach((d: any, i: number) => {
      const x = this.PADDING + i * step + step / 2;
      const y = height - this.PADDING + 35;

      ctx.save();
      ctx.translate(x, y);
      ctx.rotate(-Math.PI / 2);
      ctx.fillText(String(d[g.xField]), 0, 0);
      ctx.restore();
    });
  }
  onMouseMove(event: MouseEvent) {
    if (!this.config?.graph) return;

    const rect = this.canvas.nativeElement.getBoundingClientRect();
    const x = event.clientX - rect.left;
    const y = event.clientY - rect.top;

    const type = this.config.graph.type;

    if (type === 'bar') {
      this.hoverIndex = this.getBarIndex(x, y);
    }
    else if (type === 'line') {
      this.hoverIndex = this.getLineIndex(x, y);
    }
    else if (type === 'pie') {
      this.hoverIndex = this.getPieIndex(x, y);
    }

    this.draw();
  }

  getLineIndex(x: number, y: number): number | null {
    const g = this.config.graph;
    const padding = this.PADDING;
    const max = Math.max(...g.data.map((d: any) => d[g.yField]));
    const chartHeight = this.config.height - padding * 2;
    const chartWidth = this.config.width - padding * 2;
    const radius = 6;

    for (let i = 0; i < g.data.length; i++) {
      const px = padding + (i * chartWidth) / (g.data.length - 1);
      const py =
        this.config.height -
        padding -
        (g.data[i][g.yField] / max) * chartHeight;

      if (Math.hypot(x - px, y - py) <= radius) {
        return i;
      }
    }
    return null;
  }
  onMouseLeave() {
    this.hoverIndex = null;
    this.draw();
  }
  getBarIndex(x: number, y: number): number | null {
    const g = this.config.graph;
    const padding = this.PADDING;
    const chartWidth = this.config.width - padding * 2;
    const chartHeight = this.config.height - padding * 2;
    const barStep = chartWidth / g.data.length;

    const max = Math.max(...g.data.map((d: any) => d[g.yField]));

    for (let i = 0; i < g.data.length; i++) {
      const barHeight = (g.data[i][g.yField] / max) * chartHeight;

      const bx = padding + i * barStep + barStep * 0.15;
      const bw = barStep * 0.7;
      const by = this.config.height - padding - barHeight;

      if (
        x >= bx &&
        x <= bx + bw &&
        y >= by &&
        y <= by + barHeight
      ) {
        return i;
      }
    }
    return null;
  }
  getPieIndex(x: number, y: number): number | null {
    const g = this.config.graph;
    const cx = this.config.width / 2;
    const cy = this.config.height / 2;
    const r = Math.min(cx, cy) - 20;

    const dx = x - cx;
    const dy = y - cy;
    const distance = Math.sqrt(dx * dx + dy * dy);

    if (distance > r) return null;

    let angle = Math.atan2(dy, dx);
    if (angle < 0) angle += Math.PI * 2;

    const total = g.data.reduce((s: number, d: any) => s + d[g.yField], 0);
    let current = 0;

    for (let i = 0; i < g.data.length; i++) {
      const slice = (g.data[i][g.yField] / total) * Math.PI * 2;
      if (angle >= current && angle <= current + slice) {
        return i;
      }
      current += slice;
    }
    return null;
  }
  drawTooltip(ctx: CanvasRenderingContext2D, x: number, y: number, text: string) {
    const canvasWidth = this.config.width;
    const canvasHeight = this.config.height;

    ctx.font = '11px Arial';
    const padding = 6;
    const textWidth = ctx.measureText(text).width;
    const w = textWidth + padding * 2;
    const h = 18;

    // default position (above point)
    let tx = x - w / 2;
    let ty = y - h - 8;

    // ⬅️ prevent left overflow
    if (tx < 5) tx = 5;

    // ➡️ prevent right overflow
    if (tx + w > canvasWidth - 5) {
      tx = canvasWidth - w - 5;
    }

    // ⬆️ prevent top overflow → show below
    if (ty < 5) {
      ty = y + 8;
    }

    // ⬇️ prevent bottom overflow
    if (ty + h > canvasHeight - 5) {
      ty = canvasHeight - h - 5;
    }

    // tooltip background
    ctx.fillStyle = '#073f4dff';
    ctx.fillRect(tx, ty, w, h);

    // tooltip text
    ctx.fillStyle = '#fff';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(text, tx + w / 2, ty + h / 2);
  }
  drawPieTooltip(
    ctx: CanvasRenderingContext2D,
    x: number,
    y: number,
    text: string,
    angle: number
  ) {
    ctx.font = '11px Arial';
    const padding = 6;
    const w = ctx.measureText(text).width + padding * 2;
    const h = 18;

    let tx = x;
    let ty = y;

    // RIGHT side → move LEFT
    if (angle >= -Math.PI / 2 && angle <= Math.PI / 2) {
      tx -= w;
    }

    // TOP side → move DOWN
    if (angle <= 0) {
      ty += h;
    }

    // clamp to canvas
    tx = Math.max(5, Math.min(tx, this.config.width - w - 5));
    ty = Math.max(5, Math.min(ty, this.config.height - h - 5));

    // background
    ctx.fillStyle = '#073f4dff';
    ctx.fillRect(tx, ty, w, h);

    // text
    ctx.fillStyle = '#fff';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(text, tx + w / 2, ty + h / 2);
  }
}
