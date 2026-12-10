import type { ServiceEvent, ServiceKind } from './ServiceEvent';
import { shiftDistanceKm, type Shift } from './Shift';

export function normalizeHistoryPlate(input: string): string | null {
  const normalized = input.replace(/[\s-]/g, '');
  return /^[0-9]{7,8}$/.test(normalized) ? normalized : null;
}

type EntryBase = { key: string; at: Date; note: string | null };
export type VehicleHistoryEntry =
  | (EntryBase & { type: 'shiftOpened'; km: number | null })
  | (EntryBase & {
      type: 'shiftClosed';
      km: number | null;
      distanceKm?: number;
    })
  | (EntryBase & {
      type: 'arrived' | 'handedOver' | 'pickedUp' | 'departed';
      kind: ServiceKind;
      place: string;
      km?: number;
    });

export function vehicleHistory(
  plate: string,
  shifts: readonly Shift[],
  events: readonly ServiceEvent[],
): VehicleHistoryEntry[] {
  const entries: VehicleHistoryEntry[] = [];
  for (const shift of shifts) {
    if (shift.plate !== plate) continue;
    entries.push({
      key: `shift:${shift.id}:open`,
      type: 'shiftOpened',
      at: shift.openedAt,
      km: shift.startKm,
      note: shift.startNote,
    });
    if (shift.closedAt) {
      const distanceKm = shiftDistanceKm(shift);
      entries.push({
        key: `shift:${shift.id}:close`,
        type: 'shiftClosed',
        at: shift.closedAt,
        km: shift.endKm,
        note: shift.endNote,
        ...(distanceKm === null ? {} : { distanceKm }),
      });
    }
  }
  for (const event of events) {
    if (event.plate !== plate) continue;
    const stages = [
      ['arrived', event.arrivedAt],
      ['handedOver', event.handedOverAt],
      ['pickedUp', event.pickedUpAt],
      ['departed', event.departedAt],
    ] as const;
    for (const [stage, at] of stages) {
      if (!at) continue;
      const km =
        stage === 'arrived'
          ? event.arrivalKm
          : stage === 'departed'
            ? event.departureKm
            : undefined;
      entries.push({
        key: `service:${event.id}:${stage}`,
        type: stage,
        at,
        kind: event.kind,
        place: event.place,
        ...(km === undefined ? {} : { km }),
        note: stage === 'arrived' ? event.note : null,
      });
    }
  }
  return entries.sort(
    (a, b) => b.at.getTime() - a.at.getTime() || a.key.localeCompare(b.key),
  );
}
