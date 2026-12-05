import { fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import type { Shift } from '@/feature/shifts/domain/Shift';
import {
  ShiftAdminScreen,
  ShiftList,
} from '@/feature/shifts/presentation/ShiftAdminScreen';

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
  it('groups conflicting open shifts by plate and leaves them outside history filters', async () => {
    const user = userEvent.setup();
    render(
      <ShiftList
        cached
        shifts={[
          { ...open, driverName: 'נועה כהן' },
          {
            ...open,
            id: 'open-conflict',
            driverId: 'second',
            driverName: 'יואב אמיתי',
          },
          {
            ...open,
            id: 'closed',
            plate: '1234568',
            endKm: 80,
            closedAt,
            driverName: 'נועה כהן',
          },
        ]}
      />,
    );
    expect(screen.getByText(/נתונים מקומיים/)).toBeVisible();
    const live = screen.getByRole('list', { name: 'רכבים במשמרות פתוחות' });
    expect(within(live).getAllByRole('listitem')).toHaveLength(1);
    expect(within(live).getByText('2 משמרות פתוחות על הרכב')).toBeVisible();
    expect(within(live).getByText('יואב אמיתי')).toBeVisible();
    const archived = screen.getByRole('list', {
      name: 'היסטוריית משמרות סגורות',
    });
    expect(
      Array.from(archived.querySelectorAll('time'), (time) => time.dateTime),
    ).toEqual([openedAt, closedAt].map((date) => date.toISOString()));
    await user.type(screen.getByRole('searchbox'), 'יואב');
    expect(screen.getByText('אין משמרות שמתאימות לסינון.')).toBeVisible();
    expect(within(live).getByText('נועה כהן')).toBeVisible();
    await user.clear(screen.getByRole('searchbox'));
    await user.type(screen.getByRole('searchbox'), '123-4568');
    expect(
      within(
        screen.getByRole('list', { name: 'היסטוריית משמרות סגורות' }),
      ).getByText('1234568'),
    ).toBeVisible();
  });

  it('orders history by closure and filters the inclusive Israel calendar date', () => {
    const later = new Date('2026-12-05T22:30:00Z'); // Dec 6 in Israel
    render(
      <ShiftList
        cached={false}
        shifts={[
          { ...open, id: 'old', plate: '0000001', endKm: 80, closedAt },
          {
            ...open,
            id: 'latest',
            plate: '0000002',
            endKm: 90,
            closedAt: later,
          },
        ]}
      />,
    );
    const list = screen.getByRole('list', { name: 'היסטוריית משמרות סגורות' });
    expect(within(list).getAllByRole('listitem')[0]).toHaveTextContent(
      '0000002',
    );
    fireEvent.change(screen.getByLabelText('נסגרה מתאריך'), {
      target: { value: '2026-12-06' },
    });
    fireEvent.change(screen.getByLabelText('נסגרה עד תאריך'), {
      target: { value: '2026-12-06' },
    });
    expect(within(list).getAllByRole('listitem')).toHaveLength(1);
    expect(within(list).queryByText('0000001')).not.toBeInTheDocument();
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
