import { useEffect, useRef, useState } from 'react';
import type {
  ServiceEvent,
  ServicePhotoSide,
  ServicePhotoSource,
} from '../domain/ServiceEvent';
import styles from './ServicePhotos.module.css';

const sideLabels: Record<ServicePhotoSide, string> = {
  front: 'קדימה',
  right: 'ימין',
  rear: 'אחורה',
  left: 'שמאל',
};

type ImageState =
  | { mode: 'loading' }
  | { mode: 'unavailable'; side: ServicePhotoSide }
  | { mode: 'ready'; side: ServicePhotoSide; image: string };

function usePrivateImage(
  event: ServiceEvent,
  photos: ServicePhotoSource,
  side?: ServicePhotoSide,
) {
  const [image, setImage] = useState<ImageState>({ mode: 'loading' });
  useEffect(() => {
    if (!side) return;
    let active = true;
    let objectUrl: string | undefined;
    void photos.image(event, side).then(
      (blob) => {
        if (!active) return;
        objectUrl = URL.createObjectURL(blob);
        setImage({ mode: 'ready', side, image: objectUrl });
      },
      () => {
        if (active) setImage({ mode: 'unavailable', side });
      },
    );
    return () => {
      active = false;
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [event, photos, side]);
  if (image.mode !== 'loading' && side !== image.side)
    return { mode: 'loading' } as const;
  return image;
}

function PrivateImage({ image, alt }: { image: string; alt: string }) {
  // Private object URLs are only available locally and must not go through Next's image optimizer.
  // eslint-disable-next-line @next/next/no-img-element
  return <img src={image} alt={alt} />;
}

function PhotoGallery({
  event,
  photos,
  sides,
  thumbnail,
  close,
}: {
  event: ServiceEvent;
  photos: ServicePhotoSource;
  sides: readonly ServicePhotoSide[];
  thumbnail: Extract<ImageState, { mode: 'ready' }>;
  close: () => void;
}) {
  const [selection, select] = useState(thumbnail.side);
  const dialog = useRef<HTMLDialogElement>(null);
  const preview = usePrivateImage(
    event,
    photos,
    thumbnail.side === selection ? undefined : selection,
  );
  useEffect(() => {
    const node = dialog.current;
    if (node && !node.open) node.showModal();
    return () => {
      if (node?.open) node.close();
    };
  }, []);
  const current = selection === thumbnail.side ? thumbnail : preview;
  return (
    <dialog
      ref={dialog}
      className={styles.gallery}
      aria-label="תמונות אירוע שירות"
      onClose={(event) => {
        if (!event.currentTarget.open) close();
      }}
    >
      <header className={styles.galleryHeader}>
        <h3>
          תמונות אירוע שירות · <bdi dir="ltr">{event.plate}</bdi>
        </h3>
        <form method="dialog">
          <button type="submit">סגור</button>
        </form>
      </header>
      <div className={styles.sides} aria-label="צד הרכב">
        {sides.map((side) => (
          <button
            type="button"
            key={side}
            aria-pressed={selection === side}
            onClick={() => select(side)}
          >
            {sideLabels[side]}
          </button>
        ))}
      </div>
      <div className={styles.photo}>
        {current.mode === 'ready' ? (
          <PrivateImage
            image={current.image}
            alt={`צד הרכב: ${sideLabels[selection]}`}
          />
        ) : (
          <p role="status">
            {current.mode === 'unavailable'
              ? 'לא ניתן לטעון את התמונה.'
              : 'טוען תמונה…'}
          </p>
        )}
      </div>
    </dialog>
  );
}

export function ServicePhotoPreview({
  event,
  photos,
}: {
  event: ServiceEvent;
  photos: ServicePhotoSource;
}) {
  const anchor = useRef<HTMLDivElement>(null);
  const [visible, setVisible] = useState(false);
  const [sides, setSides] = useState<readonly ServicePhotoSide[]>([]);
  const [unavailable, setUnavailable] = useState(false);
  const [open, show] = useState(false);
  useEffect(() => {
    const node = anchor.current;
    if (!node) return;
    if (typeof IntersectionObserver === 'undefined') {
      // Fallback for embedded/older browsers.
      const timer = window.setTimeout(() => setVisible(true), 0);
      return () => window.clearTimeout(timer);
    }
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) {
          setVisible(true);
        } else {
          setVisible(false);
        }
      },
      { rootMargin: '96px' },
    );
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    if (!visible) return;
    let active = true;
    void photos.sides(event).then(
      (next) => {
        if (active) {
          setSides(next);
          setUnavailable(false);
        }
      },
      () => {
        if (active) {
          setSides([]);
          setUnavailable(true);
        }
      },
    );
    return () => {
      active = false;
    };
  }, [event, photos, visible]);
  const thumbnail = usePrivateImage(
    event,
    photos,
    visible || open ? sides[0] : undefined,
  );
  return (
    <div ref={anchor} className={styles.preview}>
      {(unavailable ||
        (sides.length > 0 && thumbnail.mode === 'unavailable')) && (
        <p role="status" className={styles.message}>
          לא ניתן לטעון את תמונות האירוע.
        </p>
      )}
      {thumbnail.mode === 'ready' && (
        <>
          <button
            type="button"
            className={styles.thumbnail}
            onClick={() => show(true)}
          >
            <PrivateImage image={thumbnail.image} alt="" />
            {sides.length === 1 ? 'תמונה אחת' : `${sides.length} תמונות`}
            <span className={styles.caption}>פתיחת גלריה</span>
          </button>
          {open && (
            <PhotoGallery
              event={event}
              photos={photos}
              sides={sides}
              thumbnail={thumbnail}
              close={() => show(false)}
            />
          )}
        </>
      )}
    </div>
  );
}
