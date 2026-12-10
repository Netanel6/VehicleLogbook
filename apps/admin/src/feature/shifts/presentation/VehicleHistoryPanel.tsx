import { useState, type FormEvent } from 'react';
import {
  normalizeHistoryPlate,
  type VehicleHistoryEntry,
} from '../domain/VehicleHistory';
import styles from './Operations.module.css';
import { OperationsTime } from './OperationsTime';

export type VehicleHistoryState =
  | { mode: 'idle' }
  | { mode: 'loading' | 'unavailable'; plate: string }
  | {
      mode: 'ready';
      plate: string;
      entries: readonly VehicleHistoryEntry[];
      cached: boolean;
    };

const labels: Record<VehicleHistoryEntry['type'], string> = {
  shiftOpened: 'פתיחת משמרת',
  shiftClosed: 'סגירת משמרת',
  arrived: 'הגעה למקום השירות',
  handedOver: 'מסירת הרכב',
  pickedUp: 'קבלת הרכב',
  departed: 'יציאה ממקום השירות',
};

const kinds = {
  garage: 'מוסך',
  wash: 'שטיפה',
  tires: 'פנצ׳ריה',
  fuelDevice: 'דלקן',
  other: 'שירות אחר',
};

export function VehicleHistoryPanel({
  state,
  onSearch,
  onClear,
  onExport,
  onExportExcel,
  excelStatus = 'idle',
}: {
  state: VehicleHistoryState;
  onSearch: (plate: string) => void;
  onClear: () => void;
  onExport?: () => void;
  onExportExcel?: () => void;
  excelStatus?: 'idle' | 'preparing' | 'failed';
}) {
  const [input, setInput] = useState('');
  const [invalid, setInvalid] = useState(false);
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const plate = normalizeHistoryPlate(input);
    setInvalid(plate === null);
    if (plate) onSearch(plate);
  }
  return (
    <section className={styles.history} aria-labelledby="vehicle-history-title">
      <div>
        <h2 id="vehicle-history-title">היסטוריה לפי רכב</h2>
        <p className={styles.subtle}>
          משמרות ואירועי שירות של אותה לוחית, מהחדש לישן.
        </p>
      </div>
      <form className={styles.historyForm} onSubmit={submit} noValidate>
        <label htmlFor="history-plate">מספר לוחית רישוי</label>
        <div className={styles.historyControls}>
          <input
            id="history-plate"
            dir="ltr"
            type="text"
            inputMode="numeric"
            autoComplete="off"
            maxLength={20}
            placeholder="123-45-678"
            value={input}
            aria-invalid={invalid}
            aria-describedby={invalid ? 'history-input-error' : undefined}
            onChange={(event) => {
              setInput(event.target.value);
              setInvalid(false);
            }}
          />
          <button className={styles.button}>חפש רכב</button>
          {state.mode !== 'idle' && (
            <button
              type="button"
              className={styles.button}
              onClick={() => {
                setInput('');
                setInvalid(false);
                onClear();
              }}
            >
              נקה
            </button>
          )}
        </div>
      </form>
      {invalid && (
        <p id="history-input-error" className={styles.notice} role="alert">
          יש להזין 7 או 8 ספרות. אפשר להקליד עם מקפים או רווחים.
        </p>
      )}
      {state.mode !== 'idle' && (
        <div className={styles.rowHeading}>
          <p className={styles.rollup}>
            תוצאות עבור <bdi dir="ltr">{state.plate}</bdi>
          </p>
          {state.mode === 'ready' &&
            !state.cached &&
            state.entries.length > 0 && (
              <div className={styles.historyControls}>
                {onExportExcel && (
                  <button
                    className={styles.button}
                    type="button"
                    onClick={onExportExcel}
                    disabled={excelStatus === 'preparing'}
                  >
                    {excelStatus === 'preparing'
                      ? 'מכין Excel…'
                      : 'הורדת Excel'}
                  </button>
                )}
                {onExport && (
                  <button
                    className={styles.button}
                    type="button"
                    onClick={onExport}
                  >
                    הורדת CSV
                  </button>
                )}
              </div>
            )}
        </div>
      )}
      {excelStatus === 'failed' && state.mode === 'ready' && !state.cached && (
        <p className={styles.notice} role="alert">
          לא ניתן להכין את קובץ ה־Excel. נסה שוב.
        </p>
      )}
      {state.mode === 'loading' && (
        <p className={styles.notice} role="status">
          טוען היסטוריה…
        </p>
      )}
      {state.mode === 'unavailable' && (
        <p className={styles.notice} role="alert">
          לא ניתן לאמת את היסטוריית הרכב. בדוק את החיבור וחפש שוב.
        </p>
      )}
      {state.mode === 'ready' && (
        <>
          {state.cached && (
            <p className={styles.notice} role="status">
              מוצגים נתונים זמניים; ממתין לאימות מול השרת.
            </p>
          )}
          {!state.entries.length ? (
            !state.cached && (
              <p className={styles.empty} role="status">
                לא נמצאו משמרות או אירועי שירות ללוחית הזו.
              </p>
            )
          ) : (
            <ol className={styles.rows} aria-label="ציר הזמן של הרכב">
              {state.entries.map((entry) => (
                <li key={entry.key} className={styles.timelineEntry}>
                  <div className={styles.rowHeading}>
                    <h3>{labels[entry.type]}</h3>
                    <OperationsTime at={entry.at} />
                  </div>
                  {'place' in entry ? (
                    <>
                      <p>
                        {kinds[entry.kind]} · {entry.place}
                      </p>
                      {entry.km !== undefined && (
                        <p>מד אוץ: {entry.km.toLocaleString('he-IL')} ק״מ</p>
                      )}
                    </>
                  ) : (
                    <>
                      {entry.km !== null && (
                        <p>מד אוץ: {entry.km.toLocaleString('he-IL')} ק״מ</p>
                      )}
                      {entry.type === 'shiftClosed' &&
                        entry.distanceKm !== undefined && (
                          <p>
                            מרחק במשמרת:{' '}
                            {entry.distanceKm.toLocaleString('he-IL')} ק״מ
                          </p>
                        )}
                    </>
                  )}
                  {entry.note && <p className={styles.note}>{entry.note}</p>}
                </li>
              ))}
            </ol>
          )}
        </>
      )}
    </section>
  );
}
