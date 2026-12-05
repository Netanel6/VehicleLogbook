import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Timestamp } from 'firebase/firestore';
import { firebaseShiftAdmin } from '@/feature/shifts/data/firebase-admin-client';

type User = { uid: string };
type Row = { id: string; data: () => Record<string, unknown> };
type Snapshot = { docs: Row[]; metadata: { fromCache: boolean } };
type Listener = {
  emit: (snapshot: Snapshot) => void;
  fail: () => void;
  stop: () => void;
};
const mocks = vi.hoisted(() => ({
  currentUser: { uid: 'test-admin' } as User | null,
  listeners: new Map<string, Listener>(),
  authListeners: new Set<(user: User | null) => void>(),
  role: vi.fn(),
  where: vi.fn((field: string, operation: string, plate: string) => ({
    field,
    operation,
    plate,
  })),
  limit: vi.fn(),
  orderBy: vi.fn(),
  onSnapshot: vi.fn(),
}));
vi.mock('firebase/app', () => ({
  getApps: () => [],
  initializeApp: () => ({}),
}));
vi.mock('firebase/auth', () => ({
  getAuth: () => mocks,
  connectAuthEmulator: vi.fn(),
  signInWithEmailAndPassword: vi.fn(),
  signOut: vi.fn(),
  onAuthStateChanged: vi.fn((_, callback: (user: User | null) => void) => {
    mocks.authListeners.add(callback);
    return () => mocks.authListeners.delete(callback);
  }),
}));
vi.mock('firebase/firestore', async (importOriginal) => {
  const actual = await importOriginal<typeof import('firebase/firestore')>();
  return {
    Timestamp: actual.Timestamp,
    getFirestore: () => ({}),
    connectFirestoreEmulator: vi.fn(),
    doc: vi.fn(),
    getDocFromServer: mocks.role,
    collection: (_: unknown, path: string) => path,
    query: (path: string, constraint: unknown) => ({ path, constraint }),
    where: mocks.where,
    limit: mocks.limit,
    orderBy: mocks.orderBy,
    onSnapshot: mocks.onSnapshot,
  };
});

const plate = '01234567';
const admin = () => ({ data: () => ({ role: 'admin' }) });
const cancellations: (() => void)[] = [];
function start(value = plate) {
  const next = vi.fn();
  const failed = vi.fn();
  const cancel = firebaseShiftAdmin().observeVehicleHistory(
    value,
    next,
    failed,
  );
  cancellations.push(cancel);
  return { next, failed, cancel };
}
async function settle() {
  await Promise.resolve();
  await Promise.resolve();
}
function shiftRow(id: string): Row {
  return {
    id,
    data: () => ({
      driverId: 'driver-a',
      plate,
      startKm: 100,
      startNote: '',
      openedAt: Timestamp.fromDate(new Date('2025-01-01T06:00:00Z')),
      status: 'open',
    }),
  };
}
function eventRow(id: string): Row {
  return {
    id,
    data: () => ({
      plate,
      kind: 'garage',
      place: 'Test garage',
      note: '',
      stage: 'arrived',
      arrivedAt: Timestamp.fromDate(new Date('2025-01-01T07:00:00Z')),
    }),
  };
}
function emit(path: string, docs: Row[] = [], fromCache = false) {
  mocks.listeners.get(path)?.emit({ docs, metadata: { fromCache } });
}

describe('vehicle history Firestore adapter', () => {
  beforeEach(() => {
    vi.stubEnv('NEXT_PUBLIC_VEHICLE_FIREBASE_MODE', 'emulator');
    vi.clearAllMocks();
    mocks.currentUser = { uid: 'test-admin' };
    mocks.role.mockResolvedValue(admin());
    mocks.onSnapshot.mockImplementation(
      (
        { path }: { path: string },
        _opts: unknown,
        callback: Listener['emit'],
        failed: Listener['fail'],
      ) => {
        const stop = vi.fn();
        mocks.listeners.set(path, { emit: callback, fail: failed, stop });
        return stop;
      },
    );
  });
  afterEach(() => {
    for (const cancel of cancellations.splice(0)) cancel();
    mocks.listeners.clear();
    mocks.authListeners.clear();
    vi.unstubAllEnvs();
  });

  it('checks the admin on the server and scopes both collections to one exact plate with no limit', async () => {
    const { next, failed } = start();
    expect(mocks.role).toHaveBeenCalledOnce();
    expect(mocks.onSnapshot).not.toHaveBeenCalled();
    await settle();
    expect(mocks.where.mock.calls).toEqual([
      ['plate', '==', plate],
      ['plate', '==', plate],
    ]);
    expect(mocks.onSnapshot.mock.calls.map(([query]) => query.path)).toEqual([
      'shifts',
      'serviceEvents',
    ]);
    expect(mocks.onSnapshot.mock.calls.map(([, opts]) => opts)).toEqual([
      { includeMetadataChanges: true },
      { includeMetadataChanges: true },
    ]);
    expect(mocks.limit).not.toHaveBeenCalled();
    expect(mocks.orderBy).not.toHaveBeenCalled();
    emit(
      'shifts',
      Array.from({ length: 120 }, (_, n) => shiftRow(String(n))),
    );
    expect(next).not.toHaveBeenCalled();
    emit('serviceEvents', [eventRow('service')], true);
    expect(next.mock.calls[0]?.[0]).toHaveLength(120);
    expect(next.mock.calls[0]?.[1]).toMatchObject([{ id: 'service', plate }]);
    expect(next.mock.calls[0]?.[2]).toBe(true);
    emit('serviceEvents', [eventRow('service')]);
    expect(next.mock.calls[1]?.[2]).toBe(false);
    expect(failed).not.toHaveBeenCalled();
  });

  it.each(['123456', '123456789', '١٢٣٤٥٦٧', '123 4567', '01234567\n'])(
    'rejects a nonexact plate without Firestore reads: %s',
    (value) => {
      const { failed } = start(value);
      expect(failed).toHaveBeenCalledOnce();
      expect(mocks.role).not.toHaveBeenCalled();
    },
  );

  it('does not subscribe when the current user is not a server-confirmed administrator', async () => {
    mocks.role.mockResolvedValueOnce({ data: () => ({ role: 'driver' }) });
    const { failed } = start();
    await settle();
    expect(failed).toHaveBeenCalledOnce();
    expect(mocks.onSnapshot).not.toHaveBeenCalled();
  });

  it('cancels an in-flight role read and drops late snapshots from stopped scopes', async () => {
    let grant: (role: ReturnType<typeof admin>) => void = () => {};
    mocks.role.mockReturnValueOnce(
      new Promise((resolve) => {
        grant = resolve;
      }),
    );
    const pending = start();
    pending.cancel();
    grant(admin());
    await settle();
    expect(mocks.onSnapshot).not.toHaveBeenCalled();
    const active = start();
    await settle();
    active.cancel();
    emit('shifts');
    emit('serviceEvents');
    expect(active.next).not.toHaveBeenCalled();
    expect(mocks.listeners.get('shifts')?.stop).toHaveBeenCalledOnce();
    expect(mocks.listeners.get('serviceEvents')?.stop).toHaveBeenCalledOnce();
  });

  it('drops the previous scope on account replacement even for the same uid', async () => {
    const previous = start();
    await settle();
    emit('serviceEvents', [eventRow('old')]);
    expect(previous.next).not.toHaveBeenCalled();
    mocks.currentUser = { uid: 'test-admin' };
    for (const callback of [...mocks.authListeners])
      callback(mocks.currentUser);
    emit('shifts', [shiftRow('late')]);
    expect(previous.next).not.toHaveBeenCalled();
    expect(previous.failed).not.toHaveBeenCalled();
    expect(mocks.listeners.get('shifts')?.stop).toHaveBeenCalledOnce();
    expect(mocks.listeners.get('serviceEvents')?.stop).toHaveBeenCalledOnce();
  });

  it('clears both subscriptions and does not deliver partial data on query or decode errors', async () => {
    const { next, failed } = start();
    await settle();
    emit('shifts', [shiftRow('shift')]);
    emit('serviceEvents', [{ id: 'invalid', data: () => ({ plate }) }]);
    mocks.listeners.get('serviceEvents')?.fail();
    expect(next).not.toHaveBeenCalled();
    expect(failed).toHaveBeenCalledOnce();
    expect(mocks.listeners.get('shifts')?.stop).toHaveBeenCalledOnce();
    expect(mocks.listeners.get('serviceEvents')?.stop).toHaveBeenCalledOnce();
  });
});
