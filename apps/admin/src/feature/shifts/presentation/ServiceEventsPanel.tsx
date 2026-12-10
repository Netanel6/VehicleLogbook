import { useState } from 'react';
import type {
  ServiceEvent,
  ServiceKind,
  ServicePhotoSource,
  ServiceStage,
} from '../domain/ServiceEvent';
import styles from './Operations.module.css';
import { ServicePhotoPreview } from './ServicePhotoPreview';
import { OperationsTime } from './OperationsTime';
import {
  RecentFilters,
  matchesRecent,
  type RecentStatus,
} from './RecentFilters';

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
export function ServiceEventsPanel({
  state,
  photos,
}: {
  state: ServiceEventsState;
  photos?: ServicePhotoSource | undefined;
}) {
  const [query, setQuery] = useState('');
  const [status, setStatus] = useState<RecentStatus>('all');
  const shown =
    state.mode === 'ready'
      ? state.events.filter((event) =>
          matchesRecent(
            query,
            status,
            event.plate,
            event.stage !== 'departed',
            kinds[event.kind] + ' ' + event.place,
          ),
        )
      : [];
  return (
    <section className={styles.section} aria-labelledby="service-events-title">
      <header>
        <h2 id="service-events-title" tabIndex={-1}>
          אירועי שירות
        </h2>
        <p className={styles.subtle}>מקום השירות והשלבים שנרשמו לכל רכב</p>
      </header>
      {state.mode === 'loading' && (
        <p className={styles.notice} role="status">
          טוען אירועי שירות…
        </p>
      )}
      {state.mode === 'unavailable' && (
        <p className={styles.notice} role="alert">
          לא ניתן לטעון אירועי שירות.
        </p>
      )}
      {state.mode === 'ready' && (
        <>
          {state.cached && (
            <p className={styles.notice} role="status">
              אירועי השירות מוצגים מהמטמון; ממתין לשרת.
            </p>
          )}
          <RecentFilters
            id="service-filters"
            query={query}
            status={status}
            queryLabel="סינון לפי לוחית או מקום"
            activeLabel="בתהליך"
            doneLabel="הושלמו"
            shown={shown.length}
            total={state.events.length}
            setQuery={setQuery}
            setStatus={setStatus}
          />
          {shown.length === 0 ? (
            <p className={styles.empty}>
              {state.events.length
                ? 'אין אירועי שירות שמתאימים לסינון.'
                : 'אין אירועי שירות להצגה.'}
            </p>
          ) : (
            <ul className={styles.rows} aria-label="אירועי שירות">
              {shown.map((event) => {
                const timeline = [
                  ['הגעה', event.arrivedAt, event.arrivalKm],
                  ['מסירת הרכב', event.handedOverAt],
                  ['קבלת הרכב', event.pickedUpAt],
                  ['יציאת הרכב', event.departedAt, event.departureKm],
                ] as const;
                return (
                  <li className={styles.row} key={event.id}>
                    <div className={styles.rowHeading}>
                      <div>
                        <h3>
                          {kinds[event.kind]} ·{' '}
                          <bdi className={styles.plate} dir="ltr">
                            {event.plate}
                          </bdi>
                        </h3>
                        <p className={styles.rollup}>{event.place}</p>
                      </div>
                      <span
                        className={styles.status}
                        data-active={event.stage !== 'departed'}
                        aria-label={`שלב נוכחי: ${stages[event.stage]}`}
                      >
                        {stages[event.stage]}
                      </span>
                    </div>
                    {event.note && (
                      <p className={styles.note}>
                        <strong>הערה:</strong> {event.note}
                      </p>
                    )}
                    <dl className={styles.metrics}>
                      {timeline.map(
                        ([label, at, km]) =>
                          at && (
                            <div className={styles.metric} key={label}>
                              <dt>{label}</dt>
                              <dd>
                                <OperationsTime at={at} />
                                {km !== undefined && (
                                  <span>
                                    {' '}
                                    · {km.toLocaleString('he-IL')} ק״מ
                                  </span>
                                )}
                              </dd>
                            </div>
                          ),
                      )}
                    </dl>
                    {!state.cached && photos && event.driverId && (
                      <ServicePhotoPreview
                        key={event.driverId}
                        event={event}
                        photos={photos}
                      />
                    )}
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
