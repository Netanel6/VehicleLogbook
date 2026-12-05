'use client';
import { useEffect, useRef, useState } from 'react';
import { firebaseShiftAdmin } from '@/feature/shifts/data/firebase-admin-client';
import type { ShiftAdmin } from '@/feature/shifts/domain/Shift';
import styles from '@/feature/shifts/presentation/Operations.module.css';
import {
  ServiceEventsPanel,
  type ServiceEventsState,
} from '@/feature/shifts/presentation/ServiceEventsPanel';
import {
  ShiftAdminScreen,
  type ShiftAdminState,
} from '@/feature/shifts/presentation/ShiftAdminScreen';

export function ShiftAdminRoute() {
  const [state, setState] = useState<ShiftAdminState>({ mode: 'connecting' });
  const [serviceEvents, setServiceEvents] = useState<ServiceEventsState>({
    mode: 'loading',
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const repository = useRef<ShiftAdmin | null>(null);
  const actionScope = useRef({ sequence: 0, busy: false });
  useEffect(() => {
    let live = true;
    const scope = actionScope.current;
    let stopShifts: (() => void) | undefined;
    let stopServices: (() => void) | undefined;
    let generation = 0;
    const start = () => {
      if (!live) return;
      try {
        const service = firebaseShiftAdmin();
        repository.current = service;
        stopSession = service.observeSession((signedIn) => {
          if (!live) return;
          const activeGeneration = ++generation;
          const active = () => live && activeGeneration === generation;
          stopShifts?.();
          stopServices?.();
          setServiceEvents({ mode: 'loading' });
          setState({ mode: signedIn ? 'loading' : 'signedOut' });
          if (signedIn)
            stopShifts = service.observeShifts(
              (shifts, cached) => {
                if (active()) setState({ mode: 'ready', shifts, cached });
              },
              () => {
                if (active()) setState({ mode: 'denied' });
              },
            );
          if (signedIn)
            stopServices = service.observeServiceEvents(
              (events, cached) => {
                if (active())
                  setServiceEvents({ mode: 'ready', events, cached });
              },
              () => {
                if (active()) setServiceEvents({ mode: 'unavailable' });
              },
            );
        });
      } catch {
        setState({ mode: 'unconfigured' });
      }
    };
    let stopSession: (() => void) | undefined;
    queueMicrotask(start);
    return () => {
      live = false;
      scope.sequence++;
      scope.busy = false;
      repository.current = null;
      stopShifts?.();
      stopServices?.();
      stopSession?.();
    };
  }, []);
  async function perform(action: (service: ShiftAdmin) => Promise<void>) {
    const service = repository.current;
    const scope = actionScope.current;
    if (!service || scope.busy) return;
    scope.busy = true;
    const sequence = ++scope.sequence;
    setBusy(true);
    setError(null);
    try {
      await action(service);
    } catch {
      if (sequence === scope.sequence)
        setError('הפעולה נכשלה. בדוק את פרטי הכניסה ואת החיבור.');
    } finally {
      if (sequence === scope.sequence) {
        scope.busy = false;
        setBusy(false);
      }
    }
  }
  return (
    <div lang="he" dir="rtl" className={styles.dashboard}>
      <ShiftAdminScreen
        state={state}
        busy={busy}
        error={error}
        onSignIn={(email, password) =>
          void perform((service) => service.signIn(email, password))
        }
        onSignOut={() => void perform((service) => service.signOut())}
      />
      {state.mode === 'ready' && <ServiceEventsPanel state={serviceEvents} />}
    </div>
  );
}
