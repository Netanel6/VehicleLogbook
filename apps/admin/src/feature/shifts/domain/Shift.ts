import type { ServiceEvent, ServicePhotoSource } from './ServiceEvent';

export type Shift = Readonly<{
  id: string;
  driverId: string;
  driverName?: string | undefined;
  plate: string;
  startKm: number;
  endKm: number | null;
  startNote: string;
  endNote: string | null;
  openedAt: Date;
  closedAt: Date | null;
}>;
export function shiftDistanceKm({
  startKm,
  endKm,
  closedAt,
}: Pick<Shift, 'startKm' | 'endKm' | 'closedAt'>): number | null {
  if (
    !closedAt ||
    !Number.isFinite(closedAt.getTime()) ||
    endKm === null ||
    !Number.isSafeInteger(startKm) ||
    !Number.isSafeInteger(endKm) ||
    startKm < 0 ||
    endKm < startKm ||
    endKm > 9_999_999
  )
    return null;
  return endKm - startKm;
}

export interface ShiftAdmin {
  readonly servicePhotos?: ServicePhotoSource | undefined;
  observeSession(next: (signedIn: boolean) => void): () => void;
  signIn(email: string, password: string): Promise<void>;
  signOut(): Promise<void>;
  observeVehicleHistory(
    plate: string,
    next: (
      shifts: readonly Shift[],
      events: readonly ServiceEvent[],
      cached: boolean,
    ) => void,
    failed: () => void,
  ): () => void;
  observeServiceEvents(
    next: (events: readonly ServiceEvent[], cached: boolean) => void,
    failed: () => void,
  ): () => void;
  observeShifts(
    next: (shifts: readonly Shift[], cached: boolean) => void,
    failed: () => void,
  ): () => void;
}
