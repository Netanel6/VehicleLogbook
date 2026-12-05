import type {
  ServiceEvent,
  ServiceKind,
  ServiceStage,
} from '../domain/ServiceEvent';

export type ServiceEventsState =
  | { mode: 'loading' | 'unavailable' }
  | { mode: 'ready'; events: readonly ServiceEvent[]; cached: boolean };

const kinds: Record<ServiceKind, string> = {
  garage: 'מוסך',
  wash: 'שטיפה',
  tires: 'פנצ׳ריה',
  fuelDevice: 'דלקן',
  other: 'אחר',
};
const stages: Record<ServiceStage, string> = {
  arrived: 'הגעה',
  handedOver: 'מסירת הרכב',
  pickedUp: 'קבלת הרכב',
  departed: 'יציאת הרכב',
};
const format = new Intl.DateTimeFormat('he-IL', {
  timeZone: 'Asia/Jerusalem',
  dateStyle: 'short',
  timeStyle: 'short',
});

export function ServiceEventsPanel({ state }: { state: ServiceEventsState }) {
  return (
    <section aria-labelledby="service-events-title">
      <h2 id="service-events-title">אירועי שירות</h2>
      {state.mode === 'loading' && <p role="status">טוען אירועי שירות…</p>}
      {state.mode === 'unavailable' && (
        <p role="alert">לא ניתן לטעון אירועי שירות.</p>
      )}
      {state.mode === 'ready' && (
        <>
          {state.cached && (
            <p role="status">אירועי השירות מוצגים מהמטמון; ממתין לשרת.</p>
          )}
          {state.events.length === 0 ? (
            <p>אין אירועי שירות להצגה.</p>
          ) : (
            <ul aria-label="אירועי שירות">
              {state.events.map((event) => {
                const timeline = [
                  ['הגעה', event.arrivedAt],
                  ['מסירת הרכב', event.handedOverAt],
                  ['קבלת הרכב', event.pickedUpAt],
                  ['יציאת הרכב', event.departedAt],
                ] as const;
                return (
                  <li key={event.id}>
                    <h3>
                      {kinds[event.kind]} · <bdi>{event.plate}</bdi>
                    </h3>
                    <p>
                      {event.place} · {stages[event.stage]}
                    </p>
                    {event.note && <p>{event.note}</p>}
                    <dl>
                      {timeline.map(
                        ([label, at]) =>
                          at && (
                            <div key={label}>
                              <dt>{label}</dt>
                              <dd>
                                <time dateTime={at.toISOString()}>
                                  {format.format(at)}
                                </time>
                              </dd>
                            </div>
                          ),
                      )}
                    </dl>
                  </li>
                );
              })}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
