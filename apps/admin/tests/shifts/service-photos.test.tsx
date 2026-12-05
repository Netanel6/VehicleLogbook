import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from '@testing-library/react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import type {
  ServiceEvent,
  ServicePhotoSource,
} from '@/feature/shifts/domain/ServiceEvent';
import { ServiceEventsPanel } from '@/feature/shifts/presentation/ServiceEventsPanel';

const event: ServiceEvent = {
  id: 'AAAAAAAAAAAAAAAAAAAA',
  driverId: 'driver',
  plate: '0123456',
  kind: 'garage',
  place: 'מוסך בדיקה',
  note: 'פרטי אירוע',
  stage: 'arrived',
  arrivedAt: new Date('2026-12-05T10:00:00Z'),
  handedOverAt: null,
  pickedUpAt: null,
  departedAt: null,
};

const createURL = vi.fn(() => 'blob:http://localhost/private-fixture');
const revokeURL = vi.fn();
beforeEach(() => {
  createURL.mockClear();
  revokeURL.mockClear();
  globalThis.URL.createObjectURL = createURL;
  globalThis.URL.revokeObjectURL = revokeURL;
  Object.defineProperty(HTMLDialogElement.prototype, 'showModal', {
    configurable: true,
    value(this: HTMLDialogElement) {
      this.setAttribute('open', '');
    },
  });
  Object.defineProperty(HTMLDialogElement.prototype, 'close', {
    configurable: true,
    value(this: HTMLDialogElement) {
      this.removeAttribute('open');
    },
  });
});
afterEach(() => {
  Reflect.deleteProperty(globalThis.URL, 'createObjectURL');
  Reflect.deleteProperty(globalThis.URL, 'revokeObjectURL');
  Reflect.deleteProperty(HTMLDialogElement.prototype, 'showModal');
  Reflect.deleteProperty(HTMLDialogElement.prototype, 'close');
});

it('keeps details visible, loads one private thumbnail, and loads another side only on selection', async () => {
  const image = vi.fn(async () => new Blob(['jpeg'], { type: 'image/jpeg' }));
  const photos: ServicePhotoSource = {
    sides: async () => ['front', 'rear'],
    image,
  };
  const { unmount } = render(
    <ServiceEventsPanel
      photos={photos}
      state={{ mode: 'ready', events: [event], cached: false }}
    />,
  );
  expect(screen.getByText('פרטי אירוע')).toBeVisible();
  fireEvent.click(await screen.findByRole('button', { name: /2 תמונות/ }));
  expect(image.mock.calls).toHaveLength(1);
  const gallery = screen.getByRole('dialog', { name: 'תמונות אירוע שירות' });
  expect(
    within(gallery).getByRole('img', { name: 'צד הרכב: קדימה' }),
  ).toBeVisible();
  fireEvent.click(within(gallery).getByRole('button', { name: 'אחורה' }));
  expect(
    await within(gallery).findByRole('img', { name: 'צד הרכב: אחורה' }),
  ).toBeVisible();
  expect(image).toHaveBeenNthCalledWith(2, event, 'rear');
  unmount();
  expect(revokeURL).toHaveBeenCalledTimes(2);
});

it('does not show a gallery for a verified event without photos', async () => {
  const sides = vi.fn<ServicePhotoSource['sides']>(async () => []);
  const image = vi.fn<ServicePhotoSource['image']>();
  render(
    <ServiceEventsPanel
      photos={{ sides, image }}
      state={{ mode: 'ready', events: [event], cached: false }}
    />,
  );
  await waitFor(() => expect(sides).toHaveBeenCalledWith(event));
  expect(screen.queryByRole('button', { name: /פתיחת גלריה/ })).toBeNull();
  expect(image).not.toHaveBeenCalled();
});

it('does not issue photo requests for events still shown from the cache', () => {
  const sides = vi.fn<ServicePhotoSource['sides']>();
  const image = vi.fn<ServicePhotoSource['image']>();
  render(
    <ServiceEventsPanel
      photos={{ sides, image }}
      state={{ mode: 'ready', events: [event], cached: true }}
    />,
  );
  expect(screen.getByText('פרטי אירוע')).toBeVisible();
  expect(sides).not.toHaveBeenCalled();
});
