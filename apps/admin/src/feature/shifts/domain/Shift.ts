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
  observeShifts(
    next: (shifts: readonly Shift[], cached: boolean) => void,
    failed: () => void,
  ): () => void;
}
