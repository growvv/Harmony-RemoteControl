export function arrayBufferToAsciiString(buf: ArrayBuffer): string {
  const view = new DataView(buf);
  let out = '';
  for (let i = 0; i < view.byteLength; i++) {
    out += String.fromCharCode(view.getUint8(i));
  }
  return out;
}

export function asciiStringToArrayBuffer(text: string): ArrayBuffer {
  const out = new ArrayBuffer(text.length);
  const view = new DataView(out);
  for (let i = 0; i < text.length; i++) {
    view.setUint8(i, text.charCodeAt(i) & 0xff);
  }
  return out;
}

export class LineAccumulator {
  private buf: string = '';

  push(chunk: string): string[] {
    this.buf += chunk;
    const lines: string[] = [];
    while (true) {
      const idx = this.buf.indexOf('\n');
      if (idx < 0) {
        break;
      }
      const line = this.buf.slice(0, idx).trim();
      this.buf = this.buf.slice(idx + 1);
      if (line.length > 0) {
        lines.push(line);
      }
    }
    return lines;
  }
}

