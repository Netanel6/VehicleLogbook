'use client';
import { useEffect, useRef, useState } from 'react';
import { firebaseShiftAdmin } from '@/feature/shifts/data/firebase-admin-client';
import type { ShiftAdmin } from '@/feature/shifts/domain/Shift';
import { vehicleHistory } from '@/feature/shifts/domain/VehicleHistory';
import { vehicleHistoryCsv } from '@/feature/shifts/domain/VehicleHistoryCsv';
import { vehicleHistoryXlsx } from '@/feature/shifts/domain/VehicleHistoryXlsx';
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

function downloadHistoryFile(blob: Blob, filename: string) {
  const url = URL.createObjectURL(blob);
  const download = document.createElement('a');
  download.href = url;
  download.download = filename;
  document.body.append(download);
  try {
    download.click();
  } finally {
    download.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
}

export function ShiftAdminRoute() {
  const [state, setState] = useState<ShiftAdminState>({ mode: 'connecting' });
  const [serviceEvents, setServiceEvents] = useState<ServiceEventsState>({
    mode: 'loading',
  });
  const [history, setHistory] = useState<VehicleHistoryState>({ mode: 'idle' });
  const [excelStatus, setExcelStatus] = useState<
    'idle' | 'preparing' | 'failed'
  >('idle');
  const historyScope = useRef<{
    generation: number;
    verified: boolean;
    exporting: boolean;
    unsubscribe?: () => void;
  }>({ generation: 0, verified: false, exporting: false });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const repository = useRef<ShiftAdmin | null>(null);
  const [servicePhotos, setServicePhotos] =
    useState<ShiftAdmin['servicePhotos']>(undefined);
  const actionScope = useRef({ sequence: 0, busy: false });
  useEffect(() => {
    let live = true;
    const scope = actionScope.current;
    const currentHistory = historyScope.current;
    function stopHistory() {
      currentHistory.generation++;
      currentHistory.verified = false;
      currentHistory.exporting = false;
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
        setServicePhotos(service.servicePhotos);
        stopSession = service.observeSession((signedIn) => {
          if (!live) return;
          const activeGeneration = ++generation;
          const active = () => live && activeGeneration === generation;
          stopShifts?.();
          stopServices?.();
          stopHistory();
          setHistory({ mode: 'idle' });
          setExcelStatus('idle');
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
    scope.verified = false;
    scope.exporting = false;
    scope.unsubscribe?.();
    delete scope.unsubscribe;
    setHistory({ mode: 'idle' });
    setExcelStatus('idle');
  }
  function searchHistory(plate: string) {
    const service = repository.current;
    if (!service || state.mode !== 'ready') return;
    const scope = historyScope.current;
    const generation = ++scope.generation;
    scope.verified = false;
    scope.exporting = false;
    scope.unsubscribe?.();
    setHistory({ mode: 'loading', plate });
    setExcelStatus('idle');
    scope.unsubscribe = service.observeVehicleHistory(
      plate,
      (shifts, events, cached) => {
        if (scope.generation === generation) {
          scope.verified = !cached;
          setHistory({
            mode: 'ready',
            plate,
            cached,
            entries: vehicleHistory(plate, shifts, events),
          });
        }
      },
      () => {
        if (scope.generation === generation) {
          scope.verified = false;
          setHistory({ mode: 'unavailable', plate });
        }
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
    downloadHistoryFile(
      new Blob([csv], { type: 'text/csv;charset=utf-8' }),
      `vehicle-${history.plate}-history.csv`,
    );
  }

  async function exportExcel() {
    const scope = historyScope.current;
    if (
      state.mode !== 'ready' ||
      actionScope.current.busy ||
      history.mode !== 'ready' ||
      history.cached ||
      !history.entries.length ||
      !scope.verified ||
      scope.exporting
    )
      return;
    const { generation } = scope;
    const { plate, entries } = history;
    const canDeliver = () =>
      scope.generation === generation &&
      scope.verified &&
      !actionScope.current.busy &&
      repository.current !== null;
    scope.exporting = true;
    setExcelStatus('preparing');
    let failed = false;
    try {
      const bytes = await vehicleHistoryXlsx(plate, entries);
      if (!canDeliver()) return;
      downloadHistoryFile(
        new Blob([bytes], {
          type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        }),
        `vehicle-${plate}-history.xlsx`,
      );
    } catch {
      failed = canDeliver();
    } finally {
      if (scope.generation === generation) {
        scope.exporting = false;
        setExcelStatus(failed ? 'failed' : 'idle');
      }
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
              services={
                <ServiceEventsPanel
                  state={serviceEvents}
                  photos={servicePhotos}
                />
              }
              history={
                <VehicleHistoryPanel
                  state={history}
                  onSearch={searchHistory}
                  onClear={clearHistory}
                  onExport={exportHistory}
                  onExportExcel={() => void exportExcel()}
                  excelStatus={excelStatus}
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
