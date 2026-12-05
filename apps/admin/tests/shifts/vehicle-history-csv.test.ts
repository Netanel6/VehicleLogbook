import { describe, expect, it } from 'vitest';
import type { VehicleHistoryEntry } from '@/feature/shifts/domain/VehicleHistory';
import { vehicleHistoryCsv } from '@/feature/shifts/domain/VehicleHistoryCsv';

const plate = '01234567';
const winter = new Date('2026-12-05T09:10:11.234Z');
const summer = new Date('2026-06-05T09:10:11.000Z');
const header =
  '"לוחית רישוי","מועד מקומי (שעון ישראל)","שלב","סוג שירות","מקום השירות","מד אוץ (ק״מ)","מרחק משמרת (ק״מ)","הערה"';

describe('vehicle history CSV', () => {
  it('uses a UTF-8 BOM, Hebrew headers, CRLF, and raw plate digits with no formula', () => {
    const result = vehicleHistoryCsv(plate, [
      { key: 'a', type: 'shiftOpened', at: winter, km: 0, note: 'הערת פתיחה' },
    ]);
    expect(result).toBe(
      '\uFEFF' +
        header +
        '\r\n' +
        '"01234567","05/12/2026 11:10:11 (IL)","פתיחת משמרת","","","0","","הערת פתיחה"\r\n',
    );
    const bytes = new TextEncoder().encode(result);
    expect(Array.from(bytes.slice(0, 3))).toEqual([0xef, 0xbb, 0xbf]);
    expect(new TextDecoder().decode(bytes)).toContain('הערת פתיחה');
    expect(result).not.toContain('="01234567"');
    expect(result).not.toContain('UTC');
  });

  it('exports the displayed order, both shift milestones, optional fields, and correct DST', () => {
    const entries: VehicleHistoryEntry[] = [
      {
        key: 'first',
        type: 'shiftClosed',
        at: summer,
        km: 542,
        distanceKm: 42,
        note: null,
      },
      {
        key: 'second',
        type: 'shiftOpened',
        at: winter,
        km: 500,
        note: 'בדיקה',
      },
      {
        key: 'third',
        type: 'pickedUp',
        at: winter,
        kind: 'tires',
        place: 'מרכז א',
        note: null,
      },
    ];
    expect(
      vehicleHistoryCsv(plate, entries).slice(1).trimEnd().split('\r\n'),
    ).toEqual([
      header,
      '"01234567","05/06/2026 12:10:11 (IL)","סגירת משמרת","","","542","42",""',
      '"01234567","05/12/2026 11:10:11 (IL)","פתיחת משמרת","","","500","","בדיקה"',
      '"01234567","05/12/2026 11:10:11 (IL)","קבלת הרכב","פנצ׳ריה","מרכז א","","",""',
    ]);
  });

  it('keeps commas, embedded quotes, and newlines inside a single field', () => {
    const note = 'ראשון, "שני"\r\nשלישי\n",=1+1,"';
    const result = vehicleHistoryCsv(plate, [
      {
        key: 'test',
        type: 'arrived',
        at: winter,
        kind: 'garage',
        place: 'מוסך, מרכז "א"',
        note,
      },
    ]);
    expect(result).toContain(
      '"הגעה למקום השירות","מוסך","מוסך, מרכז ""א""","","","ראשון, ""שני""\r\nשלישי\n"",=1+1,"""\r\n',
    );
  });

  it.each([
    '=1+1',
    ' +2',
    '\t-2',
    '\u200e@SUM(1,2)',
    '\u000b\u00a0=1',
    '＝1',
    '\r\nplain',
  ])(
    'neutralizes formula and control prefixes in both free-text columns: %j',
    (unsafe) => {
      const result = vehicleHistoryCsv(plate, [
        {
          key: 'danger',
          type: 'departed',
          at: winter,
          kind: 'other',
          place: unsafe,
          note: unsafe,
        },
      ]);
      expect(result).toContain(
        `"יציאה ממקום השירות","שירות אחר","'${unsafe}","","","'${unsafe}"\r\n`,
      );
    },
  );

  it('returns a header-only CSV for empty history and rejects an unsafe plate', () => {
    expect(vehicleHistoryCsv(plate, [])).toBe(`\uFEFF${header}\r\n`);
    expect(() => vehicleHistoryCsv('=1+1', [])).toThrow();
  });
});
