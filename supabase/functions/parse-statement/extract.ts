// Turns a PDF into text lines with the x position of each piece of text,
// so the app can tell which column (debit or credit) an amount sits in.
import { getDocumentProxy } from "npm:unpdf@1";

export type Piece = { x: number; w: number; t: string };
export type Line = { page: number; y: number; items: Piece[] };

export async function pdfLines(bytes: Uint8Array): Promise<Line[]> {
  const pdf = await getDocumentProxy(bytes);
  const out: Line[] = [];
  for (let p = 1; p <= Math.min(pdf.numPages, 60); p++) {
    const page = await pdf.getPage(p);
    const content = await page.getTextContent();
    const rows: Line[] = [];
    for (const it of content.items as Array<{ str?: string; transform?: number[]; width?: number }>) {
      const t = (it.str ?? "").trim();
      if (!t || !it.transform) continue;
      const x = Math.round(it.transform[4]);
      const y = it.transform[5];
      // Pieces within 3 points vertically belong to the same line.
      let row = rows.find((r) => Math.abs(r.y - y) < 3);
      if (!row) rows.push((row = { page: p, y, items: [] }));
      row.items.push({ x, w: Math.round(it.width ?? 0), t });
    }
    rows.sort((a, b) => b.y - a.y); // top of page first
    for (const r of rows) {
      r.items.sort((a, b) => a.x - b.x);
      r.y = Math.round(r.y);
      out.push(r);
    }
  }
  return out;
}
