import type {
  ServiceEvent,
  ServiceKind,
  ServiceStage,
} from '../domain/ServiceEvent';
import styles from './Operations.module.css';
import { OperationsTime } from './OperationsTime';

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
export function ServiceEventsPanel({ state }: { state: ServiceEventsState }) {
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
          {state.events.length === 0 ? (
            <p className={styles.empty}>אין אירועי שירות להצגה.</p>
          ) : (
            <ul className={styles.rows} aria-label="אירועי שירות">
              {state.events.map((event) => {
                const timeline = [
                  ['הגעה', event.arrivedAt],
                  ['מסירת הרכב', event.handedOverAt],
                  ['קבלת הרכב', event.pickedUpAt],
                  ['יציאת הרכב', event.departedAt],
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
                        ([label, at]) =>
                          at && (
                            <div className={styles.metric} key={label}>
                              <dt>{label}</dt>
                              <dd>
                                <OperationsTime at={at} />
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
