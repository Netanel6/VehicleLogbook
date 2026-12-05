import type { FormEvent, ReactNode } from 'react';
import type { Shift } from '../domain/Shift';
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
  history,
}: {
  state: ShiftAdminState;
  busy: boolean;
  error: string | null;
  onSignIn: (email: string, password: string) => void;
  onSignOut: () => void;
  history?: ReactNode;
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
      {state.mode === 'ready' && (
        <>
          {history}
          <ShiftList shifts={state.shifts} cached={state.cached} />
        </>
      )}
    </section>
  );
}

function ShiftList({
  shifts,
  cached,
}: {
  shifts: readonly Shift[];
  cached: boolean;
}) {
  const active = shifts.filter((shift) => !shift.closedAt).length;
  return (
    <>
      {cached && (
        <p className={styles.notice} role="status">
          מוצגים נתונים מקומיים; ממתין לעדכון מהשרת.
        </p>
      )}
      <ul className={styles.summary} aria-label="סיכום המשמרות המוצגות">
        <li>
          <strong>{active}</strong>משמרות פתוחות
        </li>
        <li>
          <strong>{shifts.length - active}</strong>משמרות סגורות
        </li>
      </ul>
      <a className={styles.jump} href="#service-events-title">
        מעבר לאירועי שירות
      </a>
      {!shifts.length ? (
        <p className={styles.empty}>אין משמרות להצגה.</p>
      ) : (
        <ul className={styles.rows} aria-label="משמרות">
          {shifts.map((shift) => (
            <li className={styles.row} key={shift.id}>
              <div className={styles.rowHeading}>
                <h2>
                  <bdi className={styles.plate} dir="ltr">
                    {shift.plate}
                  </bdi>
                </h2>
                <span className={styles.status} data-active={!shift.closedAt}>
                  {shift.closedAt ? 'משמרת סגורה' : 'משמרת פתוחה'}
                </span>
              </div>
              <dl className={styles.metrics}>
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
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
