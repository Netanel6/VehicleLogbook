import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import type { Shift } from '@/feature/shifts/domain/Shift';
import type { ServiceEvent } from '@/feature/shifts/domain/ServiceEvent';
import {
  normalizeHistoryPlate,
  vehicleHistory,
} from '@/feature/shifts/domain/VehicleHistory';
import { VehicleHistoryPanel } from '@/feature/shifts/presentation/VehicleHistoryPanel';

const at = (minute: number) => new Date(Date.UTC(2026, 11, 5, 10, minute));
const shift: Shift = {
  id: 'one',
  driverId: 'driver',
  plate: '1234567',
  startKm: 100,
  endKm: 110,
  startNote: '',
  endNote: null,
  openedAt: at(1),
  closedAt: at(10),
};
const service: ServiceEvent = {
  id: 'one',
  plate: '1234567',
  kind: 'garage',
  place: 'מוסך בדיקה',
  note: '',
  stage: 'departed',
  arrivedAt: at(2),
  handedOverAt: null,
  pickedUpAt: null,
  departedAt: at(4),
};

describe('vehicle history', () => {
  it('normalizes separators without dropping leading zeros or leaving partial matches', () => {
    expect(normalizeHistoryPlate(' 01-234-56 ')).toBe('0123456');
    expect(normalizeHistoryPlate('123 45 678')).toBe('12345678');
    expect(normalizeHistoryPlate('123456')).toBeNull();
    expect(normalizeHistoryPlate('a1234567')).toBeNull();
  });

  it('merges chronological milestones, excludes near matches and does not invent missing stages', () => {
    const entries = vehicleHistory(
      shift.plate,
      [shift, { ...shift, id: 'other', plate: '1234568' }],
      [service],
    );
    expect(entries.map((entry) => entry.type)).toEqual([
      'shiftClosed',
      'departed',
      'arrived',
      'shiftOpened',
    ]);
    expect(new Set(entries.map((entry) => entry.key)).size).toBe(4);
    render(
      <VehicleHistoryPanel
        state={{ mode: 'ready', plate: shift.plate, entries, cached: false }}
        onSearch={vi.fn()}
        onClear={vi.fn()}
      />,
    );
    const timeline = screen.getByRole('list', { name: 'ציר הזמן של הרכב' });
    expect(within(timeline).getAllByRole('listitem')).toHaveLength(4);
    expect(
      Array.from(timeline.querySelectorAll('time'), (time) => time.dateTime),
    ).toEqual([10, 4, 2, 1].map((minute) => at(minute).toISOString()));
  });

  it('validates before searching and keeps no-result distinct from loading/cache', async () => {
    const onSearch = vi.fn();
    const onClear = vi.fn();
    const user = userEvent.setup();
    const { rerender } = render(
      <VehicleHistoryPanel
        state={{ mode: 'idle' }}
        onSearch={onSearch}
        onClear={onClear}
      />,
    );
    const field = screen.getByLabelText('מספר לוחית רישוי');
    await user.type(field, '123{Enter}');
    expect(screen.getByRole('alert')).toHaveTextContent('7 או 8');
    expect(onSearch).not.toHaveBeenCalled();
    await user.clear(field);
    await user.type(field, '123-45-67{Enter}');
    expect(onSearch).toHaveBeenCalledExactlyOnceWith('1234567');
    rerender(
      <VehicleHistoryPanel
        state={{ mode: 'ready', plate: '1234567', entries: [], cached: true }}
        onSearch={onSearch}
        onClear={onClear}
      />,
    );
    expect(screen.getByRole('status')).toHaveTextContent('ממתין לאימות');
    expect(screen.queryByText(/לא נמצאו/)).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: 'נקה' }));
    expect(onClear).toHaveBeenCalledOnce();
    expect(field).toHaveValue('');
  });
});

describe('history download affordance', () => {
  it('only offers export for a nonempty server-confirmed timeline', async () => {
    const onExport = vi.fn();
    const onSearch = vi.fn();
    const onClear = vi.fn();
    const entries = vehicleHistory(shift.plate, [shift], []);
    const user = userEvent.setup();
    const { rerender } = render(
      <VehicleHistoryPanel
        state={{ mode: 'loading', plate: shift.plate }}
        onSearch={onSearch}
        onClear={onClear}
        onExport={onExport}
      />,
    );
    expect(
      screen.queryByRole('button', { name: 'הורדת CSV' }),
    ).not.toBeInTheDocument();
    rerender(
      <VehicleHistoryPanel
        state={{ mode: 'ready', plate: shift.plate, entries, cached: true }}
        onSearch={onSearch}
        onClear={onClear}
        onExport={onExport}
      />,
    );
    expect(
      screen.queryByRole('button', { name: 'הורדת CSV' }),
    ).not.toBeInTheDocument();
    rerender(
      <VehicleHistoryPanel
        state={{
          mode: 'ready',
          plate: shift.plate,
          entries: [],
          cached: false,
        }}
        onSearch={onSearch}
        onClear={onClear}
        onExport={onExport}
      />,
    );
    expect(
      screen.queryByRole('button', { name: 'הורדת CSV' }),
    ).not.toBeInTheDocument();
    rerender(
      <VehicleHistoryPanel
        state={{ mode: 'ready', plate: shift.plate, entries, cached: false }}
        onSearch={onSearch}
        onClear={onClear}
        onExport={onExport}
      />,
    );
    await user.click(screen.getByRole('button', { name: 'הורדת CSV' }));
    expect(onExport).toHaveBeenCalledOnce();
    rerender(
      <VehicleHistoryPanel
        state={{ mode: 'unavailable', plate: shift.plate }}
        onSearch={onSearch}
        onClear={onClear}
        onExport={onExport}
      />,
    );
    expect(
      screen.queryByRole('button', { name: 'הורדת CSV' }),
    ).not.toBeInTheDocument();
  });
});
