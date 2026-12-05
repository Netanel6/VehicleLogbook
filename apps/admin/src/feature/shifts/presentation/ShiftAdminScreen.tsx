import type { FormEvent } from 'react';
import type { Shift } from '../domain/Shift';

export type ShiftAdminState =
  | { mode: 'connecting' | 'unconfigured' | 'signedOut' | 'loading' | 'denied' }
  | { mode: 'ready'; shifts: readonly Shift[]; cached: boolean };

export function ShiftAdminScreen({
  state,
  busy,
  error,
  onSignIn,
  onSignOut,
}: {
  state: ShiftAdminState;
  busy: boolean;
  error: string | null;
  onSignIn: (email: string, password: string) => void;
  onSignOut: () => void;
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
    <section dir="rtl" lang="he" aria-labelledby="shifts-title">
      <h1 id="shifts-title">ניהול משמרות</h1>
      {state.mode === 'unconfigured' && (
        <p role="alert">חיבור Firebase עדיין לא הוגדר בסביבה זו.</p>
      )}
      {state.mode === 'connecting' && <p role="status">בודק התחברות…</p>}
      {state.mode === 'signedOut' && (
        <form onSubmit={submit}>
          <p>
            <label>
              כתובת אימייל{' '}
              <input
                dir="ltr"
                name="email"
                type="email"
                autoComplete="username"
                required
              />
            </label>
          </p>
          <p>
            <label>
              סיסמה{' '}
              <input
                dir="ltr"
                name="password"
                type="password"
                autoComplete="current-password"
                required
              />
            </label>
          </p>
          <button disabled={busy}>כניסה למנהל</button>
        </form>
      )}
      {showSignOut && (
        <button type="button" onClick={onSignOut} disabled={busy}>
          התנתקות
        </button>
      )}
      {error && <p role="alert">{error}</p>}
      {state.mode === 'loading' && <p role="status">טוען משמרות…</p>}
      {state.mode === 'denied' && (
        <p role="alert">לא ניתן לטעון משמרות. בדוק הרשאת מנהל וחיבור לרשת.</p>
      )}
      {state.mode === 'ready' && (
        <>
          {state.cached && (
            <p role="status">מוצגים נתונים מקומיים; ממתין לעדכון מהשרת.</p>
          )}
          {!state.shifts.length ? (
            <p>אין משמרות להצגה.</p>
          ) : (
            <ul aria-label="משמרות">
              {state.shifts.map((shift) => (
                <li key={shift.id}>
                  <h2 dir="ltr">{shift.plate}</h2>
                  <p>{shift.closedAt ? 'משמרת סגורה' : 'משמרת פתוחה'}</p>
                  <p>
                    פתיחה:{' '}
                    {shift.openedAt.toLocaleString('he-IL', {
                      timeZone: 'Asia/Jerusalem',
                    })}{' '}
                    · {shift.startKm} ק״מ
                  </p>
                  {shift.startNote && <p>{shift.startNote}</p>}
                  {shift.closedAt && (
                    <p>
                      סגירה:{' '}
                      {shift.closedAt.toLocaleString('he-IL', {
                        timeZone: 'Asia/Jerusalem',
                      })}{' '}
                      · {shift.endKm} ק״מ
                    </p>
                  )}
                  {shift.endNote && <p>{shift.endNote}</p>}
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
