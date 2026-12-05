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
  'מועד מקומי (שעון ישראל)',
  'שלב',
  'סוג שירות',
  'מקום השירות',
  'מד אוץ (ק״מ)',
  'מרחק משמרת (ק״מ)',
  'הערה',
];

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

function jerusalemTimestamp(at: Date): string {
  const parts = Object.fromEntries(
    localTime.formatToParts(at).map(({ type, value }) => [type, value]),
  );
  // CSV cannot store widths. The zone suffix keeps automatic spreadsheet
  // imports from rendering the local date as an undersized numeric cell.
  return `${parts.day}/${parts.month}/${parts.year} ${parts.hour}:${parts.minute}:${parts.second} (IL)`;
}

function safeText(value: string): string {
  // A CSV quote protects the record boundary, not the spreadsheet cell parser.
  // Also account for invisible prefixes and full-width locale-specific markers.
  const dangerousStart =
    /^[\p{White_Space}\p{Cc}\p{Cf}]*[=+\-@＝＋－＠\t\r\n]/u;
  return dangerousStart.test(value) ? `'${value}` : value;
}

function line(cells: readonly string[]): string {
  return cells.map((cell) => `"${cell.replaceAll('"', '""')}"`).join(',');
}

export function vehicleHistoryCsv(
  plate: string,
  entries: readonly VehicleHistoryEntry[],
): string {
  if (!/^[0-9]{7,8}$/.test(plate)) {
    throw new Error('Expected a verified, normalized plate.');
  }
  const records = entries.map((entry) => {
    const service = 'place' in entry;
    const validTime = Number.isFinite(entry.at.getTime());
    return line([
      plate,
      validTime ? jerusalemTimestamp(entry.at) : '',
      labels[entry.type],
      service ? kinds[entry.kind] : '',
      service ? safeText(entry.place) : '',
      !service && entry.km !== null ? String(entry.km) : '',
      entry.type === 'shiftClosed' && entry.distanceKm !== undefined
        ? String(entry.distanceKm)
        : '',
      entry.note === null ? '' : safeText(entry.note),
    ]);
  });
  return `\uFEFF${[line(headers), ...records].join('\r\n')}\r\n`;
}
