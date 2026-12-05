import { initializeApp, getApps } from 'firebase/app';
import {
  connectAuthEmulator,
  getAuth,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signOut,
} from 'firebase/auth';
import {
  Timestamp,
  collection,
  connectFirestoreEmulator,
  doc,
  getDocFromServer,
  getFirestore,
  limit,
  onSnapshot,
  orderBy,
  query,
  where,
} from 'firebase/firestore';
import type { Shift, ShiftAdmin } from '../domain/Shift';
import type { ServiceEvent } from '../domain/ServiceEvent';
import { decodeServiceEvent } from './service-event-decoder';

export function decodeShift(id: string, value: Record<string, unknown>): Shift {
  const {
    driverId,
    plate,
    startKm,
    startNote,
    openedAt,
    status,
    endKm,
    endNote,
    closedAt,
  } = value;
  if (
    typeof driverId !== 'string' ||
    typeof plate !== 'string' ||
    !/^[0-9]{7,8}$/.test(plate) ||
    typeof startKm !== 'number' ||
    !Number.isInteger(startKm) ||
    startKm < 0 ||
    startKm > 9_999_999 ||
    typeof startNote !== 'string' ||
    startNote.length > 500 ||
    !(openedAt instanceof Timestamp) ||
    (status !== 'open' && status !== 'closed')
  )
    throw new Error('Invalid shift.');
  const base = {
    id,
    driverId,
    plate,
    startKm,
    startNote,
    openedAt: openedAt.toDate(),
  };
  if (status === 'open')
    return { ...base, endKm: null, endNote: null, closedAt: null };
  if (
    typeof endKm !== 'number' ||
    !Number.isInteger(endKm) ||
    endKm < startKm ||
    endKm > 9_999_999 ||
    typeof endNote !== 'string' ||
    endNote.length > 500 ||
    !(closedAt instanceof Timestamp)
  )
    throw new Error('Invalid closed shift.');
  return { ...base, endKm, endNote, closedAt: closedAt.toDate() };
}

let instance: ShiftAdmin | undefined;
export function firebaseShiftAdmin(): ShiftAdmin {
  if (instance) return instance;
  const mode = process.env.NEXT_PUBLIC_VEHICLE_FIREBASE_MODE;
  const emulator = mode === 'emulator';
  const apiKey = process.env.NEXT_PUBLIC_VEHICLE_FIREBASE_API_KEY;
  const projectId = process.env.NEXT_PUBLIC_VEHICLE_FIREBASE_PROJECT_ID;
  const appId = process.env.NEXT_PUBLIC_VEHICLE_FIREBASE_APP_ID;
  if (
    !emulator &&
    (mode !== 'live' ||
      !apiKey ||
      projectId !== 'vehiclelogbook-netanel-dev' ||
      !appId)
  ) {
    throw new Error('VehicleLogbook Firebase is not configured.');
  }
  const appName = 'vehicle-logbook-admin';
  const app =
    getApps().find((candidate) => candidate.name === appName) ??
    initializeApp(
      emulator
        ? {
            apiKey: 'vehicle-logbook-emulator',
            projectId: 'demo-vehiclelogbook',
          }
        : {
            apiKey: apiKey ?? '',
            projectId: projectId ?? '',
            appId: appId ?? '',
            authDomain: `${projectId}.firebaseapp.com`,
          },
      appName,
    );
  const auth = getAuth(app);
  const db = getFirestore(app);
  if (emulator) {
    connectAuthEmulator(auth, 'http://127.0.0.1:9099');
    connectFirestoreEmulator(db, '127.0.0.1', 8080);
  }
  function observeLatest<T>(
    path: 'shifts' | 'serviceEvents',
    sortBy: 'openedAt' | 'arrivedAt',
    decode: (id: string, value: Record<string, unknown>) => T,
    next: (rows: readonly T[], cached: boolean) => void,
    failed: () => void,
  ): () => void {
    let active = true;
    let unsubscribe: (() => void) | undefined;
    const user = auth.currentUser;
    if (!user) {
      failed();
      return () => {};
    }
    void getDocFromServer(doc(db, 'members', user.uid))
      .then((member) => {
        if (!active || auth.currentUser?.uid !== user.uid) return;
        if (member.data()?.role !== 'admin') {
          failed();
          return;
        }
        unsubscribe = onSnapshot(
          query(collection(db, path), orderBy(sortBy, 'desc'), limit(100)),
          { includeMetadataChanges: true },
          (snapshot) => {
            if (!active || auth.currentUser?.uid !== user.uid) return;
            try {
              next(
                snapshot.docs.map((item) => decode(item.id, item.data())),
                snapshot.metadata.fromCache,
              );
            } catch {
              failed();
            }
          },
          () => {
            if (active) failed();
          },
        );
      })
      .catch(() => {
        if (active) failed();
      });
    return () => {
      active = false;
      unsubscribe?.();
    };
  }
  function observeVehicleHistory(
    plate: string,
    next: (
      shifts: readonly Shift[],
      events: readonly ServiceEvent[],
      cached: boolean,
    ) => void,
    failed: () => void,
  ): () => void {
    const user = auth.currentUser;
    if (!/^[0-9]{7,8}$/.test(plate) || !user) {
      failed();
      return () => {};
    }

    let active = true;
    const unsubscribe: (() => void)[] = [];
    let shifts: { rows: readonly Shift[]; cached: boolean } | undefined;
    let events: { rows: readonly ServiceEvent[]; cached: boolean } | undefined;
    const isCurrent = () => active && auth.currentUser === user;
    const stop = () => {
      active = false;
      for (const teardown of unsubscribe.splice(0)) teardown();
    };
    const fail = () => {
      if (!isCurrent()) return;
      stop();
      failed();
    };
    const emit = () => {
      if (isCurrent() && shifts && events) {
        next(shifts.rows, events.rows, shifts.cached || events.cached);
      }
    };

    // Discard the entire query scope when sign-out or account replacement occurs.
    unsubscribe.push(
      onAuthStateChanged(auth, (current) => {
        if (current !== user) stop();
      }),
    );
    void getDocFromServer(doc(db, 'members', user.uid))
      .then((member) => {
        if (!isCurrent()) return;
        if (member.data()?.role !== 'admin') {
          fail();
          return;
        }
        unsubscribe.push(
          onSnapshot(
            query(collection(db, 'shifts'), where('plate', '==', plate)),
            { includeMetadataChanges: true },
            (snapshot) => {
              if (!isCurrent()) return;
              try {
                shifts = {
                  rows: snapshot.docs.map((item) =>
                    decodeShift(item.id, item.data()),
                  ),
                  cached: snapshot.metadata.fromCache,
                };
              } catch {
                fail();
                return;
              }
              emit();
            },
            fail,
          ),
        );
        unsubscribe.push(
          onSnapshot(
            query(collection(db, 'serviceEvents'), where('plate', '==', plate)),
            { includeMetadataChanges: true },
            (snapshot) => {
              if (!isCurrent()) return;
              try {
                events = {
                  rows: snapshot.docs.map((item) =>
                    decodeServiceEvent(item.id, item.data()),
                  ),
                  cached: snapshot.metadata.fromCache,
                };
              } catch {
                fail();
                return;
              }
              emit();
            },
            fail,
          ),
        );
      })
      .catch(fail);
    return stop;
  }
  instance = {
    observeSession(next) {
      return onAuthStateChanged(auth, (user) => next(Boolean(user)));
    },
    async signIn(email, password) {
      await signInWithEmailAndPassword(auth, email, password);
    },
    async signOut() {
      await signOut(auth);
    },
    observeVehicleHistory,
    observeShifts(next, failed) {
      return observeLatest('shifts', 'openedAt', decodeShift, next, failed);
    },
    observeServiceEvents(next, failed) {
      return observeLatest(
        'serviceEvents',
        'arrivedAt',
        decodeServiceEvent,
        next,
        failed,
      );
    },
  };
  return instance;
}
