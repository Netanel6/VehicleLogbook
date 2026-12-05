import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import type { Shift } from '@/feature/shifts/domain/Shift';
import { ShiftAdminScreen } from '@/feature/shifts/presentation/ShiftAdminScreen';

const openedAt = new Date('2026-12-05T10:00:00Z');
const closedAt = new Date('2026-12-05T11:00:00Z');
const open: Shift = {
  id: 'open',
  driverId: 'driver',
  plate: '1234567',
  openedAt,
  closedAt: null,
  startKm: 50,
  endKm: null,
  startNote: '',
  endNote: null,
};

describe('admin operations presentation', () => {
  it('distinguishes the displayed shifts and preserves server timestamps', () => {
    render(
      <ShiftAdminScreen
        state={{
          mode: 'ready',
          cached: true,
          shifts: [
            open,
            { ...open, id: 'closed', plate: '1234568', endKm: 80, closedAt },
          ],
        }}
        busy={false}
        error={null}
        onSignIn={vi.fn()}
        onSignOut={vi.fn()}
      />,
    );
    const summary = screen.getByRole('list', { name: 'סיכום המשמרות המוצגות' });
    expect(within(summary).getAllByText('1')).toHaveLength(2);
    expect(screen.getByRole('status')).toHaveTextContent('נתונים מקומיים');
    const rows = screen.getByRole('list', { name: 'משמרות' });
    expect(within(rows).getByText('משמרת פתוחה')).toBeVisible();
    expect(within(rows).getByText('משמרת סגורה')).toBeVisible();
    expect(
      Array.from(rows.querySelectorAll('time'), (time) => time.dateTime),
    ).toEqual([openedAt, openedAt, closedAt].map((date) => date.toISOString()));
    expect(
      screen.getByRole('link', { name: 'מעבר לאירועי שירות' }),
    ).toHaveAttribute('href', '#service-events-title');
  });

  it('keeps the administrator sign-in form keyboard operable', async () => {
    const onSignIn = vi.fn();
    const user = userEvent.setup();
    render(
      <ShiftAdminScreen
        state={{ mode: 'signedOut' }}
        busy={false}
        error={null}
        onSignIn={onSignIn}
        onSignOut={vi.fn()}
      />,
    );
    await user.tab();
    await user.keyboard('admin@example.test');
    await user.tab();
    await user.keyboard('demo-pass{Enter}');
    expect(onSignIn).toHaveBeenCalledExactlyOnceWith(
      'admin@example.test',
      'demo-pass',
    );
  });
});
