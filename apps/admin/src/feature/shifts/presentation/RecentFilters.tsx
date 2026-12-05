import styles from './Operations.module.css';

export type RecentStatus = 'all' | 'active' | 'done';

export function matchesRecent(
  query: string,
  status: RecentStatus,
  plate: string,
  active: boolean,
  text = '',
) {
  if (status !== 'all' && (status === 'active') !== active) return false;
  const term = query.trim();
  if (!term) return true;
  const digits = term.replace(/[\s-]/g, '');
  return /^[0-9]+$/.test(digits)
    ? plate.includes(digits)
    : text.toLocaleLowerCase('he-IL').includes(term.toLocaleLowerCase('he-IL'));
}

export function RecentFilters({
  id,
  query,
  status,
  queryLabel,
  activeLabel,
  doneLabel,
  shown,
  total,
  setQuery,
  setStatus,
}: {
  id: string;
  query: string;
  status: RecentStatus;
  queryLabel: string;
  activeLabel: string;
  doneLabel: string;
  shown: number;
  total: number;
  setQuery: (value: string) => void;
  setStatus: (value: RecentStatus) => void;
}) {
  const filtered = query.trim() !== '' || status !== 'all';
  return (
    <div className={styles.filterBlock}>
      <div className={styles.filterControls}>
        <label htmlFor={id + '-query'}>
          {queryLabel}
          <input
            id={id + '-query'}
            type="search"
            dir="auto"
            value={query}
            autoComplete="off"
            maxLength={120}
            onChange={(event) => setQuery(event.currentTarget.value)}
          />
        </label>
        <label htmlFor={id + '-status'}>
          סטטוס
          <select
            id={id + '-status'}
            value={status}
            onChange={(event) => {
              const value = event.currentTarget.value;
              if (value === 'all' || value === 'active' || value === 'done')
                setStatus(value);
            }}
          >
            <option value="all">הכול</option>
            <option value="active">{activeLabel}</option>
            <option value="done">{doneLabel}</option>
          </select>
        </label>
        <button
          type="button"
          className={styles.button}
          disabled={!filtered}
          onClick={() => {
            setQuery('');
            setStatus('all');
          }}
        >
          נקה סינון
        </button>
      </div>
      <p className={styles.subtle} role="status">
        מוצגות {shown} מתוך {total} רשומות אחרונות
      </p>
    </div>
  );
}
