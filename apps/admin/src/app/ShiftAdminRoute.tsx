'use client';
import { useEffect, useRef, useState } from 'react';
import { firebaseShiftAdmin } from '@/feature/shifts/data/firebase-admin-client';
import type { ShiftAdmin } from '@/feature/shifts/domain/Shift';
import { vehicleHistory } from '@/feature/shifts/domain/VehicleHistory';
import { vehicleHistoryCsv } from '@/feature/shifts/domain/VehicleHistoryCsv';
import {
  VehicleHistoryPanel,
  type VehicleHistoryState,
} from '@/feature/shifts/presentation/VehicleHistoryPanel';
import styles from '@/feature/shifts/presentation/Operations.module.css';
import { OperationsViews } from '@/feature/shifts/presentation/OperationsViews';
import {
  ServiceEventsPanel,
  type ServiceEventsState,
} from '@/feature/shifts/presentation/ServiceEventsPanel';
import {
  ShiftAdminScreen,
  ShiftList,
  type ShiftAdminState,
} from '@/feature/shifts/presentation/ShiftAdminScreen';

export function ShiftAdminRoute() {
  const [state, setState] = useState<ShiftAdminState>({ mode: 'connecting' });
  const [serviceEvents, setServiceEvents] = useState<ServiceEventsState>({
    mode: 'loading',
  });
  const [history, setHistory] = useState<VehicleHistoryState>({ mode: 'idle' });
  const historyScope = useRef<{ generation: number; unsubscribe?: () => void }>(
    { generation: 0 },
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const repository = useRef<ShiftAdmin | null>(null);
  const actionScope = useRef({ sequence: 0, busy: false });
  useEffect(() => {
    let live = true;
    const scope = actionScope.current;
    const currentHistory = historyScope.current;
    function stopHistory() {
      currentHistory.generation++;
      currentHistory.unsubscribe?.();
      delete currentHistory.unsubscribe;
    }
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
          stopHistory();
          setHistory({ mode: 'idle' });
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
      stopHistory();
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
  function clearHistory() {
    const scope = historyScope.current;
    scope.generation++;
    scope.unsubscribe?.();
    delete scope.unsubscribe;
    setHistory({ mode: 'idle' });
  }
  function searchHistory(plate: string) {
    const service = repository.current;
    if (!service || state.mode !== 'ready') return;
    const scope = historyScope.current;
    const generation = ++scope.generation;
    scope.unsubscribe?.();
    setHistory({ mode: 'loading', plate });
    scope.unsubscribe = service.observeVehicleHistory(
      plate,
      (shifts, events, cached) => {
        if (scope.generation === generation)
          setHistory({
            mode: 'ready',
            plate,
            cached,
            entries: vehicleHistory(plate, shifts, events),
          });
      },
      () => {
        if (scope.generation === generation)
          setHistory({ mode: 'unavailable', plate });
      },
    );
  }
  function exportHistory() {
    if (
      state.mode !== 'ready' ||
      busy ||
      history.mode !== 'ready' ||
      history.cached ||
      !history.entries.length
    )
      return;
    const csv = vehicleHistoryCsv(history.plate, history.entries);
    const url = URL.createObjectURL(
      new Blob([csv], { type: 'text/csv;charset=utf-8' }),
    );
    const download = document.createElement('a');
    download.href = url;
    download.download = `vehicle-${history.plate}-history.csv`;
    document.body.append(download);
    try {
      download.click();
    } finally {
      download.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
  }
  return (
    <div lang="he" dir="rtl" className={styles.dashboard}>
      <ShiftAdminScreen
        state={state}
        busy={busy}
        error={error}
        workspace={
          state.mode === 'ready' && (
            <OperationsViews
              shifts={<ShiftList shifts={state.shifts} cached={state.cached} />}
              services={<ServiceEventsPanel state={serviceEvents} />}
              history={
                <VehicleHistoryPanel
                  state={history}
                  onSearch={searchHistory}
                  onClear={clearHistory}
                  onExport={exportHistory}
                />
              }
            />
          )
        }
        onSignIn={(email, password) =>
          void perform((service) => service.signIn(email, password))
        }
        onSignOut={() => void perform((service) => service.signOut())}
      />
    </div>
  );
}
