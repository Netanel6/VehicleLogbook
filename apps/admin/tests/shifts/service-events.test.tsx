import { render, screen, within } from '@testing-library/react';
import { Timestamp } from 'firebase/firestore';
import { describe, expect, it } from 'vitest';
import { decodeServiceEvent } from '@/feature/shifts/data/service-event-decoder';
import { vehicleHistory } from '@/feature/shifts/domain/VehicleHistory';
import { vehicleHistoryCsv } from '@/feature/shifts/domain/VehicleHistoryCsv';
import { ServiceEventsPanel } from '@/feature/shifts/presentation/ServiceEventsPanel';

const date = (minute: number) =>
  Timestamp.fromDate(new Date(Date.UTC(2026, 11, 5, 10, minute)));
const fixture = {
  plate: '1234567',
  kind: 'garage',
  stage: 'arrived',
  place: 'מוסך לדוגמה',
  note: 'בדיקה מקומית',
  arrivedAt: date(15),
};

describe('service events', () => {
  it('keeps arrival, handover, pickup and departure distinct in the admin timeline', () => {
    const event = decodeServiceEvent('test', {
      ...fixture,
      stage: 'departed',
      handedOverAt: date(20),
      pickedUpAt: date(30),
      departedAt: date(35),
    });
    render(
      <ServiceEventsPanel
        state={{ mode: 'ready', events: [event], cached: false }}
      />,
    );
    const list = screen.getByRole('list', { name: 'אירועי שירות' });
    expect(within(list).getAllByRole('listitem')).toHaveLength(1);
    expect(within(list).getByText('מסירת הרכב')).toBeVisible();
    expect(within(list).getByText('קבלת הרכב')).toBeVisible();
    expect(
      Array.from(list.querySelectorAll('time')).map((t) => t.dateTime),
    ).toEqual(
      [15, 20, 30, 35].map((minute) => date(minute).toDate().toISOString()),
    );
  });

  it('displays and exports equal optional mileage with the correct milestones', () => {
    const event = decodeServiceEvent('test', {
      ...fixture,
      stage: 'departed',
      departedAt: date(35),
      arrivalKm: 72000,
      departureKm: 72000,
    });
    render(
      <ServiceEventsPanel
        state={{ mode: 'ready', events: [event], cached: false }}
      />,
    );
    expect(screen.getAllByText('· 72,000 ק״מ')).toHaveLength(2);
    const history = vehicleHistory(event.plate, [], [event]);
    expect(history.map(({ type, km }) => [type, km])).toEqual([
      ['departed', 72000],
      ['arrived', 72000],
    ]);
    expect(
      vehicleHistoryCsv(event.plate, history).match(/"72000"/g),
    ).toHaveLength(2);
    expect(() =>
      decodeServiceEvent('test', {
        ...fixture,
        arrivalKm: 72000,
        departureKm: 72000,
      }),
    ).toThrow();
    expect(() =>
      decodeServiceEvent('test', {
        ...fixture,
        stage: 'departed',
        departedAt: date(35),
        arrivalKm: 72000,
        departureKm: 71999,
      }),
    ).toThrow();
  });

  it('accepts departure without handover but rejects inconsistent progression and data', () => {
    expect(
      decodeServiceEvent('test', {
        ...fixture,
        stage: 'departed',
        departedAt: date(30),
      }).handedOverAt,
    ).toBeNull();
    expect(() =>
      decodeServiceEvent('test', {
        ...fixture,
        stage: 'pickedUp',
        pickedUpAt: date(30),
      }),
    ).toThrow();
    expect(() =>
      decodeServiceEvent('test', { ...fixture, kind: 'not-a-service' }),
    ).toThrow();
    expect(() =>
      decodeServiceEvent('test', { ...fixture, place: '  ' }),
    ).toThrow();
  });
});
