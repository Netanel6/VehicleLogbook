import { useState, type ReactNode } from 'react';
import styles from './Operations.module.css';

const views = [
  ['shifts', 'משמרות'],
  ['services', 'אירועי שירות'],
  ['history', 'היסטוריית רכב'],
] as const;
type View = (typeof views)[number][0];

export function OperationsViews({
  shifts,
  services,
  history,
}: Record<View, ReactNode>) {
  const [selected, setSelected] = useState<View>('shifts');
  const panels = { shifts, services, history };
  return (
    <div className={styles.workspace}>
      <div className={styles.viewSwitch} role="group" aria-label="תצוגת ניהול">
        {views.map(([id, label]) => (
          <button
            key={id}
            type="button"
            aria-pressed={id === selected}
            aria-controls={`operations-${id}`}
            onClick={() => setSelected(id)}
          >
            {label}
          </button>
        ))}
      </div>
      {views.map(([id]) => (
        <div key={id} id={`operations-${id}`} hidden={id !== selected}>
          {panels[id]}
        </div>
      ))}
    </div>
  );
}
