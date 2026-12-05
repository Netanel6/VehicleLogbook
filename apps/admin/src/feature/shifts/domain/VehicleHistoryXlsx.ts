import type { CellObject, SheetData } from 'write-excel-file/browser';
import type { ServiceKind } from './ServiceEvent';
import type { VehicleHistoryEntry } from './VehicleHistory';

const labels: Record<VehicleHistoryEntry['type'], string> = {
  shiftOpened: 'פתיחת משמרת',
  shiftClosed: 'סגירת משמרת',
  arrived: 'הגעה למקום השירות',
  handedOver: 'מסירת הרכב',
  pickedUp: 'קבלת הרכב',
  departed: 'יציאה ממקום השירות',
};
const kinds: Record<ServiceKind, string> = {
  garage: 'מוסך',
  wash: 'שטיפה',
  tires: 'פנצ׳ריה',
  fuelDevice: 'דלקן',
  other: 'שירות אחר',
};
const headers = [
  'לוחית רישוי',
  'מועד בישראל',
  'שלב',
  'סוג שירות',
  'מקום השירות',
  'מד אוץ (ק״מ)',
  'מרחק משמרת (ק״מ)',
  'הערה',
];
const widths = [16, 26, 27, 17, 36, 17, 24, 60];
const dateFormat = 'dd/mm/yyyy hh:mm:ss';
const localTime = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Jerusalem',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23',
});

function israelWallTime(at: Date): Date {
  const parts = Object.fromEntries(
    localTime.formatToParts(at).map(({ type, value }) => [type, value]),
  );
  // XLSX date serials have no timezone; set the serial to Israel wall time.
  return new Date(
    Date.UTC(
      Number(parts.year),
      Number(parts.month) - 1,
      Number(parts.day),
      Number(parts.hour),
      Number(parts.minute),
      Number(parts.second),
      at.getUTCMilliseconds(),
    ),
  );
}

function wrappedLines(value: string | null, width: number): number {
  return (value ?? '')
    .split(/\r\n|\r|\n/u)
    .reduce(
      (lines, part) => lines + Math.max(1, Math.ceil(part.length / width)),
      0,
    );
}

export const vehicleHistoryXlsxSheetOptions = {
  sheet: 'היסטוריית רכב',
  columns: widths.map((width) => ({ width })),
  dateFormat,
  stickyRowsCount: 4,
  rightToLeft: true,
  showGridLines: false,
};
export const vehicleHistoryXlsxOptions = { fontFamily: 'Arial', fontSize: 10 };

export function vehicleHistoryXlsxRows(
  plate: string,
  entries: readonly VehicleHistoryEntry[],
): SheetData {
  if (!/^[0-9]{7,8}$/.test(plate))
    throw new Error('Expected a verified, normalized plate.');

  function heading(
    value: string,
    backgroundColor: string,
    fontSize: number,
    height: number,
  ): SheetData[number] {
    return [
      {
        value,
        type: String,
        columnSpan: headers.length,
        backgroundColor,
        textColor: '#ffffff',
        fontWeight: 'bold',
        fontSize,
        height,
        align: 'right',
        alignVertical: 'center',
        indent: 1,
      },
      ...headers.slice(1).map(() => null),
    ];
  }

  const rows: SheetData = [
    heading('דוח היסטוריית רכב', '#18354c', 19, 38),
    heading(
      `לוחית רישוי: ${plate}  |  ${entries.length} רשומות  |  מהחדש לישן`,
      '#22506a',
      11,
      25,
    ),
    heading(
      'שעון ישראל · Asia/Jerusalem · שעון קיץ או חורף לפי מועד האירוע',
      '#315f75',
      10,
      22,
    ),
    headers.map((value): CellObject => ({
      value,
      type: String,
      fontWeight: 'bold',
      height: 25,
      backgroundColor: '#246b6c',
      textColor: '#ffffff',
      align: 'center',
      alignVertical: 'center',
    })),
  ];

  for (const [index, entry] of entries.entries()) {
    const service = 'place' in entry;
    const validTime = Number.isFinite(entry.at.getTime());
    const place = service ? entry.place : null;
    const lines = Math.max(
      wrappedLines(place, 30),
      wrappedLines(entry.note, 52),
    );
    const height = Math.min(240, Math.max(24, lines * 14 + 8));
    const values = [
      plate,
      validTime ? israelWallTime(entry.at) : '',
      labels[entry.type],
      service ? kinds[entry.kind] : '',
      place ?? '',
      service ? '' : (entry.km ?? ''),
      entry.type === 'shiftClosed' ? (entry.distanceKm ?? '') : '',
      entry.note ?? '',
    ];
    rows.push(
      values.map((value, column): CellObject => ({
        value,
        // Do not infer formulas or number-coerce registration plates.
        type:
          typeof value === 'string'
            ? String
            : typeof value === 'number'
              ? Number
              : Date,
        ...(value instanceof Date
          ? { format: dateFormat }
          : typeof value === 'number'
            ? { format: '#,##0' }
            : [0, 4, 7].includes(column)
              ? { format: '@' }
              : {}),
        ...(column === 2 ? { fontWeight: 'bold' as const } : {}),
        textColor: column === 2 ? (service ? '#176b68' : '#215b88') : '#172a3a',
        backgroundColor: index % 2 ? '#eff6fa' : '#ffffff',
        align: [0, 1, 5, 6].includes(column) ? 'center' : 'right',
        alignVertical: 'center',
        wrap: column === 4 || column === 7,
        bottomBorderStyle: 'thin',
        bottomBorderColor: '#dce8ef',
        height,
      })),
    );
  }
  return rows;
}

export async function vehicleHistoryXlsx(
  plate: string,
  entries: readonly VehicleHistoryEntry[],
): Promise<ArrayBuffer> {
  const rows = vehicleHistoryXlsxRows(plate, entries);
  // Defer the workbook writer and its worker until the user clicks Excel.
  const { default: writeExcelFile } = await import('write-excel-file/browser');
  const blob = await writeExcelFile(
    rows,
    vehicleHistoryXlsxSheetOptions,
    vehicleHistoryXlsxOptions,
  ).toBlob();
  return blob.arrayBuffer();
}
