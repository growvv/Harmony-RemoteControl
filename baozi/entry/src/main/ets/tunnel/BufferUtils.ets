export function arrayBufferToAsciiString(buf: ArrayBuffer): string {
  const u8 = new Uint8Array(buf);
  let s = '';
  for (let i = 0; i < u8.length; i++) {
    s += String.fromCharCode(u8[i]);
  }
  return s;
}

export class LineAccumulator {
  private buffer: string = '';

  push(chunk: string): string[] {
    this.buffer += chunk;
    const lines: string[] = [];
    while (true) {
      const idx = this.buffer.indexOf('\n');
      if (idx === -1) {
        break;
      }
      const line = this.buffer.slice(0, idx).trim();
      this.buffer = this.buffer.slice(idx + 1);
      if (line) {
        lines.push(line);
      }
    }
    return lines;
  }
}

