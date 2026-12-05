import type { ServiceEvent } from './ServiceEvent';

export type Shift = Readonly<{
  id: string;
  driverId: string;
  plate: string;
  startKm: number;
  endKm: number | null;
  startNote: string;
  endNote: string | null;
  openedAt: Date;
  closedAt: Date | null;
}>;
export interface ShiftAdmin {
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
