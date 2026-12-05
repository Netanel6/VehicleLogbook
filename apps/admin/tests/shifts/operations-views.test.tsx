import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it } from 'vitest';
import type { Shift } from '@/feature/shifts/domain/Shift';
import type { ServiceEvent } from '@/feature/shifts/domain/ServiceEvent';
import { OperationsViews } from '@/feature/shifts/presentation/OperationsViews';
import { ShiftList } from '@/feature/shifts/presentation/ShiftAdminScreen';
import { ServiceEventsPanel } from '@/feature/shifts/presentation/ServiceEventsPanel';

const openedAt = new Date('2026-12-05T12:00:00Z');
const shift: Shift = {
  id: 'one',
  driverId: 'driver',
  plate: '1234567',
  startKm: 50,
  startNote: '',
  openedAt,
  closedAt: null,
  endKm: null,
  endNote: null,
};
const service: ServiceEvent = {
  id: 'one',
  plate: '1234567',
  kind: 'garage',
  place: 'מוסך בדיקה',
  note: '',
  stage: 'arrived',
  arrivedAt: openedAt,
  handedOverAt: null,
  pickedUpAt: null,
  departedAt: null,
};

describe('operations views', () => {
  it('shows odometer distance only for closed shifts and totals the filtered results', async () => {
    const user = userEvent.setup();
    render(
      <ShiftList
        cached={false}
        shifts={[
          shift,
          {
            ...shift,
            id: 'closed1',
            plate: '1234568',
            driverName: 'נהג ראשון',
            closedAt: openedAt,
            endKm: 75,
          },
          {
            ...shift,
            id: 'closed2',
            plate: '1234569',
            driverName: 'נהג שני',
            closedAt: openedAt,
            endKm: 80,
          },
          {
            ...shift,
            id: 'parked',
            plate: '1234570',
            closedAt: openedAt,
            endKm: shift.startKm,
          },
        ]}
      />,
    );
    const live = screen.getByRole('list', { name: 'רכבים במשמרות פתוחות' });
    const history = screen.getByRole('list', {
      name: 'היסטוריית משמרות סגורות',
    });
    expect(within(live).queryByText('מרחק במשמרת')).not.toBeInTheDocument();
    expect(within(history).getByText('0 ק״מ')).toBeVisible();
    expect(screen.getByText(/סך מרחק במשמרות המוצגות/)).toHaveTextContent(
      '55 ק״מ',
    );
    await user.type(screen.getByLabelText('חיפוש לפי רכב או נהג'), 'נהג ראשון');
    expect(screen.getByText(/סך מרחק במשמרות המוצגות/)).toHaveTextContent(
      '25 ק״מ',
    );
    expect(within(history).queryByText('נהג שני')).not.toBeInTheDocument();
  });

  it('shows one workspace at a time, preserving each independent filter', async () => {
    const user = userEvent.setup();
    render(
      <OperationsViews
        shifts={
          <ShiftList
            shifts={[
              shift,
              {
                ...shift,
                id: 'two',
                plate: '1234568',
                closedAt: openedAt,
                endKm: 60,
              },
            ]}
            cached={false}
          />
        }
        services={
          <ServiceEventsPanel
            state={{
              mode: 'ready',
              events: [
                service,
                {
                  ...service,
                  id: 'two',
                  plate: '1234568',
                  place: 'שטיפה בדיקה',
                  kind: 'wash',
                  stage: 'departed',
                  departedAt: openedAt,
                },
              ],
              cached: false,
            }}
          />
        }
        history={<h2>היסטוריה לפי רכב</h2>}
      />,
    );
    expect(
      screen.queryByRole('heading', { name: 'היסטוריה לפי רכב' }),
    ).not.toBeInTheDocument();
    const live = screen.getByRole('list', { name: 'רכבים במשמרות פתוחות' });
    const history = screen.getByRole('list', {
      name: 'היסטוריית משמרות סגורות',
    });
    expect(within(live).getByText('1234567')).toBeVisible();
    expect(within(history).getByText('1234568')).toBeVisible();
    await user.type(screen.getByLabelText('חיפוש לפי רכב או נהג'), '123-45-67');
    expect(screen.getByText('אין משמרות שמתאימות לסינון.')).toBeVisible();
    expect(within(live).getByText('1234567')).toBeVisible();
    await user.click(screen.getByRole('button', { name: 'אירועי שירות' }));
    expect(
      screen.queryByRole('heading', { name: 'משמרות פתוחות' }),
    ).not.toBeInTheDocument();
    await user.type(screen.getByLabelText('סינון לפי לוחית או מקום'), 'מוסך');
    expect(screen.getByText('מוסך בדיקה')).toBeVisible();
    expect(screen.queryByText('שטיפה בדיקה')).not.toBeInTheDocument();
    await user.click(screen.getByRole('button', { name: 'היסטוריית רכב' }));
    expect(
      screen.getByRole('heading', { name: 'היסטוריה לפי רכב' }),
    ).toBeVisible();
    await user.click(screen.getByRole('button', { name: /^משמרות$/ }));
    expect(screen.getByLabelText('חיפוש לפי רכב או נהג')).toHaveValue(
      '123-45-67',
    );
    await user.click(screen.getByRole('button', { name: 'נקה סינון' }));
    expect(screen.getByText('מוצגות 1 מתוך 1 משמרות סגורות')).toBeVisible();
  });
});
