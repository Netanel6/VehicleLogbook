import type { FirebaseApp } from 'firebase/app';
import type { Auth } from 'firebase/auth';
import {
  connectStorageEmulator,
  getBytes,
  getMetadata,
  getStorage,
  ref,
} from 'firebase/storage';
import {
  servicePhotoSides,
  type ServiceEvent,
  type ServicePhotoSide,
  type ServicePhotoSource,
} from '../domain/ServiceEvent';

const limit = 8 * 1024 * 1024;
const eventID = /^[A-Za-z0-9]{20}$/;

export function firebaseServicePhotos(
  app: FirebaseApp,
  auth: Auth,
  bucket: string,
  emulator: boolean,
): ServicePhotoSource {
  function storage() {
    // Prevent a malformed live configuration from breaking shifts or service records.
    if (!/^[a-z0-9.-]+$/.test(bucket)) throw new Error('Invalid photo bucket.');
    const client = getStorage(app, `gs://${bucket}`);
    if (!initialized) {
      if (emulator) connectStorageEmulator(client, '127.0.0.1', 9199);
      client.maxOperationRetryTime = 12_000;
      initialized = true;
    }
    return client;
  }
  let initialized = false;
  function object(event: ServiceEvent, side: ServicePhotoSide) {
    if (
      !event.driverId ||
      event.driverId.includes('/') ||
      !eventID.test(event.id)
    )
      throw new Error('Invalid photo reference.');
    return ref(
      storage(),
      `serviceEventPhotos/${event.driverId}/${event.id}/${side}.jpg`,
    );
  }
  return {
    async sides(event) {
      const user = auth.currentUser;
      if (!user) throw new Error('Photo session unavailable.');
      if (
        !event.driverId ||
        event.driverId.includes('/') ||
        !eventID.test(event.id)
      )
        return [];
      const found = await Promise.all(
        servicePhotoSides.map(async (side) => {
          try {
            const data = await getMetadata(object(event, side));
            return data.contentType === 'image/jpeg' &&
              data.size >= 4 &&
              data.size <= limit
              ? side
              : null;
          } catch (failure) {
            if (
              failure &&
              typeof failure === 'object' &&
              'code' in failure &&
              failure.code === 'storage/object-not-found'
            )
              return null;
            throw failure;
          }
        }),
      );
      if (auth.currentUser !== user) throw new Error('Photo session changed.');
      return found.filter((side): side is ServicePhotoSide => side !== null);
    },
    async image(event, side) {
      const user = auth.currentUser;
      if (!user) throw new Error('Photo session unavailable.');
      const data = await getBytes(object(event, side), limit);
      const bytes = new Uint8Array(data);
      if (
        auth.currentUser !== user ||
        bytes.length < 4 ||
        bytes.length > limit ||
        bytes[0] !== 0xff ||
        bytes[1] !== 0xd8 ||
        bytes[2] !== 0xff
      )
        throw new Error('Photo unavailable.');
      // The emulator can return bytes as a generic content type even for JPEG objects.
      return new Blob([data], { type: 'image/jpeg' });
    },
  };
}
