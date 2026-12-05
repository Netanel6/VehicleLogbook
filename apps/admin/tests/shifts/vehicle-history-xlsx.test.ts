import { describe, expect, it } from 'vitest';
import { strFromU8, unzipSync } from 'fflate';
import writeExcelFile from 'write-excel-file/node';
import type { VehicleHistoryEntry } from '@/feature/shifts/domain/VehicleHistory';
import {
  vehicleHistoryXlsxOptions,
  vehicleHistoryXlsxRows,
  vehicleHistoryXlsxSheetOptions,
} from '@/feature/shifts/domain/VehicleHistoryXlsx';

const winter = new Date('2026-12-05T09:10:11.234Z');
const summer = new Date('2026-06-05T09:10:11.000Z');
const plate = '01234567';
const fixture: VehicleHistoryEntry[] = [
  {
    key: 'close',
    type: 'shiftClosed',
    at: winter,
    km: 510,
    distanceKm: 42,
    note: null,
  },
  {
    key: 'service',
    type: 'arrived',
    at: summer,
    kind: 'garage',
    place: '=1+1',
    note: '\t@SUM(1,2)\nעברית "&" <טקסט>',
  },
  { key: 'open', type: 'shiftOpened', at: winter, km: 0, note: '' },
];

function worksheet(bytes: Uint8Array) {
  const parts = unzipSync(bytes);
  function xml(path: string) {
    const part = parts[path];
    if (!part) throw Error(`Missing workbook part: ${path}`);
    return new DOMParser().parseFromString(strFromU8(part), 'application/xml');
  }
  return {
    sheet: xml('xl/worksheets/sheet1.xml'),
    styles: xml('xl/styles.xml'),
    workbook: xml('xl/workbook.xml'),
    ...(parts['xl/sharedStrings.xml']
      ? { shared: xml('xl/sharedStrings.xml') }
      : {}),
  };
}

describe('vehicle history XLSX', () => {
  it('writes an actual styled RTL workbook with frozen headers, wide dates and plain text', async () => {
    const bytes = await writeExcelFile(
      vehicleHistoryXlsxRows(plate, fixture),
      vehicleHistoryXlsxSheetOptions,
      vehicleHistoryXlsxOptions,
    ).toBuffer();
    const { sheet, styles, workbook, shared } = worksheet(bytes);
    const cell = (ref: string) => sheet.querySelector(`c[r="${ref}"]`);
    const content = (ref: string) => {
      const element = cell(ref);
      if (element?.getAttribute('t') === 's') {
        const index = Number(element.querySelector('v')?.textContent);
        return shared?.querySelectorAll('si')[index]?.textContent;
      }
      return element?.querySelector('is, v')?.textContent;
    };
    expect(workbook.querySelector('sheet')?.getAttribute('name')).toBe(
      'היסטוריית רכב',
    );
    expect(sheet.querySelector('sheetView')?.getAttribute('rightToLeft')).toBe(
      '1',
    );
    expect(sheet.querySelector('pane')?.getAttribute('ySplit')).toBe('4');
    expect(sheet.querySelector('mergeCell[ref="A1:H1"]')).not.toBeNull();
    expect(sheet.querySelector('mergeCell[ref="A3:H3"]')).not.toBeNull();
    expect(content('A1')).toBe('דוח היסטוריית רכב');
    expect(content('A3')).toContain('Asia/Jerusalem');
    expect(
      Number(sheet.querySelector('col[min="2"]')?.getAttribute('width')),
    ).toBeGreaterThanOrEqual(24);
    expect(sheet.querySelectorAll('col')).toHaveLength(8);
    expect(content('B4')).toBe('מועד בישראל');
    expect(content('C4')).toBe('שלב');
    expect(shared?.documentElement.textContent).not.toContain('UTC');
    expect(
      styles.querySelector('numFmt[formatCode="dd/mm/yyyy hh:mm:ss"]'),
    ).not.toBeNull();
    expect(cell('A5')?.getAttribute('t')).toMatch(/^(s|inlineStr)$/);
    expect(content('A5')).toBe(plate);
    expect(content('C5')).toBe('סגירת משמרת');
    expect(content('C7')).toBe('פתיחת משמרת');
    expect(Number(content('F7'))).toBe(0);
    expect(content('E6')).toBe('=1+1');
    expect(content('G4')).toBe('מרחק משמרת (ק״מ)');
    expect(content('G5')).toBe('42');
    expect([null, 'n']).toContain(cell('G5')?.getAttribute('t'));
    expect(content('G6') ?? '').toBe('');
    expect(content('G7') ?? '').toBe('');
    expect(content('H6')).toBe(fixture[1]?.note);
    expect(sheet.querySelector('f')).toBeNull();
    const serial = (wallTime: string) =>
      Date.parse(wallTime + 'Z') / 86_400_000 + 25_569;
    expect(Number(content('B5'))).toBeCloseTo(
      serial('2026-12-05T11:10:11.234'),
      8,
    );
    expect(Number(content('B6'))).toBeCloseTo(
      serial('2026-06-05T12:10:11.000'),
      8,
    );
    expect(cell('A5')?.getAttribute('s')).not.toBe(
      cell('A6')?.getAttribute('s'),
    );
  });

  it('uses the historical winter transition offset for each instant', () => {
    const rows = vehicleHistoryXlsxRows(plate, [
      {
        key: 'before',
        type: 'shiftOpened',
        at: new Date('2026-10-24T22:59:59Z'),
        km: 1,
        note: null,
      },
      {
        key: 'after',
        type: 'shiftClosed',
        at: new Date('2026-10-24T23:00:00Z'),
        km: 2,
        note: null,
      },
    ]);
    expect(rows[4]?.[1]).toMatchObject({
      value: new Date('2026-10-25T01:59:59Z'),
      type: Date,
    });
    expect(rows[5]?.[1]).toMatchObject({
      value: new Date('2026-10-25T01:00:00Z'),
      type: Date,
    });
  });

  it('includes title and headers for an empty fixture and rejects an invalid plate', () => {
    const rows = vehicleHistoryXlsxRows(plate, []);
    expect(rows).toHaveLength(4);
    expect(rows[1]?.[0]).toMatchObject({
      value: expect.stringContaining('0 רשומות'),
    });
    expect(() => vehicleHistoryXlsxRows('=1+1', [])).toThrow();
  });
});
