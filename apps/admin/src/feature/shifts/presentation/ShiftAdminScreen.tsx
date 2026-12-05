import { useState, type FormEvent, type ReactNode } from 'react';
import { shiftDistanceKm, type Shift } from '../domain/Shift';
import styles from './Operations.module.css';
import { OperationsTime } from './OperationsTime';
export type ShiftAdminState =
  | { mode: 'connecting' | 'unconfigured' | 'signedOut' | 'loading' | 'denied' }
  | { mode: 'ready'; shifts: readonly Shift[]; cached: boolean };

export function ShiftAdminScreen({
  state,
  busy,
  error,
  onSignIn,
  onSignOut,
  workspace,
}: {
  state: ShiftAdminState;
  busy: boolean;
  error: string | null;
  onSignIn: (email: string, password: string) => void;
  onSignOut: () => void;
  workspace?: ReactNode;
}) {
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    onSignIn(
      String(data.get('email') ?? '').trim(),
      String(data.get('password') ?? ''),
    );
  }

  const showSignOut =
    state.mode === 'loading' ||
    state.mode === 'ready' ||
    state.mode === 'denied';

  return (
    <section
      dir="rtl"
      lang="he"
      aria-labelledby="shifts-title"
      className={styles.section}
    >
      <header className={styles.heading}>
        <div>
          <p className={styles.kicker}>יומן רכב · ניהול</p>
          <h1 id="shifts-title">ניהול משמרות</h1>
          <p className={styles.subtle}>משמרות ואירועי שירות במקום אחד</p>
        </div>
        {showSignOut && (
          <button
            type="button"
            className={styles.button}
            onClick={onSignOut}
            disabled={busy}
          >
            התנתקות
          </button>
        )}
      </header>
      {state.mode === 'unconfigured' && (
        <p className={styles.notice} role="alert">
          חיבור Firebase עדיין לא הוגדר בסביבה זו.
        </p>
      )}
      {state.mode === 'connecting' && (
        <p className={styles.notice} role="status">
          בודק התחברות…
        </p>
      )}
      {state.mode === 'signedOut' && (
        <form
          onSubmit={submit}
          className={styles.signIn}
          aria-label="כניסת מנהל"
        >
          <label>
            כתובת אימייל
            <input
              dir="ltr"
              name="email"
              type="email"
              autoComplete="username"
              required
            />
          </label>
          <label>
            סיסמה
            <input
              dir="ltr"
              name="password"
              type="password"
              autoComplete="current-password"
              required
            />
          </label>
          <button className={styles.button} disabled={busy}>
            {busy ? 'מתחבר…' : 'כניסה למנהל'}
          </button>
        </form>
      )}
      {error && (
        <p className={styles.notice} role="alert">
          {error}
        </p>
      )}
      {state.mode === 'loading' && (
        <p className={styles.notice} role="status">
          טוען משמרות…
        </p>
      )}
      {state.mode === 'denied' && (
        <p className={styles.notice} role="alert">
          לא ניתן לטעון משמרות. בדוק הרשאת מנהל וחיבור לרשת.
        </p>
      )}
      {state.mode === 'ready' && workspace}
    </section>
  );
}

const israelDate = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Jerusalem',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

function dayKey(date: Date) {
  const fields = Object.fromEntries(
    israelDate.formatToParts(date).map((part) => [part.type, part.value]),
  );
  return `${fields.year}-${fields.month}-${fields.day}`;
}

function driverLabel(shift: Shift) {
  return (
    shift.driverName ??
    (shift.driverId ? `נהג · ${shift.driverId.slice(-6)}` : 'לא זוהה')
  );
}

function ShiftDetails({ shift }: { shift: Shift }) {
  const distanceKm = shiftDistanceKm(shift);
  return (
    <>
      <dl className={styles.metrics}>
        <div className={styles.metric}>
          <dt>נהג רשום</dt>
          <dd>
            <bdi>{driverLabel(shift)}</bdi>
          </dd>
        </div>
        <div className={styles.metric}>
          <dt>פתיחה</dt>
          <dd>
            <OperationsTime at={shift.openedAt} /> · {shift.startKm} ק״מ
          </dd>
        </div>
        {shift.closedAt && (
          <div className={styles.metric}>
            <dt>סגירה</dt>
            <dd>
              <OperationsTime at={shift.closedAt} /> · {shift.endKm} ק״מ
            </dd>
          </div>
        )}
        {distanceKm !== null && (
          <div className={styles.metric}>
            <dt>מרחק במשמרת</dt>
            <dd>
              <strong>{distanceKm.toLocaleString('he-IL')} ק״מ</strong>
            </dd>
          </div>
        )}
      </dl>
      {shift.startNote && (
        <p className={styles.note}>
          <strong>הערת פתיחה:</strong> {shift.startNote}
        </p>
      )}
      {shift.endNote && (
        <p className={styles.note}>
          <strong>הערת סגירה:</strong> {shift.endNote}
        </p>
      )}
    </>
  );
}

export function ShiftList({
  shifts,
  cached,
}: {
  shifts: readonly Shift[];
  cached: boolean;
}) {
  const [query, setQuery] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const term = query.trim().toLocaleLowerCase('he-IL');
  const digits = term.replace(/[\s-]/g, '');
  const invalidRange = Boolean(from && to && from > to);
  const groups = new Map<string, Shift[]>();
  for (const shift of shifts
    .filter((s) => !s.closedAt)
    .sort((a, b) => b.openedAt.getTime() - a.openedAt.getTime())) {
    const group = groups.get(shift.plate);
    if (group) group.push(shift);
    else groups.set(shift.plate, [shift]);
  }
  const closed = shifts
    .filter(
      (shift): shift is Shift & { closedAt: Date } => shift.closedAt !== null,
    )
    .sort(
      (a, b) =>
        b.closedAt.getTime() - a.closedAt.getTime() || a.id.localeCompare(b.id),
    );
  const shown = invalidRange
    ? []
    : closed.filter((shift) => {
        const day = dayKey(shift.closedAt);
        const matches =
          !term ||
          driverLabel(shift).toLocaleLowerCase('he-IL').includes(term) ||
          (/^\d+$/.test(digits) && shift.plate.includes(digits));
        return matches && (!from || day >= from) && (!to || day <= to);
      });
  const distances = shown.map(shiftDistanceKm).filter((km) => km !== null);
  const totalKm = distances.reduce((total, km) => total + km, 0);
  return (
    <div className={styles.shiftWorkspace}>
      {cached && (
        <p className={styles.notice} role="status">
          מוצגים נתונים מקומיים; ממתין לעדכון מהשרת.
        </p>
      )}
      <section className={styles.section} aria-labelledby="open-shifts-title">
        <div className={styles.rowHeading}>
          <h2 id="open-shifts-title">משמרות פתוחות</h2>
          <span className={styles.status} data-active={groups.size > 0}>
            {groups.size === 1 ? 'רכב אחד' : `${groups.size} רכבים`}
          </span>
        </div>
        <p className={styles.subtle}>לפי רכב והנהגים שרשומים על המשמרת.</p>
        {!groups.size ? (
          <p className={styles.empty}>אין משמרות פתוחות כרגע.</p>
        ) : (
          <ul className={styles.rows} aria-label="רכבים במשמרות פתוחות">
            {[...groups].map(([plate, group]) => (
              <li key={plate} className={styles.row}>
                <div className={styles.rowHeading}>
                  <h3>
                    <bdi className={styles.plate} dir="ltr">
                      {plate}
                    </bdi>
                  </h3>
                  {group.length > 1 && (
                    <span className={styles.overlap}>
                      {group.length} משמרות פתוחות על הרכב
                    </span>
                  )}
                </div>
                <div className={styles.openDrivers}>
                  {group.map((shift) => (
                    <div key={shift.id}>
                      <ShiftDetails shift={shift} />
                    </div>
                  ))}
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>
      <section className={styles.section} aria-labelledby="closed-shifts-title">
        <div>
          <h2 id="closed-shifts-title">היסטוריית משמרות סגורות</h2>
          <p className={styles.subtle}>
            עד 100 האחרונות, מהחדשה לישנה לפי מועד הסגירה.
          </p>
        </div>
        <div className={styles.filterBlock}>
          <div
            className={styles.filterControls}
            aria-label="סינון היסטוריית משמרות"
          >
            <label>
              חיפוש לפי רכב או נהג
              <input
                type="search"
                dir="auto"
                value={query}
                maxLength={120}
                autoComplete="off"
                onChange={(e) => setQuery(e.currentTarget.value)}
              />
            </label>
            <label>
              נסגרה מתאריך
              <input
                type="date"
                value={from}
                onChange={(e) => setFrom(e.currentTarget.value)}
              />
            </label>
            <label>
              נסגרה עד תאריך
              <input
                type="date"
                value={to}
                onChange={(e) => setTo(e.currentTarget.value)}
              />
            </label>
            <button
              type="button"
              className={styles.button}
              disabled={!term && !from && !to}
              onClick={() => {
                setQuery('');
                setFrom('');
                setTo('');
              }}
            >
              נקה סינון
            </button>
          </div>
          <p className={styles.subtle} role="status">
            מוצגות {shown.length} מתוך {closed.length} משמרות סגורות
          </p>
          {distances.length > 0 && (
            <p className={styles.rollup}>
              סך מרחק במשמרות המוצגות:{' '}
              <strong>{totalKm.toLocaleString('he-IL')} ק״מ</strong>
              {distances.length < shown.length && (
                <> ({distances.length} עם נתוני מרחק)</>
              )}
            </p>
          )}
        </div>
        {invalidRange ? (
          <p className={styles.notice} role="alert">
            תאריך ההתחלה מאוחר מתאריך הסיום.
          </p>
        ) : !shown.length ? (
          <p className={styles.empty}>
            {closed.length
              ? 'אין משמרות שמתאימות לסינון.'
              : 'אין עדיין משמרות סגורות.'}
          </p>
        ) : (
          <ul className={styles.rows} aria-label="היסטוריית משמרות סגורות">
            {shown.map((shift) => (
              <li className={styles.row} key={shift.id}>
                <div className={styles.rowHeading}>
                  <h3>
                    <bdi className={styles.plate} dir="ltr">
                      {shift.plate}
                    </bdi>
                  </h3>
                </div>
                <ShiftDetails shift={shift} />
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
